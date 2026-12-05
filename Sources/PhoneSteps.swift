import Foundation
import CoreMotion

final class PhoneSteps {
    enum Failure: Error { case notAvailable, notAuthorized, noData }
    private let pedometer = CMPedometer()

    private func count(_ from: Date, _ until: Date) async throws -> Int {
        guard from < until else { return 0 }
        return try await withCheckedThrowingContinuation { (reply: CheckedContinuation<Int, Error>) in
            pedometer.queryPedometerData(from: from, to: until) { data, error in
                if let data, error == nil { reply.resume(returning: max(0, data.numberOfSteps.intValue)) }
                else { reply.resume(throwing: error ?? Failure.noData) }
            }
        }
    }

    private func windows(on start: Date, earliest: Date, end: Date, calendar: Calendar) async throws -> Walk {
        let total = try await count(earliest, end)
        func boundary(_ hour: Int) -> Date {
            calendar.date(bySettingHour: hour, minute: 0, second: 0, of: start, matchingPolicy: .nextTime) ?? end
        }
        let dawn = await (try? count(earliest, min(boundary(7), end))) ?? 0
        let early = await (try? count(earliest, min(boundary(6), end))) ?? 0
        let dusk = await (try? count(max(earliest, boundary(21)), end)) ?? 0
        let late = await (try? count(max(earliest, boundary(23)), end)) ?? 0
        return Walk(total: total, beforeSix: min(total, early), beforeSeven: min(total, dawn),
                    afterNine: min(total, dusk), afterEleven: min(total, late))
    }

    /// Core Motion only keeps seven days. Only reconstruct complete calendar
    /// days in that window (apart from the journey's deliberate first partial day).
    func history(start: Int, startsAt: Date?, now: Date, calendar: Calendar) async throws -> [Int: Walk] {
        guard CMPedometer.isStepCountingAvailable() else { throw Failure.notAvailable }
        if [.denied, .restricted].contains(CMPedometer.authorizationStatus()) { throw Failure.notAuthorized }
        let today = LocalDay.id(now, using: calendar)
        guard start <= today else { return [:] }
        let cutoff = now.addingTimeInterval(-7 * 86400 + 600)
        var result: [Int: Walk] = [:]
        for day in stride(from: today, through: max(start, today - 6), by: -1) {
            guard let midnight = LocalDay.start(day, using: calendar),
                  let next = calendar.date(byAdding: .day, value: 1, to: midnight) else { continue }
            let earliest = max(midnight, startsAt ?? midnight)
            guard earliest >= cutoff else { continue }
            do {
                result[day] = try await windows(on: midnight, earliest: earliest, end: min(next, now), calendar: calendar)
            } catch {
                if day == today {
                    if [.denied, .restricted].contains(CMPedometer.authorizationStatus()) { throw Failure.notAuthorized }
                    throw error
                }
            }
        }
        return result
    }
}
