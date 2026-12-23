import Foundation
import GRDB
import MarktstandCore

extension ListStore {
    /// Einmalig: Was vor der automatischen Verbesserung falsch eingetragen wurde, bekommt den Namen aus dem Katalog.
    /// Später nicht mehr, denn dann ist eine abweichende Schreibweise ausdrücklich gewählt.
    static func registerSpellingMigration(_ migrator: inout DatabaseMigrator) {
        migrator.registerMigration("local-spelling") { db in
            let names = try String.fetchAll(db, sql: "SELECT name FROM item UNION SELECT name FROM usage")
            // Ohne lesbaren Katalog bleibt alles, wie es ist. Die App muss trotzdem starten.
            guard !names.isEmpty, let catalog = try? Catalog.bundled().items else { return }
            let library = ArticleLibrary(catalog: catalog)
            for name in names {
                if let correct = library.catalogName(forMisspelled: name) { try rename(db, name, to: correct) }
            }
        }
    }

    /// Mit SQL statt `Item`, damit spätere Spalten diese alte Migration nicht brechen. Der Abgleich sendet, was von `base_name` abweicht.
    private static func rename(_ db: Database, _ name: String, to correct: String) throws {
        try db.execute(sql: """
            UPDATE item SET name = :name, articleKey = :new WHERE articleKey = :old AND deletedRound < round
              AND listID IN (SELECT id FROM list WHERE status = 'active' AND NOT readOnly);
            """, arguments: ["old": articleKey(for: name), "new": articleKey(for: correct), "name": correct])
        try db.execute(sql: """
            INSERT INTO usage (articleKey, name, count, lastBought, amount, unit)
              SELECT :new, :name, count, lastBought, amount, unit FROM usage WHERE articleKey = :old
              ON CONFLICT (articleKey) DO UPDATE SET count = count + excluded.count, lastBought = MAX(lastBought, excluded.lastBought)
            """, arguments: ["old": articleKey(for: name), "new": articleKey(for: correct), "name": correct])
        for table in ["correction", "price"] {
            // Was schon für den richtigen Namen gilt, geht vor.
            try db.execute(sql: "UPDATE OR IGNORE \(table) SET articleKey = ? WHERE articleKey = ?", arguments: [articleKey(for: correct), articleKey(for: name)])
        }
        for table in ["usage", "correction", "price"] {
            try db.execute(sql: "DELETE FROM \(table) WHERE articleKey = ?", arguments: [articleKey(for: name)])
        }
    }
}
