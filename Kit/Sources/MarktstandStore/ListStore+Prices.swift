import Foundation
import GRDB
import MarktstandCore

/// Gemerkte Preise nach `articleKey`. Eigene Tabelle, die weder Abgleich noch Jev und Claude lesen.
extension ListStore {
    /// `UserDefaults`: Preise anzeigen.
    public static let showsPricesKey = "showsPrices"

    static func registerPriceMigration(_ migrator: inout DatabaseMigrator) {
        migrator.registerMigration("local-prices") { db in
            try db.create(table: "price") { t in
                t.primaryKey("articleKey", .text)
                t.column("cents", .integer).notNull()
                t.column("packAmount", .text).notNull()
                t.column("packUnit", .text)
                t.column("date", .datetime).notNull()
            }
        }
    }

    public func prices() -> AsyncValueObservation<[String: Price]> {
        ValueObservation.tracking { db in
            try Row.fetchAll(db, sql: "SELECT * FROM price").reduce(into: [:]) { prices, row in
                guard let pack = Quantity(stored: row["packAmount"], unit: row["packUnit"]) else { return }
                prices[row["articleKey"]] = Price(cents: row["cents"], pack: pack, date: row["date"])
            }
        }.removeDuplicates().values(in: db)
    }

    /// `nil` vergisst den Preis.
    public func setPrice(_ price: Price?, for name: String) throws {
        let key = articleKey(for: name)
        try db.write { db in
            guard let price else { return try db.execute(sql: "DELETE FROM price WHERE articleKey = ?", arguments: [key]) }
            try db.execute(
                sql: "INSERT OR REPLACE INTO price (articleKey, cents, packAmount, packUnit, date) VALUES (?, ?, ?, ?, ?)",
                arguments: [key, price.cents, price.pack.storedAmount, price.pack.unit, price.date])
        }
    }

    public func deleteAllPrices() throws {
        try db.write { try $0.execute(sql: "DELETE FROM price") }
    }
}

extension ListEntry {
    /// Geschätzte Kosten der offenen Einträge in Cent, `nil` ohne passenden Preis.
    public func cost(_ prices: [String: Price]) -> Decimal? {
        prices[articleKey(for: name)]?.cost(of: items.filter(\.state.isOpen).map(\.state.quantity))
    }
}

extension PriceSum {
    /// Nur offene Artikel zählen.
    public init(_ entries: [ListEntry], _ prices: [String: Price]) {
        self.init(entries.filter(\.isOpen).map { $0.cost(prices) })
    }
}
