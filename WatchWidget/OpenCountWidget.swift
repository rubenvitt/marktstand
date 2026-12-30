import SwiftUI
import WidgetKit

private struct Entry: TimelineEntry {
    let date: Date
    let count: Int
}

private struct Provider: TimelineProvider {
    private var current: Entry { Entry(date: .now, count: OpenCount.defaults?.integer(forKey: OpenCount.key) ?? 0) }

    func placeholder(in context: Context) -> Entry { Entry(date: .now, count: 6) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : current)
    }

    /// Neue Zahlen meldet die App über `WidgetCenter`.
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [current], policy: .never))
    }
}

private struct OpenCountView: View {
    @Environment(\.widgetFamily) private var family
    let count: Int

    private var text: String { count == 0 ? "Nichts zu holen" : count == 1 ? "1 Artikel offen" : "\(count) Artikel offen" }

    var body: some View {
        switch family {
        case .accessoryInline:
            Label(text, systemImage: "basket")
        case .accessoryCorner:
            Image(systemName: "basket").font(.title3).widgetLabel(text)
        case .accessoryRectangular:
            HStack(spacing: 10) {
                Image(systemName: "basket").font(.title2).widgetAccentable()
                VStack(alignment: .leading) {
                    Text("Einkaufsliste").font(.headline).widgetAccentable()
                    Text(text)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
        default:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: -2) {
                    Image(systemName: "basket").font(.caption2)
                    Text("\(count)").font(.title2.bold()).fontWidth(.condensed).minimumScaleFactor(0.6).widgetAccentable()
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
        }
    }
}

@main
struct OpenCountWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: OpenCount.kind, provider: Provider()) { entry in
            OpenCountView(count: entry.count).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Offene Artikel")
        .description("Wie viele Artikel noch auf der Liste stehen.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline, .accessoryRectangular])
    }
}
