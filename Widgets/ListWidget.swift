import AppIntents
import MarktstandStore
import SwiftUI
import WidgetKit

@main
struct MarktstandWidgets: WidgetBundle {
    var body: some Widget { ListWidget() }
}

struct SelectListIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Liste wählen"
    static let description = IntentDescription("Legt fest, welche Einkaufsliste das Widget zeigt.")

    @Parameter(title: "Liste", description: "Ohne Auswahl die zuletzt geöffnete Liste")
    var list: ListEntity?
}

struct ListWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "list", intent: SelectListIntent.self, provider: ListProvider()) { ListWidgetView(entry: $0) }
            .configurationDisplayName("Einkaufsliste")
            .description("Zeigt, was als Nächstes fehlt. Auf dem Home-Bildschirm kannst du direkt abhaken.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
            // Die Abteilungsflächen reichen bis an den Rand, Abstände setzt die Ansicht selbst.
            .contentMarginsDisabled()
    }
}

struct WidgetEntry: TimelineEntry {
    enum Content {
        case glance(Glance)
        /// Ruhiger Hinweis, was zu tun ist.
        case hint(String)
    }

    var date = Date.now
    var content: Content
}

struct ListProvider: AppIntentTimelineProvider {
    /// Bleibt über mehrere Widgets desselben Laufs im Speicher, statt je Widget neu zu entstehen.
    private static let catalog = Result { ArticleLibrary(catalog: try Catalog.bundled().items) }

    func placeholder(in context: Context) -> WidgetEntry { WidgetEntry(content: .glance(.sample)) }

    func snapshot(for configuration: SelectListIntent, in context: Context) async -> WidgetEntry {
        // In der Galerie wirbt das Widget mit erfundenen Artikeln, nicht mit den eigenen.
        context.isPreview ? WidgetEntry(content: .glance(.sample)) : await entry(for: configuration, in: context.family).entry
    }

    func timeline(for configuration: SelectListIntent, in context: Context) async -> Timeline<WidgetEntry> {
        let (entry, reload) = await entry(for: configuration, in: context.family)
        return Timeline(entries: [entry], policy: reload.map { .after($0) } ?? .never)
    }

    private func entry(for configuration: SelectListIntent, in family: WidgetFamily) async -> (entry: WidgetEntry, reload: Date?) {
        let soon = Date.now.addingTimeInterval(15 * 60)
        do {
            let catalog = try Self.catalog.get()
            let (chosen, current) = (configuration.list?.id, SharedState.currentList)
            let limit = switch family {
            case .systemMedium: 3
            case .systemLarge: 12
            default: 1
            }
            let result = try await ListStore.withExisting(appGroup: appGroup) { store -> (Glance, Date?)? in
                // Die zuletzt geöffnete Liste kann inzwischen gelöscht sein, eine gewählte nicht still wechseln.
                let id = try chosen ?? store.currentLists().first { $0.id == current }?.id ?? store.currentLists().first?.id
                let trip = id.flatMap(StoredTrip.active)
                return try store.glance(listID: id, limit: limit, trip: trip, catalog: catalog).map { ($0, trip?.expiry) }
            }
            guard let (glance, tripEnd) = result else {
                return (WidgetEntry(content: .hint(
                    chosen == nil ? "Öffne die Einkaufsliste und lege eine Liste an." : "Diese Liste gibt es nicht mehr. Wähle im Widget eine andere.")), nil)
            }
            return (WidgetEntry(content: .glance(glance)), tripEnd)
        } catch StoreError.databaseNotReady, StoreError.databaseTooNew {
            // Die App lädt das Widget neu, sobald sie die Datenbank angelegt oder umgebaut hat.
            return (WidgetEntry(content: .hint("Öffne die Einkaufsliste einmal, dann steht hier deine Liste.")), nil)
        } catch {
            return (WidgetEntry(content: .hint("Deine Liste ist gerade nicht lesbar. Öffne die Einkaufsliste.")), soon)
        }
    }
}
