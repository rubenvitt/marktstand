import MarktstandCore
import Testing
@testable import MarktstandStore

struct ShoppingProgressTests {
    private let library = ArticleLibrary(catalog: [])
    private let store: ListStore
    private let listID: String

    init() throws {
        store = try ListStore()
        listID = try store.createList(name: "Einkauf").id
        for (name, department) in [("A", Department.produce), ("B", .produce), ("C", .chilled), ("D", .chilled)] {
            let item = try store.addItem(name, to: listID)
            var state = item.state
            state.category = department
            try store.update(item, to: state)
        }
    }

    private var items: [Item] { get throws { try store.db.read { try ListStore.visibleItems($0, listID: listID) } } }
    private func item(_ name: String) throws -> Item { try #require(try items.first { $0.state.name == name }) }

    private func progress(_ trip: ShoppingTrip?, settled: Set<String> = [], after: Department? = nil) throws -> ShoppingProgress {
        ShoppingProgress(items: try items, trip: trip, settled: settled, after: after, library: library)
    }

    @Test func earlierChecksDoNotCount() throws {
        try store.check([item("A")])
        #expect(try progress(nil).total == 3)
        let trip = ShoppingTrip(listID: listID, items: try items, isDense: true)
        try store.check([item("C")])
        let now = try progress(trip)
        #expect(try now.total == 3 && now.checked == [item("C").id])
    }

    @Test func checkedMovesDownOnlyOnceSettled() throws {
        let trip = ShoppingTrip(listID: listID, items: try items, isDense: true)
        let first = try item("A")
        try store.check([first])
        let before = try progress(trip, after: .produce)
        #expect(before.open.flatMap(\.entries).map(\.name) == ["A", "B", "C", "D"])
        #expect(before.inCart.isEmpty && before.current == first.id)
        let after = try progress(trip, settled: before.checked, after: .produce)
        #expect(after.open.flatMap(\.entries).map(\.name) == ["B", "C", "D"])
        #expect(after.inCart.map(\.name) == ["A"])
        #expect(try after.current == item("B").id && after.total == 4)
        // Zurückgelegt steht es sofort wieder oben, auch wenn `settled` noch hinterherhinkt.
        try store.takeBack([first])
        #expect(try progress(trip, settled: before.checked).inCart.isEmpty)
    }

    @Test func staysInDepartmentThenFollowsTheStore() throws {
        let trip = ShoppingTrip(listID: listID, items: try items, isDense: true)
        try store.check([item("C")])
        var settled = try progress(trip).checked
        #expect(try progress(trip, settled: settled, after: .chilled).current == item("D").id)
        try store.check([item("D")])
        settled = try progress(trip).checked
        let now = try progress(trip, settled: settled, after: .chilled)
        #expect(try now.current == item("A").id)
        #expect(now.open.map(\.department) == [.produce])
    }

    @Test func finishedTripIsNotAnEmptyList() throws {
        let trip = ShoppingTrip(listID: listID, items: try items, isDense: true)
        try store.check(items)
        let now = try progress(trip, settled: progress(trip).checked)
        #expect(now.open.isEmpty && now.current == nil && now.inCart.count == 4 && now.total == 4)
    }
}
