import MarktstandCore
import MarktstandStore
import SwiftUI

/// Wählt die Liste aus und hält alles, was über einer einzelnen Liste steht.
struct RootView: View {
    @Bindable var model: AppModel
    @AppStorage(SharedState.currentListKey, store: SharedState.defaults) private var currentID = ""
    @State private var lists: [ShoppingList] = []
    @State private var showsLists = false
    @State private var generated: (listID: String, articles: GeneratedArticles)?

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
        .onOpenURL { url in
            if let id = SharedState.listID(from: url) { model.requestedList = id }
        }
        .onChange(of: model.requestedList, initial: true) { _, id in
            guard let id else { return }
            currentID = id
            showsLists = false
            model.requestedList = nil
        }
        .onChange(of: currentID) { reloadWidgets() }
        .messageAlert(model, isCovered: showsLists)
    }

    @ViewBuilder private var content: some View {
        if let current, let library {
            ListScreen(model: model, list: current, library: library) { showsLists = true }
                .id(current.id)
                .task(id: current.id) { await observeGenerated(current.id) }
                .sheet(isPresented: $showsLists) {
                    ListsSheet(model: model, lists: lists, currentID: current.id) { currentID = $0 }
                }
        } else {
            Color(uiColor: .systemBackground).ignoresSafeArea()
        }
    }

    private var library: ArticleLibrary? {
        var library = model.library
        if let generated, generated.listID == current?.id { library?.generated = generated.articles }
        return library
    }

    private func observeGenerated(_ listID: String) async {
        do {
            for try await results in model.store.smartResults(in: listID) { generated = (listID, GeneratedArticles(results)) }
        } catch {
            model.store.addLog("Bilder und Abteilungen nicht lesbar", error: error)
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

extension View {
    /// Meldungen des Modells. Liegt ein Blatt darüber (`isCovered`), muss es sie selbst zeigen.
    func messageAlert(_ model: AppModel, isCovered: Bool = false) -> some View {
        alert(
            "Hinweis", isPresented: Binding { model.message != nil && !isCovered } set: { if !$0, !isCovered { model.message = nil } }
        ) {} message: { Text(model.message ?? "") }
    }
}
