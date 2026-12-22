import Foundation
import GRDB
import MarktstandCore

/// Obergrenzen gegen überlange Texte. Sie gelten beim Schreiben und beim Empfang gleich, sonst bliebe eine Zeile ewig ungesendet.
enum Limits {
    static let name = 200
    static let note = 2_000
    static let unit = 20
    static let result = 16_384
}

public struct ListState: Hashable, Sendable {
    public var name: String
    public var color: String?

    public init(name: String, color: String? = nil) {
        self.name = name
        self.color = color
    }

    var clamped: ListState {
        ListState(name: String(name.prefix(Limits.name)), color: color.map { String($0.prefix(Limits.unit)) })
    }
}

public struct ShoppingList: Identifiable, Hashable, Sendable {
    public enum Status: String, Sendable {
        case active
        /// Verlassen oder gelöscht, der Server weiß es noch nicht. Ausgeblendet.
        case leaving
        /// Zugriff verloren oder anderswo gelöscht. Schreibgeschützt, bis der Nutzer entscheidet.
        case removed
    }

    /// Lokale Kennung: Dieselbe Zone kann unter zwei Konten auf dem Gerät liegen.
    public var id: String = UUID().uuidString
    /// `nil`: noch keinem iCloud-Konto zugeordnet.
    public var accountID: String?
    public var scope: CloudScope = .private
    var zone: ZoneID
    public var state: ListState
    var base: ListState?
    var systemFields: Data?
    var baseModifiedAt: Date?
    public var status: Status = .active
    var zoneSaved = false
    public var isShared = false
    public var readOnly = false
    var needsReconcile = false

    public var isWritable: Bool { status == .active && !readOnly }
}

public struct Item: Identifiable, Hashable, Sendable {
    public var listID: String
    /// Name des Records in iCloud, nur innerhalb der Liste eindeutig.
    public var id: String = UUID().uuidString
    public var state: ItemState
    /// Zuletzt bekannte rohe Serverwerte. Ohne `systemFields`: der erste gesendete, noch unbestätigte Stand.
    var base: ItemState?
    var systemFields: Data?
    var baseModifiedAt: Date?
    public var notice: String?

    /// Wartet noch auf iCloud.
    public var isUnsent: Bool { systemFields == nil || state != base }
}

struct EnrichmentState: Hashable, Sendable {
    enum Status: String, Sendable { case claimed, done, failed }
    var status: Status
    var claimToken: String
    /// SVG oder Kategorie, je nach Präfix des Record-Namens. Kommt von anderen Geräten: vor dem Anzeigen prüfen.
    var result: String?
    var generation: Int = 1
}

struct Enrichment: Hashable, Sendable {
    var listID: String
    var id: String
    var state: EnrichmentState
    var systemFields: Data?
    /// Token des eigenen Claims. Bleibt nach verlorener Antwort oder Absturz erkennbar.
    var ownToken: String?
    var needsUpload = false
}

// MARK: - Datenbank

extension ListState {
    init?(row: Row, prefix: String = "") {
        guard let name: String = row[prefix + "name"] else { return nil }
        self.init(name: name, color: row[prefix + "color"])
    }
}

extension ShoppingList: FetchableRecord, PersistableRecord {
    public static let databaseTableName = "list"

    public init(row: Row) {
        id = row["id"]
        accountID = row["accountID"]
        scope = CloudScope(rawValue: row["scope"])!
        zone = ZoneID(name: row["zoneName"], owner: row["ownerName"])
        state = ListState(row: row)!
        base = ListState(row: row, prefix: "base_")
        systemFields = row["systemFields"]
        baseModifiedAt = row["baseModifiedAt"]
        status = Status(rawValue: row["status"])!
        zoneSaved = row["zoneSaved"]
        isShared = row["isShared"]
        readOnly = row["readOnly"]
        needsReconcile = row["needsReconcile"]
    }

    public func encode(to container: inout PersistenceContainer) {
        container["id"] = id
        container["accountID"] = accountID
        container["scope"] = scope.rawValue
        container["zoneName"] = zone.name
        container["ownerName"] = zone.owner
        container["name"] = state.name
        container["color"] = state.color
        container["base_name"] = base?.name
        container["base_color"] = base?.color
        container["systemFields"] = systemFields
        container["baseModifiedAt"] = baseModifiedAt
        container["status"] = status.rawValue
        container["zoneSaved"] = zoneSaved
        container["isShared"] = isShared
        container["readOnly"] = readOnly
        container["needsReconcile"] = needsReconcile
    }
}

extension Quantity {
    /// Als Text gespeichert: `Double` veränderte Werte wie 0,07 beim Hin- und Rückweg.
    init?(stored amount: String?, unit: String?) {
        guard let amount, let value = Decimal(string: amount, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        self.init(value, unit)
    }

    var storedAmount: String { amount.description }
}

extension ItemState {
    static let columns = ["name", "amount", "unit", "note", "category", "round", "checkedRound", "deletedRound"]

    init?(row: Row, prefix: String = "") {
        guard let name: String = row[prefix + "name"] else { return nil }
        let category: String? = row[prefix + "category"]
        self.init(
            name: name,
            quantity: Quantity(stored: row[prefix + "amount"], unit: row[prefix + "unit"]),
            note: row[prefix + "note"],
            category: category.flatMap(Department.init(rawValue:)),
            round: row[prefix + "round"], checkedRound: row[prefix + "checkedRound"],
            deletedRound: row[prefix + "deletedRound"])
    }

    var clamped: ItemState {
        var copy = self
        copy.name = String(name.prefix(Limits.name))
        copy.note = String(note.prefix(Limits.note))
        if let unit = quantity?.unit { copy.quantity?.unit = String(unit.prefix(Limits.unit)) }
        return copy
    }
}

extension Item: FetchableRecord, PersistableRecord {
    public static let databaseTableName = "item"

    public init(row: Row) {
        listID = row["listID"]
        id = row["id"]
        state = ItemState(row: row)!
        base = ItemState(row: row, prefix: "base_")
        systemFields = row["systemFields"]
        baseModifiedAt = row["baseModifiedAt"]
        notice = row["notice"]
    }

    public func encode(to container: inout PersistenceContainer) {
        container["listID"] = listID
        container["id"] = id
        container["articleKey"] = articleKey(for: state.name)
        for (prefix, value) in [("", state), ("base_", base)] as [(String, ItemState?)] {
            container[prefix + "name"] = value?.name
            container[prefix + "amount"] = value?.quantity?.storedAmount
            container[prefix + "unit"] = value?.quantity?.unit
            container[prefix + "note"] = value?.note
            container[prefix + "category"] = value?.category?.rawValue
            container[prefix + "round"] = value?.round
            container[prefix + "checkedRound"] = value?.checkedRound
            container[prefix + "deletedRound"] = value?.deletedRound
        }
        container["systemFields"] = systemFields
        container["baseModifiedAt"] = baseModifiedAt
        container["notice"] = notice
    }
}

extension Enrichment: FetchableRecord, PersistableRecord {
    static let databaseTableName = "enrichment"

    init(row: Row) {
        listID = row["listID"]
        id = row["id"]
        state = EnrichmentState(
            status: EnrichmentState.Status(rawValue: row["status"])!, claimToken: row["claimToken"],
            result: row["result"], generation: row["generation"])
        systemFields = row["systemFields"]
        ownToken = row["ownToken"]
        needsUpload = row["needsUpload"]
    }

    func encode(to container: inout PersistenceContainer) {
        container["listID"] = listID
        container["id"] = id
        container["status"] = state.status.rawValue
        container["claimToken"] = state.claimToken
        container["result"] = state.result
        container["generation"] = state.generation
        container["systemFields"] = systemFields
        container["ownToken"] = ownToken
        container["needsUpload"] = needsUpload
    }
}
