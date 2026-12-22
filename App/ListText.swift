import MarktstandCore
import MarktstandDesign
import MarktstandStore

extension ShoppingList {
    var summary: String {
        if status == .removed { return "Kein Zugriff mehr" }
        if accountID == nil { return "Nur auf diesem Gerät" }
        if readOnly { return "Geteilt, nur lesen" }
        return scope == .shared ? "Geteilt von jemand anderem" : isShared ? "Von dir geteilt" : "In iCloud"
    }
}

extension ListEntry {
    func content(_ state: ItemContent.State = .listed, prices: [String: Price] = [:]) -> ItemContent {
        let cost = isOpen ? cost(prices) : nil
        return ItemContent(
            id: id, name: name, quantity: detail, price: cost.map(priceText), priceAge: cost.flatMap { _ in prices[articleKey(for: name)]?.age() },
            artwork: .of(artwork), state: state)
    }
}

extension Artwork {
    static func of(_ source: ArtworkSource?) -> Artwork {
        switch source {
        case .catalog(let id): .seed(id) ?? .placeholder
        case .drawn(let svg): .svg(svg) ?? .placeholder
        case nil: .placeholder
        }
    }
}

/// „1 Artikel“ und „6 Artikel“ lauten gleich, nur die Null braucht Worte.
func countText(_ count: Int) -> String { count == 0 ? "Noch nichts drauf" : "\(count) Artikel" }
