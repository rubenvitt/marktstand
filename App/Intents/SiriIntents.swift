import AppIntents
import MarktstandCore
import MarktstandStore

/// Fehler, die Siri vorliest.
private struct SpokenError: Error, CustomLocalizedStringResourceConvertible {
    let localizedStringResource: LocalizedStringResource
}

@MainActor private func requestedList(_ entity: ListEntity?) async throws -> ShoppingList {
    let lists = try await IntentHost.read { try $0.currentLists() }
    if let entity {
        guard let list = lists.first(where: { $0.id == entity.id }) else { throw SpokenError(localizedStringResource: "Diese Liste gibt es nicht mehr.") }
        return list
    }
    // Ohne Angabe die Liste, die auch die App zeigt.
    guard let list = lists.first(where: { $0.id == SharedState.currentList }) ?? lists.first else {
        throw SpokenError(localizedStringResource: "Öffne Marktstand einmal, dann gibt es eine Liste.")
    }
    return list
}

struct AddArticlesIntent: AppIntent {
    static let title: LocalizedStringResource = "Auf die Einkaufsliste setzen"
    static let description = IntentDescription(
        "Setzt einen oder mehrere Artikel auf die Einkaufsliste. Steht ein Artikel schon drauf, wächst seine Menge.")

    @Parameter(
        title: "Artikel", description: "Ein Artikel oder mehrere, mit Komma oder „und“ getrennt, gern mit Menge: 2 l Milch, 10 Eier",
        requestValueDialog: "Was brauchen wir?")
    var text: String

    @Parameter(title: "Liste", description: "Ohne Angabe die zuletzt geöffnete Liste")
    var list: ListEntity?

    static var parameterSummary: some ParameterSummary { Summary("\(\.$text) auf \(\.$list) setzen") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let list = try await requestedList(list)
        guard list.isWritable else { throw SpokenError(localizedStringResource: "Die Liste „\(list.state.name)“ ist schreibgeschützt.") }
        let model = try AppDelegate.model.get()
        // Beim Start durch Siri ist der Katalog noch nicht geladen.
        let requests = try (model.library ?? model.store.library()).requests(for: text)
        guard !requests.isEmpty else { throw $text.needsValueError("Was brauchen wir?") }
        try await IntentHost.write { _ = try $0.add(requests, to: list.id) }
        return .result(dialog: "Auf „\(list.state.name)“ gesetzt: \(requests.map(\.name).formatted(.list(type: .and)))")
    }
}

struct ReadListIntent: AppIntent {
    static let title: LocalizedStringResource = "Einkaufsliste vorlesen"
    static let description = IntentDescription("Nennt, was noch auf der Einkaufsliste steht.")
    /// Wie auf dem Sperrbildschirm: Was jemand kauft, erfährt nicht jeder, der das iPhone in der Hand hält.
    static let authenticationPolicy = IntentAuthenticationPolicy.requiresAuthentication

    @Parameter(title: "Liste", description: "Ohne Angabe die zuletzt geöffnete Liste")
    var list: ListEntity?

    static var parameterSummary: some ParameterSummary { Summary("\(\.$list) vorlesen") }

    @MainActor func perform() async throws -> some ReturnsValue<[String]> & ProvidesDialog {
        let list = try await requestedList(list)
        let model = try AppDelegate.model.get()
        let library = try model.library ?? model.store.library()
        guard let glance = try model.store.glance(listID: list.id, limit: .max, catalog: library) else {
            throw SpokenError(localizedStringResource: "Diese Liste gibt es nicht mehr.")
        }
        return .result(value: glance.entries.map(\.name), dialog: "\(glance.spoken())")
    }
}

#if os(iOS)
struct StartShoppingIntent: AppIntent {
    static let title: LocalizedStringResource = "Einkauf starten"
    static let description = IntentDescription("Öffnet die Einkaufsliste im Einkaufsmodus.")
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Liste", description: "Ohne Angabe die zuletzt geöffnete Liste")
    var list: ListEntity?

    static var parameterSummary: some ParameterSummary { Summary("Einkauf mit \(\.$list) starten") }

    @MainActor func perform() async throws -> some IntentResult {
        let id = try await requestedList(list).id
        let model = try AppDelegate.model.get()
        model.requestedList = id
        model.requestedTrip = id
        return .result()
    }
}
#endif

/// Jeder Satz braucht den Namen der App. „Einkaufsliste“ ist ihr zweiter Name (`INAlternativeAppNames`).
struct MarktstandShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddArticlesIntent(),
            phrases: [
                "Setz etwas auf die \(.applicationName)",
                "Schreib etwas auf die \(.applicationName)",
                "Etwas auf die \(.applicationName)",
                "Setz etwas auf die Einkaufsliste in \(.applicationName)",
                "Setz etwas auf \(\.$list) in \(.applicationName)",
            ],
            shortTitle: "Artikel hinzufügen", systemImageName: "plus")
        AppShortcut(
            intent: ReadListIntent(),
            phrases: [
                "Was steht auf der \(.applicationName)",
                "Lies die \(.applicationName) vor",
                "Was steht auf der Einkaufsliste in \(.applicationName)",
                "Was muss ich einkaufen laut \(.applicationName)",
                "Was steht auf \(\.$list) in \(.applicationName)",
            ],
            shortTitle: "Liste vorlesen", systemImageName: "list.bullet")
        #if os(iOS)
        AppShortcut(
            intent: StartShoppingIntent(),
            phrases: [
                "Einkauf starten mit \(.applicationName)",
                "Starte den Einkauf mit \(.applicationName)",
                "Einkauf mit der \(.applicationName) starten",
                "Einkauf starten mit \(\.$list) in \(.applicationName)",
            ],
            shortTitle: "Einkauf starten", systemImageName: "cart")
        #endif
    }
}
