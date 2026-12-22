import Foundation
import MarktstandCore
import MarktstandStore
import SwiftUI
import Testing

@MainActor
struct ListWindowTests {
    private let store: ListStore
    private let model: AppModel
    private let window: ListWindow
    private let undo = UndoManager()
    private let observing: Task<Void, Never>

    init() async throws {
        store = try ListStore()
        model = try AppModel(store: store)
        let list = try store.createList(name: "Test")
        window = ListWindow(model)
        undo.groupsByEvent = false
        window.undoManager = undo
        window.show(list)
        observing = Task { [window] in await window.observe(list.id) }
        try await wait { model.library != nil && window.items != nil }
        window.updateLibrary()
    }

    private func wait(_ isDone: () -> Bool) async throws {
        for _ in 0..<500 where !isDone() { try await Task.sleep(for: .milliseconds(10)) }
        try #require(isDone())
    }

    private func wait(forNames names: Set<String>) async throws {
        try await wait { Set(window.entries.map(\.name)) == names }
    }

    private func step(_ action: () -> Void) {
        undo.beginUndoGrouping()
        action()
        undo.endUndoGrouping()
    }

    @Test func pastedLinesUndoAndRedoAsOne() async throws {
        step { window.add(text: "2 l Milch\nVollkornbrot\n500 g Tomaten") }
        try await wait(forNames: ["Milch", "Vollkornbrot", "Tomaten"])
        undo.undo()
        try await wait(forNames: [])
        undo.redo()
        try await wait(forNames: ["Milch", "Vollkornbrot", "Tomaten"])
        #expect(window.entries.first { $0.name == "Milch" }?.detail == "2 l")
    }

    @Test func checkingMovesTheSelectionOn() async throws {
        step { window.add(text: "Milch\nVollkornbrot\nTomaten") }
        try await wait(forNames: ["Milch", "Vollkornbrot", "Tomaten"])
        let order = window.entries
        window.select(order[0].id)
        step { window.check(window.selected) }
        try await wait { window.entries.count == 2 }
        #expect(window.selection == [order[1].id])
    }

    @Test func deletingSavesTheOpenFormFirst() async throws {
        step { window.add(text: "Milch") }
        try await wait(forNames: ["Milch"])
        let item = window.entries[0].items[0]
        window.openForm = (item.id, {
            var state = item.state
            state.note = "frisch"
            window.update(item, to: state)
        })
        step { window.delete(window.entries) }
        try await wait(forNames: [])
        undo.undo()
        try await wait(forNames: ["Milch"])
        #expect(window.entries[0].items[0].state.note == "frisch")
    }

    @Test func droppingOnAnotherDepartmentCorrectsAndUndoes() async throws {
        step { window.add(text: "Milch") }
        try await wait(forNames: ["Milch"])
        let payload = DropPayload.entries(window.dragged(window.entries[0]))
        step { _ = window.drop([payload], on: .bakery) }
        try await wait { window.entries.first?.department == .bakery }
        #expect(window.entries.count == 1)
        undo.undo()
        try await wait { window.entries.first?.department == .chilled }
    }

    @Test func droppedTextAddsArticles() async throws {
        step { _ = window.drop([.text("Milch\n6 Eier")], on: .bakery) }
        try await wait(forNames: ["Milch", "Eier"])
    }

    @Test func searchHidesAndNeverActsOnHidden() async throws {
        step { window.add(text: "Milch\nVollkornbrot") }
        try await wait(forNames: ["Milch", "Vollkornbrot"])
        window.selectAll()
        window.search = "milch"
        #expect(window.selected.map(\.name) == ["Milch"])
        window.search = ""
        #expect(window.selected.map(\.name) == ["Milch"])
    }

    @Test func copiedTextReadsBack() async throws {
        step { window.add(text: "2 l Milch (laktosefrei)\n6 Eier") }
        try await wait(forNames: ["Milch", "Eier"])
        let text = ListWindow.text(window.entries)
        #expect(Set(text.split(separator: "\n").map(String.init)) == ["2 l Milch (laktosefrei)", "6 Stück Eier"])
        let requests = try #require(window.library).requests(for: text)
        #expect(Set(requests.map(\.name)) == ["Milch", "Eier"])
    }

    @Test func arrowKeysFollowTheTiles() {
        // Zwei Abteilungen: a b c und darunter d e.
        let frames = ["a": CGRect(x: 0, y: 0, width: 90, height: 50), "b": CGRect(x: 100, y: 0, width: 90, height: 50),
                      "c": CGRect(x: 200, y: 0, width: 90, height: 50), "d": CGRect(x: 0, y: 90, width: 90, height: 50),
                      "e": CGRect(x: 100, y: 90, width: 90, height: 50)]
        let order = ["a", "b", "c", "d", "e"]
        #expect(nextTile(from: "c", .right, order: order, frames: frames) == "d")
        #expect(nextTile(from: "a", .left, order: order, frames: frames) == nil)
        #expect(nextTile(from: "b", .down, order: order, frames: frames) == "e")
        #expect(nextTile(from: "c", .down, order: order, frames: frames) == "e")
        #expect(nextTile(from: "d", .up, order: order, frames: frames) == "a")
        #expect(nextTile(from: "e", .down, order: order, frames: frames) == nil)
        #expect(neighbor(of: "e", in: order, remaining: ["a", "b"]) == "b")
        #expect(neighbor(of: "b", in: order, remaining: ["a", "d"]) == "d")
    }

    @Test func inspectorKeepsUnfinishedInputWhenOthersChange() async throws {
        step { window.add(text: "2 l Milch") }
        try await wait(forNames: ["Milch"])
        let library = try #require(window.library)
        let item = window.entries[0].items[0]
        var draft = ItemDraft(item, prices: [:], library: library)
        #expect(!draft.hasChanges)
        draft.note = "frisch"
        var remote = item
        remote.state.quantity = Quantity(3, "l")
        draft.rebase(on: remote, prices: [:], library: library)
        #expect(draft.note == "frisch")
        #expect(draft.edited.quantity == Quantity(3, "l"))
        draft.amount = "1,5"
        #expect(draft.edited.quantity == Quantity(1.5, "l"))
        draft.amount = "viel"
        #expect(draft.edited.quantity == Quantity(3, "l"))
        draft.amount = ""
        #expect(draft.edited.quantity == nil)
    }
}
