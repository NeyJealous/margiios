import Foundation

struct LocalizedText: Decodable {
    let ru: String
    let en: String
}

struct RoadStage: Decodable, Identifiable {
    let id: String
    let part: String
    let length: Int
    let name: LocalizedText
    let guardian: LocalizedText
    let trial: String
    let args: [Double]
    let bribe: Int

    static func decodeRoad(_ data: Data) throws -> [RoadStage] {
        try JSONDecoder().decode([RoadStage].self, from: data)
    }
}

extension LocalizedText {
    func inLanguage(_ english: Bool) -> String { english ? en : ru }
}
