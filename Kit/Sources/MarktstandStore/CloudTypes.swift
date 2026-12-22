import Foundation
import MarktstandCore

// Der Schnitt zwischen Abgleich-Logik und CloudKit. `CKSyncEngine.Event` und die Änderungsmarken von
// `CKRecord` lassen sich nicht selbst erzeugen, deshalb sieht der Coordinator nur diese Werte.

public enum CloudScope: String, CaseIterable, Sendable {
    case `private`, shared
}

public struct ZoneID: Hashable, Sendable {
    /// Wert von `CKCurrentUserDefaultName`.
    static let currentOwner = "__defaultOwner__"
    var name: String
    var owner: String = ZoneID.currentOwner

    var isList: Bool { name.hasPrefix("list-") }
}

public struct RecordID: Hashable, Sendable {
    /// Wert von `CKRecordNameZoneWideShare`.
    static let shareName = "cloudkit.zoneshare"
    static let listName = "list"
    var zone: ZoneID
    var name: String

    var isEnrichment: Bool { EnrichmentKind.allCases.contains { name.hasPrefix($0.rawValue) } }
}

public struct CloudRecord: Sendable {
    /// Felder ohne eigenen „unmöglich“-Wert. Zähler und Mengen erkennt `ItemState.sanitized`.
    enum UnreadableField: Hashable, Sendable { case name, note, category }

    enum Content: Hashable, Sendable {
        /// `nil`: Name fehlt oder hat den falschen Typ.
        case list(ListState?)
        case item(ItemState, unreadable: Set<UnreadableField> = [])
        case enrichment(EnrichmentState)
        case share(canWrite: Bool)
        /// Fremder Typ, etwa aus einer neueren App-Version: nie anfassen.
        case unknown
    }

    var id: RecordID
    var content: Content
    /// `nil` heißt: Der Record soll neu entstehen.
    var systemFields: Data?
    var changeTag: String?
    var modifiedAt: Date?
}

public enum CloudError: Error, Sendable {
    case conflict(server: CloudRecord)
    case zoneNotFound
    /// Der Nutzer hat die iCloud-Daten der App in den Einstellungen gelöscht.
    case zonePurged
    case unknownItem
    case permission
    case tokenExpired
    case other(code: Int)

    /// Fürs Protokoll: nie `localizedDescription` von CloudKit, darin können Artikelnamen stehen.
    var logText: String {
        switch self {
        case .conflict: "Konflikt"
        case .zoneNotFound: "Zone fehlt"
        case .zonePurged: "iCloud-Daten vom Nutzer gelöscht"
        case .unknownItem: "Record fehlt"
        case .permission: "keine Berechtigung"
        case .tokenExpired: "Token abgelaufen"
        case .other(let code): "CKError \(code)"
        }
    }
}

public enum PendingChange: Hashable, Sendable {
    case saveZone(ZoneID)
    case deleteZone(ZoneID)
    case saveRecord(RecordID)
    case deleteRecord(RecordID)
}

public enum ZoneDeletionReason: Sendable {
    case deleted, purged, encryptedDataReset
}

public enum CloudEvent: Sendable {
    case stateUpdate(Data)
    case accountChange(currentUser: String?)
    case zonesFetched(modified: [ZoneID], deleted: [ZoneID: ZoneDeletionReason])
    case recordsFetched(modified: [CloudRecord], deleted: [RecordID])
    case zoneFetchFailed(ZoneID, CloudError)
    case zonesSent(saved: [ZoneID], failedSaves: [ZoneID: CloudError], deleted: [ZoneID], failedDeletes: [ZoneID: CloudError])
    case recordsSent(saved: [CloudRecord], failedSaves: [RecordID: CloudError], deleted: [RecordID], failedDeletes: [RecordID: CloudError])
}

/// Umgesetzt von `CloudKitTransport` und in den Tests von einem simulierten Server. Fehler sind immer `CloudError`.
public protocol CloudTransport: Sendable {
    /// Startet die Engine neu. Ereignisse tragen `epoch`, damit späte Ereignisse der alten Engine auffallen.
    func start(_ scope: CloudScope, state: Data?, epoch: Int, coordinator: SyncCoordinator) async
    func enqueue(_ changes: [PendingChange], scope: CloudScope) async
    func fetch(_ scope: CloudScope) async throws
    func send(_ scope: CloudScope) async throws
    /// `nil`, wenn der Record nicht existiert.
    func record(_ id: RecordID, scope: CloudScope) async throws -> CloudRecord?
    /// Speichert an der Engine vorbei und nur, wenn die Änderungsmarke noch stimmt, sonst `CloudError.conflict`.
    func saveIfUnchanged(_ record: CloudRecord, scope: CloudScope) async throws -> CloudRecord
    /// Alle Records der Zone ohne Token, über alle Seiten.
    func allRecords(in zone: ZoneID, scope: CloudScope) async throws -> [CloudRecord]
}
