import Foundation

struct Walk: Codable {
    var total = 0
    var beforeSix = 0
    var beforeSeven = 0
    var afterNine = 0
    var afterEleven = 0
}

enum LocalDay {
    static func calendar(timeZone: TimeZone = .autoupdatingCurrent) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        return c
    }
    static let utc = calendar(timeZone: TimeZone(secondsFromGMT: 0)!)
    static func id(_ date: Date, using c: Calendar = calendar()) -> Int {
        let local = c.dateComponents([.year, .month, .day], from: date)
        return Int(utc.date(from: local)!.timeIntervalSince1970 / 86400)
    }
    static func utcDate(_ day: Int) -> Date { Date(timeIntervalSince1970: Double(day) * 86400) }
    static func start(_ day: Int, using c: Calendar) -> Date? {
        c.date(from: utc.dateComponents([.year, .month, .day], from: utcDate(day)))
    }
    static func parse(_ text: String) -> Int? {
        let f = DateFormatter()
        f.calendar = utc
        f.timeZone = utc.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard let date = f.date(from: text), f.string(from: date) == text else { return nil }
        return id(date, using: utc)
    }
}

struct Journey: Codable {
    var start: Int
    var startsAt: Date?
    var days: [Int: Walk] = [:]
    var quotas: [Int: Int] = [:]
    var bribes: [String: Int] = [:]
    var spent = 0
    var indulgences = 0
    var covered: Set<Int> = []
    var found: [Int: Int] = [:]
    var firstQuota = 8000
    var female = false
    var crime = ""
    var readPages: Set<String> = []
    // Keep imported/prototype observations separate from new phone totals.
    var phoneFrom: Int? = nil

    func range(_ today: Int) -> Range<Int> {
        start <= today ? start..<(today + 1) : start..<start
    }
    func walk(_ day: Int) -> Walk { days[day] ?? Walk() }
    func quota(_ day: Int) -> Int {
        if let stored = quotas[day] { return stored }
        let counts = ((day - 7)..<day).map { walk($0).total }.filter { $0 >= 500 }.sorted()
        guard counts.count >= 3 else { return firstQuota }
        let mid = counts.count / 2
        let median = counts.count % 2 == 0 ? (counts[mid - 1] + counts[mid]) / 2 : counts[mid]
        return min(25_000, max(3_000, median * 9 / 5_000 * 500))
    }
    func met(_ day: Int) -> Bool { walk(day).total >= quota(day) }
    func leaf(_ day: Int) -> Bool { walk(day).total >= 2 * quota(day) }
    func balance(_ today: Int) -> Int {
        max(0, range(today).reduce(0) { $0 + (met($1) ? 1 : 0) + (leaf($1) ? 1 : 0) } - spent)
    }
    func streak(_ today: Int) -> Int {
        var day = met(today) ? today : today - 1
        var n = 0
        while day >= start && (met(day) || covered.contains(day)) {
            if met(day) { n += 1 }
            day -= 1
        }
        return n
    }
    @discardableResult
    mutating func record(_ steps: Walk, on day: Int) -> Bool {
        guard day >= start && day >= (phoneFrom ?? start) else { return false }
        let old = walk(day)
        // Each read is cumulative for its window, never a delta. A failed
        // narrow read cannot erase an earlier confirmed count.
        let merged = Walk(total: max(old.total, min(70_000, steps.total)),
                          beforeSix: max(old.beforeSix, steps.beforeSix),
                          beforeSeven: max(old.beforeSeven, steps.beforeSeven),
                          afterNine: max(old.afterNine, steps.afterNine),
                          afterEleven: max(old.afterEleven, steps.afterEleven))
        days[day] = merged
        return true
    }

    mutating func tick(_ today: Int, road: [RoadStage]) {
        for d in range(today) where d >= today - 60 && quotas[d] == nil { quotas[d] = quota(d) }
        if indulgences > 0 && today > start {
            for d in max(start + 1, today - 7)..<today {
                if indulgences > 0 && !met(d) && !covered.contains(d) && streak(d - 1) >= 2 {
                    covered.insert(d)
                    indulgences -= 1
                }
            }
        }
        let p = progress(today, road: road)
        for id in Discoveries.unlocked(self, p, today) where found[id] == nil { found[id] = today }
    }

    mutating func buy(_ today: Int) {
        guard indulgences < 2 && balance(today) >= 5 else { return }
        spent += 5
        indulgences += 1
    }

    mutating func pay(_ today: Int, road: [RoadStage]) {
        let p = progress(today, road: road)
        guard p.atGate, road.indices.contains(p.stage) else { return }
        let s = road[p.stage]
        guard s.part == "HELL", s.bribe > 0, balance(today) >= s.bribe else { return }
        bribes[s.id] = today
        spent += s.bribe
        tick(today, road: road)
    }

    func progress(_ today: Int, road: [RoadStage]) -> RoadProgress {
        var p = RoadProgress()
        guard !road.isEmpty else { return p }
        for d in range(today) {
            var left = walk(d).total
            while road.indices.contains(p.stage) {
                let s = road[p.stage]
                if p.position == s.length {
                    if s.trial != "None" {
                        if p.arrived[p.stage] == nil { p.arrived[p.stage] = d }
                        let bribed = bribes[s.id].map { $0 <= d } ?? false
                        guard bribed || trialMet(s, from: p.arrived[p.stage] ?? d, through: d) else {
                            p.bank += left
                            p.atGate = true
                            break
                        }
                        p.passed[p.stage] = GatePass(day: d, bribed: bribed)
                        left += p.bank
                        p.bank = 0
                        p.atGate = false
                    } else { p.passed[p.stage] = GatePass(day: d, bribed: false) }
                    p.stage += 1
                    p.position = 0
                    continue
                }
                guard left > 0 else { break }
                let take = min(s.length - p.position, left)
                p.position += take
                p.walked += take
                left -= take
            }
            if p.stage == road.count { p.finished = d; break }
        }
        return p
    }

    private func target(_ s: RoadStage, _ day: Int, streak: Bool = false) -> Int {
        let ratio = streak ? (s.args.dropFirst().first ?? 1) : (s.args.first ?? 1)
        return Int((Double(quota(day)) * ratio + 0.000001) / 100) * 100
    }
    func trialCount(_ s: RoadStage, _ d: Int) -> (Int, Int) {
        switch s.trial {
        case "Day": return (walk(d).total, target(s, d))
        case "Streak":
            let n = Int(s.args.first ?? 1)
            var day = walk(d).total >= target(s, d, streak: true) ? d : d - 1
            var count = 0
            while day >= start && count < n && walk(day).total >= target(s, day, streak: true) {
                day -= 1
                count += 1
            }
            return (count, n)
        case "Week":
            return (((d - 6)...d).reduce(0) { $0 + walk($1).total },
                    ((d - 6)...d).reduce(0) { $0 + quota($1) })
        case "Dawn": return (walk(d).beforeSeven, Int(s.args.first ?? 0))
        case "Dusk": return (walk(d).afterNine, Int(s.args.first ?? 0))
        default: return (0, 0)
        }
    }
    func trialMet(_ s: RoadStage, from: Int, through end: Int) -> Bool {
        guard from <= end else { return false }
        return (from...end).contains { d in
            if s.trial == "Week" && d - 6 < start { return false }
            if s.trial == "Streak" && walk(d).total < target(s, d, streak: true) { return false }
            let (done, required) = trialCount(s, d)
            return done >= required
        }
    }
}

struct GatePass { let day: Int; let bribed: Bool }
struct RoadProgress {
    var stage = 0
    var position = 0
    var bank = 0
    var walked = 0
    var arrived: [Int: Int] = [:]
    var passed: [Int: GatePass] = [:]
    var atGate = false
    var finished: Int?
}

enum Discoveries {
    static func unlocked(_ w: Journey, _ p: RoadProgress, _ today: Int) -> Set<Int> {
        var out = Set(p.passed.keys)
        var consecutive = 0, doubles = 0, best = 0, bestDouble = 0, leaves = 0, mondays = 0
        var lessonDays: Set<Int> = []
        let cal = LocalDay.utc
        for d in w.range(today) {
            let count = w.walk(d)
            for (i, threshold) in [15_000, 20_000, 25_000, 30_000].enumerated() where count.total >= threshold {
                out.insert(i + 31)
            }
            if count.beforeSix >= 2_000 { out.insert(39) }
            if count.afterEleven >= 1_000 { out.insert(40) }
            if d < today && (6660...6669).contains(count.total) { out.insert(58) }
            let c = cal.dateComponents([.month, .day, .weekday], from: LocalDay.utcDate(d))
            if c.month == 1 && c.day == 1 && count.total >= 5_000 { out.insert(46) }
            if w.met(d) {
                consecutive += 1
                best = max(best, consecutive)
                let x = (Double(d) + 0.5 - 10_962.76) / 29.530588853
                let phase = x - floor(x)
                if abs(phase - 0.5) < 0.034 { out.insert(41) }
                if phase < 0.034 || phase > 0.966 { out.insert(42) }
                if let weekday = c.weekday { lessonDays.insert(weekday) }
                if c.weekday == 2 { mondays += 1 }
                if c.weekday == 6 && c.day == 13 { out.insert(44) }
                if c.weekday == 1 && d > w.start && w.met(d - 1) { out.insert(45) }
                if d - 3 > w.start && (1...3).allSatisfy({ !w.met(d - $0) }) { out.insert(57) }
            } else { consecutive = 0 }
            if w.leaf(d) {
                leaves += 1
                doubles += 1
                bestDouble = max(bestDouble, doubles)
            } else { doubles = 0 }
        }
        for (i, n) in [3, 7, 14, 30].enumerated() where best >= n { out.insert(i + 35) }
        if mondays >= 4 { out.insert(43) }
        if leaves >= 1 { out.insert(47) }
        if leaves >= 10 { out.insert(48) }
        for (i, n) in [100_000, 500_000, 1_000_000, 2_000_000].enumerated() where p.walked + p.bank >= n { out.insert(i + 49) }
        if w.indulgences > 0 || !w.covered.isEmpty { out.insert(53) }
        if !w.bribes.isEmpty { out.insert(54) }
        if p.passed.filter({ $0.key <= 10 && !$0.value.bribed }).count >= 5 { out.insert(55) }
        if bestDouble >= 3 { out.insert(56) }
        if lessonDays.count == 7 { out.insert(59) }
        return out
    }
}
