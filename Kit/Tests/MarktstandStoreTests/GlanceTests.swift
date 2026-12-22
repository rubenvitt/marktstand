import Foundation
import GRDB
import MarktstandCore
@testable import MarktstandStore
import Testing

/// Die App mit ihrer Datenbank auf der Platte, daneben eine zweite Verbindung wie im Widget.
private struct Fixture {
    let directory = FileManager.default.temporaryDirectory.appending(path: "glance-\(UUID().uuidString)")
    let app: ListStore
    let list: String

    init() throws {
        app = try ListStore(directory: directory)
        list = try app.createList(name: "Einkauf").id
    }

    func widget<T>(_ body: (ListStore) throws -> T) throws -> T {
        let store = try ListStore.openExisting(directory: directory)
        defer { try? store.db.close() }
        return try body(store)
    }

    func glance(limit: Int = 10, trip: ShoppingTrip? = nil) throws -> Glance {
        try #require(try widget { try $0.glance(listID: list, limit: limit, trip: trip, catalog: catalog) })
    }

    func add(_ text: String) throws { try app.add(catalog.requests(for: text), to: list) }

    var items: [Item] { get throws { try app.db.read { try ListStore.visibleItems($0, listID: list) } } }
}

private let catalog = ArticleLibrary(catalog: (try? Catalog.bundled().items) ?? [])

@Test func widgetChecksWhatItShows() throws {
    let fixture = try Fixture()
    try fixture.add("2 l Milch, 10 Eier")
    // Zweiter Eintrag derselben Kachel.
    try fixture.app.addItem("Milch", note: "laktosefrei", to: fixture.list)
    let milk = try #require(try fixture.glance().entries.first { $0.name == "Milch" })
    #expect(milk.items.count == 2)

    try fixture.widget { try $0.check(milk.items.map(ItemMark.init)) }
    #expect(try fixture.items.filter(\.state.isOpen).map(\.state.name) == ["Eier"])
    // Der Haken weicht von `base_*` ab, deshalb findet ihn der nächste Abgleich.
    #expect(try fixture.items.filter(\.isUnsent).count == 3)
}

@Test func staleWidgetDoesNotCheckAReopenedItem() throws {
    let fixture = try Fixture()
    try fixture.add("Milch")
    let shown = try fixture.glance().entries[0].items.map(ItemMark.init)
    // Inzwischen abgehakt und neu eingetragen, der Knopf im Widget stammt noch von vorher.
    try fixture.app.check(try fixture.items)
    try fixture.add("3 l Milch")
    try fixture.widget { try $0.check(shown) }
    #expect(try fixture.glance().entries.map(\.detail) == ["3 l"])
}

@Test func deletedItemsAndListsIgnoreAStaleWidget() throws {
    let fixture = try Fixture()
    try fixture.add("Milch")
    let shown = try fixture.glance().entries[0].items.map(ItemMark.init)
    try fixture.app.delete(try fixture.items)
    try fixture.widget { try $0.check(shown) }
    #expect(try fixture.items.isEmpty)
    try fixture.app.leaveList(fixture.list)
    #expect(throws: StoreError.self) { try fixture.widget { try $0.check(shown) } }
    #expect(try fixture.widget { try $0.glance(listID: fixture.list, limit: 3, catalog: catalog) } == nil)
}

@Test func readOnlyListStaysUntouched() throws {
    let fixture = try Fixture()
    try fixture.add("Milch")
    try fixture.app.db.write { try $0.execute(sql: "UPDATE list SET readOnly = 1") }
    let glance = try fixture.glance()
    #expect(!glance.isWritable)
    #expect(throws: StoreError.self) { try fixture.widget { try $0.check(glance.entries[0].items.map(ItemMark.init)) } }
}

@Test func extensionNeitherCreatesNorMigrates() throws {
    let empty = FileManager.default.temporaryDirectory.appending(path: "glance-\(UUID().uuidString)")
    #expect(throws: StoreError.databaseNotReady) { try ListStore.openExisting(directory: empty) }
    #expect(!FileManager.default.fileExists(atPath: empty.path))

    // Stand vor der letzten Migration.
    try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
    let old = try DatabaseQueue(path: empty.appending(path: "marktstand.sqlite").path)
    try ListStore.migrator.migrate(old, upTo: "v1")
    #expect(throws: StoreError.databaseNotReady) { try ListStore.openExisting(directory: empty) }
    #expect(try old.read(ListStore.migrator.appliedMigrations) == ["v1"])

    let fixture = try Fixture()
    try fixture.app.db.write { try $0.execute(sql: "INSERT INTO grdb_migrations VALUES ('aus-der-zukunft')") }
    #expect(throws: StoreError.databaseTooNew) { try fixture.widget { _ in } }
}

@Test func glanceFollowsTheStoreAndCutsOff() throws {
    let fixture = try Fixture()
    try fixture.add("Zahnpasta, Milch, Eier, Tomaten, Vollkornbrot")
    let glance = try fixture.glance(limit: 3)
    #expect(glance.openCount == 5)
    #expect(glance.countText == "5 Artikel")
    #expect(glance.sections.map(\.department) == [.produce, .bakery, .chilled])
    #expect(glance.entries.map(\.name) == ["Tomaten", "Vollkornbrot", "Milch"])
    #expect(glance.spoken(limit: 2).hasSuffix("; und 3 weitere."))
}

@Test func glanceCountsTheCurrentTrip() throws {
    let fixture = try Fixture()
    try fixture.add("Brot")
    try fixture.app.check(try fixture.items)
    try fixture.add("Milch, Eier, Tomaten")
    let trip = ShoppingTrip(listID: fixture.list, items: try fixture.items, isDense: false)
    #expect(try fixture.glance(trip: trip).countText == "0 von 3")
    try fixture.app.check(try fixture.items.filter { $0.state.name == "Milch" })
    #expect(try fixture.glance(trip: trip).countText == "1 von 3")
}

@Test func glanceShowsCorrectionsAndCheckedDrawings() throws {
    let fixture = try Fixture()
    try fixture.add("Zauberknete, Mondstaub")
    let svg = ##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 96 96"><path d="M4 4H92V92H4Z" fill="#E8432E"/><path d="M20 20H60V60H20Z" fill="#B92A22"/></svg>"##
    try fixture.app.db.write { db in
        try db.execute(sql: "INSERT INTO correction VALUES ('zauberknete', 'sweets')")
        for (article, result) in [("Zauberknete", svg), ("Mondstaub", "<svg onload='x'/>")] {
            try Enrichment(
                listID: fixture.list, id: EnrichmentKind.image.recordName(for: article),
                state: EnrichmentState(status: .done, claimToken: "", result: result)).insert(db)
        }
    }
    let entries = try fixture.glance().entries
    let isValid = (try? checkIcon(svg)) != nil
    #expect(entries.first?.department == .sweets)
    #expect(entries.first?.artwork == (isValid ? .drawn(svg) : nil))
    #expect(isValid)
    #expect(entries.last?.artwork == nil)
}

@Test func appNoticesExternalChanges() async throws {
    let fixture = try Fixture()
    try fixture.add("Milch")
    var counts = fixture.app.openCounts().makeAsyncIterator()
    #expect(try await counts.next() == [fixture.list: 1])
    let shown = try fixture.glance().entries[0].items.map(ItemMark.init)
    try fixture.widget { try $0.check(shown) }
    try await fixture.app.refreshAfterExternalChange()
    #expect(try await counts.next() == [:])
}

@Test func sendingDoesNotReloadWidgets() async throws {
    let fixture = try Fixture()
    try fixture.add("Milch")
    var changes = fixture.app.glanceChanges().makeAsyncIterator()
    let first = try await changes.next()
    // Nur der Abgleichsstand ändert sich, danach etwas Sichtbares: Es darf genau eine Meldung kommen.
    try await fixture.app.db.write { try $0.execute(sql: "UPDATE item SET systemFields = x'00'") }
    try await Task.sleep(for: .milliseconds(100))
    try fixture.app.renameList(fixture.list, to: "Wochenmarkt")
    let second = try await changes.next()
    #expect(first != second)
    #expect(try fixture.glance().listName == "Wochenmarkt")
}

@Test func markSurvivesTheIntentParameter() throws {
    let item = Item(listID: UUID().uuidString, id: "fremde|ID", state: ItemState(name: "Milch"))
    #expect(ItemMark(text: ItemMark(item).text) == ItemMark(item))
    #expect(ItemMark(text: "x|y|z") == nil)
}
