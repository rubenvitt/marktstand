import Foundation
import MarktstandCore
@testable import MarktstandStore
import Testing

private func prices(_ store: ListStore) async throws -> [String: Price] {
    for try await prices in store.prices() { return prices }
    return [:]
}

private let milk = Price(cents: 119, pack: Quantity(1, "l"), date: Date(timeIntervalSince1970: 1_800_000_000))

@Test func pricesSurviveReopening() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    try ListStore(directory: directory).setPrice(milk, for: "Milch")
    #expect(try await prices(ListStore(directory: directory)) == ["milch": milk])
}

@Test func lastPriceWinsAndCanBeForgotten() async throws {
    let store = try ListStore()
    try store.setPrice(milk, for: "Milch")
    var newer = milk
    newer.cents = 129
    newer.pack = Quantity(Decimal(string: "0.75")!, nil)
    try store.setPrice(newer, for: "milch")
    try store.setPrice(milk, for: "Hafermilch")
    #expect(try await prices(store) == ["milch": newer, "hafermilch": milk])
    try store.setPrice(nil, for: "Milch")
    #expect(try await prices(store).keys.sorted() == ["hafermilch"])
    try store.deleteAllPrices()
    #expect(try await prices(store).isEmpty)
}

@Test func sumCountsOnlyOpenEntries() throws {
    let store = try ListStore()
    let list = try store.createList(name: "Einkauf").id
    for amount in [2, 1] as [Decimal] { try store.addItem("Milch", quantity: Quantity(amount, "l"), to: list) }
    try store.addItem("Eier", to: list)
    func entries() throws -> [ListEntry] {
        sections(of: try store.db.read { try ListStore.visibleItems($0, listID: list) }, library: ArticleLibrary(catalog: []))
            .flatMap(\.entries)
    }
    let shown = try entries()
    #expect(PriceSum(shown, ["milch": milk]) == PriceSum([357, nil]))
    let entry = try #require(shown.first { $0.name == "Milch" })
    try store.check([entry.items[0]])
    #expect(PriceSum(try entries(), ["milch": milk]) == PriceSum([119, nil]))
    try store.check([entry.items[1]])
    #expect(PriceSum(try entries(), ["milch": milk]) == PriceSum([nil]))
}
