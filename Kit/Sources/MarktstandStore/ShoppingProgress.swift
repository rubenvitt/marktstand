import MarktstandCore

/// Der laufende Einkauf, wie ihn die Uhr zeigt: Offenes nach Abteilungen, Erledigtes gesammelt am Ende.
public struct ShoppingProgress {
    /// Ohne das, was unten im Korb steht. Eben Abgehaktes bleibt hier, bis es in `settled` auftaucht.
    public var open: [ListSection] = []
    public var inCart: [ListEntry] = []
    /// Alles Abgehakte, auch was noch in `open` steht.
    public var checked: Set<String> = []
    public var total = 0
    /// Der Artikel, der groß erscheint.
    public var current: String?

    /// - Parameters:
    ///   - trip: `nil` vor dem ersten eigenen Haken. Dann zählt nur Offenes.
    ///   - settled: Abgehakte Einträge, die schon nach unten gewandert sind.
    ///   - last: Abteilung, in der zuletzt abgehakt wurde.
    public init(items: [Item], trip: ShoppingTrip?, settled: Set<String>, after last: Department?, library: ArticleLibrary) {
        for var section in sections(of: trip?.items(from: items) ?? items.filter(\.state.isOpen), library: library) {
            total += section.entries.count
            checked.formUnion(section.entries.filter { !$0.isOpen }.map(\.id))
            let isSettled = { (entry: ListEntry) in !entry.isOpen && settled.contains(entry.id) }
            inCart += section.entries.filter(isSettled)
            section.entries.removeAll(where: isSettled)
            if !section.entries.isEmpty { open.append(section) }
        }
        current = currentItem(in: open.map { ($0.department, $0.entries.map(\.id)) }, after: last)
    }
}
