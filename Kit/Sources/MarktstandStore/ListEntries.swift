import Foundation
import MarktstandCore

/// Eine Kachel: ein Artikel oder mehrere Einträge desselben Artikels von verschiedenen Personen.
public struct ListEntry: Identifiable, Hashable, Sendable {
    /// In der Reihenfolge des Hinzufügens, nie leer.
    public var items: [Item]
    public var department: Department
    public var artwork: ArtworkSource?

    public var id: String { items[0].id }
    public var name: String { items[0].state.name }
    public var isOpen: Bool { items.contains { $0.state.isOpen } }

    /// „2 l, laktosefrei“ oder „2 Einträge“
    public var detail: String {
        if items.count > 1 { return "\(items.count) Einträge" }
        return items[0].detail
    }
}

extension Item {
    public var detail: String { [state.quantity?.text, state.note].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: ", ") }
}

public struct ListSection: Identifiable, Hashable, Sendable {
    public var department: Department
    public var entries: [ListEntry]
    public var id: Department { department }
    public var isDone: Bool { entries.allSatisfy { !$0.isOpen } }
}

/// Fasst gleiche Artikel zusammen und ordnet sie nach Laden. Innerhalb einer Abteilung steht Neues hinten.
public func sections(of items: [Item], library: ArticleLibrary) -> [ListSection] {
    var order: [String] = []
    let groups = Dictionary(grouping: items) { item in
        let key = articleKey(for: item.state.name)
        order.append(key)
        return key
    }
    var seen: Set<String> = []
    var departments: [Department: [ListEntry]] = [:]
    for key in order where seen.insert(key).inserted {
        guard let items = groups[key], let first = items.first else { continue }
        let department = items.lazy.compactMap { library.departments.resolve($0.state.category) }.first ?? library.department(for: first.state.name)
        departments[department, default: []].append(
            ListEntry(items: items, department: department, artwork: library.artwork(for: first.state.name)))
    }
    return library.departments.all.compactMap { department in departments[department].map { ListSection(department: department, entries: $0) } }
}

/// Ein Gang durch den Laden. Nur auf dem Gerät, damit ein Neustart mitten im Einkauf nichts vergisst.
public struct ShoppingTrip: Codable, Hashable, Sendable {
    public var listID: String
    public var isDense: Bool
    public var startedAt: Date
    /// Der Einkaufsmodus ist gerade offen.
    public var isActive = true
    /// Haken von früheren Einkäufen: Sie zählen nicht zu „8 von 25“.
    private var earlier: Set<String>

    public init(listID: String, items: [Item], isDense: Bool, at date: Date = .now) {
        self.listID = listID
        self.isDense = isDense
        startedAt = date
        earlier = Set(items.filter { !$0.state.isOpen }.map(Self.mark))
    }

    public func items(from items: [Item]) -> [Item] {
        items.filter { $0.state.isOpen || !earlier.contains(Self.mark($0)) }
    }

    private static func mark(_ item: Item) -> String { "\(item.id)#\(item.state.checkedRound)" }
}
