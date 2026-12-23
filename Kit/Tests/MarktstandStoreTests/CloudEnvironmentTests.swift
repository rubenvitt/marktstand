import Foundation
import MarktstandCore
@testable import MarktstandStore
import Testing

/// Dasselbe Gerät startet mit einem TestFlight-Build: gleiche Datenbank, andere iCloud mit anderer Kennung des Kontos.
private func relaunch(_ store: ListStore, _ cloud: FakeCloud, user: String, _ environment: CloudEnvironment = .production) async -> SyncCoordinator {
    let sync = SyncCoordinator(store: store, transport: FakeTransport(cloud: cloud, user: user), environment: environment)
    await sync.start(automatically: false)
    await sync.syncNow()
    return sync
}

@Test func listsMoveToTheOtherEnvironment() async throws {
    let phone = try await Device(FakeCloud(), user: "anna-dev")
    try phone.store.createList(name: "Einkauf")
    try phone.add("Milch", Quantity(2, "l"))
    try phone.add("Brot")
    try phone.check("Brot")
    await phone.sync.syncNow()
    #expect(try phone.isClean)
    let before = try phone.items.map(\.state)

    let production = FakeCloud()
    let sync = await relaunch(phone.store, production, user: "anna")
    #expect(try phone.list.isWritable && phone.list.zoneSaved)
    #expect(try phone.items.map(\.state) == before)
    #expect(try phone.isClean, "Alles hochgeladen")

    // Die Uhr zieht später um und bringt dieselbe Liste mit: keine doppelten Artikel.
    let watch = try await Device(production, user: "anna")
    // In welcher Reihenfolge iCloud liefert, ist offen.
    #expect(try Set(watch.items.map(\.state)) == Set(before))

    // Der nächste Start zieht nicht noch einmal um.
    try watch.setQuantity(Quantity(3, "l"), "Milch")
    await watch.sync.syncNow()
    await sync.syncNow()
    let again = await relaunch(phone.store, production, user: "anna")
    await again.syncNow()
    #expect(try phone.item("Milch").state.quantity == Quantity(3, "l"))
    #expect(try phone.lists.count == 1)
}

@Test func bothDevicesMoveTheSameListWithoutDuplicates() async throws {
    let development = FakeCloud()
    let phone = try await Device(development, user: "anna-dev")
    try phone.store.createList(name: "Einkauf")
    try phone.add("Milch")
    await phone.sync.syncNow()
    let watch = try await Device(development, user: "anna-dev")
    #expect(try watch.items.count == 1)

    let production = FakeCloud()
    let first = await relaunch(phone.store, production, user: "anna")
    try watch.add("Brot")
    let second = await relaunch(watch.store, production, user: "anna")
    await first.syncNow()
    await second.syncNow()
    #expect(try Set(phone.items.map(\.state.name)) == ["Milch", "Brot"])
    #expect(try phone.items.count == 2 && watch.items.count == 2 && phone.lists.count == 1 && watch.lists.count == 1)
    #expect(try phone.isClean && watch.isClean)
}

@Test func foreignSharedListStaysReadableAfterTheMove() async throws {
    let pair = try await Pair()
    let sync = await relaunch(pair.b.store, FakeCloud(), user: "ben-neu")
    #expect(try pair.b.list.status == .removed)
    #expect(try pair.b.items.map(\.state.name) == ["Milch"])
    let copy = try pair.b.store.copyAsOwnList(pair.b.list.id)
    await sync.syncNow()
    let copied = try await pair.b.store.db.read { try ListStore.visibleItems($0, listID: copy.id) }
    #expect(copied.map(\.isUnsent) == [false], "Die Kopie ist hochgeladen")
}
