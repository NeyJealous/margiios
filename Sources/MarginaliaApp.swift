import Foundation
import SwiftUI
import UIKit

private struct StoryScene: Decodable {
    let at: Double
    let title: LocalizedText
    let text: LocalizedText
}
private struct StoryStage: Decodable {
    let id: String
    let scenes: [StoryScene]
}
private struct StoryFile: Decodable { let stages: [StoryStage] }

@main
struct MarginaliaApp: App {
    var body: some Scene { WindowGroup { RoadView() } }
}

private struct RoadView: View {
    @AppStorage("stepsLedgerV1") private var ledgerData: Data = Data()
    @AppStorage("femaleHero") private var femaleHero = false
    @Environment(\.scenePhase) private var phase
    @State private var stages: [RoadStage] = []
    @State private var story: [String: [StoryScene]] = [:]
    @State private var error: String?
    @State private var refreshError: String?
    @State private var busy = false
    @State private var todayCount = 0
    @State private var pedometer = PhoneSteps()
    private let paper = Color(red: 0.97, green: 0.91, blue: 0.79)
    private let ink = Color(red: 0.26, green: 0.13, blue: 0.08)
    private var ledger: [String: Int] { (try? JSONDecoder().decode([String:Int].self, from: ledgerData)) ?? [:] }
    private var today: String { key(Date()) }
    private var total: Int { ledger.values.reduce(0, +) }
    private var maxSteps: Int { stages.map(\.length).reduce(0,+) }
    private var location: (Int, Int) {
        var remaining = total
        for (i, stage) in stages.enumerated() {
            if remaining < stage.length { return (i, remaining) }
            remaining -= stage.length
        }
        let last = max(0, stages.count - 1)
        return (last, stages.last?.length ?? 0)
    }
    private func key(_ date: Date) -> String {
        let c = Calendar.autoupdatingCurrent.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    private var quota: Int {
        let calendar = Calendar.autoupdatingCurrent
        let counts = (1...7).compactMap { calendar.date(byAdding: .day, value: -$0, to: Date()) }
            .compactMap { ledger[key($0)] }.filter { $0 >= 500 }.sorted()
        guard counts.count >= 3 else { return 6000 }
        let mid = counts.count / 2
        let median = counts.count.isMultiple(of: 2) ? (counts[mid-1]+counts[mid])/2 : counts[mid]
        return min(25000, max(3000, Int(Double(median) * 0.9 / 500.0) * 500))
    }
    var body: some View {
        TabView {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let error { Text(error) }
                        if !stages.isEmpty {
                            let (index, position) = location
                            let stage = stages[index]
                            if let url = Bundle.main.resourceURL?.appendingPathComponent("Resources/Art/st_\(stage.id).png"),
                               let picture = UIImage(contentsOfFile: url.path) {
                                Image(uiImage: picture).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 16))
                            }
                            Text(stage.name.ru).font(.system(.largeTitle, design: .serif).bold())
                            ProgressView(value: Double(position), total: Double(stage.length)).tint(ink)
                            Text("На дороге: \(min(total, maxSteps).formatted()) из \(maxSteps.formatted())")
                            Text("Сегодня: \(todayCount.formatted()) / \(quota.formatted()) шагов").font(.headline)
                            if let refreshError { Text(refreshError).font(.callout) }
                            Button("Обновить шаги") { Task { await refresh() } }.buttonStyle(.borderedProminent).tint(ink).disabled(busy)
                            Toggle("Героиня", isOn: $femaleHero)
                            Text("Пробная версия: страницы открываются по пройденным шагам. Испытания стражей пока не блокируют путь.").font(.footnote)
                        }
                    }.frame(maxWidth: 560).padding()
                }.background(paper).foregroundStyle(ink).navigationTitle("Дорога")
            }.tabItem { Label("Дорога", systemImage: "figure.walk") }
            NavigationStack {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 15) {
                        ForEach(stages.indices, id: \.self) { index in
                            let stage = stages[index]
                            if index <= location.0 {
                                let fraction = index < location.0 ? 1.0 : Double(location.1)/Double(stage.length)
                                let available = (story[stage.id] ?? []).filter { $0.at <= fraction + 0.0001 }
                                if !available.isEmpty {
                                    Text(stage.name.ru).font(.system(.title2, design: .serif).bold())
                                    ForEach(available.indices, id: \.self) { i in
                                        NavigationLink {
                                            ScrollView {
                                                Text(render(available[i].text.ru))
                                                    .font(.system(.title3, design: .serif))
                                                    .frame(maxWidth: 620, alignment: .leading).padding()
                                            }.background(paper).foregroundStyle(ink)
                                              .navigationTitle(render(available[i].title.ru)).navigationBarTitleDisplayMode(.inline)
                                        } label: { Text(render(available[i].title.ru)).frame(maxWidth: .infinity, alignment: .leading) }
                                    }
                                }
                            }
                        }
                    }.padding()
                }.background(paper).foregroundStyle(ink).navigationTitle("Книга")
            }.tabItem { Label("Книга", systemImage: "book") }
        }
        .task { if stages.isEmpty { loadContent() }; await refresh() }
        .onChange(of: phase) { newPhase in if newPhase == .active { Task { await refresh() } } }
    }

    private func render(_ input: String) -> String {
        let result = NSMutableString(string: input)
        let regex = try! NSRegularExpression(pattern: #"\{([^{}|]*)\|([^{}|]*)\}"#)
        let ns = input as NSString
        for match in regex.matches(in: input, range: NSRange(location: 0, length: ns.length)).reversed() {
            result.replaceCharacters(in: match.range, with: ns.substring(with: match.range(at: femaleHero ? 2 : 1)))
        }
        return result as String
    }
    private func loadContent() {
        do {
            guard let root = Bundle.main.resourceURL?.appendingPathComponent("Resources") else { return }
            stages = try RoadStage.decodeRoad(Data(contentsOf: root.appendingPathComponent("road.json")))
            for name in ["hell1","hell2","purgatory","paradise"] {
                let file = root.appendingPathComponent("story/\(name).json")
                let contents = try JSONDecoder().decode(StoryFile.self, from: Data(contentsOf: file))
                for stage in contents.stages { story[stage.id] = stage.scenes }
            }
        } catch { self.error = "Не удалось открыть файлы истории." }
    }
    @MainActor private func refresh() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let day = today
        todayCount = ledger[day] ?? 0
        do {
            let count = try await pedometer.today()
            guard today == day else { return }
            var copy = ledger
            copy[day] = max(copy[day] ?? 0, count)
            ledgerData = try JSONEncoder().encode(copy)
            todayCount = copy[day] ?? 0
            refreshError = nil
        } catch PhoneSteps.Failure.notAvailable {
            refreshError = "На этом устройстве счётчик шагов недоступен."
        } catch PhoneSteps.Failure.notAuthorized {
            refreshError = "Разреши доступ к движению в настройках iPhone."
        } catch {
            refreshError = "Не удалось прочитать шаги. Сохранённый прогресс не сброшен."
        }
    }
}
