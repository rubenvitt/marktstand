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
    /// `false` heißt: Die Obergrenze ist erreicht (nur durch Manipulation möglich), dann hilft nur ein neuer Artikel.
    @discardableResult
    public mutating func reopen() -> Bool {
        if !isOpen { raiseRound() }
        return isOpen
    }

    /// Höhere Zähler vom Server gelten als manipuliert.
    public static let maxRound = 1_000_000_000

    fileprivate mutating func raiseRound() { if round < Self.maxRound { round += 1 } }

    /// Ersetzt unmögliche Zähler und Mengen, statt sie zu kappen: Ein gekappter Zähler ließe sich nie wieder erhöhen.
    /// Beim ersten Empfang gibt es keinen Ersatz, dann gelten offene Anfangszähler und keine Menge.
    /// `base_*` muss trotzdem die rohen Serverwerte behalten, damit die Korrektur als Änderung gesendet wird.
    public func sanitized(fallback: ItemState?) -> ItemState {
        var clean = self
        let limits = 0...Self.maxRound
        if !limits.contains(round) || !(0...round).contains(checkedRound) || !(0...round).contains(deletedRound) {
            clean.round = fallback?.round ?? 1
            clean.checkedRound = fallback?.checkedRound ?? 0
            clean.deletedRound = fallback?.deletedRound ?? 0
        }
        if let amount = quantity?.amount, amount.isNaN || amount < 0 || amount > 1_000_000 {
            clean.quantity = fallback?.quantity
        }
        return clean
    }
}

/// Obergrenze für zusammengefügte Notizen in UTF-8-Bytes.
private let maxMergedNoteBytes = 2_000

/// Hinweis für die Oberfläche, jeweils mit dem Wert, der sich nicht durchgesetzt hat.
public enum MergeNotice: Hashable, Sendable {
    case quantity(other: Quantity?)
    case name(other: String)
    case category(other: Department?)
    /// Nur wenn beide Notizen zusammen zu lang wären, sonst stehen beide Texte im Artikel.
    case note(other: String)
    /// Abgehakt, während die andere Seite diese Menge eingetragen hat.
    case checkedDespiteNewQuantity(Quantity?)
    /// „wurde gelöscht und gleichzeitig geändert“
    case keptDespiteDeletion
}

/// Dreiseitiger Merge nach der Tabelle in docs/sync.md. Unmögliche Serverwerte zählen als „auf dem Server unverändert“.
public func mergeItem(base: ItemState, local: ItemState, server: ItemState) -> (item: ItemState, notices: [MergeNotice]) {
    let base = base.sanitized(fallback: nil)
    let local = local.sanitized(fallback: base)
    let server = server.sanitized(fallback: base)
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
        // Vor dem Zerlegen prüfen, eine riesige fremde Notiz würde sonst das Gerät blockieren.
        var joined: String?
        if both.server.utf8.count + both.local.utf8.count <= 2 * maxMergedNoteBytes {
            var parts: [String] = []
            for part in both.server.components(separatedBy: " / ") + both.local.components(separatedBy: " / ")
            where !part.isEmpty && !parts.contains(part) {
                parts.append(part)
            }
            joined = parts.joined(separator: " / ")
        }
        if let joined, joined.utf8.count <= maxMergedNoteBytes {
            merged.note = joined
        } else {
            notices.append(.note(other: both.local))
        }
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
        merged.raiseRound()
        if merged.isVisible { notices.append(.keptDespiteDeletion) }
    }
    // Beide haben unabhängig zurückgeholt und dieselbe Nummer vergeben: Ein Haken gilt nur dem eigenen Wunsch.
    if !merged.isOpen, local.round > base.round, server.round > base.round, local.isOpen || server.isOpen {
        merged.raiseRound()
    }
    if merged.isVisible, !merged.isOpen {
        for (checker, editor) in [(local, server), (server, local)]
        where checker.checkedRound > base.checkedRound && editor.checkedRound <= base.checkedRound
            && editor.quantity != base.quantity && editor.quantity != checker.quantity {
            notices.append(.checkedDespiteNewQuantity(editor.quantity))
        }
    }
    return (merged, notices)
}
