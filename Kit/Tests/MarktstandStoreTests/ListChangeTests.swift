import Foundation
import MarktstandCore
import Testing
@testable import MarktstandStore

struct ListChangeTests {
    private let store = try! ListStore()
    private let list: String

    init() throws { list = try store.createList(name: "Test").id }

    private func items() throws -> [Item] { try store.db.read { try ListStore.visibleItems($0, listID: list) } }
    private func open() throws -> [String] { try items().filter(\.state.isOpen).map { "\($0.state.name) \($0.detail)" } }
    private func purchases() throws -> Int { try store.db.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM usage")! } }

    private func add(_ name: String, _ quantity: Quantity? = nil) throws -> ListChange {
        try store.recording(in: list) { try store.add([ArticleRequest(name: name, typed: quantity, unit: quantity?.unit)], to: list) }
    }

    @Test func checkUndoRedo() throws {
        _ = try add("Milch")
        let check = try store.recording(in: list) { try store.check(items()) }
        #expect(try open().isEmpty)
        #expect(try purchases() == 1)
        let redo = try store.revert(check)
        #expect(try open().count == 1)
        #expect(try purchases() == 0)
        let undo = try store.revert(redo)
        #expect(try open().isEmpty)
        #expect(try purchases() == 1)
        _ = try store.revert(undo)
        #expect(try open().count == 1)
    }

    @Test func undoingAnAddRestoresTheEarlierQuantity() throws {
        let first = try add("Milch", Quantity(2, "l"))
        let more = try add("Milch", Quantity(1, "l"))
        #expect(try open() == ["Milch 3 l"])
        _ = try store.revert(more)
        #expect(try open() == ["Milch 2 l"])
        let redo = try store.revert(first)
        #expect(try items().isEmpty)
        _ = try store.revert(redo)
        #expect(try open() == ["Milch 2 l"])
    }

    /// Wieder erledigt, aber nicht noch einmal gekauft.
    @Test func undoingARevivedArticleIsNoPurchase() throws {
        _ = try add("Milch")
        try store.check(items())
        let again = try add("Milch", Quantity(3, "l"))
        _ = try store.revert(again)
        #expect(try open().isEmpty)
        let count = try store.db.read { try Int.fetchOne($0, sql: "SELECT count FROM usage")! }
        #expect(count == 1)
    }

    @Test func undoingADepartmentForgetsTheCorrection() throws {
        _ = try add("Milch")
        let item = try items()[0]
        var moved = item.state
        moved.category = .drinks
        let change = try store.recording(in: list) { try store.update(item, to: moved) }
        #expect(try store.corrections() == ["milch": .drinks])
        let redo = try store.revert(change)
        #expect(try store.corrections().isEmpty)
        #expect(try items()[0].state.category == nil)
        _ = try store.revert(redo)
        #expect(try store.corrections() == ["milch": .drinks])
    }

    @Test func laterChangesOfOthersStay() throws {
        _ = try add("Milch", Quantity(2, "l"))
        let item = try items()[0]
        var edited = item.state
        edited.quantity = Quantity(4, "l")
        edited.note = "Bio"
        let change = try store.recording(in: list) { try store.update(item, to: edited) }
        try store.setQuantity(Quantity(6, "l"), itemID: item.id, in: list)
        _ = try store.revert(change)
        #expect(try open() == ["Milch 6 l"])
    }

    @Test func pricesComeBack() throws {
        let price = Price(cents: 119, pack: Quantity(1, "l"), date: Date(timeIntervalSince1970: 1_800_000_000))
        let change = try store.recording(in: list) { try store.setPrice(price, for: "Milch") }
        func count() throws -> Int { try store.db.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM price")! } }
        #expect(try count() == 1)
        let redo = try store.revert(change)
        #expect(try count() == 0)
        _ = try store.revert(redo)
        #expect(try count() == 1)
    }
}
