import Foundation
import GRDB
@testable import MarktstandStore
import Testing

/// Ein Bestand von vor der automatischen Verbesserung.
@Test func oldMisspellingsAreRepairedOnce() throws {
    let db = try DatabaseQueue()
    try ListStore.migrator.migrate(db, upTo: "default-list")
    let store = ListStore(existing: db)
    let list = try store.createList(name: "Einkauf").id
    func item(_ name: String, in list: String) throws { try store.addItem(name, note: "Notiz", to: list) }
    try item("Creme fresh", in: list)
    try item("Zauberknete", in: list)
    let foreign = try store.createList(name: "Nur lesbar").id
    try item("Mlich", in: foreign)
    try db.write { db in
        try db.execute(sql: "UPDATE list SET readOnly = 1 WHERE id = ?", arguments: [foreign])
        try db.execute(sql: """
            INSERT INTO usage VALUES ('creme fresh', 'Creme fresh', 2, '2026-12-22 10:00:00.000', NULL, NULL),
              ('creme fraiche', 'Crème fraîche', 3, '2026-12-01 10:00:00.000', NULL, NULL);
            INSERT INTO correction VALUES ('creme fresh', 'chilled');
            INSERT INTO price VALUES ('creme fresh', 99, '200', 'g', '2026-12-22 10:00:00.000'), ('creme fraiche', 89, '200', 'g', '2026-12-22 10:00:00.000');
            """)
    }

    try ListStore.migrator.migrate(db)

    let (own, readOnly) = try db.read { (try ListStore.visibleItems($0, listID: list), try ListStore.visibleItems($0, listID: foreign)) }
    #expect(own.map(\.state.name) == ["Crème fraîche", "Zauberknete"])
    #expect(own.map(\.state.note) == ["Notiz", "Notiz"])
    #expect(readOnly.map(\.state.name) == ["Mlich"])
    let knowledge = try db.read { try String.fetchAll($0, sql: """
        SELECT articleKey || ' ' || count FROM usage UNION ALL SELECT articleKey FROM correction UNION ALL SELECT articleKey || ' ' || cents FROM price
        """) }
    #expect(knowledge == ["creme fraiche 5", "creme fraiche", "creme fraiche 89"], "Der Preis am richtigen Namen gilt")

    // Später ausdrücklich so gewollt.
    try item("Tomatne", in: list)
    try ListStore.migrator.migrate(db)
    let later = try db.read { try ListStore.visibleItems($0, listID: list) }
    #expect(later.map(\.state.name).contains("Tomatne"))
}
