import SwiftUI
import WidgetKit
import UIKit

private struct StepEntry: TimelineEntry {
    let date: Date
    let data: WidgetSnapshot?
    var fresh: Bool {
        guard let data else { return false }
        return Calendar.autoupdatingCurrent.isDate(date, inSameDayAs: data.timestamp)
    }
}

private struct StepTimeline: TimelineProvider {
    func placeholder(in context: Context) -> StepEntry {
        StepEntry(date: .now, data: WidgetSnapshot(timestamp: .now, stage: "Ахерон", steps: 4213, quota: 8000,
                                                    roadNote: "До стража: 8 600 шагов", english: false, miniature: nil))
    }
    func getSnapshot(in context: Context, completion: @escaping (StepEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : StepEntry(date: .now, data: WidgetSnapshot.read()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<StepEntry>) -> Void) {
        let now = Date()
        let next = Calendar.autoupdatingCurrent.dateInterval(of: .day, for: now)?.end ?? now.addingTimeInterval(3600)
        let data = WidgetSnapshot.read()
        completion(Timeline(entries: [StepEntry(date: now, data: data), StepEntry(date: next, data: data)], policy: .after(next)))
    }
}

private struct StepCard: View {
    @Environment(\.widgetFamily) private var family
    let entry: StepEntry
    private let paper = Color(red: 0.97, green: 0.91, blue: 0.79)
    private let ink = Color(red: 0.26, green: 0.13, blue: 0.08)
    var body: some View {
        if #available(iOS 17.0, *) {
            card.containerBackground(paper, for: .widget)
        } else {
            card.padding(12).background(paper)
        }
    }
    private var card: some View {
        HStack(spacing: 12) {
            if family == .systemMedium, let d = entry.data?.miniature, let img = UIImage(data: d) {
                Image(uiImage: img).resizable().scaledToFill().frame(width: 92, height: 92)
                    .clipped().clipShape(RoundedRectangle(cornerRadius: 9)).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.data?.stage ?? "Marginalia").font(.system(.headline, design: .serif)).lineLimit(2)
                if let data = entry.data, entry.fresh {
                    Text("\(data.steps.formatted()) / \(data.quota.formatted())").font(.headline).minimumScaleFactor(0.65)
                    ProgressView(value: Double(min(data.steps, data.quota)), total: Double(max(1, data.quota)))
                        .tint(data.steps >= data.quota ? Color(red: 0.55, green: 0.34, blue: 0.08) : ink)
                    if family == .systemMedium { Text(data.roadNote).font(.caption2).lineLimit(2) }
                } else {
                    Text(entry.data?.english == true ? "Open to refresh today’s steps" : "Открой, чтобы обновить шаги").font(.caption)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.foregroundStyle(ink).widgetURL(URL(string: "margiios://book"))
    }
}

@main
struct StepsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.kind, provider: StepTimeline()) { StepCard(entry: $0) }
            .configurationDisplayName("Marginalia")
            .description("Прогресс по дороге и дневной урок. / Progress on the road and today’s lesson.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
