/// Abteilungen in der voreingestellten Ladenreihenfolge, dazu eigene einer Liste.
/// Die Rohwerte werden gespeichert und abgeglichen: nie umbenennen.
public enum Department: RawRepresentable, CaseIterable, Hashable, Codable, Sendable {
    case produce, bakery, meat, chilled, frozen, pantry, sweets, drinks, drugstore, household, pet, other
    /// Aus der Datenbank kommt nur die Kennung. Name, Farbe und Platz ergänzt `ListDepartments.resolve`.
    indirect case own(OwnDepartment)

    /// Nur die festen, „Sonstiges“ zuletzt.
    public static let allCases: [Department] = [
        .produce, .bakery, .meat, .chilled, .frozen, .pantry, .sweets, .drinks, .drugstore, .household, .pet, .other,
    ]
    private static let fixed = Dictionary(uniqueKeysWithValues: allCases.map { ($0.rawValue, $0) })

    public init?(rawValue: String) {
        if let department = Self.fixed[rawValue] {
            self = department
        } else if OwnDepartment.isID(rawValue) {
            self = .own(OwnDepartment(id: rawValue))
        } else {
            return nil
        }
    }

    public var rawValue: String {
        switch self {
        case .produce: "produce"
        case .bakery: "bakery"
        case .meat: "meat"
        case .chilled: "chilled"
        case .frozen: "frozen"
        case .pantry: "pantry"
        case .sweets: "sweets"
        case .drinks: "drinks"
        case .drugstore: "drugstore"
        case .household: "household"
        case .pet: "pet"
        case .other: "other"
        case .own(let own): own.id
        }
    }

    public var isOwn: Bool { if case .own = self { true } else { false } }

    public var title: String {
        switch self {
        case .produce: "Obst & Gemüse"
        case .bakery: "Brot & Backwaren"
        case .meat: "Fleisch & Fisch"
        case .chilled: "Kühlregal"
        case .frozen: "Tiefkühl"
        case .pantry: "Vorräte"
        case .sweets: "Süßes & Snacks"
        case .drinks: "Getränke"
        case .drugstore: "Drogerie"
        case .household: "Haushalt"
        case .pet: "Tierbedarf"
        case .other: "Sonstiges"
        case .own(let own): own.name
        }
    }
}
