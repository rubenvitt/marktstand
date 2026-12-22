import Foundation
import GRDB
import MarktstandCore
import notify
import Synchronization

/// Ein Eintrag in der Runde, die gerade angezeigt wird.
public struct ItemMark: Hashable, Sendable {
    public var listID: String
    public var itemID: String
    public var round: Int

    public init(_ item: Item) {
        listID = item.listID
        itemID = item.id
        round = item.state.round
    }

    /// Als Text, weil Parameter von App Intents einfache Werte sein müssen.
    public var text: String { "\(round)|\(listID)|\(itemID)" }

    public init?(text: String) {
        // Die ID eines Artikels kommt aus iCloud und darf selbst Striche enthalten, sie steht deshalb am Ende.
        let parts = text.split(separator: "|", maxSplits: 2).map(String.init)
        guard parts.count == 3, let round = Int(parts[0]) else { return nil }
        (self.round, listID, itemID) = (round, parts[1], parts[2])
    }
}

/// Was Widget und Siri von einer Liste zeigen.
public struct Glance: Hashable, Sendable {
    public var listID: String
    public var listName: String
    public var isWritable: Bool
    /// Offene Kacheln, auch die nicht mehr gezeigten.
    public var openCount: Int
    /// Während eines Einkaufs alle Kacheln dieses Einkaufs, sonst `nil`.
    public var tripCount: Int?
    /// Die nächsten offenen Kacheln in Ladenreihenfolge.
    public var sections: [ListSection]

    public var entries: [ListEntry] { sections.flatMap(\.entries) }

    /// „2 von 6“ oder „6 Artikel“
    public var countText: String {
        if let tripCount { return "\(tripCount - openCount) von \(tripCount)" }
        return openCount == 0 ? "Alles erledigt" : "\(openCount) Artikel"
    }

    public init(
        listID: String, listName: String, isWritable: Bool, openCount: Int, tripCount: Int? = nil, sections: [ListSection]
    ) {
        self.listID = listID
        self.listName = listName
        self.isWritable = isWritable
        self.openCount = openCount
        self.tripCount = tripCount
        self.sections = sections
    }

    /// Antwort auf „Was steht auf der Einkaufsliste?“. Lange Listen kürzt Siri sonst nicht selbst.
    public func spoken(limit: Int = 12) -> String {
        guard openCount > 0 else { return "Auf „\(listName)“ steht nichts." }
        var parts = entries.prefix(limit).map { [$0.name, $0.detail].filter { !$0.isEmpty }.joined(separator: ", ") }
        if openCount > parts.count { parts.append("und \(openCount - parts.count) weitere") }
        return "Auf „\(listName)“ \(openCount == 1 ? "steht" : "stehen") \(openCount) Artikel: \(parts.joined(separator: "; "))."
    }
}

extension Glance {
    /// Erfundener Einkauf für die Widget-Galerie.
    public static let sample = Glance(
        listID: "", listName: "Einkauf", isWritable: true, openCount: 4, tripCount: 6,
        sections: ([
            ("Vollkornbrot", nil, .bakery), ("Milch", Quantity(2, "l"), .chilled), ("Eier", Quantity(10, "Stück"), .chilled),
            ("Kaffee", Quantity(500, "g"), .pantry),
        ] as [(String, Quantity?, Department)]).reduce(into: []) { sections, article in
            let item = Item(listID: "", id: article.0, state: ItemState(name: article.0, quantity: article.1))
            let entry = ListEntry(items: [item], department: article.2, artwork: .catalog(articleKey(for: article.0)))
            if sections.last?.department == article.2 {
                sections[sections.count - 1].entries.append(entry)
            } else {
                sections.append(ListSection(department: article.2, entries: [entry]))
            }
        })
}

extension ListStore {
    // MARK: - Zugriff aus Erweiterungen

    /// Führt `body` auf der fertigen Datenbank der App aus und schließt sie danach. Legt nichts an und baut nichts um.
    /// Vor dem Anhalten bricht iOS die Transaktion ab, sonst beendete es den Prozess mit 0xDEAD10CC.
    public static func withExisting<T: Sendable>(appGroup: String, _ body: @escaping @Sendable (ListStore) throws -> T) async throws -> T {
        guard let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else {
            throw StoreError.databaseNotReady
        }
        return try await withoutSuspension {
            let store = try openExisting(directory: shared.appending(path: "Database"))
            defer { try? store.db.close() }
            return try body(store)
        }
    }

    static func openExisting(directory: URL) throws -> ListStore {
        let path = directory.appending(path: "marktstand.sqlite").path
        // SQLite legte sonst eine leere Datei an.
        guard FileManager.default.fileExists(atPath: path) else { throw StoreError.databaseNotReady }
        var configuration = Configuration()
        configuration.journalMode = .wal
        configuration.busyMode = .timeout(5)
        configuration.observesSuspensionNotifications = true
        // Eine einzelne Verbindung braucht weniger Speicher als ein Pool.
        let queue = try DatabaseQueue(path: path, configuration: configuration)
        try queue.read { db in
            if try migrator.hasBeenSuperseded(db) { throw StoreError.databaseTooNew }
            guard try migrator.hasCompletedMigrations(db) else { throw StoreError.databaseNotReady }
        }
        return ListStore(existing: queue)
    }

    // MARK: - Lesen

    /// - Parameters:
    ///   - listID: `nil` nimmt die erste Liste. Eine unbekannte ergibt `nil`, nie still eine andere.
    ///   - limit: So viele Kacheln, nur für sie werden Bilder geladen.
    public func glance(listID: String?, limit: Int, trip: ShoppingTrip? = nil, catalog: ArticleLibrary) throws -> Glance? {
        try db.read { db in
            let lists = try Self.visibleLists(db)
            guard let list = listID == nil ? lists.first : lists.first(where: { $0.id == listID }) else { return nil }
            let items = try Self.visibleItems(db, listID: list.id)
            let open = items.filter(\.state.isOpen)
            var library = catalog.updated(knownNames: [], corrections: try Self.corrections(db), usage: [:])
            let categories = try Self.results(db, listID: list.id, [.category, .choice], for: open.map(\.state.name))
            library.generated = GeneratedArticles(
                departments: categories.departments, department: { categories.department(for: $0) }, svg: { _ in nil })

            var sections = MarktstandStore.sections(of: open, library: library)
            let openCount = sections.reduce(0) { $0 + $1.entries.count }
            var remaining = limit
            for index in sections.indices {
                sections[index].entries = Array(sections[index].entries.prefix(remaining))
                remaining -= sections[index].entries.count
            }
            sections.removeAll(where: \.entries.isEmpty)

            let undrawn = sections.flatMap(\.entries).filter { $0.artwork == nil }.map(\.name)
            let drawings = try Self.results(db, listID: list.id, [.image], for: undrawn)
            for section in sections.indices {
                for entry in sections[section].entries.indices where sections[section].entries[entry].artwork == nil {
                    sections[section].entries[entry].artwork =
                        drawings.svg(for: sections[section].entries[entry].name).map(ArtworkSource.drawn)
                }
            }
            let tripCount = trip.flatMap { $0.listID == list.id ? Set($0.items(from: items).map { articleKey(for: $0.state.name) }).count : nil }
            return Glance(
                listID: list.id, listName: list.state.name, isWritable: list.isWritable, openCount: openCount,
                tripCount: tripCount, sections: sections)
        }
    }

    public func currentItems(in listID: String) throws -> [Item] { try db.read { try Self.visibleItems($0, listID: listID) } }

    public func currentLists() throws -> [ShoppingList] { try db.read(Self.visibleLists) }

    /// Ändert sich mit allem, was ein Widget zeigt, aber nicht durch bloßes Senden: Neu laden kostet das Tagesbudget.
    public func glanceChanges() -> AsyncValueObservation<Int> {
        ValueObservation.tracking { db in
            var hasher = Hasher()
            for list in try Self.visibleLists(db) { hasher.combine([list.id, list.state.name, "\(list.isWritable)"]) }
            for sql in [
                """
                SELECT listID, id, name, amount, unit, note, category, round, checkedRound FROM item
                WHERE deletedRound < round ORDER BY rowid
                """,
                "SELECT articleKey, department FROM correction ORDER BY articleKey",
                "SELECT listID, id, generation, LENGTH(result) FROM enrichment WHERE status = 'done' ORDER BY listID, id",
                "SELECT listID, id FROM smartJob WHERE wish = 'placeholder' ORDER BY listID, id",
            ] {
                let rows = try Row.fetchCursor(db, sql: sql)
                while let row = try rows.next() { hasher.combine(row) }
            }
            return hasher.finalize()
        }.removeDuplicates().values(in: db)
    }

    // MARK: - Änderungen anderer Prozesse

    private static let changeNotification = "dev.rubeen.marktstand.database-changed"

    /// Aus einer Erweiterung nach dem Schreiben. GRDB bemerkt nur Änderungen des eigenen Prozesses.
    public static func announceExternalChange() { notify_post(changeNotification) }

    public static func onExternalChange(_ action: @escaping @Sendable () -> Void) {
        var token: Int32 = 0
        notify_register_dispatch(changeNotification, &token, .main) { _ in action() }
    }

    /// Lässt alle Beobachtungen neu lesen. Auch bei jeder Rückkehr in den Vordergrund, eine angehaltene App hört nichts.
    public func refreshAfterExternalChange() async throws {
        try await db.write { try $0.notifyChanges(in: .fullDatabase) }
    }
}

/// Bittet iOS um Laufzeit für `body`. Läuft sie ab, bricht GRDB laufende Transaktionen ab und gibt die Sperre frei.
private func withoutSuspension<T: Sendable>(_ body: @escaping @Sendable () throws -> T) async throws -> T {
    #if os(macOS)
    return try body()
    #else
    let isClaimed = Mutex(false)
    @Sendable func claim() -> Bool {
        isClaimed.withLock { claimed in
            defer { claimed = true }
            return !claimed
        }
    }
    return try await withCheckedThrowingContinuation { continuation in
        ProcessInfo.processInfo.performExpiringActivity(withReason: "Einkaufsliste") { expired in
            if !expired {
                if claim() { continuation.resume(with: Result(catching: body)) }
            } else if claim() {
                // Ohne Laufzeit gar nicht erst anfangen.
                continuation.resume(throwing: CancellationError())
            } else {
                NotificationCenter.default.post(name: Database.suspendNotification, object: nil)
            }
        }
    }
    #endif
}
