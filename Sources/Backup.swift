import Foundation

enum BackupError: Error { case invalid }
struct Backup: Codable {
    var format = 1
    let journey: Journey
}
private struct AndroidSave: Decodable {
    struct Day: Decodable {
        let phone: Int?
        let health: Int?
        let ph: [Int]?
        let hh: [Int]?
    }
    struct Settings: Decodable {
        let firstQuota: Int?
        let female: Bool?
        let crime: String?
    }
    let start: Int
    let days: [Int: Day]?
    let quotas: [Int: Int]?
    let bribes: [String: Int]?
    let spent: Int?
    let indulgences: Int?
    let covered: Set<Int>?
    let found: [String: Int]?
    let seen: Int?
    let settings: Settings?
}

extension Journey {
    static func restore(_ data: Data, today: Int, tale: Tale, english: Bool) throws -> Journey {
        guard data.count <= 4_000_000 else { throw BackupError.invalid }
        let decoder = JSONDecoder()
        var journey: Journey
        if let backup = try? decoder.decode(Backup.self, from: data) {
            guard backup.format == 1 else { throw BackupError.invalid }
            journey = backup.journey
        } else {
            let old = try decoder.decode(AndroidSave.self, from: data)
            journey = Journey(start: old.start, startsAt: nil)
            journey.days = (old.days ?? [:]).mapValues { day in
                let phone = min(70_000, max(0, day.phone ?? 0)), health = min(70_000, max(0, day.health ?? 0))
                let total = max(phone, health)
                let hours = (health > phone ? day.hh : day.ph) ?? []
                func hoursIn(_ range: Range<Int>) -> Int {
                    hours.prefix(24).enumerated().reduce(0) { $0 + (range.contains($1.offset) ? min(total, max(0, $1.element)) : 0) }
                }
                return Walk(total: total, beforeSix: min(total, hoursIn(0..<6)), beforeSeven: min(total, hoursIn(0..<7)),
                            afterNine: min(total, hoursIn(21..<24)), afterEleven: min(total, hoursIn(23..<24)))
            }
            journey.quotas = old.quotas ?? [:]
            journey.bribes = old.bribes ?? [:]
            journey.spent = old.spent ?? 0
            journey.indulgences = old.indulgences ?? 0
            journey.covered = old.covered ?? []
            journey.female = old.settings?.female ?? false
            journey.crime = old.settings?.crime ?? ""
            journey.firstQuota = old.settings?.firstQuota ?? 8000
            for (key, day) in old.found ?? [:] {
                guard key.hasPrefix("d"), let id = Int(key.dropFirst()), (0..<60).contains(id) else { continue }
                journey.found[id] = day
            }
            journey.phoneFrom = today + 1
            try journey.validate(today: today, road: tale.road)
            let pages = tale.pages(journey.progress(today, road: tale.road), journey, english: english)
            journey.readPages = Set(pages.prefix(max(0, old.seen ?? 0)).map(\.id))
        }
        try journey.validate(today: today, road: tale.road)
        return journey
    }

    private func validate(today: Int, road: [RoadStage]) throws {
        guard (0...today).contains(start), (3_000...25_000).contains(firstQuota),
              (0...100_000).contains(spent), (0...2).contains(indulgences),
              phoneFrom.map({ (start...(today + 1)).contains($0) }) ?? true,
              days.keys.allSatisfy({ (start...(today + 1)).contains($0) }),
              days.values.allSatisfy({ w in
                  (0...70_000).contains(w.total) && [w.beforeSix,w.beforeSeven,w.afterNine,w.afterEleven].allSatisfy { (0...w.total).contains($0) }
              }),
              quotas.values.allSatisfy({ (3000...25_000).contains($0) }),
              bribes.allSatisfy({ key, d in road.contains { $0.id == key && $0.bribe > 0 } && (start...(today + 1)).contains(d) }),
              covered.allSatisfy({ (start...(today + 1)).contains($0) }),
              found.allSatisfy({ (0..<60).contains($0.key) && (start...(today + 1)).contains($0.value) })
        else { throw BackupError.invalid }
    }
}
