import Foundation

struct TaleScene: Decodable {
    let at: Double
    let title: LocalizedText
    let text: LocalizedText
}
struct TaleStage: Decodable {
    let id: String
    let scenes: [TaleScene]
    let gate: LocalizedText?
    let honest: LocalizedText?
    let bribe: LocalizedText?
}
struct TaleFile: Decodable { let stages: [TaleStage] }
struct Crime: Decodable, Identifiable {
    let id: String
    let line: LocalizedText
    let verdict: LocalizedText
    let coda: LocalizedText
}
struct Discovery: Decodable, Identifiable {
    let id: Int
    let name: LocalizedText
    let hint: LocalizedText
}
struct Page: Identifiable {
    let id: String
    let stage: Int
    let title: String
    let text: String
}
struct Tale {
    var road: [RoadStage] = []
    var stages: [String: TaleStage] = [:]
    var sins: [LocalizedText] = []
    var crimes: [Crime] = []
    var discoveries: [Discovery] = []

    init() {}
    init(root: URL) throws {
        func read<T: Decodable>(_ path: String, as type: T.Type) throws -> T {
            try JSONDecoder().decode(type, from: Data(contentsOf: root.appendingPathComponent(path)))
        }
        road = try read("road.json", as: [RoadStage].self)
        discoveries = try read("discoveries.json", as: [Discovery].self)
        crimes = try read("story/crimes.json", as: [Crime].self)
        sins = try read("story/sins.json", as: [LocalizedText].self)
        for f in ["hell1", "hell2", "purgatory", "paradise"] {
            for stage in try read("story/\(f).json", as: TaleFile.self).stages { stages[stage.id] = stage }
        }
    }

    func pages(_ p: RoadProgress, _ w: Journey, english: Bool) -> [Page] {
        func l(_ words: LocalizedText?) -> String { words?.inLanguage(english) ?? "" }
        var result: [Page] = []
        let actual = crimes.first { $0.id == w.crime } ?? crimes.first
        let otherSins = sins.filter { !$0.en.contains("off-key") && $0.en != actual?.line.en }
        for (i, s) in road.enumerated() where i <= p.stage {
            guard let t = stages[s.id] else { continue }
            let fraction = i < p.stage ? 1 : Double(p.position) / Double(s.length)
            func append(_ key: String, _ title: String, _ text: String) {
                guard !text.isEmpty else { return }
                result.append(Page(id: "\(s.id):\(key)", stage: i,
                                   title: Self.gender(title, female: w.female),
                                   text: Self.gender(text, female: w.female)))
            }
            for (n, entry) in t.scenes.enumerated() where entry.at <= fraction + 0.0001 {
                append("SCENE:\(n)", l(entry.title), l(entry.text))
            }
            if fraction >= 1, let gate = t.gate {
                let hashed = s.id.utf16.reduce(Int32(0)) { $0 &* 31 &+ Int32($1) } &* 31 &+ Int32(clamping: w.start)
                let index = otherSins.isEmpty ? 0 : (Int(hashed) % otherSins.count + otherSins.count) % otherSins.count
                let sin = otherSins.isEmpty ? "" : l(otherSins[index])
                let line = l(actual?.line)
                append("GATE:0", l(s.guardian).isEmpty ? l(s.name) : l(s.guardian), l(gate)
                    .replacingOccurrences(of: "{sin}", with: sin)
                    .replacingOccurrences(of: "{crime}", with: line.prefix(1).uppercased() + String(line.dropFirst()))
                    .replacingOccurrences(of: "{verdict}", with: l(actual?.verdict))
                    .replacingOccurrences(of: "{coda}", with: l(actual?.coda)))
            }
            if let pass = p.passed[i] {
                let alternative = l(t.bribe)
                append("PASS:0", english ? "Onwards" : "Дальше",
                       pass.bribed && !alternative.isEmpty ? alternative : l(t.honest))
            }
        }
        return result
    }

    static func gender(_ text: String, female: Bool) -> String {
        guard text.contains("|") else { return text }
        return text.replacingOccurrences(of: #"\{([^{}|]*)\|([^{}|]*)\}"#,
                                         with: female ? "$2" : "$1", options: .regularExpression)
    }
}
