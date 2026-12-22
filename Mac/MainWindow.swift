import MarktstandCore
import MarktstandDesign
import MarktstandStore
import SwiftUI

extension FocusedValues {
    /// Vorderstes Fenster, für die Menüs.
    @Entry var listWindow: ListWindow?
    @Entry var listSelection: Binding<String?>?
}

struct MainWindow: View {
    static let id = "list"

    let model: AppModel
    let lists: Lists
    @Binding var listID: String?
    @State private var window: ListWindow
    @SceneStorage("sidebar") private var showsSidebar = true
    @SceneStorage("inspector") private var showsInspector = false
    @FocusState private var focus: ListWindow.Focus?
    @Environment(\.undoManager) private var undoManager
    @Environment(\.appearsActive) private var appearsActive
    @State private var showsRecents = false

    init(model: AppModel, lists: Lists, listID: Binding<String?>) {
        self.model = model
        self.lists = lists
        _listID = listID
        let window = ListWindow(model)
        #if DEBUG
        window.isInspectorShown = UserDefaults.standard.bool(forKey: "inspector")
        #endif
        _window = State(initialValue: window)
    }

    private var list: ShoppingList? { lists.list(listID) }

    var body: some View {
        @Bindable var window = window
        NavigationSplitView(columnVisibility: Binding { showsSidebar ? .all : .detailOnly } set: { showsSidebar = $0 != .detailOnly }) {
            Sidebar(window: window, lists: lists, listID: $listID).navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 320)
        } detail: {
            Group {
                if window.list != nil {
                    ListArea(window: window, focus: $focus)
                        .overlay(alignment: .bottom) { if window.isWritable { entryBar } }
                } else if lists.isWaiting {
                    ProgressView("Deine Listen kommen aus iCloud")
                }
            }
            .frame(minWidth: 420, minHeight: 380)
            .inspector(isPresented: $window.isInspectorShown) {
                ItemInspector(window: window).inspectorColumnWidth(min: 260, ideal: 290, max: 380).toolbar { toolbar }
            }
        }
        .searchable(text: $window.search, placement: .toolbarPrincipal, prompt: "In dieser Liste")
        .searchFocused($focus, equals: .search)
        .navigationTitle(window.list?.state.name ?? "Marktstand")
        .toolbar(removing: .title)
        .focusedSceneValue(\.listWindow, window)
        .focusedSceneValue(\.listSelection, $listID)
        .messageAlert(model, isCovered: !appearsActive)
        .onAppear {
            if showsInspector { window.isInspectorShown = true }
            focus = .list
        }
        .onChange(of: window.isInspectorShown) { showsInspector = window.isInspectorShown }
        .onChange(of: undoManager, initial: true) { window.undoManager = undoManager }
        .onChange(of: list, initial: true) {
            window.show(list)
            if let id = list?.id, listID != id { listID = id }
        }
        .onChange(of: model.library?.version, initial: true) { window.updateLibrary() }
        .task(id: window.list?.id) {
            guard let id = window.list?.id else { return }
            window.updateLibrary()
            await window.observe(id)
        }
        .onChange(of: listID) { if appearsActive { SharedState.defaults.set(listID, forKey: SharedState.currentListKey) } }
        .onChange(of: lists.joined) { if appearsActive, let joined = lists.joined { listID = joined } }
        .onChange(of: window.focusRequest) {
            guard let request = window.focusRequest else { return }
            window.focusRequest = nil
            focus = request
        }
        #if DEBUG
        .modifier(DebugHooks(window: window))
        #endif
    }

    private var entryBar: some View {
        VStack(spacing: 8) {
            if focus == .entry, !window.entry.text.isEmpty, !window.entry.draft.suggestions.isEmpty {
                SuggestionList(window: window)
                    .background(.regularMaterial)
                    .clipShape(.rect(cornerRadius: 20))
                    .shadow(color: .black.opacity(0.2), radius: 18, y: 6)
                    .transition(.opacity)
            }
            HStack(spacing: 8) {
                EntryField(window: window, focus: $focus) { focus = .list }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 13)
                    .contentShape(.rect)
                    .onTapGesture { focus = .entry }
                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
                if window.library?.hasUsage == true {
                    Button("Zuletzt gekauft", systemImage: "clock.arrow.circlepath") { showsRecents = true }
                        .labelStyle(.iconOnly)
                        .font(.system(size: 17, weight: .medium))
                        .buttonStyle(.plain)
                        .frame(width: 47, height: 47)
                        .contentShape(.circle)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .help("Zuletzt gekauft")
                        .popover(isPresented: $showsRecents, arrowEdge: .top) { Recents(window: window) }
                }
            }
        }
        .frame(maxWidth: 580)
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
        .animation(.easeOut(duration: 0.12), value: window.entry.draft.suggestions.isEmpty)
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem {
            Button("Liste teilen", systemImage: "person.2") {
                guard let list = window.list else { return }
                Task { await CloudSharing.share(list, model) }
            }
            .help("Liste teilen")
            .disabled(window.list?.status != .active)
        }
        ToolbarItem {
            Button("Informationen", systemImage: "sidebar.trailing") { window.isInspectorShown.toggle() }
                .help("Artikel bearbeiten")
        }
    }
}

/// Beim Öffnen festgehalten, damit Angeklicktes als Loch stehen bleibt.
private struct Recents: View {
    let window: ListWindow
    @State private var suggestions: [Suggestion] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Zuletzt gekauft").font(.system(size: 21, weight: .bold)).fontWidth(.condensed)
            if suggestions.isEmpty {
                Text("Alles davon steht schon drauf.").foregroundStyle(.secondary)
            } else {
                TileGrid(minimum: 170) { ForEach(suggestions) { RecentTile(window: window, suggestion: $0) } }
            }
        }
        .padding(16)
        .frame(width: 400)
        .department(.bakery)
        .background { Rectangle().fill(Department.bakery.surface).ignoresSafeArea() }
        .onAppear {
            let onList = Set((window.items ?? []).filter(\.state.isOpen).map { articleKey(for: $0.state.name) })
            suggestions = window.library?.recent(limit: 12, excluding: onList) ?? []
        }
    }
}
