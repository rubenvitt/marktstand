import Foundation

/// Selbst gemerkter Preis einer Packung. Bleibt auf dem Gerät.
public struct Price: Hashable, Sendable {
    public var cents: Int
    public var pack: Quantity
    public var date: Date

    public init(cents: Int, pack: Quantity, date: Date) {
        self.cents = cents
        self.pack = pack
        self.date = date
    }

    /// Ganze Packungen, die für alle Mengen zusammen reichen. Ohne Menge gilt eine Packung.
    /// `nil`, wenn eine Einheit nicht zur Packung passt.
    public func packs(for quantities: [Quantity?]) -> Decimal? {
        guard pack.amount > 0 else { return nil }
        var needed: Decimal = 0
        for quantity in quantities {
            guard let amount = (quantity ?? pack).amount(in: pack.unit) else { return nil }
            needed += amount
        }
        var (exact, whole) = (needed / pack.amount, Decimal())
        NSDecimalRound(&whole, &exact, 0, .up)
        return whole.isNaN ? nil : whole
    }

    /// In Cent. `Decimal`, weil eine riesige Menge bei winziger Packung nicht in `Int` passt.
    public func cost(of quantities: [Quantity?]) -> Decimal? {
        packs(for: quantities).map { $0 * Decimal(cents) }
    }

    /// „3 Monate alt“, bis 60 Tage `nil`.
    public func age(at now: Date = .now) -> String? {
        let days = Int(now.timeIntervalSince(date) / 86_400)
        guard days > 60 else { return nil }
        return days < 730 ? "\(days / 30) Monate alt" : "\(days / 365) Jahre alt"
    }

    /// „1,9“ sind 190 Cent. `nil` bei leerer, ungültiger oder Null-Eingabe.
    public static func cents(from text: String) -> Int? {
        guard isInput(text), let euros = Decimal(string: "0" + text.replacing(",", with: "."), locale: Locale(identifier: "en_US_POSIX")),
              euros > 0
        else { return nil }
        return NSDecimalNumber(decimal: euros * 100).intValue
    }

    /// Auch halb Getipptes wie „1,“.
    public static func isInput(_ text: String) -> Bool { text.wholeMatch(of: /[0-9]{0,5}([.,][0-9]{0,2})?/) != nil }

    /// „1,90“ für das Eingabefeld.
    public var input: String {
        (Decimal(cents) / 100).formatted(.number.locale(Locale(identifier: "de_DE")).grouping(.never).precision(.fractionLength(2)))
    }
}

/// „ca. 2,70 €“
public func priceText(cents: Decimal) -> String {
    "ca.\u{A0}" + (cents / 100).formatted(.currency(code: "EUR").locale(Locale(identifier: "de_DE")))
}

/// Geschätzte Summe, die nicht verschweigt, wie viele Artikel sie umfasst.
public struct PriceSum: Hashable, Sendable {
    public private(set) var cents: Decimal = 0
    public private(set) var priced = 0
    public private(set) var count = 0

    /// - Parameter costs: `nil` für Artikel ohne Preis.
    public init(_ costs: [Decimal?]) {
        count = costs.count
        for case let cost? in costs {
            cents += cost
            priced += 1
        }
    }

    public var isComplete: Bool { priced == count }

    /// „ca. 23,40 € für 14 von 18“, ohne Zusatz, wenn alle einen Preis haben. `nil` ohne einen einzigen Preis.
    public var text: String? {
        guard priced > 0 else { return nil }
        return priceText(cents: cents) + (isComplete ? "" : " für\u{A0}\(priced)\u{A0}von\u{A0}\(count)")
    }
}
