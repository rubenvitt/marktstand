import Foundation
import GRDB
import MarktstandCore

/// Alle Listen und ob ihr Fehlen etwas bedeutet.
public struct ListOverview: Hashable, Sendable {
    public var lists: [ShoppingList]
    /// Beide Datenbanken dieses Kontos wurden vollständig abgeholt. Erst dann heißt „keine Listen“ auch keine in iCloud.
    public var isFetched: Bool
}

/// Die Standardliste entsteht von selbst und bleibt auf dem Gerät, bis jemand sie benutzt. So legt ein weiteres Gerät
/// nie ein zweites „Einkauf“ in iCloud an, und sie kann spurlos verschwinden, wenn echte Listen eintreffen.
extension ListStore {
    static func registerDefaultListMigration(_ migrator: inout DatabaseMigrator) {
        migrator.registerMigration("default-list") { db in
            // Nicht in `ShoppingList`: Dort überschriebe ein veralteter Stand die Spalte.
            try db.alter(table: "list") { $0.add(column: "isDefault", .boolean).notNull().defaults(to: false) }
        }
    }

    /// Auch Abgehaktes und Gelöschtes zählt als Inhalt. Umbenennen und Teilen löschen `isDefault`.
    static let isUntouchedDefault = "(list.isDefault AND NOT EXISTS (SELECT 1 FROM item WHERE item.listID = list.id))"

    public func overview() -> AsyncValueObservation<ListOverview> {
        ValueObservation.tracking { db in
            let isFetched = try Bool.fetchOne(db, sql: """
                SELECT COUNT(*) = 0 FROM engine WHERE accountID IS NULL OR lastFetchAt IS NULL
                """) ?? false
            return ListOverview(lists: try Self.visibleLists(db), isFetched: isFetched)
        }.removeDuplicates().values(in: db)
    }

    /// Legt die Standardliste an, falls es noch keine Liste gibt.
    public func ensureList(named name: String) throws {
        try db.write { db in
            guard try Self.visibleLists(db).isEmpty else { return }
            let list = ShoppingList(
                accountID: try Self.accountID(db, .private),
                zone: ZoneID(name: "list-\(UUID().uuidString)"), state: ListState(name: name))
            try list.insert(db)
            try db.execute(sql: "UPDATE list SET isDefault = 1 WHERE id = ?", arguments: [list.id])
        }
    }

    /// Ab jetzt eine Liste wie jede andere.
    static func keepDefaultList(_ db: Database, _ listID: String) throws {
        try db.execute(sql: "UPDATE list SET isDefault = 0 WHERE id = ?", arguments: [listID])
    }

    /// Nur aufrufen, wenn gerade Listen aus iCloud dazugekommen sind.
    static func removeUntouchedDefault(_ db: Database) throws {
        try db.execute(sql: """
            DELETE FROM list WHERE \(isUntouchedDefault) AND status = 'active' AND EXISTS (
                SELECT 1 FROM list AS other WHERE other.status = 'active' AND other.zoneSaved
                  AND other.accountID = (SELECT accountID FROM engine WHERE scope = 'private'))
            """)
    }
}
