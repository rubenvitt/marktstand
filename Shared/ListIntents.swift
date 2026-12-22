import AppIntents
import MarktstandStore

// Diese Typen braucht auch das Widget. Alles andere für Siri steht nur in der App.
// `IntentHost` gibt es je Ziel einmal: Die App nimmt ihren laufenden Store, das Widget öffnet kurz die fertige Datenbank.

struct ListEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Einkaufsliste"
    static let defaultQuery = ListQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init(_ list: ShoppingList) {
        id = list.id
        name = list.state.name
    }
}

struct ListQuery: EntityStringQuery {
    private func all() async throws -> [ListEntity] {
        try await IntentHost.read { try $0.currentLists().map(ListEntity.init) }
    }

    func entities(for identifiers: [String]) async throws -> [ListEntity] {
        try await all().filter { identifiers.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [ListEntity] {
        try await all().filter { $0.name.localizedStandardContains(string) }
    }

    func suggestedEntities() async throws -> [ListEntity] { try await all() }
}

/// Knopf im Widget. Nie „umschalten“: Die Anzeige kann veraltet sein, deshalb gilt der Haken nur für die gezeigte Runde.
struct CheckEntryIntent: AppIntent {
    static let title: LocalizedStringResource = "Artikel abhaken"
    static let isDiscoverable = false

    @Parameter(title: "Einträge") var marks: [String]

    init() {}

    init(_ entry: ListEntry) { marks = entry.items.map { ItemMark($0).text } }

    /// Im Prozess der App gleicht sie den Haken sofort ab. Unter iOS 26 schreibt das Widget selbst, abgeglichen wird beim nächsten Start.
    @available(iOS 27, macOS 27, *)
    static var allowedExecutionTargets: IntentExecutionTargets { .main }

    func perform() async throws -> some IntentResult {
        let marks = marks.compactMap(ItemMark.init(text:))
        // Ein Fehler lässt den Artikel offen, und das neu geladene Widget zeigt genau das.
        try? await IntentHost.write { try $0.check(marks) }
        return .result()
    }
}
