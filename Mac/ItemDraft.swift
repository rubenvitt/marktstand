import Foundation
import MarktstandCore
import MarktstandStore

/// Eingabe im Inspector. Jedes Feld wird beim Verlassen gespeichert, `original` rückt dann nach.
struct ItemDraft {
    private(set) var original: Item
    var name: String
    var amount: String
    var unit: String?
    var note: String
    var price: PriceDraft

    init(_ item: Item, prices: [String: Price], library: ArticleLibrary) {
        original = item
        name = item.state.name
        amount = item.state.quantity.map { Quantity($0.amount).text } ?? ""
        unit = item.state.quantity?.unit
        note = item.state.note
        price = PriceDraft(prices[articleKey(for: item.state.name)], for: item.state, library: library)
    }

    /// Was keine Zahl ist, ändert die Menge nicht.
    var quantity: Quantity? {
        let text = amount.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        guard text.wholeMatch(of: /[0-9]{1,6}([.,][0-9]{1,3})?/) != nil,
              let value = Decimal(string: text.replacing(",", with: "."), locale: Locale(identifier: "en_US_POSIX")), value > 0
        else { return original.state.quantity }
        return Quantity(value, unit)
    }

    var edited: ItemState {
        var state = original.state
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { state.name = trimmed }
        state.quantity = quantity
        state.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        // Die alte Abteilung gehörte zum alten Namen.
        if articleKey(for: state.name) != articleKey(for: original.state.name) { state.category = nil }
        return state
    }

    var hasChanges: Bool { edited != original.state || price.isTouched }

    /// Neuer Stand aus der Datenbank, eigener oder der eines anderen. Unfertige Eingaben bleiben stehen.
    mutating func rebase(on item: Item, prices: [String: Price], library: ArticleLibrary) {
        let fresh = ItemDraft(item, prices: prices, library: library)
        let old = ItemDraft(original, prices: [:], library: library)
        if name == old.name { name = fresh.name }
        if amount == old.amount { amount = fresh.amount }
        if unit == old.unit { unit = fresh.unit }
        if note == old.note { note = fresh.note }
        if !price.isTouched { price = fresh.price }
        original = item
    }
}
