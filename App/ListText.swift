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
    func content(_ state: ItemContent.State = .listed) -> ItemContent {
        ItemContent(
            id: id, name: name, quantity: detail, artwork: .named(artworkID), state: state)
    }
}

extension Artwork {
    static func named(_ id: String?) -> Artwork { id.flatMap(Artwork.seed) ?? .placeholder }
}

/// „1 Artikel“ und „6 Artikel“ lauten gleich, nur die Null braucht Worte.
func countText(_ count: Int) -> String { count == 0 ? "Noch nichts drauf" : "\(count) Artikel" }
