import Foundation
import CoreMotion

final class PhoneSteps {
    enum Failure: Error {
        case notAvailable
        case notAuthorized
        case noData
    }

    private let pedometer = CMPedometer()

    /// Reads the current local day. Do not treat denied access as zero steps.
    /// The caller should refresh when the app returns to the foreground.
    func today() async throws -> Int {
        guard CMPedometer.isStepCountingAvailable() else { throw Failure.notAvailable }
        switch CMPedometer.authorizationStatus() {
        case .denied, .restricted: throw Failure.notAuthorized
        default: break
        }
        let now = Date()
        let start = Calendar.autoupdatingCurrent.startOfDay(for: now)
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Int, Error>) in
            pedometer.queryPedometerData(from: start, to: now) { data, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let data {
                    continuation.resume(returning: data.numberOfSteps.intValue)
                } else {
                    continuation.resume(throwing: Failure.noData)
                }
            }
        }
    }
}
