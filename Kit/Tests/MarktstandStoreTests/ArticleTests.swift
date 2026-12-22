import Foundation
import GRDB
import MarktstandCore
@testable import MarktstandStore
import Testing

private struct Fixture {
    let store: ListStore
    let list: String

    init() throws {
        store = try ListStore()
        list = try store.createList(name: "Einkauf").id
    }

    var items: [Item] { get throws { try store.db.read { try ListStore.visibleItems($0, listID: list) } } }
    var data: ArticleData {
        get async throws {
            for try await data in store.articleData() { return data }
            return ArticleData()
        }
    }

    @discardableResult
    func add(_ name: String, _ quantity: Quantity? = nil, unit: String? = nil, note: String = "") throws -> String {
        try store.add([ArticleRequest(name: name, typed: quantity, unit: unit, note: note)], to: list)[0]
    }
}

@Test func addingAgainRaisesTheQuantity() throws {
    let fixture = try Fixture()
    try fixture.add("Milch", unit: "l")
    try fixture.add("milch", Quantity(500, "ml"), note: "frisch")
    #expect(try fixture.items.map(\.detail) == ["1,5 l, frisch"])
}

@Test func incompatibleUnitsBecomeASecondEntry() throws {
    let fixture = try Fixture()
    try fixture.add("Milch", Quantity(2, "l"))
    try fixture.add("Milch", Quantity(3, "Flasche"))
    let entries = sections(of: try fixture.items, library: ArticleLibrary(catalog: [])).flatMap(\.entries)
    #expect(entries.map(\.detail) == ["2 Einträge"])

    try fixture.store.combine(entries[0].items, quantity: Quantity(5, "l"))
    #expect(try fixture.items.map(\.state.quantity) == [Quantity(5, "l")])
}

@Test func combiningKeepsNotesAndSkipsStaleEntries() throws {
    let fixture = try Fixture()
    for note in ["frisch", "laktosefrei"] { try fixture.store.addItem("Milch", note: note, to: fixture.list) }
    let shown = try fixture.items
    try fixture.store.check([shown[0]])
    try fixture.store.combine(shown, quantity: nil)
    #expect(try fixture.items.count == 2)
    try fixture.store.takeBack([shown[0]])
    try fixture.store.combine(try fixture.items, quantity: nil)
    #expect(try fixture.items.map(\.state.note) == ["frisch / laktosefrei"])
}

@Test func checkingCoversAllEntriesAndCanBeUndone() async throws {
    let fixture = try Fixture()
    for _ in 0..<2 { try fixture.store.addItem("Milch", quantity: Quantity(1, "l"), to: fixture.list) }
    let shown = try fixture.items
    try fixture.store.check(shown)
    #expect(try fixture.items.allSatisfy { !$0.state.isOpen })
    #expect(try await fixture.data.usage["milch"]?.quantity == Quantity(1, "l"))
    try fixture.store.takeBack(shown)
    #expect(try fixture.items.allSatisfy { $0.state.isOpen })
    #expect(try await fixture.data.usage.isEmpty)
}

@Test func deletingCanBeUndone() throws {
    let fixture = try Fixture()
    try fixture.add("Milch")
    let shown = try fixture.items
    try fixture.store.delete(shown)
    #expect(try fixture.items.isEmpty)
    try fixture.store.takeBack(shown)
    #expect(try fixture.items.map(\.state.isOpen) == [true])
}

@Test func reopenedArticleMovesToTheEnd() throws {
    let fixture = try Fixture()
    try fixture.add("Milch")
    try fixture.add("Eier")
    try fixture.store.check([try fixture.items[0]])
    try fixture.add("Milch")
    #expect(try fixture.items.map(\.state.name) == ["Eier", "Milch"])
    #expect(try fixture.items.count == 2)
}

@Test func correctionAppliesNextTime() async throws {
    let fixture = try Fixture()
    try fixture.add("Zauberknete")
    let item = try fixture.items[0]
    var edited = item.state
    edited.category = .sweets
    try fixture.store.update(item, to: edited)
    #expect(try await fixture.data.corrections == ["zauberknete": .sweets])

    let other = try fixture.store.createList(name: "Zweite").id
    try fixture.store.add([ArticleRequest(name: "Zauberknete")], to: other)
    let added = try await fixture.store.db.read { try ListStore.visibleItems($0, listID: other) }
    #expect(added.map(\.state.category) == [.sweets])
}

@Test func editingKeepsWhatOthersChanged() throws {
    let fixture = try Fixture()
    try fixture.add("Milch", Quantity(1, "l"))
    let shown = try fixture.items[0]
    try fixture.store.setQuantity(Quantity(4, "l"), itemID: shown.id, in: fixture.list)
    var edited = shown.state
    edited.note = "frisch"
    try fixture.store.update(shown, to: edited)
    #expect(try fixture.items.map(\.detail) == ["4 l, frisch"])
}

@Test func tripIgnoresEarlierPurchases() throws {
    let fixture = try Fixture()
    try fixture.add("Milch")
    try fixture.add("Eier")
    try fixture.store.check([try fixture.items[0]])
    let trip = ShoppingTrip(listID: fixture.list, items: try fixture.items, isDense: false)
    #expect(trip.items(from: try fixture.items).map(\.state.name) == ["Eier"])
    try fixture.store.check([try fixture.items[1]])
    let restored = try JSONDecoder().decode(ShoppingTrip.self, from: JSONEncoder().encode(trip))
    #expect(restored.items(from: try fixture.items).map(\.state.name) == ["Eier"])
    // Neu eingetragen und wieder gekauft zählt auch Milch.
    try fixture.add("Milch")
    try fixture.store.check(try fixture.items)
    #expect(restored.items(from: try fixture.items).count == 2)
}

@Test func thereIsAlwaysOneList() throws {
    let store = try ListStore()
    for _ in 0..<2 { try store.ensureList(named: "Einkauf") }
    let lists = try store.db.read { try ListStore.visibleLists($0) }
    #expect(lists.map(\.state.name) == ["Einkauf"])
    try store.renameList(lists[0].id, to: "Grillfest")
    #expect(try store.db.read { try ListStore.visibleLists($0) }.map(\.state.name) == ["Grillfest"])
}
