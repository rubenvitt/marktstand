import Foundation
import GRDB
import MarktstandCore

/// Was eine eigene Handlung geändert hat, Grundlage für Rückgängig und Wiederholen.
public struct ListChange: Sendable {
    fileprivate typealias LocalRow = [String: DatabaseValue]

    fileprivate struct Snapshot {
        var items: [String: Item]
        /// Tabelle → `articleKey` → Zeile
        var local: [String: [String: LocalRow]]
    }

    fileprivate var listID: String
    fileprivate var items: [(id: String, before: ItemState?, after: ItemState)] = []
    fileprivate var local: [(table: String, key: String, before: LocalRow?, after: LocalRow?)] = []

    public var isEmpty: Bool { items.isEmpty && local.isEmpty }
}

extension ListStore {
    /// Nur auf diesem Gerät, alle nach `articleKey`.
    private static let localTables = ["correction", "usage", "price"]

    /// Führt `action` aus und merkt sich, was sie an der Liste geändert hat.
    public func recording(in listID: String, _ action: () throws -> Void) throws -> ListChange {
        let before = try db.read { try Self.snapshot($0, listID) }
        try action()
        let after = try db.read { try Self.snapshot($0, listID) }

        var change = ListChange(listID: listID)
        for (id, item) in after.items {
            let old = before.items[id]
            // Der Abgleich kann dazwischenkommen. Nur er ändert die Serverwerte, seine Änderungen macht niemand rückgängig.
            guard old?.state != item.state, old?.base == item.base, old?.systemFields == item.systemFields else { continue }
            change.items.append((id, old?.state, item.state))
        }
        for table in Self.localTables {
            let (old, new) = (before.local[table] ?? [:], after.local[table] ?? [:])
            for key in Set(old.keys).union(new.keys) where old[key] != new[key] { change.local.append((table, key, old[key], new[key])) }
        }
        return change
    }

    /// Nimmt eine Änderung zurück, Feld für Feld und nur, wo seither niemand anderes etwas geändert hat.
    /// Liefert die Gegenrichtung zum Wiederholen.
    public func revert(_ change: ListChange) throws -> ListChange {
        try recording(in: change.listID) {
            try db.write { db in
                try Self.requireWritable(db, change.listID)
                // Vor den Artikeln lesen: Ein Haken zählt über einen Trigger als Kauf. Hier gilt nur, was `change` darüber weiß.
                var rows = try change.items.flatMap { [$0.after.name, $0.before?.name].compactMap(\.self) }.map(articleKey).map { key in
                    ("usage", key, try Self.localRow(db, "usage", key))
                }
                for (table, key, before, after) in change.local where try Self.localRow(db, table, key) == after { rows.append((table, key, before)) }
                for (id, before, after) in change.items {
                    guard var item = try Item.fetchOne(db, key: ["listID": change.listID, "id": id]) else { continue }
                    item.state.revert(from: after, to: before)
                    try item.update(db)
                }
                for (table, key, before) in rows {
                    try db.execute(sql: "DELETE FROM \(table) WHERE articleKey = ?", arguments: [key])
                    guard let before else { continue }
                    let columns = before.keys.sorted()
                    try db.execute(
                        sql: "INSERT INTO \(table) (\(columns.joined(separator: ", "))) VALUES (\(columns.map { _ in "?" }.joined(separator: ", ")))",
                        arguments: StatementArguments(columns.map { before[$0]! }))
                }
            }
        }
    }

    private static func snapshot(_ db: Database, _ listID: String) throws -> ListChange.Snapshot {
        let items = try Item.fetchAll(db, sql: "SELECT * FROM item WHERE listID = ?", arguments: [listID])
        var local: [String: [String: ListChange.LocalRow]] = [:]
        for table in localTables {
            for row in try Row.fetchAll(db, sql: "SELECT * FROM \(table)") { local[table, default: [:]][row["articleKey"]] = values(row) }
        }
        return ListChange.Snapshot(items: Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) }), local: local)
    }

    private static func localRow(_ db: Database, _ table: String, _ key: String) throws -> ListChange.LocalRow? {
        try Row.fetchOne(db, sql: "SELECT * FROM \(table) WHERE articleKey = ?", arguments: [key]).map(values)
    }

    private static func values(_ row: Row) -> ListChange.LocalRow { Dictionary(uniqueKeysWithValues: row.map { ($0, $1) }) }
}

extension ItemState {
    private enum Standing { case open, checked, deleted }
    private var standing: Standing { !isVisible ? .deleted : isOpen ? .open : .checked }

    /// `before` ist `nil` für einen neu angelegten Artikel.
    fileprivate mutating func revert(from after: ItemState, to before: ItemState?) {
        let current = standing
        if let before {
            func restore<Value: Equatable>(_ field: WritableKeyPath<ItemState, Value>) {
                if before[keyPath: field] != after[keyPath: field], self[keyPath: field] == after[keyPath: field] {
                    self[keyPath: field] = before[keyPath: field]
                }
            }
            restore(\.name)
            restore(\.quantity)
            restore(\.note)
            restore(\.category)
        }
        let target = before?.standing ?? .deleted
        guard target != after.standing, current == after.standing else { return }
        // Zähler wachsen nur, sonst verlöre die Änderung gegen den Stand auf dem Server.
        switch target {
        case .open: reopen()
        case .checked:
            reopen()
            check()
        case .deleted: delete()
        }
    }
}
