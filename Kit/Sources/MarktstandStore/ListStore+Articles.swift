import Foundation
import GRDB
import MarktstandCore

/// Grundlage für `ArticleLibrary.updated`. Bleibt auf dem Gerät.
public struct ArticleData: Hashable, Sendable {
    public var knownNames: [String] = []
    public var corrections: [String: Department] = [:]
    public var usage: [String: ArticleUsage] = [:]
}

/// Handlungen der Oberfläche. Jede ist eine Transaktion und entscheidet nach dem Stand der Datenbank, nie nach dem der Anzeige.
extension ListStore {
    static func registerArticleMigration(_ migrator: inout DatabaseMigrator) {
        migrator.registerMigration("local-articles") { db in
            try db.create(table: "correction") { t in
                t.primaryKey("articleKey", .text)
                t.column("department", .text).notNull()
            }
            try db.create(table: "usage") { t in
                t.primaryKey("articleKey", .text)
                t.column("name", .text).notNull()
                t.column("count", .integer).notNull()
                t.column("lastBought", .datetime).notNull()
                t.column("amount", .text)
                t.column("unit", .text)
            }
            // Als Trigger, damit auch Haken der anderen und später des Widgets zählen.
            try db.execute(sql: """
                CREATE TRIGGER countPurchase AFTER UPDATE OF checkedRound ON item
                WHEN NEW.checkedRound = NEW.round AND OLD.checkedRound < NEW.checkedRound AND NEW.deletedRound < NEW.round
                BEGIN
                    INSERT INTO usage (articleKey, name, count, lastBought, amount, unit)
                    VALUES (NEW.articleKey, NEW.name, 1, strftime('%Y-%m-%d %H:%M:%f', 'now'), NEW.amount, NEW.unit)
                    ON CONFLICT (articleKey) DO UPDATE SET
                        name = excluded.name, count = count + 1, lastBought = excluded.lastBought,
                        amount = excluded.amount, unit = excluded.unit;
                END
                """)
        }
    }

    /// Eigene Abteilungen nach `articleKey`.
    public func corrections() throws -> [String: Department] { try db.read(Self.corrections) }

    static func corrections(_ db: Database) throws -> [String: Department] {
        try Row.fetchAll(db, sql: "SELECT * FROM correction").reduce(into: [:]) {
            $0[$1["articleKey"]] = Department(rawValue: $1["department"])
        }
    }

    // MARK: - Beobachten

    public func articleData() -> AsyncValueObservation<ArticleData> {
        ValueObservation.tracking(Self.articleData).removeDuplicates().values(in: db)
    }

    private static func articleData(_ db: Database) throws -> ArticleData {
        var data = ArticleData()
        data.knownNames = try String.fetchAll(db, sql: """
            SELECT name FROM item WHERE listID IN (
                SELECT id FROM list WHERE accountID IS NULL OR accountID = (SELECT accountID FROM engine WHERE scope = 'private'))
            GROUP BY articleKey ORDER BY articleKey
            """)
        data.corrections = try Self.corrections(db)
        for row in try Row.fetchAll(db, sql: "SELECT * FROM usage") {
            data.usage[row["articleKey"]] = ArticleUsage(
                name: row["name"], count: row["count"], lastBought: row["lastBought"],
                quantity: Quantity(stored: row["amount"], unit: row["unit"]))
        }
        return data
    }

    /// Einmaliger Stand für Kurzbefehle. Die App selbst beobachtet `articleData()`.
    public func library() throws -> ArticleLibrary {
        let data = try db.read(Self.articleData)
        return ArticleLibrary(catalog: try Catalog.bundled().items)
            .updated(knownNames: data.knownNames, corrections: data.corrections, usage: data.usage)
    }

    /// Katalog samt Artikelwissen dieses Geräts, neu mit jeder Änderung daran. Gebaut außerhalb des Hauptthreads.
    /// Ist etwas nicht lesbar, kommt der bloße oder ein leerer Katalog.
    public func libraries() -> AsyncStream<ArticleLibrary> {
        AsyncStream { continuation in
            let task = Task.detached(priority: .userInitiated) { [self] in
                var base = ArticleLibrary(catalog: [])
                do { base = ArticleLibrary(catalog: try Catalog.bundled().items) } catch { addLog("Katalog nicht lesbar", error: error) }
                var isFirst = true
                do {
                    for try await data in articleData() {
                        continuation.yield(base.updated(knownNames: data.knownNames, corrections: data.corrections, usage: data.usage))
                        isFirst = false
                    }
                } catch {
                    addLog("Artikelwissen nicht lesbar", error: error)
                    if isFirst { continuation.yield(base) }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Offene Artikel je Liste.
    public func openCounts() -> AsyncValueObservation<[String: Int]> {
        ValueObservation.tracking { db in
            try Row.fetchAll(db, sql: """
                SELECT listID, COUNT(DISTINCT articleKey) AS n FROM item
                WHERE deletedRound < round AND checkedRound < round GROUP BY listID
                """).reduce(into: [:]) { $0[$1["listID"]] = $1["n"] }
        }.removeDuplicates().values(in: db)
    }

    // MARK: - Listen

    public func renameList(_ listID: String, to name: String) throws {
        try db.write { db in
            try Self.requireWritable(db, listID)
            guard var list = try ShoppingList.fetchOne(db, key: listID) else { throw StoreError.notFound }
            list.state = ListState(name: name, color: list.state.color).clamped
            try list.update(db)
            try Self.keepDefaultList(db, listID)
        }
    }

    // MARK: - Artikel

    /// Steht der Artikel schon offen drauf, wächst seine Menge. Nur bei unvereinbaren Einheiten entsteht ein zweiter Eintrag.
    /// Liefert die IDs der betroffenen Einträge.
    @discardableResult
    public func add(_ requests: [ArticleRequest], to listID: String) throws -> [String] {
        try db.write { db in
            try Self.requireWritable(db, listID)
            return try requests.map { try Self.add($0, to: listID, db) }
        }
    }

    private static func add(_ request: ArticleRequest, to listID: String, _ db: Database) throws -> String {
        let wanted = ItemState(name: request.name, quantity: request.initial, note: request.note).clamped.sanitized(fallback: nil)
        let key = articleKey(for: wanted.name)
        let earlier = try Item.fetchAll(
            db, sql: "SELECT * FROM item WHERE listID = ? AND articleKey = ? ORDER BY rowid", arguments: [listID, key])
        for var item in earlier where item.state.isOpen {
            guard let total = request.total(on: item.state.quantity) else { continue }
            var state = item.state
            state.quantity = total
            if !wanted.note.isEmpty, !state.note.components(separatedBy: " / ").contains(wanted.note) {
                state.note = state.note.isEmpty ? wanted.note : "\(state.note) / \(wanted.note)"
            }
            // An den Obergrenzen lieber ein zweiter Eintrag als still gekürzt.
            guard state.clamped.sanitized(fallback: item.state) == state else { continue }
            item.state = state
            try item.update(db)
            return item.id
        }
        // Korrekturen gelten für alle Listen, eigene Abteilungen nur für ihre.
        let correction = try departments(db, listID: listID).resolve(
            String.fetchOne(db, sql: "SELECT department FROM correction WHERE articleKey = ?", arguments: [key])
                .flatMap(Department.init(rawValue:)))
        for var item in earlier where !item.state.isOpen {
            item.state.name = wanted.name
            item.state.quantity = wanted.quantity
            item.state.note = wanted.note
            item.state.category = correction ?? item.state.category
            guard item.state.reopen() else { continue }
            try item.update(db)
            // Zurückgeholtes steht wie Neues am Ende seiner Abteilung.
            try db.execute(
                sql: "UPDATE item SET rowid = (SELECT MAX(rowid) + 1 FROM item) WHERE listID = ? AND id = ?",
                arguments: [listID, item.id])
            return item.id
        }
        var item = Item(listID: listID, state: wanted)
        item.state.category = correction
        try item.insert(db)
        return item.id
    }

    /// Hakt alle Einträge einer Kachel ab, jeweils nur in der angezeigten Runde.
    public func check(_ items: [Item]) throws {
        try change(items.map(ItemMark.init), Self.check)
    }

    /// Dasselbe für Knöpfe im Widget, die womöglich einen alten Stand zeigen.
    public func check(_ marks: [ItemMark]) throws { try change(marks, Self.check) }

    private static func check(_ state: inout ItemState, inRound round: Int) {
        if state.round == round, state.isOpen { state.check() }
    }

    public func delete(_ items: [Item]) throws {
        try change(items.map(ItemMark.init)) { state, round in if state.round == round { state.delete() } }
    }

    /// Macht `check` oder `delete` rückgängig. Ein versehentlicher Haken zählt nicht als Kauf.
    public func takeBack(_ items: [Item]) throws {
        try db.write { db in
            for item in items {
                try Self.requireWritable(db, item.listID)
                guard var current = try Item.fetchOne(db, key: ["listID": item.listID, "id": item.id]), !current.state.isOpen else { continue }
                if current.state.isVisible {
                    try db.execute(sql: "UPDATE usage SET count = count - 1 WHERE articleKey = ?", arguments: [articleKey(for: current.state.name)])
                    try db.execute(sql: "DELETE FROM usage WHERE count < 1")
                }
                current.state.reopen()
                try current.update(db)
            }
        }
    }

    /// Schreibt nur, was sich gegenüber `original` geändert hat: Was andere inzwischen eingetragen haben, bleibt stehen.
    /// Eine geänderte Abteilung gilt ab jetzt als eigene Korrektur.
    public func update(_ original: Item, to edited: ItemState) throws {
        try db.write { db in
            try Self.requireWritable(db, original.listID)
            guard var item = try Item.fetchOne(db, key: ["listID": original.listID, "id": original.id]) else { throw StoreError.notFound }
            let before = item.state
            if edited.name != original.state.name, !edited.name.isEmpty { item.state.name = edited.name }
            if edited.quantity != original.state.quantity { item.state.quantity = edited.quantity }
            if edited.note != original.state.note { item.state.note = edited.note }
            if edited.category != original.state.category {
                item.state.category = edited.category
                if let category = edited.category {
                    try db.execute(
                        sql: "INSERT INTO correction VALUES (?, ?) ON CONFLICT (articleKey) DO UPDATE SET department = excluded.department",
                        arguments: [articleKey(for: item.state.clamped.name), category.rawValue])
                }
            }
            item.state = item.state.clamped.sanitized(fallback: before)
            guard item.state != before else { return }
            // Inzwischen anderswo gelöscht: Die Änderung gewinnt wie im Merge.
            if !item.state.isVisible { item.state.reopen() }
            try item.update(db)
        }
    }

    /// Legt mehrere Einträge auf Wunsch zu einem zusammen. Alle Notizen bleiben stehen.
    /// Hat sich inzwischen ein Eintrag erledigt, geschieht nichts, sonst ginge der Rest mit verloren.
    public func combine(_ items: [Item], quantity: Quantity?) throws {
        try db.write { db in
            var current: [Item] = []
            for item in items {
                try Self.requireWritable(db, item.listID)
                guard let stored = try Item.fetchOne(db, key: ["listID": item.listID, "id": item.id]),
                      stored.state.isOpen, stored.state.round == item.state.round else { return }
                current.append(stored)
            }
            guard var first = current.first else { return }
            var seen: Set<String> = []
            first.state.note = current.flatMap { $0.state.note.components(separatedBy: " / ") }
                .filter { !$0.isEmpty && seen.insert($0).inserted }.joined(separator: " / ")
            first.state.quantity = quantity
            guard first.state.clamped == first.state else { return }
            try first.update(db)
            for var item in current.dropFirst() {
                item.state.delete()
                try item.update(db)
            }
        }
    }

    private func change(_ marks: [ItemMark], _ body: (_ state: inout ItemState, _ shownRound: Int) -> Void) throws {
        try db.write { db in
            for mark in marks {
                try Self.requireWritable(db, mark.listID)
                guard var current = try Item.fetchOne(db, key: ["listID": mark.listID, "id": mark.itemID]) else { continue }
                let before = current.state
                body(&current.state, mark.round)
                current.state = current.state.clamped.sanitized(fallback: before)
                if current.state != before { try current.update(db) }
            }
        }
    }
}
