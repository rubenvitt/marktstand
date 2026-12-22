import Foundation
import MarktstandCore
import Testing
@testable import MarktstandStore

/// Weiteres iPhone, Watch oder Neuinstallation: „Einkauf“ darf in iCloud nie doppelt entstehen.
struct DefaultListTests {
    /// Konto „anna“ mit einer benutzten Liste in iCloud.
    private func cloudWithList() async throws -> FakeCloud {
        let cloud = FakeCloud()
        let first = try await Device(cloud, user: "anna")
        try first.store.createList(name: "Zuhause")
        try first.add("Milch")
        await first.sync.syncNow()
        return cloud
    }

    private func overview(_ device: Device) async throws -> ListOverview {
        for try await overview in device.store.overview() { return overview }
        throw CancellationError()
    }

    private func names(_ device: Device) throws -> [String] { try device.lists.map(\.state.name) }

    private func zones(_ cloud: FakeCloud, _ user: String = "anna") async -> Int {
        await cloud.changes(since: 0, for: user, scope: .private).zones.count
    }

    /// Startet ohne Netz, legt die Standardliste an und geht erst nach `change` online.
    private func startOffline(_ cloud: FakeCloud, _ change: (Device) throws -> Void = { _ in }) async throws -> Device {
        let device = try await Device(cloud, user: "anna", isOffline: true)
        try device.store.ensureList(named: "Einkauf")
        try change(device)
        await device.transport.set(\.isOffline, false)
        await device.sync.syncNow()
        await device.sync.syncNow()
        return device
    }

    @Test func secondDeviceFindsExistingLists() async throws {
        let device = try await Device(cloudWithList(), user: "anna")
        #expect(try await overview(device).isFetched)
        try device.store.ensureList(named: "Einkauf")
        #expect(try names(device) == ["Zuhause"])
    }

    @Test func sharedListAloneCounts() async throws {
        let pair = try await Pair()
        let second = try await Device(pair.cloud, user: "ben")
        #expect(try await overview(second).isFetched)
        #expect(try names(second).count == 1)
    }

    @Test func emptyIsOnlyCertainAfterFetchingBothDatabases() async throws {
        let device = try await Device(FakeCloud(), user: "anna", isOffline: true)
        #expect(try await overview(device) == ListOverview(lists: [], isFetched: false))
        await device.transport.set(\.isOffline, false)
        await device.sync.syncNow()
        #expect(try await overview(device) == ListOverview(lists: [], isFetched: true))
    }

    @Test func fetchWithoutAccountProvesNothing() async throws {
        let device = try await Device(FakeCloud(), user: nil)
        await device.transport.set(\.skipsFetch, true)
        await device.sync.syncNow()
        #expect(try await !overview(device).isFetched)
        await device.transport.signIn("anna")
        #expect(try await !overview(device).isFetched)
    }

    @Test func untouchedDefaultStaysLocal() async throws {
        let cloud = FakeCloud()
        let device = try await startOffline(cloud)
        #expect(try names(device) == ["Einkauf"])
        #expect(await zones(cloud) == 0)
        try device.add("Milch")
        await device.sync.syncNow()
        #expect(await zones(cloud) == 1)
        #expect(try device.isClean)
    }

    @Test func untouchedDefaultGivesWay() async throws {
        let cloud = try await cloudWithList()
        let device = try await startOffline(cloud)
        #expect(try names(device) == ["Zuhause"])
        #expect(await zones(cloud) == 1)
        #expect(try device.isClean)
    }

    @Test func usedDefaultIsNeverRemoved() async throws {
        let changes: [(Device) throws -> Void] = [
            { try $0.add("Brot") },
            { try $0.add("Brot"); try $0.check("Brot") },
            { try $0.add("Brot"); try $0.delete("Brot") },
            { try $0.store.renameList($0.list.id, to: "Garten") },
        ]
        for change in changes {
            let cloud = try await cloudWithList()
            let device = try await startOffline(cloud, change)
            #expect(try device.lists.count == 2)
            #expect(await zones(cloud) == 2)
            #expect(try device.isClean)
        }
    }

    @Test func signingInReplacesUntouchedDefault() async throws {
        let device = try await Device(cloudWithList(), user: nil)
        try device.store.ensureList(named: "Einkauf")
        await device.transport.signIn("anna")
        await device.sync.syncNow()
        #expect(try names(device) == ["Zuhause"])
        // Beim zweiten Mal kennt das Gerät die Listen des Kontos schon.
        await device.transport.signIn(nil)
        try device.store.ensureList(named: "Einkauf")
        #expect(try names(device) == ["Einkauf"])
        await device.transport.signIn("anna")
        #expect(try names(device) == ["Zuhause"])
    }

    @Test func ownSecondListKeepsDefault() async throws {
        let device = try await Device(FakeCloud(), user: "anna")
        try device.store.ensureList(named: "Einkauf")
        try device.store.createList(name: "Garten")
        await device.sync.syncNow()
        await device.sync.syncNow()
        #expect(try names(device) == ["Einkauf", "Garten"])
    }

    @Test func untouchedDefaultCanBeShared() async throws {
        let device = try await Device(FakeCloud(), user: "anna")
        try device.store.ensureList(named: "Einkauf")
        _ = try await device.sync.prepareForSharing(listID: device.list.id)
        #expect(try device.isClean)
    }

    @Test func untouchedDefaultCanBeDeleted() async throws {
        let device = try await Device(FakeCloud(), user: "anna")
        try device.store.ensureList(named: "Einkauf")
        try device.store.leaveList(device.list.id)
        await device.sync.syncNow()
        #expect(try device.lists.isEmpty)
        #expect(try device.isClean)
    }
}
