import Foundation
import GRDB
import MarktstandCore

public enum StoreError: Error {
    case notWritable
    case notFound
    /// Eine neuere App-Version hat die Datenbank bereits umgebaut.
    case databaseTooNew
    /// Nur für Erweiterungen: Die App hat die Datenbank noch nicht angelegt oder nach einer Aktualisierung noch nicht umgebaut.
    case databaseNotReady
}

public struct LogEntry: Identifiable, Hashable, Sendable {
    public var id: Int64
    public var at: Date
    public var text: String
}

/// Lokale Datenbank und einzige Quelle der Oberfläche. Kennt kein CloudKit.
public final class ListStore: Sendable {
    let db: any DatabaseWriter

    /// Nur im Speicher, für Tests und Vorschauen.
    public init() throws {
        db = try DatabaseQueue()
        try Self.migrator.migrate(db)
    }

    public init(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        #if !os(macOS)
        // Ein Widget auf dem Sperrbildschirm muss lesen können. Neue Dateien im Ordner erben den Schutz.
        try FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: directory.path)
        #endif
        var configuration = Configuration()
        configuration.busyMode = .timeout(5)
        let pool = try DatabasePool(path: directory.appending(path: "marktstand.sqlite").path, configuration: configuration)
        // Nur die App migriert, Erweiterungen öffnen die fertige Datenbank.
        guard try !pool.read(Self.migrator.hasBeenSuperseded) else { throw StoreError.databaseTooNew }
        try Self.migrator.migrate(pool)
        db = pool
    }

    /// Nur für `openExisting`: ohne Migration.
    init(existing db: any DatabaseWriter) { self.db = db }

    /// App Group, ersatzweise der Container der App (unsignierter Simulator).
    public static func open(appGroup: String) throws -> ListStore {
        if let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) {
            return try ListStore(directory: shared.appending(path: "Database"))
        }
        return try ListStore(directory: .applicationSupportDirectory.appending(path: "Database"))
    }

    static let migrator: DatabaseMigrator = {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: "list") { t in
                t.primaryKey("id", .text)
                t.column("accountID", .text)
                t.column("scope", .text).notNull()
                t.column("zoneName", .text).notNull()
                t.column("ownerName", .text).notNull()
                t.column("name", .text).notNull()
                t.column("color", .text)
                t.column("base_name", .text)
                t.column("base_color", .text)
                t.column("systemFields", .blob)
                t.column("baseModifiedAt", .datetime)
                t.column("status", .text).notNull()
                t.column("zoneSaved", .boolean).notNull()
                t.column("isShared", .boolean).notNull()
                t.column("readOnly", .boolean).notNull()
                t.column("needsReconcile", .boolean).notNull()
                t.uniqueKey(["accountID", "ownerName", "zoneName"])
            }
            try db.create(table: "item") { t in
                t.column("listID", .text).notNull().references("list", onDelete: .cascade)
                t.column("id", .text).notNull()
                t.column("articleKey", .text).notNull()
                for name in ["name", "note"] { t.column(name, .text).notNull() }
                for name in ["amount", "unit", "category"] { t.column(name, .text) }
                for name in ["round", "checkedRound", "deletedRound"] { t.column(name, .integer).notNull() }
                for name in ["name", "note", "amount", "unit", "category"] { t.column("base_" + name, .text) }
                for name in ["round", "checkedRound", "deletedRound"] { t.column("base_" + name, .integer) }
                t.column("systemFields", .blob)
                t.column("baseModifiedAt", .datetime)
                t.column("notice", .text)
                t.column("rejections", .integer).notNull()
                t.primaryKey(["listID", "id"])
            }
            try db.create(table: "enrichment") { t in
                t.column("listID", .text).notNull().references("list", onDelete: .cascade)
                t.column("id", .text).notNull()
                t.column("status", .text).notNull()
                t.column("claimToken", .text).notNull()
                t.column("result", .text)
                t.column("generation", .integer).notNull()
                t.column("systemFields", .blob)
                t.column("ownToken", .text)
                t.column("needsUpload", .boolean).notNull()
                t.primaryKey(["listID", "id"])
            }
            try db.create(table: "engine") { t in
                t.primaryKey("scope", .text)
                t.column("accountID", .text)
                t.column("state", .blob)
                t.column("lastFetchAt", .datetime)
            }
            for scope in CloudScope.allCases {
                try db.execute(sql: "INSERT INTO engine (scope) VALUES (?)", arguments: [scope.rawValue])
            }
            try db.create(table: "syncLog") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("at", .datetime).notNull()
                t.column("text", .text).notNull()
            }
        }
        registerArticleMigration(&migrator)
        registerSmartMigration(&migrator)
        registerPriceMigration(&migrator)
        registerDefaultListMigration(&migrator)
        registerSpellingMigration(&migrator)
        registerEnvironmentMigration(&migrator)
        return migrator
    }()

    // MARK: - Beobachten

    /// Listen ohne Konto und die des angemeldeten Kontos.
    public func lists() -> AsyncValueObservation<[ShoppingList]> {
        ValueObservation.tracking { try Self.visibleLists($0) }.removeDuplicates().values(in: db)
    }

    /// Alle nicht gelöschten Artikel, auch abgehakte.
    public func items(in listID: String) -> AsyncValueObservation<[Item]> {
        ValueObservation.tracking { try Self.visibleItems($0, listID: listID) }.removeDuplicates().values(in: db)
    }

    public func log() -> AsyncValueObservation<[LogEntry]> {
        ValueObservation.tracking { db in
            try Row.fetchAll(db, sql: "SELECT * FROM syncLog ORDER BY id DESC LIMIT 200")
                .map { LogEntry(id: $0["id"], at: $0["at"], text: $0["text"]) }
        }.values(in: db)
    }

    static func visibleLists(_ db: Database) throws -> [ShoppingList] {
        try ShoppingList.fetchAll(db, sql: """
            SELECT * FROM list WHERE status <> 'leaving'
              AND (accountID IS NULL OR accountID = (SELECT accountID FROM engine WHERE scope = 'private'))
            ORDER BY rowid
            """)
    }

    static func visibleItems(_ db: Database, listID: String) throws -> [Item] {
        try Item.fetchAll(db, sql: "SELECT * FROM item WHERE listID = ? AND deletedRound < round ORDER BY rowid", arguments: [listID])
    }

    // MARK: - Schreiben

    @discardableResult
    public func createList(name: String, color: String? = nil) throws -> ShoppingList {
        try db.write { db in
            let list = ShoppingList(
                accountID: try Self.accountID(db, .private),
                zone: ZoneID(name: "list-\(UUID().uuidString)"), state: ListState(name: name, color: color).clamped)
            try list.insert(db)
            return list
        }
    }

    /// Holt einen erledigten oder gelöschten Eintrag desselben Artikels zurück. Ist er noch offen, entsteht bewusst ein zweiter.
    @discardableResult
    public func addItem(_ name: String, quantity: Quantity? = nil, note: String = "", to listID: String) throws -> Item {
        try db.write { db in
            try Self.requireWritable(db, listID)
            let wanted = ItemState(name: name, quantity: quantity, note: note).clamped.sanitized(fallback: nil)
            let earlier = try Item.fetchAll(
                db, sql: "SELECT * FROM item WHERE listID = ? AND articleKey = ? ORDER BY rowid",
                arguments: [listID, articleKey(for: wanted.name)])
            for var item in earlier where !item.state.isOpen {
                item.state.name = wanted.name
                item.state.quantity = wanted.quantity
                item.state.note = wanted.note
                guard item.state.reopen() else { continue }
                try item.update(db)
                return item
            }
            let item = Item(listID: listID, state: wanted)
            try item.insert(db)
            return item
        }
    }

    public func setQuantity(_ quantity: Quantity?, itemID: String, in listID: String) throws {
        try change(itemID, in: listID) { $0.quantity = quantity }
    }

    /// `round` stammt aus der Anzeige: Ein veralteter Knopf hakt keinen inzwischen neu eingetragenen Artikel ab.
    public func setChecked(itemID: String, round: Int, in listID: String) throws {
        try change(itemID, in: listID) { if $0.round == round { $0.check() } }
    }

    public func reopen(itemID: String, in listID: String) throws {
        try change(itemID, in: listID) { $0.reopen() }
    }

    public func deleteItem(itemID: String, round: Int, in listID: String) throws {
        try change(itemID, in: listID) { if $0.round == round { $0.delete() } }
    }

    public func dismissNotice(itemID: String, in listID: String) throws {
        try db.write { db in
            try db.execute(sql: "UPDATE item SET notice = NULL WHERE listID = ? AND id = ?", arguments: [listID, itemID])
        }
    }

    /// Verlässt eine fremde oder löscht eine eigene Liste. Der Server erfährt es beim nächsten Abgleich.
    public func leaveList(_ listID: String) throws {
        try db.write { db in
            guard var list = try ShoppingList.fetchOne(db, key: listID) else { throw StoreError.notFound }
            if list.accountID == nil || list.status == .removed {
                try list.delete(db)
            } else {
                list.status = .leaving
                try list.update(db)
            }
        }
    }

    /// „Als eigene Liste behalten“: neue Zone, neue Records, samt ungesendeter Änderungen.
    @discardableResult
    public func copyAsOwnList(_ listID: String) throws -> ShoppingList {
        try db.write { db in
            guard let source = try ShoppingList.fetchOne(db, key: listID) else { throw StoreError.notFound }
            let copy = ShoppingList(
                accountID: try Self.accountID(db, .private),
                zone: ZoneID(name: "list-\(UUID().uuidString)"), state: source.state)
            try copy.insert(db)
            for item in try Self.visibleItems(db, listID: listID) {
                try Item(listID: copy.id, state: item.state, notice: item.notice).insert(db)
            }
            // Bezahlte Bilder nicht noch einmal erzeugen.
            for enrichment in try Enrichment.fetchAll(
                db, sql: "SELECT * FROM enrichment WHERE listID = ? AND status = 'done'", arguments: [listID]) {
                try Enrichment(listID: copy.id, id: enrichment.id, state: enrichment.state, needsUpload: true).insert(db)
            }
            return copy
        }
    }

    private func change(_ itemID: String, in listID: String, _ body: (inout ItemState) -> Void) throws {
        try db.write { db in
            try Self.requireWritable(db, listID)
            guard var item = try Item.fetchOne(db, key: ["listID": listID, "id": itemID]) else { throw StoreError.notFound }
            let before = item.state
            body(&item.state)
            // Dieselben Grenzen wie beim Empfang.
            item.state = item.state.clamped.sanitized(fallback: before)
            try item.update(db)
        }
    }

    static func requireWritable(_ db: Database, _ listID: String) throws {
        guard let list = try ShoppingList.fetchOne(db, key: listID) else { throw StoreError.notFound }
        guard list.isWritable else { throw StoreError.notWritable }
    }

    // MARK: - Abgleich

    static func accountID(_ db: Database, _ scope: CloudScope) throws -> String? {
        try String.fetchOne(db, sql: "SELECT accountID FROM engine WHERE scope = ?", arguments: [scope.rawValue])
    }

    /// Alles, was von `base_*` abweicht. Ohne eigene Warteschlange, damit auch Änderungen anderer Prozesse auffallen.
    static func pendingChanges(_ db: Database, _ scope: CloudScope) throws -> [PendingChange] {
        guard let accountID = try accountID(db, scope) else { return [] }
        var changes: [PendingChange] = []
        let lists = try ShoppingList.fetchAll(
            db, sql: """
                SELECT * FROM list WHERE accountID = ? AND scope = ? AND NOT (status = 'active' AND \(isUntouchedDefault)) ORDER BY rowid
                """, arguments: [accountID, scope.rawValue])
        let differs = ItemState.columns.map { "\($0) IS NOT base_\($0)" }.joined(separator: " OR ")
        for list in lists {
            switch list.status {
            case .removed: continue
            case .leaving:
                changes.append(scope == .private
                    ? .deleteZone(list.zone) : .deleteRecord(RecordID(zone: list.zone, name: RecordID.shareName)))
            case .active where !list.zoneSaved:
                // Die Records folgen, sobald die Zone bestätigt ist.
                changes.append(.saveZone(list.zone))
            case .active where list.readOnly: continue
            case .active:
                if list.state != list.base { changes.append(.saveRecord(RecordID(zone: list.zone, name: RecordID.listName))) }
                changes += try String.fetchAll(
                    db, sql: "SELECT id FROM item WHERE listID = ? AND rejections < ? AND (systemFields IS NULL OR \(differs)) ORDER BY rowid",
                    arguments: [list.id, Item.maxRejections]
                ).map { .saveRecord(RecordID(zone: list.zone, name: $0)) }
            }
        }
        return changes
    }

    /// Schreibt nur die Art des Fehlers ins Protokoll: Beschreibungen von CloudKit können Artikelnamen enthalten.
    public func addLog(_ text: String, error: any Error) {
        let reason = (error as? CloudError)?.logText ?? "\((error as NSError).domain) \((error as NSError).code)"
        addLog("\(text): \(reason)")
    }

    /// Auch innerhalb einer Transaktion erlaubt. Das Protokoll ist Diagnose: Ein Fehler hier darf den Abgleich nicht aufhalten.
    func addLog(_ text: String) {
        db.asyncWrite({ db in
            try db.execute(sql: "INSERT INTO syncLog (at, text) VALUES (?, ?)", arguments: [Date(), text])
            try db.execute(sql: "DELETE FROM syncLog WHERE id <= (SELECT MAX(id) FROM syncLog) - 1000")
        }, completion: { _, _ in })
    }
}
