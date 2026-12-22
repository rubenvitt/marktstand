import MarktstandStore
import SwiftUI

/// Wählt die Liste aus und hält alles, was über einer einzelnen Liste steht.
struct RootView: View {
    @Bindable var model: AppModel
    @AppStorage("currentList") private var currentID = ""
    @State private var lists: [ShoppingList] = []
    @State private var showsLists = false

    private var current: ShoppingList? { lists.first { $0.id == currentID } ?? lists.first }

    var body: some View {
        Group {
            #if DEBUG
            if UserDefaults.standard.string(forKey: "gallery") != nil { GalleryView() } else { content }
            #else
            content
            #endif
        }
        .task { await observeLists() }
        .alert("Hinweis", isPresented: Binding { model.message != nil } set: { if !$0 { model.message = nil } }) {
        } message: { Text(model.message ?? "") }
    }

    @ViewBuilder private var content: some View {
        if let current, let library = model.library {
            ListScreen(model: model, list: current, library: library) { showsLists = true }
                .id(current.id)
                .sheet(isPresented: $showsLists) {
                    ListsSheet(model: model, lists: lists, currentID: current.id) { currentID = $0 }
                }
        } else {
            Color(uiColor: .systemBackground).ignoresSafeArea()
        }
    }

    private func observeLists() async {
        do {
            for try await new in model.store.lists() {
                if new.isEmpty {
                    model.perform { try model.store.ensureList(named: "Einkauf") }
                    continue
                }
                // Wer gerade eine Einladung angenommen hat, will diese Liste sehen.
                let joined = new.first { list in list.scope == .shared && !lists.contains { $0.id == list.id } }
                if !lists.isEmpty, let joined { currentID = joined.id }
                lists = new
            }
        } catch {
            model.store.addLog("Listen nicht lesbar", error: error)
            model.message = "Deine Listen lassen sich gerade nicht lesen. Starte die App neu."
        }
    }
}
