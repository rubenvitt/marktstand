import MarktstandCore
import MarktstandStore
import SwiftUI

/// Wählt die Liste aus und hält alles, was über einer einzelnen Liste steht.
struct RootView: View {
    @Bindable var model: AppModel
    @Binding var windowListID: String?
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(SharedState.currentListKey, store: SharedState.defaults) private var currentID = ""
    @State private var lists: [ShoppingList] = []
    /// Letzter Stand der Datenbank. `lists` behält beim Löschen der letzten Liste die alte, bis die neue da ist.
    @State private var overview: ListOverview?
    @State private var showsLists = false
    @State private var columns = NavigationSplitViewVisibility.automatic
    @State private var compactColumn = NavigationSplitViewColumn.detail
    @State private var menuID = UUID()
    @State private var isCreating = false
    @State private var generated: (listID: String, articles: GeneratedArticles)?

    private var current: ShoppingList? { lists.first { $0.id == windowID } ?? lists.first { $0.id == currentID } ?? lists.first }
    /// Nur iPad und Mac kennen mehrere Fenster.
    private var windowID: String? { hasSidebar ? windowListID : nil }

    /// Gilt für dieses Fenster und als zuletzt geöffnete Liste auch für Widgets und Siri.
    private func show(_ id: String) {
        currentID = id
        guard hasSidebar else { return }
        windowListID = id
        compactColumn = .detail
    }

    var body: some View {
        Group {
            #if DEBUG
            if UserDefaults.standard.string(forKey: "gallery") != nil { GalleryView() } else { content }
            #else
            content
            #endif
        }
        .task { await observeLists() }
        .task(id: needsDefaultList) {
            if needsDefaultList { model.perform { try model.store.ensureList(named: "Einkauf") } }
        }
        .onOpenURL { url in
            if let id = SharedState.listID(from: url) { show(id); showsLists = false }
        }
        .onChange(of: model.requestedList, initial: true) { _, id in
            // Mehrere Fenster hören zu, nur das erste folgt.
            guard let id, model.requestedList == id else { return }
            show(id)
            showsLists = false
            model.requestedList = nil
        }
        .onChange(of: currentID) { reloadWidgets() }
        .messageAlert(model, isCovered: showsLists)
    }

    @ViewBuilder private var content: some View {
        if let current, let library {
            Group {
                if hasSidebar {
                    // Auch im schmalsten Fenster dieselbe Hülle, sonst ginge beim Verkleinern die Eingabe verloren.
                    NavigationSplitView(columnVisibility: $columns, preferredCompactColumn: $compactColumn) {
                        ListSidebar(model: model, lists: lists, currentID: current.id, isCreating: $isCreating, select: show)
                            .navigationSplitViewColumnWidth(min: 240, ideal: typeSize.isAccessibilitySize ? 420 : 280, max: typeSize.isAccessibilitySize ? 480 : 340)
                    } detail: {
                        ListScreen(model: model, list: current, library: library, columns: $columns) { showsLists = true }.id(current.id)
                    }
                    .focusedSceneValue(\.windowMenu, WindowMenu(windowID: menuID, lists: lists, select: show) { isCreating = true })
                    // Steht fest, sobald das Fenster eine Liste zeigt. Sonst wechselte es mit der Wahl in einem anderen Fenster.
                    .onChange(of: current.id, initial: true) { _, id in if windowListID == nil { windowListID = id } }
                } else {
                    ListScreen(model: model, list: current, library: library) { showsLists = true }.id(current.id)
                }
            }
            .task(id: current.id) { await observeGenerated(current.id) }
            .sheet(isPresented: $showsLists) {
                ListsSheet(model: model, lists: lists, currentID: current.id, select: show)
            }
        } else {
            ZStack {
                Color(uiColor: .systemBackground).ignoresSafeArea()
                if overview?.lists.isEmpty == true { ProgressView("Deine Listen kommen aus iCloud") }
            }
        }
    }

    private var needsDefaultList: Bool {
        guard let overview, overview.lists.isEmpty else { return false }
        return overview.isFetched || model.canStartWithoutCloud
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
            for try await overview in model.store.overview() {
                self.overview = overview
                let new = overview.lists
                if new.isEmpty { continue }
                // Wer gerade eine Einladung angenommen hat, will diese Liste sehen.
                let joined = new.first { list in list.scope == .shared && !lists.contains { $0.id == list.id } }
                if !lists.isEmpty, let joined { show(joined.id) }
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
