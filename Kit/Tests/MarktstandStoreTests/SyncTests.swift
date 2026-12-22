import Foundation
import GRDB
import MarktstandCore
import Testing
@testable import MarktstandStore

/// Von außen verstellbare Zeit für Fristen.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var seconds: TimeInterval = 0
    var elapsed: TimeInterval { lock.withLock { seconds } }
    func advance(_ interval: TimeInterval) { lock.withLock { seconds += interval } }
}

struct Device {
    let store: ListStore
    let transport: FakeTransport
    let sync: SyncCoordinator
    let clock = TestClock()

    init(_ cloud: FakeCloud, user: String?, isOffline: Bool = false) async throws {
        store = try ListStore()
        transport = FakeTransport(cloud: cloud, user: user)
        await transport.set(\.isOffline, isOffline)
        sync = SyncCoordinator(
            store: store, transport: transport,
            now: { [clock] in Date(timeIntervalSince1970: clock.elapsed) }, uptime: { [clock] in clock.elapsed })
        await sync.start(automatically: false)
        await sync.syncNow()
    }

    var lists: [ShoppingList] { get throws { try store.db.read { try ListStore.visibleLists($0) } } }
    var list: ShoppingList { get throws { try #require(try lists.first) } }
    var items: [Item] { get throws { let id = try list.id; return try store.db.read { try ListStore.visibleItems($0, listID: id) } } }
    func item(_ name: String) throws -> Item { try #require(try items.first { $0.state.name == name }) }
    var isClean: Bool { get throws { try store.db.read { db in try CloudScope.allCases.allSatisfy { try ListStore.pendingChanges(db, $0).isEmpty } } } }

    func add(_ name: String, _ quantity: Quantity? = nil) throws { try store.addItem(name, quantity: quantity, to: list.id) }
    func check(_ name: String) throws { let item = try item(name); try store.setChecked(itemID: item.id, round: item.state.round, in: item.listID) }
    func delete(_ name: String) throws { let item = try item(name); try store.deleteItem(itemID: item.id, round: item.state.round, in: item.listID) }
    func setQuantity(_ quantity: Quantity, _ name: String) throws { let item = try item(name); try store.setQuantity(quantity, itemID: item.id, in: item.listID) }
}

/// Zwei Konten mit einer geteilten Liste, auf der eine Milch steht.
struct Pair {
    let cloud = FakeCloud()
    let a: Device
    let b: Device

    init() async throws {
        a = try await Device(cloud, user: "anna")
        b = try await Device(cloud, user: "ben")
        try a.store.createList(name: "Einkauf")
        try a.add("Milch", Quantity(1, "l"))
        await a.sync.syncNow()
        try await join()
    }

    func join() async throws {
        let (zone, _) = try await a.sync.prepareForSharing(listID: a.list.id)
        await b.sync.didJoin(try await cloud.share(zone, by: "anna", with: "ben"))
    }

    /// Bis beide alles gesehen haben.
    func settle() async {
        for device in [a, b, a, b] { await device.sync.syncNow() }
    }

    func expectSame(_ comment: Comment? = nil) throws {
        let left = Dictionary(uniqueKeysWithValues: try a.items.map { ($0.id, $0.state) })
        let right = Dictionary(uniqueKeysWithValues: try b.items.map { ($0.id, $0.state) })
        #expect(left == right, comment)
        #expect(try a.isClean && b.isClean, comment)
    }
}

struct SyncTests {
    @Test func sharedListArrivesCompletely() async throws {
        let pair = try await Pair()
        #expect(try pair.b.list.state.name == "Einkauf")
        #expect(try pair.b.item("Milch").state.quantity == Quantity(1, "l"))
        #expect(try pair.b.list.isShared && pair.b.list.scope == .shared)
        try pair.expectSame()
    }

    @Test func bothCheck() async throws {
        let pair = try await Pair()
        try pair.a.check("Milch")
        try pair.b.check("Milch")
        await pair.settle()
        #expect(try !pair.a.item("Milch").state.isOpen)
        #expect(try pair.a.item("Milch").notice == nil && pair.b.item("Milch").notice == nil)
        try pair.expectSame()
    }

    @Test(arguments: [true, false]) func deleteAgainstQuantityKeepsItem(deleterFirst: Bool) async throws {
        let pair = try await Pair()
        try pair.a.delete("Milch")
        try pair.b.setQuantity(Quantity(3, "l"), "Milch")
        await (deleterFirst ? pair.a : pair.b).sync.syncNow()
        await pair.settle()
        await pair.settle()
        #expect(try pair.a.item("Milch").state.isOpen)
        #expect(try pair.a.item("Milch").state.quantity == Quantity(3, "l"))
        let notices = try [pair.a, pair.b].compactMap { try $0.item("Milch").notice }
        #expect(notices.contains { $0.contains("gelöscht") })
        try pair.expectSame()
    }

    @Test func bothAddMilk() async throws {
        let pair = try await Pair()
        // Neu auf beiden Seiten: zwei Einträge.
        try pair.a.add("Hafermilch")
        try pair.b.add("Hafermilch")
        await pair.settle()
        #expect(try pair.a.items.filter { $0.state.name == "Hafermilch" }.count == 2)
        // Schon einmal auf der Liste: Beide holen denselben Record zurück.
        try pair.a.check("Milch")
        await pair.settle()
        try pair.a.add("Milch")
        try pair.b.add("Milch")
        await pair.settle()
        #expect(try pair.a.items.filter { $0.state.name == "Milch" }.count == 1)
        #expect(try pair.a.item("Milch").state.isOpen)
        try pair.expectSame()
    }

    @Test func staleCheckDoesNotCloseReaddedItem() async throws {
        let pair = try await Pair()
        await pair.b.transport.set(\.isOffline, true)
        try pair.b.check("Milch")
        try pair.a.check("Milch")
        try pair.a.add("Milch")
        await pair.a.sync.syncNow()
        await pair.b.transport.set(\.isOffline, false)
        await pair.settle()
        #expect(try pair.b.item("Milch").state.isOpen)
        try pair.expectSame()
    }

    @Test func leavingKeepsListForOthersAndRejoinRestoresEverything() async throws {
        let pair = try await Pair()
        try pair.b.store.leaveList(pair.b.list.id)
        #expect(try pair.b.lists.isEmpty)
        await pair.settle()
        #expect(try pair.b.lists.isEmpty)
        #expect(try pair.a.items.count == 1)
        try pair.a.add("Brot")
        await pair.settle()
        try await pair.join()
        #expect(try Set(pair.b.items.map(\.state.name)) == ["Milch", "Brot"])
        try pair.expectSame()
    }

    @Test func removedParticipantKeepsUnsentChangesInCopy() async throws {
        let pair = try await Pair()
        try pair.b.add("Eier")
        let shared = try pair.b.list
        try await pair.cloud.removeParticipant("ben", from: shared.zone)
        await pair.b.sync.syncNow()
        #expect(try pair.b.list.status == .removed)
        #expect(throws: StoreError.self) { try pair.b.add("Käse") }
        let copy = try pair.b.store.copyAsOwnList(shared.id)
        try pair.b.store.leaveList(shared.id)
        await pair.b.sync.syncNow()
        #expect(try pair.b.list.id == copy.id && pair.b.list.scope == .private)
        #expect(try Set(pair.b.items.map(\.state.name)) == ["Milch", "Eier"])
        #expect(try pair.b.isClean)
    }

    @Test func purgedZoneIsDeletedAndNotResent() async throws {
        let pair = try await Pair()
        try await pair.cloud.deleteZone(pair.a.list.zone, by: "anna", reason: .purged)
        await pair.settle()
        #expect(try pair.a.lists.isEmpty && pair.b.lists.isEmpty)
    }

    @Test func weekOfflineWithDiscardedState() async throws {
        let pair = try await Pair()
        try pair.a.add("Brot")
        await pair.settle()
        await pair.b.transport.set(\.isOffline, true)
        try pair.b.check("Brot")
        try pair.b.setQuantity(Quantity(2, "l"), "Milch")
        try pair.b.add("Eier")
        try pair.a.add("Käse")
        try pair.a.delete("Brot")
        await pair.a.sync.syncNow()
        // Ein hart gelöschter Record darf lokal nicht verschwinden.
        let milk = try pair.a.item("Milch")
        try await pair.cloud.eraseRecord(RecordID(zone: pair.a.list.zone, name: milk.id), by: "anna")

        await pair.b.transport.set(\.isOffline, false)
        await pair.b.sync.discardEngineState()
        await pair.settle()
        #expect(try Set(pair.b.items.map(\.state.name)) == ["Milch", "Eier", "Käse"])
        #expect(try pair.a.item("Milch").state.quantity == Quantity(2, "l"))
        try pair.expectSame()
    }

    @Test func expiredTokenAndLongPauseReconcile() async throws {
        let pair = try await Pair()
        try pair.a.add("Brot")
        await pair.a.sync.syncNow()
        await pair.b.transport.set(\.expiresToken, true)
        await pair.b.sync.syncNow()
        #expect(try pair.b.items.count == 2)
        await pair.b.transport.set(\.expiresToken, false)

        let milk = try pair.a.item("Milch")
        try await pair.cloud.eraseRecord(RecordID(zone: pair.a.list.zone, name: milk.id), by: "anna")
        pair.b.clock.advance(8 * 24 * 3600)
        await pair.settle()
        let restored = try await pair.cloud.record(RecordID(zone: pair.a.list.zone, name: milk.id), for: "anna")
        #expect(restored != nil)
        try pair.expectSame()
    }

    @Test func changeDuringSendIsSentAfterwards() async throws {
        let pair = try await Pair()
        try pair.a.setQuantity(Quantity(2, "l"), "Milch")
        let a = pair.a
        await a.transport.set(\.duringSend) { try a.setQuantity(Quantity(5, "l"), "Milch") }
        await pair.settle()
        #expect(try pair.b.item("Milch").state.quantity == Quantity(5, "l"))
        #expect(try pair.a.item("Milch").notice == nil)
        try pair.expectSame()
    }

    @Test func secondSyncWaitsForTheRunningOne() async throws {
        let pair = try await Pair()
        try pair.a.check("Milch")
        let (started, start) = AsyncStream<Void>.makeStream()
        await pair.a.transport.set(\.duringSend) {
            start.finish()
            try await Task.sleep(for: .milliseconds(200))
        }
        async let first: Void = pair.a.sync.syncNow()
        for await _ in started {}
        try pair.a.add("Brot")
        await pair.a.sync.syncNow()
        #expect(try pair.a.isClean)
        await first
    }

    @Test func lostResponseKeepsLaterEdit() async throws {
        let pair = try await Pair()
        await pair.a.transport.set(\.losesResponses, true)
        try pair.a.add("Eier", Quantity(6))
        try pair.a.add("Käse", Quantity(1))
        await pair.a.sync.syncNow()
        // Was A für ungesendet hält, hat B schon geändert.
        await pair.b.sync.syncNow()
        try pair.b.setQuantity(Quantity(8), "Käse")
        await pair.b.sync.syncNow()
        await pair.a.transport.set(\.losesResponses, false)
        try pair.a.setQuantity(Quantity(4), "Eier")
        await pair.settle()
        #expect(try pair.b.item("Eier").state.quantity == Quantity(4))
        #expect(try pair.a.item("Käse").state.quantity == Quantity(8))
        #expect(try pair.a.item("Eier").notice == nil && pair.a.item("Käse").notice == nil)
        try pair.expectSame()
    }

    @Test func failedWriteDoesNotAdvanceEngineState() async throws {
        let pair = try await Pair()
        try pair.a.add("Brot")
        await pair.a.sync.syncNow()
        try await pair.b.store.db.write { try $0.execute(sql: "CREATE TRIGGER full BEFORE INSERT ON item BEGIN SELECT RAISE(FAIL, 'voll'); END") }
        await pair.b.sync.syncNow()
        #expect(try pair.b.items.count == 1)
        try await pair.b.store.db.write { try $0.execute(sql: "DROP TRIGGER full") }
        await pair.b.sync.syncNow()
        #expect(try pair.b.items.count == 2)
    }

    @Test func missingPermissionStopsWithoutLoopOrLoss() async throws {
        let pair = try await Pair()
        try pair.b.add("Eier")
        await pair.b.transport.set(\.deniedRecords, [try pair.b.item("Eier").id])
        let before = await pair.b.transport.sentBatches
        await pair.b.sync.syncNow()
        await pair.b.sync.syncNow()
        #expect(await pair.b.transport.sentBatches == before + 1)
        #expect(try pair.b.list.readOnly)
        #expect(try pair.b.item("Eier").isUnsent)
    }

    /// Ein manipulierter Client belegt bekannte Record-Namen mit fremden Typen.
    @Test func foreignRecordUnderKnownNameMovesItemWithoutLoop() async throws {
        let pair = try await Pair()
        let zone = try pair.a.list.zone
        func occupy(_ name: String) async throws {
            _ = try await pair.cloud.save(CloudRecord(id: RecordID(zone: zone, name: name), content: .unknown), by: "anna", force: true)
        }
        let old = try pair.a.item("Milch").id
        try await occupy(old)
        try pair.a.setQuantity(Quantity(2, "l"), "Milch")
        await pair.a.sync.syncNow()
        #expect(try pair.a.item("Milch").id != old)
        #expect(try !pair.a.item("Milch").isUnsent)

        // Der Angreifer folgt jedem Umzug: Nach der Obergrenze ist Ruhe, der Artikel bleibt sichtbar.
        for _ in 0..<5 {
            try await occupy(pair.a.item("Milch").id)
            try pair.a.setQuantity(Quantity((pair.a.item("Milch").state.quantity?.amount ?? 0) + 1), "Milch")
            await pair.a.sync.syncNow()
        }
        #expect(try pair.a.item("Milch").isBlocked && pair.a.item("Milch").isUnsent)
        let before = await pair.a.transport.sentBatches
        await pair.a.sync.syncNow()
        #expect(await pair.a.transport.sentBatches == before)

        // Der Listenname kann nicht umziehen, darf aber nicht kreisen.
        try await occupy("list")
        try await pair.a.store.db.write { try $0.execute(sql: "UPDATE list SET name = 'Neu'") }
        await pair.a.sync.syncNow()
        #expect(await pair.a.transport.sentBatches == before + 1)
        #expect(try pair.a.list.state.name == "Neu")
    }

    @Test func lateEventOfOldEngineIsIgnored() async throws {
        let pair = try await Pair()
        await pair.b.transport.emit(.zonesFetched(modified: [], deleted: [try pair.b.list.zone: .purged]), .shared, epoch: 0)
        #expect(try pair.b.items.count == 1)
    }

    @Test func signOutHidesAndSignInRestoresUnsentChanges() async throws {
        let pair = try await Pair()
        await pair.b.transport.set(\.isOffline, true)
        try pair.b.add("Eier")
        await pair.b.transport.signIn(nil)
        #expect(try pair.b.lists.isEmpty)
        await pair.b.transport.set(\.isOffline, false)
        await pair.b.transport.signIn("carla")
        await pair.b.sync.syncNow()
        #expect(try pair.b.lists.isEmpty)
        await pair.b.transport.signIn("ben")
        await pair.settle()
        #expect(try pair.a.item("Eier").state.isOpen)
        try pair.expectSame()
    }

    @Test func listsWithoutAccountAreAdoptedOnSignIn() async throws {
        let device = try await Device(FakeCloud(), user: nil)
        try device.store.createList(name: "Lokal")
        try device.add("Brot")
        await device.sync.syncNow()
        #expect(try device.item("Brot").isUnsent)
        await device.transport.signIn("anna")
        await device.sync.syncNow()
        #expect(try !device.item("Brot").isUnsent)
    }

    // MARK: - Zufallslauf

    /// Beliebige Reihenfolgen, Funklöcher und verlorene Antworten: Am Ende gleicher Stand, und kein nie gelöschter Artikel fehlt.
    @Test(arguments: 0..<40) func randomRunsConverge(seed: UInt64) async throws {
        var random = SplitMix(state: seed)
        let pair = try await Pair()
        let names = ["Milch", "Brot", "Eier"]
        var deleted: Set<String> = [], added: Set<String> = ["Milch"]
        for _ in 0..<40 {
            let device = Bool.random(using: &random) ? pair.a : pair.b
            let name = names.randomElement(using: &random)!
            let known = try device.items.first { $0.state.name == name }
            switch Int.random(in: 0..<8, using: &random) {
            case 0: try device.add(name); added.insert(name)
            case 1 where known != nil: try device.check(name)
            case 2 where known != nil: try device.delete(name); deleted.insert(name)
            case 3 where known != nil: try device.setQuantity(Quantity(Decimal(Int.random(in: 1...9, using: &random))), name)
            case 4: await device.transport.set(\.losesResponses, Bool.random(using: &random))
            case 5: await device.sync.discardEngineState()
            default: await device.sync.syncNow()
            }
        }
        for device in [pair.a, pair.b] { await device.transport.set(\.losesResponses, false) }
        for _ in 0..<3 { await pair.settle() }
        try pair.expectSame("Startwert \(seed)")
        let remaining = Set(try pair.a.items.map(\.state.name))
        #expect(added.subtracting(deleted).isSubset(of: remaining), "Startwert \(seed)")
    }
}

struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
