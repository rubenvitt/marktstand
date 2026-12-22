import CloudKit
import Foundation
import MarktstandCore

/// Dünne Schicht zu CloudKit: zwei `CKSyncEngine` und wenige direkte Aufrufe. Keine Entscheidungen, nur Übersetzung.
///
/// Nur erzeugen, wenn die App die iCloud-Berechtigung hat: `CKContainer` beendet sie sonst.
public actor CloudKitTransport: CloudTransport {
    public nonisolated let container: CKContainer
    /// Die Konfiguration hält ihren Delegate nur schwach.
    private var engines: [CloudScope: (engine: CKSyncEngine, delegate: EngineDelegate)] = [:]

    public init(containerIdentifier: String) {
        container = CKContainer(identifier: containerIdentifier)
    }

    private nonisolated func database(_ scope: CloudScope) -> CKDatabase {
        scope == .private ? container.privateCloudDatabase : container.sharedCloudDatabase
    }

    // MARK: - Engine

    public func start(_ scope: CloudScope, state: Data?, epoch: Int, coordinator: SyncCoordinator) async {
        if let old = engines.removeValue(forKey: scope) { await old.engine.cancelOperations() }
        let delegate = EngineDelegate(scope: scope, epoch: epoch, coordinator: coordinator)
        // Ein unlesbarer Zustand wirkt wie ein verworfener: Die Engine holt alles neu.
        let serialization = state.flatMap { try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: $0) }
        let configuration = CKSyncEngine.Configuration(
            database: database(scope), stateSerialization: serialization, delegate: delegate)
        engines[scope] = (CKSyncEngine(configuration), delegate)
    }

    public func enqueue(_ changes: [PendingChange], scope: CloudScope) {
        guard !changes.isEmpty, let state = engines[scope]?.engine.state else { return }
        var zones: [CKSyncEngine.PendingDatabaseChange] = []
        var records: [CKSyncEngine.PendingRecordZoneChange] = []
        for change in changes {
            switch change {
            case .saveZone(let zone): zones.append(.saveZone(CKRecordZone(zoneID: zone.ck)))
            case .deleteZone(let zone): zones.append(.deleteZone(zone.ck))
            case .saveRecord(let id): records.append(.saveRecord(id.ck))
            case .deleteRecord(let id): records.append(.deleteRecord(id.ck))
            }
        }
        if !zones.isEmpty { state.add(pendingDatabaseChanges: zones) }
        if !records.isEmpty { state.add(pendingRecordZoneChanges: records) }
    }

    public func fetch(_ scope: CloudScope) async throws {
        guard let engine = engines[scope]?.engine else { return }
        try await translated { try await engine.fetchChanges() }
    }

    public func send(_ scope: CloudScope) async throws {
        guard let engine = engines[scope]?.engine else { return }
        try await translated { try await engine.sendChanges() }
    }

    // MARK: - Direkte Aufrufe

    public func record(_ id: RecordID, scope: CloudScope) async throws -> CloudRecord? {
        do {
            return try await translated { CloudRecord(try await self.database(scope).record(for: id.ck)) }
        } catch CloudError.unknownItem {
            return nil
        }
    }

    public func saveIfUnchanged(_ record: CloudRecord, scope: CloudScope) async throws -> CloudRecord {
        try await translated {
            let ckRecord = record.ck
            let results = try await self.database(scope).modifyRecords(
                saving: [ckRecord], deleting: [], savePolicy: .ifServerRecordUnchanged)
            // Ablehnungen einzelner Records stehen nur im Ergebnis, der Aufruf selbst wirft dann nicht.
            guard let result = results.saveResults[ckRecord.recordID] else { throw CKError(.internalError) }
            return CloudRecord(try result.get())
        }
    }

    public func allRecords(in zone: ZoneID, scope: CloudScope) async throws -> [CloudRecord] {
        try await translated {
            var records: [CloudRecord] = []
            var token: CKServerChangeToken?
            var moreComing = true
            while moreComing {
                let page = try await self.database(scope).recordZoneChanges(inZoneWith: zone.ck, since: token)
                // Ein nicht lesbarer Record bricht ab: Er gälte sonst als auf dem Server fehlend.
                for result in page.modificationResultsByID.values { records.append(CloudRecord(try result.get().record)) }
                token = page.changeToken
                moreComing = page.moreComing
            }
            return records
        }
    }

    // MARK: - Teilen

    /// Vorhandene Freigabe der Liste oder eine neue, nur für Eingeladene.
    public func share(listID: String, coordinator: SyncCoordinator) async throws -> CKShare {
        let (zone, title) = try await coordinator.prepareForSharing(listID: listID)
        let id = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zone.ck)
        return try await translated {
            do {
                if let share = try await self.container.privateCloudDatabase.record(for: id) as? CKShare { return share }
            } catch let error as CKError where error.code == .unknownItem {}
            let share = CKShare(recordZoneID: zone.ck)
            share[CKShare.SystemFieldKey.title] = title
            share.publicPermission = .none
            let results = try await self.container.privateCloudDatabase.modifyRecords(saving: [share], deleting: [])
            guard let saved = try results.saveResults[share.recordID]?.get() as? CKShare else { throw CKError(.internalError) }
            return saved
        }
    }

    /// Nimmt eine Einladung an, bei laufender App wie beim Kaltstart.
    public func accept(_ metadata: CKShare.Metadata, coordinator: SyncCoordinator) async throws {
        guard metadata.containerIdentifier == container.containerIdentifier else {
            return coordinator.store.addLog("Einladung gehört zu einem anderen Container")
        }
        guard metadata.participantRole != .owner else { return coordinator.store.addLog("Einladung in die eigene Liste ignoriert") }
        if metadata.participantStatus != .accepted {
            _ = try await translated { try await self.container.accept(metadata) }
        }
        await coordinator.didJoin(ZoneID(metadata.share.recordID.zoneID))
    }

    private nonisolated func translated<T: Sendable>(_ body: @Sendable () async throws -> T) async throws -> T {
        do {
            return try await body()
        } catch let error as CKError {
            throw CloudError(error)
        }
    }
}

private final class EngineDelegate: CKSyncEngineDelegate {
    let scope: CloudScope
    let epoch: Int
    private weak let coordinator: SyncCoordinator?

    init(scope: CloudScope, epoch: Int, coordinator: SyncCoordinator) {
        self.scope = scope
        self.epoch = epoch
        self.coordinator = coordinator
    }

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        guard let event = CloudEvent(event) else { return }
        await coordinator?.handle(event, scope: scope, epoch: epoch)
    }

    func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let changes = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: changes) { [coordinator, scope] id in
            if let record = await coordinator?.recordToSend(RecordID(id), scope: scope) { return record.ck }
            syncEngine.state.remove(pendingRecordZoneChanges: [.saveRecord(id)])
            return nil
        }
    }
}
