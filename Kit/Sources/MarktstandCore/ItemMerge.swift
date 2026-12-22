import Foundation

public struct Quantity: Hashable, Codable, Sendable {
    public var amount: Decimal
    public var unit: String?

    public init(_ amount: Decimal, _ unit: String? = nil) {
        self.amount = amount
        self.unit = unit
    }
}

/// Abgeglichene Felder eines Artikels. `articleKey` fehlt bewusst: Er folgt immer aus dem Namen.
public struct ItemState: Hashable, Sendable {
    public var name: String
    public var quantity: Quantity?
    public var note: String
    public var category: Department?
    public var round: Int
    public var checkedRound: Int
    public var deletedRound: Int

    public init(
        name: String, quantity: Quantity? = nil, note: String = "", category: Department? = nil,
        round: Int = 1, checkedRound: Int = 0, deletedRound: Int = 0
    ) {
        self.name = name
        self.quantity = quantity
        self.note = note
        self.category = category
        self.round = round
        self.checkedRound = checkedRound
        self.deletedRound = deletedRound
    }

    public var isVisible: Bool { deletedRound < round }
    public var isOpen: Bool { isVisible && checkedRound < round }

    public mutating func check() { checkedRound = round }
    public mutating func delete() { deletedRound = round }
    public mutating func reopen() { if !isOpen { round += 1 } }
}

/// Hinweis für die Oberfläche, jeweils mit dem Wert, der sich nicht durchgesetzt hat.
public enum MergeNotice: Hashable, Sendable {
    case quantity(other: Quantity?)
    case name(other: String)
    case category(other: Department?)
    /// „wurde gelöscht und gleichzeitig geändert“
    case keptDespiteDeletion
}

/// Dreiseitiger Merge nach der Tabelle in docs/sync.md.
public func mergeItem(base: ItemState, local: ItemState, server: ItemState) -> (item: ItemState, notices: [MergeNotice]) {
    var merged = server
    var notices: [MergeNotice] = []

    /// `nil`, wenn höchstens eine Seite geändert hat oder beide dasselbe wollen.
    func conflict<Value: Equatable>(_ field: WritableKeyPath<ItemState, Value>) -> (local: Value, server: Value)? {
        let (localValue, serverValue) = (local[keyPath: field], server[keyPath: field])
        if localValue == base[keyPath: field] || localValue == serverValue { return nil }
        if serverValue == base[keyPath: field] {
            merged[keyPath: field] = localValue
            return nil
        }
        return (localValue, serverValue)
    }

    if let both = conflict(\.quantity) {
        let localIsLarger = both.local?.unit == both.server?.unit && (both.local?.amount ?? 0) > (both.server?.amount ?? 0)
        merged.quantity = localIsLarger ? both.local : both.server
        notices.append(.quantity(other: localIsLarger ? both.server : both.local))
    }
    if let both = conflict(\.note) {
        var parts: [String] = []
        for part in both.server.components(separatedBy: " / ") + both.local.components(separatedBy: " / ")
        where !part.isEmpty && !parts.contains(part) {
            parts.append(part)
        }
        merged.note = parts.joined(separator: " / ")
    }
    if let both = conflict(\.name) { notices.append(.name(other: both.local)) }
    if let both = conflict(\.category) { notices.append(.category(other: both.local)) }

    merged.round = max(local.round, server.round)
    merged.checkedRound = max(local.checkedRound, server.checkedRound)
    merged.deletedRound = max(local.deletedRound, server.deletedRound)

    func deleted(_ side: ItemState) -> Bool { side.deletedRound > base.deletedRound }
    func edited(_ side: ItemState) -> Bool {
        side.quantity != base.quantity || side.note != base.note || side.name != base.name
    }
    if !merged.isVisible,
       deleted(local) && !deleted(server) && edited(server) || deleted(server) && !deleted(local) && edited(local) {
        merged.round += 1
        notices.append(.keptDespiteDeletion)
    }
    return (merged, notices)
}
