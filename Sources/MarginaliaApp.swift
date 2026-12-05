import Foundation
import SwiftUI
import UniformTypeIdentifiers
import UIKit
#if MARGINALIA_WIDGET
import WidgetKit
#endif

@main
struct MarginaliaApp: App {
    var body: some Scene { WindowGroup { JourneyView() } }
}

let parchment = Color(red: 0.97, green: 0.91, blue: 0.79)
let ink = Color(red: 0.26, green: 0.13, blue: 0.08)
let gilt = Color(red: 0.54, green: 0.32, blue: 0.07)

struct Miniature: View {
    let name: String
    var decorative = true
    var body: some View {
        if let root = Bundle.main.resourceURL,
           let file = UIImage(contentsOfFile: root.appendingPathComponent("Resources/Art/\(name).\(name.hasPrefix("st_") ? "jpg" : "png")").path) {
            Image(uiImage: file).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(decorative)
        }
    }
}

struct SaveDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    var data: Data
    init(data: Data = Data()) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw BackupError.invalid }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct JourneyView: View {
    @AppStorage("journeyV2") private var saved = Data()
    @AppStorage("journeyBackupV2") private var recovery = Data()
    @State private var revision = UUID()
    @AppStorage("stepsLedgerV1") private var legacy = Data()
    @AppStorage("femaleHero") private var legacyFemale = false
    @AppStorage("englishV2") private var english = false
    @Environment(\.scenePhase) private var phase

    @State private var tale = Tale()
    @State private var journey: Journey?
    @State private var today = LocalDay.id(Date())
    @State private var pedometer = PhoneSteps()
    @State private var busy = false
    @State private var selected = 0
    @State private var firstQuota = 8000
    @State private var female = false
    @State private var crime = ""
    @State private var motionMessage: String?
    @State private var message: String?
    @State private var pending: Journey?
    @State private var importing = false
    @State private var exporting = false
    @State private var shareURL: URL?
    @State private var choosingPostcard = false
    @State private var document = SaveDocument()
    @State private var started = false
    @State private var contentReady = false
    @State private var demo = false

    func t(_ ru: String, _ en: String) -> String { english ? en : ru }
    func l(_ words: LocalizedText) -> String { words.inLanguage(english) }
    var locale: Locale { Locale(identifier: english ? "en_US" : "ru_RU") }
    func num(_ n: Int) -> String { n.formatted(.number.locale(locale)) }
    func date(_ d: Int) -> String {
        let f = DateFormatter()
        f.calendar = LocalDay.utc
        f.timeZone = LocalDay.utc.timeZone
        f.locale = locale
        f.setLocalizedDateFormatFromTemplate("d MMMM")
        return f.string(from: LocalDay.utcDate(d))
    }

    var body: some View {
        Group {
            if let w = journey {
                tabs(w)
            } else if contentReady {
                welcome
            } else {
                VStack(spacing: 16) {
                    ProgressView()
                    Text(t("Открываем книгу…", "Opening the book…"))
                }
            }
        }
        .background(parchment)
        .tint(gilt)
        .environment(\.locale, locale)
        .preferredColorScheme(.light)
        .task {
            guard !started else { return }
            started = true
            load()
            if journey != nil { await refresh() }
        }
        .onOpenURL { url in if url.scheme == "margiios" && url.host == "book" { selected = 1 } }
        .onChange(of: english) { _ in if let journey { updateWidget(journey) } }
        .task(id: phase) {
            guard phase == .active else { return }
            if journey != nil { await refresh() }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 120_000_000_000)
                if !Task.isCancelled, journey != nil { await refresh() }
            }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json, defaultFilename: "Marginalia-progress") { result in
            if case .failure = result { message = t("Не удалось сохранить файл.", "Could not save the file.") }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let accessible = url.startAccessingSecurityScopedResource()
                defer { if accessible { url.stopAccessingSecurityScopedResource() } }
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= 4_000_000 else { throw BackupError.invalid }
                pending = try Journey.restore(Data(contentsOf: url), today: LocalDay.id(Date()), tale: tale, english: english)
            } catch {
                message = t("Не удалось открыть сохранение. Твой прогресс не изменился.", "Could not open the save. Your progress is unchanged.")
            }
        }
        .confirmationDialog(t("Заменить текущий путь?", "Replace the current journey?"),
                            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible, presenting: pending) { replacement in
            Button(t("Восстановить из файла", "Restore from file"), role: .destructive) {
                pending = nil
                revision = UUID()
                commit(replacement)
                selected = 0
            }
            Button(t("Отмена", "Cancel"), role: .cancel) { pending = nil }
        } message: { _ in
            Text(t("Импорт заменит текущий прогресс. Его можно заранее экспортировать в настройках.",
                   "Import replaces your journey. Export a copy in Settings first if you want to keep it."))
        }
        .alert(t("Marginalia", "Marginalia"),
               isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
    }

    private var welcome: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Miniature(name: "st_h0")
                    Text("Marginalia").font(.system(.largeTitle, design: .serif).bold())
                    Text(t("Дорога из Ада начинается с одного шага. Твои прогулки откроют страницы рукописи.",
                           "The road out of Hell starts with a single step. Your walks unlock pages of the manuscript."))
                    Toggle(t("Героиня", "Female runaway"), isOn: $female)
                    Stepper(t("Первый урок: \(num(firstQuota))", "First lesson: \(num(firstQuota))"), value: $firstQuota, in: 3_000...25_000, step: 500)
                    Picker(t("За что осудили?", "The charge"), selection: $crime) {
                        Text(t("Не помню", "I don't remember")).tag("")
                        ForEach(tale.crimes) { entry in Text(Tale.gender(l(entry.line), female: female)).tag(entry.id) }
                    }
                    Toggle("English", isOn: $english)
                    Button(t("Начать путь", "Begin the journey")) {
                        let time = Date()
                        today = LocalDay.id(time)
                        var w = Journey(start: today, startsAt: time)
                        w.firstQuota = firstQuota
                        w.female = female
                        w.crime = crime
                        w.tick(today, road: tale.road)
                        commit(w)
                        Task { await refresh() }
                    }.buttonStyle(.borderedProminent).accessibilityIdentifier("begin")
                    Button(t("Восстановить из файла", "Restore from file")) { importing = true }
                }.frame(maxWidth: 560, alignment: .leading).padding()
            }.background(parchment).foregroundStyle(ink)
        }
    }

    private func tabs(_ w: Journey) -> some View {
        let p = w.progress(today, road: tale.road)
        return TabView(selection: $selected) {
            navigation(t("Дорога", "Road")) { road(w, p) }
                .tabItem { Label(t("Дорога", "Road"), systemImage: "figure.walk") }.tag(0)
            navigation(t("Книга", "Book")) { book(w, p) }
                .tabItem { Label(t("Книга", "Book"), systemImage: "book") }.tag(1)
            navigation(t("Карта", "Map")) { map(p) }
                .tabItem { Label(t("Карта", "Map"), systemImage: "map") }.tag(2)
            navigation(t("Сумка", "Satchel")) { satchel(w, p) }
                .tabItem { Label(t("Сумка", "Satchel"), systemImage: "bag") }.tag(3)
            navigation(t("Настройки", "Settings")) { settings(w) }
                .tabItem { Label(t("Настройки", "Settings"), systemImage: "gearshape") }.tag(4)
        }
        .accessibilityIdentifier("journeyTabs")
    }

    private func navigation<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        NavigationStack {
            ScrollView {
                content().frame(maxWidth: 620, alignment: .leading).padding()
            }.background(parchment).foregroundStyle(ink).navigationTitle(title)
        }
    }

    @ViewBuilder private func road(_ w: Journey, _ p: RoadProgress) -> some View {
        if let s = tale.road[safe: min(p.stage, tale.road.count - 1)] {
            let walked = p.finished != nil ? s.length : p.position
            let count = w.walk(today).total
            let goal = w.quota(today)
            VStack(alignment: .leading, spacing: 16) {
                Miniature(name: "st_\(s.id)")
                Text(p.finished == nil ? l(s.name) : t("Путь завершён", "Journey complete"))
                    .font(.system(.largeTitle, design: .serif).bold())
                ProgressView(value: Double(walked), total: Double(s.length))
                Text(t("Пройдено: \(num(p.walked)) / \(num(2_730_000))", "On the road: \(num(p.walked)) / \(num(2_730_000))"))
                if p.atGate { gate(w, p, s) }
                else if p.finished == nil {
                    Text(t("До конца этапа: \(num(s.length - walked)) шагов", "\(num(s.length - walked)) steps to the end of this stage"))
                }
                Divider()
                Text(t("Сегодня: \(num(count)) / \(num(goal)) шагов", "Today: \(num(count)) / \(num(goal)) steps"))
                    .font(.headline)
                ProgressView(value: Double(min(count, goal)), total: Double(goal))
                Text(t("Серия: \(w.streak(today)) · Веток: \(w.balance(today))", "Streak: \(w.streak(today)) · Branches: \(w.balance(today))"))
                if let motionMessage { Text(motionMessage).font(.footnote) }
                Button(t("Обновить шаги", "Refresh steps")) { Task { await refresh() } }
                    .buttonStyle(.bordered).disabled(busy)
                Button(t("Открыть книгу", "Open the book")) { selected = 1 }
                    .buttonStyle(.borderedProminent)
                Button(t("Сделать открытку", "Make a postcard")) { choosingPostcard = true }
                    .confirmationDialog(t("Вид открытки", "Postcard style"), isPresented: $choosingPostcard, titleVisibility: .visible) {
                        Button(t("День в пути", "Day on the road")) {
                            makePostcard(title: l(s.name), note: t("\(num(count)) шагов сегодня · \(num(p.walked)) в пути",
                                                                  "\(num(count)) steps today · \(num(p.walked)) on the road"),
                                         pictures: ["st_\(s.id)"])
                        }
                        Button(t("Разыскивается", "Wanted poster")) {
                            makePostcard(title: t("Разыскивается", "Wanted"), note: l(s.name), pictures: [poster(w, p)])
                        }
                        if let i = p.passed.keys.sorted().last(where: { tale.road[$0].trial != "None" }), let pass = p.passed[i] {
                            Button(t("Грамота стража", "Guardian’s charter")) {
                                let stage = tale.road[i]
                                let how = pass.bribed ? t("Пройдён за ветки", "Passed with branches") : t("Испытание пройдено", "Trial completed")
                                makePostcard(title: l(stage.guardian), note: "\(how) · \(date(pass.day))", pictures: ["st_\(stage.id)"])
                            }
                        }
                        if !w.found.isEmpty {
                            Button(t("Находки на полях", "In the margins")) {
                                let ids = w.found.keys.sorted { (w.found[$0] ?? 0, $0) > (w.found[$1] ?? 0, $1) }
                                makePostcard(title: t("На полях", "In the margins"),
                                             note: t("Найдено: \(w.found.count) из 60", "Found: \(w.found.count) of 60"),
                                             pictures: ids.prefix(4).map { "dr_\($0)" })
                            }
                        }
                    }
                if let shareURL { ShareLink(item: shareURL) }
            }
        }
    }

    private func gate(_ w: Journey, _ p: RoadProgress, _ s: RoadStage) -> some View {
        let (actual, goal) = w.trialCount(s, today)
        let detail: String
        switch s.trial {
        case "Day": detail = t("Дневной урок", "Daily lesson")
        case "Streak": detail = t("Дней подряд", "Consecutive days")
        case "Week": detail = t("Шагов за семь дней", "Steps over seven days")
        case "Dawn": detail = t("Шагов до 07:00", "Steps before 7 AM")
        case "Dusk": detail = t("Шагов после 21:00", "Steps after 9 PM")
        default: detail = ""
        }
        return VStack(alignment: .leading, spacing: 8) {
            Text(l(s.guardian)).font(.system(.title2, design: .serif).bold())
            Text("\(detail): \(num(actual)) / \(num(goal))")
            Text(t("Сохранено у ворот: \(num(p.bank)) шагов", "Banked at the gate: \(num(p.bank)) steps")).font(.footnote)
            if s.part == "HELL", s.bribe > 0 {
                Button(t("Заплатить ветками: \(s.bribe)", "Pay \(s.bribe) branches")) {
                    change { $0.pay(today, road: tale.road) }
                }.disabled(w.balance(today) < s.bribe)
            }
        }.padding().frame(maxWidth: .infinity, alignment: .leading)
            .background(gilt.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
    }

    private func book(_ w: Journey, _ p: RoadProgress) -> some View {
        let pages = tale.pages(p, w, english: english)
        return LazyVStack(alignment: .leading, spacing: 13) {
            ForEach(tale.road.indices.filter { $0 <= p.stage }, id: \.self) { i in
                let section = pages.filter { $0.stage == i }
                if !section.isEmpty {
                    Text(l(tale.road[i].name)).font(.system(.title2, design: .serif).bold())
                    ForEach(section) { page in
                        NavigationLink {
                            ScrollView {
                                VStack(alignment: .leading, spacing: 20) {
                                    Miniature(name: "st_\(tale.road[i].id)")
                                    Text(page.text).font(.system(.title3, design: .serif)).textSelection(.enabled)
                                }.frame(maxWidth: 620, alignment: .leading).padding()
                            }.background(parchment).foregroundStyle(ink)
                                .navigationTitle(page.title).navigationBarTitleDisplayMode(.inline)
                                .onAppear { change { $0.readPages.insert(page.id) } }
                        } label: {
                            Label(page.title, systemImage: w.readPages.contains(page.id) ? "checkmark" : "book.closed")
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
        }
    }

    private func map(_ p: RoadProgress) -> some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            ForEach(tale.road.indices, id: \.self) { i in
                let s = tale.road[i]
                if i == 0 || s.part != tale.road[i-1].part {
                    Text(s.part == "HELL" ? t("Ад", "Hell") : s.part == "HEAVEN" ? t("Рай", "Heaven") : t("Чистилище", "Purgatory"))
                        .font(.system(.title, design: .serif).bold())
                }
                Label(l(s.name), systemImage: i < p.stage ? "checkmark.circle.fill" : i == p.stage ? "location.circle.fill" : "lock")
                    .opacity(i <= p.stage ? 1 : 0.68)
            }
        }
    }

    private func satchel(_ w: Journey, _ p: RoadProgress) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(t("Веток: \(w.balance(today))", "Branches: \(w.balance(today))")).font(.headline)
            DisclosureGroup(t("Разыскивается", "Wanted poster")) {
                Miniature(name: poster(w, p)).frame(maxWidth: 250).frame(maxWidth: .infinity)
                if let clean = tale.road.firstIndex(where: { $0.id == "a2" }), p.passed[clean] != nil {
                    let marks = 7 - (1...7).filter { n in
                        tale.road.firstIndex(where: { $0.id == "p\(n)" }).map { p.passed[$0] != nil } ?? false
                    }.count
                    if marks > 0 {
                        Text(String(repeating: "P ", count: marks)).font(.system(.title2, design: .serif))
                            .accessibilityLabel(t("Отметок Чистилища: \(marks)", "Marks of Purgatory: \(marks)"))
                    } else { Text(t("Все отметки Чистилища стёрты.", "Every mark of Purgatory has been erased.")) }
                }
            }
            Text(t("Индульгенций: \(w.indulgences) / 2", "Indulgences: \(w.indulgences) / 2"))
            Text(t("Урок приносит ветку, двойной урок приносит две. Индульгенция может спасти серию и стоит 5 веток.",
                   "A lesson earns one branch; a double lesson earns two. An indulgence can save a streak and costs five branches.")).font(.footnote)
            Button(t("Купить индульгенцию", "Buy an indulgence")) {
                change { $0.buy(today); $0.tick(today, road: tale.road) }
            }.disabled(w.balance(today) < 5 || w.indulgences >= 2).buttonStyle(.bordered)
            NavigationLink(t("На полях: \(w.found.count) из 60", "In the margins: \(w.found.count) of 60")) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 15) {
                        ForEach(tale.discoveries) { item in
                            let found = w.found[item.id]
                            HStack {
                                if found != nil { Miniature(name: "dr_\(item.id)").frame(width: 65, height: 65) }
                                else { Image(systemName: "lock").frame(width: 65) }
                                VStack(alignment: .leading) {
                                    Text(found != nil ? l(item.name) : t("Не найдено", "Undiscovered")).font(.headline)
                                    Text(l(item.hint)).font(.footnote)
                                    if let found { Text(date(found)).font(.caption) }
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }.padding()
                }.background(parchment).foregroundStyle(ink).navigationTitle(t("На полях", "In the margins"))
            }
            NavigationLink(t("Летопись", "Chronicle")) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(w.range(today).suffix(61).reversed()), id: \.self) { d in
                            let here = w.progress(d, road: tale.road)
                            let stage = tale.road[safe: min(here.stage, tale.road.count - 1)]
                            let steps = w.walk(d).total
                            VStack(alignment: .leading) {
                                Text("\(date(d)) · \(stage.map { l($0.name) } ?? "")").font(.headline)
                                Text(t("\(num(steps)) шагов", "\(num(steps)) steps"))
                                if w.covered.contains(d) { Text(t("День прощён индульгенцией.", "Forgiven by an indulgence.")).font(.footnote) }
                                else if w.leaf(d) { Text(t("Двойной урок.", "Double lesson.")).font(.footnote) }
                                else if w.met(d) { Text(t("Урок выполнен.", "Lesson complete.")).font(.footnote) }
                                if p.passed.contains(where: { $0.value.day == d && $0.value.bribed }) {
                                    Text(t("Страж взял ветки.", "The guardian took branches.")).font(.footnote)
                                }
                            }
                        }
                    }.frame(maxWidth: 620, alignment: .leading).padding()
                }.background(parchment).foregroundStyle(ink).navigationTitle(t("Летопись", "Chronicle"))
            }
        }
    }

    private func settings(_ w: Journey) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Toggle("English", isOn: $english)
            Toggle(t("Героиня", "Female runaway"), isOn: Binding(get: { w.female }, set: { value in change { $0.female = value } }))
            Picker(t("За что осудили?", "The charge"),
                   selection: Binding(get: { w.crime }, set: { value in change { $0.crime = value } })) {
                Text(t("Не помню", "I don't remember")).tag("")
                ForEach(tale.crimes) { entry in Text(Tale.gender(l(entry.line), female: w.female)).tag(entry.id) }
            }
            Divider()
            Button(t("Экспортировать прогресс", "Export progress")) {
                if let data = try? JSONEncoder().encode(Backup(journey: w)) {
                    document = SaveDocument(data: data)
                    exporting = true
                }
            }
            Button(t("Импортировать прогресс", "Import progress")) { importing = true }
            Text(t("Прогресс хранится на этом iPhone. По файлу JSON можно восстановить путь из этой версии или из Marginalia для Android.",
                   "Progress stays on this iPhone. Restore a JSON backup from this port or Marginalia for Android."))
                .font(.footnote)
            Link(t("Оригинальная Marginalia", "Original Marginalia"), destination: URL(string: "https://github.com/bigdevwhale/marginalia")!)
        }
    }

    private func load() {
        do {
            guard let url = Bundle.main.resourceURL?.appendingPathComponent("Resources") else { throw BackupError.invalid }
            tale = try Tale(root: url)
            contentReady = true
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--uitest-demo") {
                demo = true
                english = true
                var w = Journey(start: today - 4, startsAt: nil)
                w.quotas = Dictionary(uniqueKeysWithValues: (w.start...today).map { ($0, 13_500) })
                for (i, n) in [12_000, 12_000, 12_000, 9_000, 10_000].enumerated() {
                    w.days[w.start + i] = Walk(total: n)
                }
                w.tick(today, road: tale.road)
                journey = w
                return
            }
            #endif
            let decoder = JSONDecoder()
            if !saved.isEmpty {
                if let current = try? decoder.decode(Journey.self, from: saved) { journey = current }
                else if let fallback = try? decoder.decode(Journey.self, from: recovery) { journey = fallback }
                else { message = t("Не удалось прочитать сохранение. Можно восстановить его из файла.", "Could not read the save. Restore a backup if available.") }
                return
            }
            if let copy = try? decoder.decode([String: Int].self, from: legacy), !copy.isEmpty {
                let days: [(Int, Int)] = copy.compactMap { key, value in LocalDay.parse(key).map { ($0, value) } }
                if let first = days.map(\.0).min() {
                    var w = Journey(start: first, startsAt: nil)
                    w.firstQuota = 6000
                    w.female = legacyFemale
                    w.days = Dictionary(uniqueKeysWithValues: days.map { ($0.0, Walk(total: min(70_000, max(0, $0.1)))) })
                    w.tick(today, road: tale.road)
                    commit(w)
                }
            }
        } catch { message = t("Не удалось открыть ресурсы истории.", "Could not open the story resources.") }
    }

    private func commit(_ w: Journey) {
        #if DEBUG
        if demo { journey = w; return }
        #endif
        updateWidget(w)
        guard let data = try? JSONEncoder().encode(w), data != saved else { journey = w; return }
        if let previous = journey, let encoded = try? JSONEncoder().encode(previous) { recovery = encoded }
        saved = data
        journey = w
    }
    private func updateWidget(_ w: Journey) {
        #if MARGINALIA_WIDGET
        let now = Date()
        let day = LocalDay.id(now)
        let p = w.progress(day, road: tale.road)
        guard let s = tale.road[safe: min(p.stage, tale.road.count - 1)] else { return }
        let count = w.walk(day).total
        let quota = w.quota(day)
        let note: String
        if p.finished != nil { note = t("Путь завершён", "Journey complete") }
        else if p.atGate { note = l(s.guardian) }
        else { note = t("До конца этапа: \(num(s.length-p.position))", "\(num(s.length-p.position)) steps left") }
        let previous = WidgetSnapshot.read()
        if let previous, Calendar.autoupdatingCurrent.isDate(previous.timestamp, inSameDayAs: now),
           previous.stage == l(s.name), previous.roadNote == note, previous.steps == count, previous.quota == quota,
           previous.english == english { return }
        let url = Bundle.main.resourceURL?.appendingPathComponent("Resources/Art/st_\(s.id).jpg")
        let miniature = url.flatMap { try? Data(contentsOf: $0) }
        if WidgetSnapshot(timestamp: now, stage: l(s.name), steps: count, quota: quota, roadNote: note,
                          english: english, miniature: miniature).write() {
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.kind)
        }
        #endif
    }

    private func change(_ apply: (inout Journey) -> Void) {
        guard var current = journey else { return }
        apply(&current)
        commit(current)
    }

    @MainActor private func refresh() async {
        guard let initial = journey, !busy, !demo else { return }
        busy = true
        defer { busy = false }
        let now = Date(), cal = LocalDay.calendar()
        let snapshot = revision
        let day = LocalDay.id(now, using: cal)
        today = day
        do {
            let records = try await pedometer.history(start: max(initial.start, initial.phoneFrom ?? initial.start),
                                                      startsAt: initial.startsAt, now: now, calendar: cal)
            guard !Task.isCancelled, revision == snapshot, let latest = journey, latest.start == initial.start,
                  latest.startsAt == initial.startsAt, latest.phoneFrom == initial.phoneFrom else { return }
            if LocalDay.id(Date(), using: cal) != day { return }
            change {
                for (d, steps) in records { $0.record(steps, on: d) }
                $0.tick(day, road: tale.road)
            }
            motionMessage = nil
        } catch PhoneSteps.Failure.notAvailable {
            motionMessage = t("На этом устройстве шагомер недоступен.", "Step counting is unavailable on this device.")
        } catch PhoneSteps.Failure.notAuthorized {
            motionMessage = t("Разреши доступ к движению в настройках iPhone.", "Allow Motion & Fitness access in iPhone Settings.")
        } catch {
            motionMessage = t("Не удалось прочитать шаги. Прогресс сохранён.", "Could not read steps. Progress is saved.")
        }
    }

    private func poster(_ w: Journey, _ p: RoadProgress) -> String {
        let passed = p.passed.keys.filter { $0 <= 10 }.count
        let level = min(3, passed / 3)
        return w.female ? "wantedf_\(level)" : "wanted_\(level)"
    }

    @MainActor private func makePostcard(title: String, note: String, pictures: [String]) {
        let card = VStack(spacing: 20) {
            Text("MARGINALIA").font(.system(.headline, design: .serif).smallCaps())
            HStack(spacing: 12) {
                ForEach(pictures, id: \.self) { Miniature(name: $0) }
            }
            Text(title).font(.system(.title, design: .serif).bold())
            Text(note)
        }.padding(35).frame(width: 500).background(parchment).foregroundStyle(ink)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 2
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Marginalia-postcard.png")
        do {
            guard let png = renderer.uiImage?.pngData() else { throw BackupError.invalid }
            try png.write(to: url, options: .atomic)
            shareURL = url
        } catch { message = t("Не удалось сделать открытку.", "Could not create the postcard.") }
    }
}

extension Collection {
    subscript(safe index: Index) -> Element? { indices.contains(index) ? self[index] : nil }
}
