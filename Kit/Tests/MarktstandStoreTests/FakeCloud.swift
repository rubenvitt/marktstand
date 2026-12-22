import Foundation
@testable import MarktstandStore

/// Simulierter iCloud-Server mit Änderungsmarken, Freigaben und Zonenlöschungen. Mehrere Geräte teilen sich eine Instanz.
actor FakeCloud {
    private struct Zone {
        var records: [String: (record: CloudRecord, sequence: Int)] = [:]
        var participants: Set<String> = []
    }

    private struct ZoneKey: Hashable { var owner: String, name: String }

    private var zones: [ZoneKey: Zone] = [:]
    /// Verlorene Zugriffe je Nutzer, in Reihenfolge.
    private var losses: [(user: String, zone: ZoneKey, reason: ZoneDeletionReason, sequence: Int)] = []
    private(set) var sequence = 0

    private func key(_ zone: ZoneID, for user: String) -> ZoneKey {
        ZoneKey(owner: zone.owner == ZoneID.currentOwner ? user : zone.owner, name: zone.name)
    }

    private func access(_ zone: ZoneID, _ user: String) throws -> ZoneKey {
        let key = key(zone, for: user)
        guard let found = zones[key], key.owner == user || found.participants.contains(user) else { throw CloudError.zoneNotFound }
        return key
    }

    /// Wie der Server den Record diesem Nutzer zeigt.
    private func view(_ record: CloudRecord, _ zone: ZoneID) -> CloudRecord {
        var copy = record
        copy.id.zone = zone
        return copy
    }

    func createZone(_ zone: ZoneID, by user: String) {
        let key = key(zone, for: user)
        if zones[key] == nil { zones[key] = Zone() }
    }

    func deleteZone(_ zone: ZoneID, by user: String, reason: ZoneDeletionReason = .deleted) throws {
        let key = try access(zone, user)
        sequence += 1
        for member in zones[key]!.participants.union([user]) { losses.append((member, key, reason, sequence)) }
        zones[key] = nil
    }

    func removeParticipant(_ participant: String, from zone: ZoneID) throws {
        let key = key(zone, for: participant)
        guard zones[key]?.participants.remove(participant) != nil else { throw CloudError.zoneNotFound }
        sequence += 1
        losses.append((participant, key, .deleted, sequence))
    }

    /// Lädt einen Nutzer ein und nimmt zugleich an. Liefert die Zone aus seiner Sicht.
    func share(_ zone: ZoneID, by owner: String, with participant: String) throws -> ZoneID {
        let key = try access(zone, owner)
        zones[key]!.participants.insert(participant)
        _ = try save(CloudRecord(id: RecordID(zone: zone, name: RecordID.shareName), content: .share(canWrite: true)), by: owner, force: true)
        return ZoneID(name: zone.name, owner: owner)
    }

    func save(_ record: CloudRecord, by user: String, force: Bool = false) throws -> CloudRecord {
        let key = try access(record.id.zone, user)
        let current = zones[key]!.records[record.id.name]?.record
        if !force {
            if let current, record.systemFields != current.systemFields { throw CloudError.conflict(server: view(current, record.id.zone)) }
            if current == nil, record.systemFields != nil { throw CloudError.unknownItem }
        }
        sequence += 1
        var saved = record
        saved.changeTag = "t\(sequence)"
        saved.systemFields = Data(saved.changeTag!.utf8)
        saved.modifiedAt = Date(timeIntervalSince1970: TimeInterval(sequence))
        zones[key]!.records[record.id.name] = (saved, sequence)
        return saved
    }

    func record(_ id: RecordID, for user: String) throws -> CloudRecord? {
        try zones[access(id.zone, user)]!.records[id.name].map { view($0.record, id.zone) }
    }

    func eraseRecord(_ id: RecordID, by user: String) throws {
        zones[try access(id.zone, user)]!.records[id.name] = nil
    }

    func records(in zone: ZoneID, for user: String) throws -> [CloudRecord] {
        try zones[access(zone, user)]!.records.values.map { view($0.record, zone) }
    }

    func changes(since token: Int, for user: String, scope: CloudScope) -> (zones: [ZoneID], deleted: [ZoneID: ZoneDeletionReason], records: [CloudRecord], token: Int) {
        var visible: [ZoneID] = [], records: [CloudRecord] = [], deleted: [ZoneID: ZoneDeletionReason] = [:]
        func id(_ key: ZoneKey) -> ZoneID { ZoneID(name: key.name, owner: scope == .private ? ZoneID.currentOwner : key.owner) }
        for (key, zone) in zones where scope == .private ? key.owner == user : zone.participants.contains(user) {
            visible.append(id(key))
            // Neu zugänglich gewordene Zonen kommen absichtlich nicht vollständig: Das muss der Vollabgleich leisten.
            records += zone.records.values.filter { $0.sequence > token }.map { view($0.record, id(key)) }
        }
        for loss in losses where loss.user == user && loss.sequence > token && (loss.zone.owner == user) == (scope == .private) {
            if !visible.contains(id(loss.zone)) { deleted[id(loss.zone)] = loss.reason }
        }
        return (visible, deleted, records, sequence)
    }
}

struct Faults {
    var isOffline = false
    /// `fetchChanges` kehrt ohne Fehler zurück, ohne etwas abzuholen.
    var skipsFetch = false
    /// Läuft, nachdem der Stapel feststeht und bevor der Server ihn speichert.
    var duringSend: (@Sendable () async throws -> Void)?
    /// Der Server speichert, die Antwort kommt nie an.
    var losesResponses = false
    var expiresToken = false
    var deniedRecords: Set<String> = []
}

/// Verhält sich wie zwei `CKSyncEngine` eines Geräts, aber nur auf Zuruf.
actor FakeTransport: CloudTransport {
    private struct Engine {
        var token: Int
        var epoch: Int
        var pending: [PendingChange] = []
        weak var coordinator: SyncCoordinator?
    }

    let cloud: FakeCloud
    private var user: String?
    private var engines: [CloudScope: Engine] = [:]
    private var faults = Faults()
    private(set) var sentBatches = 0

    init(cloud: FakeCloud, user: String?) {
        self.cloud = cloud
        self.user = user
    }

    func set<T: Sendable>(_ path: WritableKeyPath<Faults, T> & Sendable, _ value: T) { faults[keyPath: path] = value }

    func start(_ scope: CloudScope, state: Data?, epoch: Int, coordinator: SyncCoordinator) async {
        let token = state.flatMap { Int(String(decoding: $0, as: UTF8.self)) }
        engines[scope] = Engine(token: token ?? 0, epoch: epoch, coordinator: coordinator)
        // Wie die echte Engine: Ohne gespeicherten Zustand meldet sie das Konto erneut.
        if token == nil, user != nil { await emit(.accountChange(currentUser: user), scope) }
    }

    func signIn(_ newUser: String?) async {
        user = newUser
        for scope in CloudScope.allCases {
            engines[scope]?.token = 0
            engines[scope]?.pending = []
            await emit(.accountChange(currentUser: newUser), scope)
        }
    }

    func emit(_ event: CloudEvent, _ scope: CloudScope, epoch: Int? = nil) async {
        guard let engine = engines[scope] else { return }
        await engine.coordinator?.handle(event, scope: scope, epoch: epoch ?? engine.epoch)
    }

    func enqueue(_ changes: [PendingChange], scope: CloudScope) {
        for change in changes where engines[scope]?.pending.contains(change) == false { engines[scope]?.pending.append(change) }
    }

    func fetch(_ scope: CloudScope) async throws {
        if faults.skipsFetch { return }
        let user = try online()
        guard let engine = engines[scope] else { return }
        if faults.expiresToken, engine.token > 0 { throw CloudError.tokenExpired }
        let changes = await cloud.changes(since: engine.token, for: user, scope: scope)
        await emit(.zonesFetched(modified: changes.zones, deleted: changes.deleted), scope)
        if !changes.records.isEmpty { await emit(.recordsFetched(modified: changes.records, deleted: []), scope) }
        engines[scope]?.token = changes.token
        await emit(.stateUpdate(Data(String(changes.token).utf8)), scope)
    }

    func send(_ scope: CloudScope) async throws {
        let user = try online()
        var rounds = 0
        while let pending = engines[scope]?.pending, !pending.isEmpty {
            rounds += 1
            guard rounds < 20 else { throw CloudError.other(code: -99) }
            engines[scope]?.pending = []
            await sendZones(pending, user, scope)
            try await sendRecords(pending, user, scope)
        }
    }

    private func sendZones(_ pending: [PendingChange], _ user: String, _ scope: CloudScope) async {
        var saved: [ZoneID] = [], deleted: [ZoneID] = [], failed: [ZoneID: CloudError] = [:]
        for change in pending {
            switch change {
            case .saveZone(let zone):
                await cloud.createZone(zone, by: user)
                saved.append(zone)
            case .deleteZone(let zone):
                do {
                    try await cloud.deleteZone(zone, by: user)
                    deleted.append(zone)
                } catch { failed[zone] = error as? CloudError }
            default: break
            }
        }
        if !(saved + deleted).isEmpty || !failed.isEmpty {
            await emit(.zonesSent(saved: saved, failedSaves: [:], deleted: deleted, failedDeletes: failed), scope)
        }
    }

    private func sendRecords(_ pending: [PendingChange], _ user: String, _ scope: CloudScope) async throws {
        var batch: [CloudRecord] = [], deletes: [RecordID] = []
        for change in pending {
            switch change {
            case .saveRecord(let id):
                if let record = await engines[scope]?.coordinator?.recordToSend(id, scope: scope) { batch.append(record) }
            case .deleteRecord(let id): deletes.append(id)
            default: break
            }
        }
        guard !batch.isEmpty || !deletes.isEmpty else { return }
        sentBatches += 1
        let hook = faults.duringSend
        faults.duringSend = nil
        try await hook?()

        var saved: [CloudRecord] = [], failed: [RecordID: CloudError] = [:], deleted: [RecordID] = []
        for record in batch {
            do {
                if faults.deniedRecords.contains(record.id.name) { throw CloudError.permission }
                saved.append(try await cloud.save(record, by: user))
            } catch { failed[record.id] = error as? CloudError }
        }
        for id in deletes where id.name == RecordID.shareName {
            // Löscht ein Teilnehmer die Freigabe, entfernt CloudKit nur ihn.
            do {
                try await cloud.removeParticipant(user, from: id.zone)
                deleted.append(id)
            } catch { failed[id] = error as? CloudError }
        }
        if faults.losesResponses { throw CloudError.other(code: 4) }
        await emit(.recordsSent(saved: saved, failedSaves: failed, deleted: deleted, failedDeletes: [:]), scope)
    }

    func record(_ id: RecordID, scope: CloudScope) async throws -> CloudRecord? {
        try await cloud.record(id, for: online())
    }

    func saveIfUnchanged(_ record: CloudRecord, scope: CloudScope) async throws -> CloudRecord {
        let user = try online()
        let hook = faults.duringSend
        faults.duringSend = nil
        try await hook?()
        let saved = try await cloud.save(record, by: user)
        if faults.losesResponses { throw CloudError.other(code: 4) }
        return saved
    }

    func allRecords(in zone: ZoneID, scope: CloudScope) async throws -> [CloudRecord] {
        try await cloud.records(in: zone, for: online())
    }

    private func online() throws -> String {
        guard !faults.isOffline, let user else { throw CloudError.other(code: 3) }
        return user
    }
}
