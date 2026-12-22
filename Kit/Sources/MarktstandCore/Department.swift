/// Abteilungen in der voreingestellten Ladenreihenfolge.
/// Die Rohwerte werden gespeichert und abgeglichen: nie umbenennen.
public enum Department: String, CaseIterable, Codable, Sendable {
    case produce, bakery, meat, chilled, frozen, pantry, sweets, drinks, drugstore, household, pet, other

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
        }
    }
}
