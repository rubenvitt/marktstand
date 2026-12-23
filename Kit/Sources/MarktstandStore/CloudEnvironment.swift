import Foundation
import GRDB

/// Xcode-Builds nutzen die Entwicklungsumgebung von iCloud, TestFlight und App Store die Produktion. Beide wissen nichts voneinander.
public enum CloudEnvironment: String, Sendable {
    case development, production

    #if DEBUG
    public static let current = Self.development
    #else
    public static let current = Self.production
    #endif
}

extension ListStore {
    static func registerEnvironmentMigration(_ migrator: inout DatabaseMigrator) {
        migrator.registerMigration("cloud-environment") { db in
            // Bis hierher war nur das Schema der Entwicklung ausgerollt, dort liegt also alles bisher Gesendete.
            try db.alter(table: "engine") {
                $0.add(column: "environment", .text).notNull().defaults(to: CloudEnvironment.development.rawValue)
            }
        }
    }

    /// Vor dem Start der Engines. Kommt der Build aus der anderen Umgebung, gilt alles Lokale wieder als ungesendet.
    /// Sonst fehlten die Listen dort scheinbar, und die App sperrte sie als „entfernt“.
    func move(to environment: CloudEnvironment) throws {
        try db.write { db in
            let isKnown = try Bool.fetchOne(
                db, sql: "SELECT environment = ? FROM engine WHERE scope = 'private'", arguments: [environment.rawValue]) ?? false
            guard !isKnown else { return }
            // Nur das angemeldete Konto: Listen eines anderen dürfen nicht in dieses geraten.
            let own = "(accountID IS NULL OR accountID = (SELECT accountID FROM engine WHERE scope = 'private'))"
            let ownLists = "(SELECT id FROM list WHERE \(own))"
            try db.execute(sql: """
                DELETE FROM list WHERE status = 'leaving' AND \(own);
                UPDATE item SET systemFields = NULL, baseModifiedAt = NULL, base_name = NULL WHERE listID IN \(ownLists);
                UPDATE enrichment SET systemFields = NULL, needsUpload = (status = 'done') WHERE listID IN \(ownLists);
                """)
            // Eine fremde Liste gibt es hier erst nach neuer Einladung. Bis dahin bleibt sie lesbar und lässt sich kopieren.
            // `accountID` zuletzt, die Bedingungen oben brauchen sie noch.
            try db.execute(sql: """
                UPDATE list SET systemFields = NULL, baseModifiedAt = NULL, base_name = NULL, base_color = NULL, zoneSaved = 0,
                  isShared = 0, readOnly = 0, needsReconcile = 0, status = CASE scope WHEN 'shared' THEN 'removed' ELSE status END,
                  accountID = NULL WHERE \(own);
                """)
            try db.execute(
                sql: "UPDATE engine SET accountID = NULL, state = NULL, lastFetchAt = NULL, environment = ?", arguments: [environment.rawValue])
        }
    }
}
