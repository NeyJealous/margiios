import Foundation

struct WidgetSnapshot: Codable {
    static let kind = "MarginaliaSteps"
    static let group = "group.io.github.neyjealous.marginalia"
    let timestamp: Date
    let stage: String
    let steps: Int
    let quota: Int
    let roadNote: String
    let english: Bool
    let miniature: Data?

    private static var url: URL? {
        let mapped = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
        let candidates = mapped.filter { $0 == group || $0.hasPrefix(group + ".") } + [group]
        for groupID in candidates {
            if let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) {
                return dir.appendingPathComponent("marginalia-widget.json")
            }
        }
        return nil
    }
    static func read() -> Self? {
        guard let url, let bytes = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: bytes)
    }
    @discardableResult
    func write() -> Bool {
        guard let url = Self.url, let data = try? JSONEncoder().encode(self) else { return false }
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch { return false }
    }
}
