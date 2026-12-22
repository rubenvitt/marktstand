import Foundation

extension Quantity {
    /// Einheiten zur Auswahl, wie `parseEntries` sie schreibt, mit Mehrzahl.
    private static let countUnits: KeyValuePairs = [
        "Stück": "Stück", "Packung": "Packungen", "Flasche": "Flaschen", "Dose": "Dosen", "Glas": "Gläser",
        "Becher": "Becher", "Beutel": "Beutel", "Tüte": "Tüten", "Netz": "Netze", "Bund": "Bund", "Kopf": "Köpfe",
        "Kiste": "Kisten", "Kasten": "Kästen", "Karton": "Kartons", "Tafel": "Tafeln", "Rolle": "Rollen",
        "Tube": "Tuben", "Scheibe": "Scheiben", "Stange": "Stangen", "Päckchen": "Päckchen",
    ]
    public static let units = ["g", "kg", "ml", "l"] + countUnits.map(\.key)
    private static let plurals = Dictionary(uniqueKeysWithValues: countUnits.map { ($0.key, $0.value) })

    private static let factors: [String: (amount: Decimal, base: String)] = [
        "g": (1, "g"), "kg": (1000, "g"), "ml": (1, "ml"), "cl": (10, "ml"), "l": (1000, "ml"),
    ]

    /// „1,5 kg“, „2 Flaschen“. Ab 1000 g oder ml in der großen Einheit.
    public var text: String {
        var (amount, unit) = (amount, unit)
        if amount >= 1000, let large = unit.flatMap({ ["g": "kg", "ml": "l"][$0] }) { (amount, unit) = (amount / 1000, large) }
        let number = amount.formatted(
            .number.locale(Locale(identifier: "de_DE")).grouping(.never).precision(.fractionLength(0...3)))
        guard let unit else { return number }
        return "\(number) \(amount == 1 ? unit : Self.plurals[unit] ?? unit)"
    }

    /// Menge in einer anderen Einheit, `nil` wenn sich die Einheiten nicht umrechnen lassen.
    func amount(in target: String?) -> Decimal? {
        if unit == target { return amount }
        // Eine bloße Anzahl zählt Stücke.
        if [unit, target].allSatisfy({ $0 == nil || $0 == "Stück" }) { return amount }
        guard let own = unit.flatMap({ Self.factors[$0] }), let other = target.flatMap({ Self.factors[$0] }), own.base == other.base
        else { return nil }
        return amount * own.amount / other.amount
    }

    /// Summe in der eigenen Einheit, `nil` wenn sich die Einheiten nicht umrechnen lassen.
    public func adding(_ other: Quantity) -> Quantity? {
        other.amount(in: unit).map { Quantity(amount + $0, unit ?? other.unit) }
    }

    /// Was ein weiterer Tipp drauflegt, wenn schon `self` auf der Liste steht.
    public var step: Quantity {
        switch unit {
        case "g", "ml": Quantity(min(amount, 500), unit)
        default: Quantity(min(max(amount, 0), 1), unit)
        }
    }
}

/// Was beim Hinzufügen gewünscht ist, unabhängig davon, ob der Artikel schon draufsteht.
public struct ArticleRequest: Hashable, Sendable {
    public var name: String
    /// Ausdrücklich eingetippt.
    public var typed: Quantity?
    /// Übliche Einheit aus dem Katalog.
    public var unit: String?
    /// Menge vom letzten Einkauf.
    public var last: Quantity?
    public var note: String

    public init(name: String, typed: Quantity? = nil, unit: String? = nil, last: Quantity? = nil, note: String = "") {
        self.name = name
        self.typed = typed
        self.unit = unit
        self.last = last
        self.note = note
    }

    /// Menge für einen neuen Eintrag. Gramm bleiben offen: Der Katalog kennt keine übliche Menge, eine geratene führte in die Irre.
    public var initial: Quantity? {
        typed ?? last ?? (unit == "g" ? nil : unit.map { Quantity(1, $0) })
    }

    /// Was zu einem Eintrag dazukommt, der schon draufsteht.
    public func increment(on existing: Quantity?) -> Quantity {
        typed ?? existing?.step ?? (unit == "g" ? Quantity(500, "g") : Quantity(1, unit))
    }

    /// Neue Menge eines vorhandenen Eintrags. `nil`: Einheiten passen nicht zusammen, dann braucht es einen zweiten Eintrag.
    public func total(on existing: Quantity?) -> Quantity? {
        let increment = increment(on: existing)
        if let existing { return existing.adding(increment) }
        // Ohne Menge steht „etwas“ drauf: Eine getippte Menge präzisiert das, ein weiterer Tipp macht aus einem zwei.
        return typed != nil || unit == "g" ? increment : Quantity(2, unit)
    }
}
