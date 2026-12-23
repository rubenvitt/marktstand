import CloudKit
import MarktstandCore
import MarktstandDesign
import MarktstandStore
import OSLog
import SwiftUI

/// Eine Liste mit Eingabe und „Zuletzt gekauft“. Die Eingabeleiste bleibt dieselbe, nur der Inhalt darüber wechselt:
/// Sonst verlöre das Feld beim Tippen den Fokus.
struct ListScreen: View {
    let model: AppModel
    let list: ShoppingList
    let library: ArticleLibrary
    var columns: Binding<NavigationSplitViewVisibility> = .constant(.automatic)
    let showLists: () -> Void

    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) var dynamicTypeSize
    @Environment(\.isPlain) var isPlain
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.undoManager) var undoManager
    @ScaledMetric(relativeTo: .title3) var textScale: CGFloat = 1
    @Environment(\.scenePhase) private var scenePhase

    // Ohne `private`, was auch das breite Layout braucht (App/Wide/ListScreen+Wide.swift).
    @State var items: [Item]?
    @State var sections: [ListSection] = []
    @State private var arrangement = Arrangement()

    @State var text = ""
    @State var draft = EntryDraft()
    @State private var typing: OSSignpostIntervalState?
    @State private var adding: OSSignpostIntervalState?
    @FocusState var isTyping: Bool
    /// Beim Öffnen festgehalten, damit Angetipptes als Loch stehen bleibt.
    @State var recents: [Suggestion]?
    @State private var addedID: String?

    @State var undo: Undo?
    @State var editing: ListEntry?
    @State var trip: ShoppingTrip?
    @State private var share: CKShare?
    @State var isPreparingShare = false
    @State private var decidesOnRemoved = false

    @State var plan = MarketPlan()
    @State var headerHeight: CGFloat = 0
    /// Ohne Leisten und Tastatur, nur danach richtet sich `plan`.
    @State var boardSize = CGSize.zero
    /// Was die Tastatur davon frei lässt.
    @State var visibleHeight: CGFloat = 0
    @State var inspectorLink = InspectorLink {}
    @State var menuTarget = ListMenu.Target()

    /// Stufe und Plätze seit dem letzten Öffnen. Hinzufügen, Abhaken und iCloud ändern daran nichts.
    private struct Arrangement {
        var isDense = false
        var wasEmpty = false
        var departments: Set<Department> = []
        var fullRows: Set<String> = []
    }

    private struct SearchInput: Equatable {
        var text: String
        var known: [UUID?]
    }

    /// Auf dem iPhone nie: Es dreht sich nicht.
    var isWide: Bool { hasSidebar && sizeClass != .compact }
    var openCount: Int { sections.reduce(0) { $0 + $1.entries.count } }
    private var headerDepartment: Department { sections.first?.department ?? .produce }

    var body: some View {
        Group {
            if let trip, let items {
                ShoppingScreen(
                    model: model, list: list, library: library, trip: trip, isWide: isWide, items: trip.items(from: items), close: endTrip)
            } else {
                listAndEntry
            }
        }
        .task { await observeItems() }
        // Nicht in `observeItems`: Die Aufgabe behält die `library` vom Start, ohne eigene und erzeugte Abteilungen.
        .onChange(of: items) { old, _ in
            refresh()
            guard old == nil else { return }
            trip = StoredTrip.active(for: list.id)
            arrange()
            startRequestedTrip()
        }
        .onChange(of: library.version) { refresh() }
        .onChange(of: model.requestedTrip) { startRequestedTrip() }
        .onChange(of: scenePhase) { old, new in
            // Nur echte Rückkehr zählt als Öffnen, nicht ein kurzer Blick ins Kontrollzentrum.
            if old == .background || new == .background { if !isTyping, recents == nil { arrange() } }
        }
        .sheet(item: isWide ? .constant(nil) : $editing) { entry in
            ItemEditor(model: model, library: library, entry: entry) { delete($0) }
        }
        .modifier(WideChrome(screen: self))
        .sheet(isPresented: Binding { share != nil } set: { if !$0 { share = nil } }, onDismiss: model.sync) {
            if let share, let cloud = model.cloud {
                SharingView(share: share, container: cloud.transport.container, store: model.store)
            }
        }
    }

    // MARK: - Aufbau

    private var listAndEntry: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    if isWide {
                        wideBoard
                    } else if !text.isEmpty, !draft.suggestions.isEmpty {
                        suggestions
                    } else if let recents {
                        recentScreen(recents)
                    } else if items != nil {
                        if sections.isEmpty { empty } else { bands }
                    }
                }
            }
            .scrollEdgeEffectHidden()
            .safeAreaInset(edge: .bottom, spacing: 0) { bottom }
            .onChange(of: sections) {
                guard let addedID, let entry = sections.lazy.flatMap(\.entries).first(where: { $0.items.contains { $0.id == addedID } })
                else { return }
                self.addedID = nil
                withAnimation(Motion.layout(reduceMotion: reduceMotion)) { proxy.scrollTo(entry.id, anchor: .center) }
            }
        }
        .task(id: SearchInput(text: text, known: library.version)) { await search() }
        .onChange(of: text) {
            if typing == nil, !text.isEmpty { typing = Signposts.poster.beginInterval(Signposts.typing) }
            // Sofort, damit nach dem Hinzufügen kein alter Vorschlag stehen bleibt.
            if text.isEmpty { draft = EntryDraft() }
        }
        .onChange(of: isTyping) { if !isTyping, text.isEmpty, recents == nil { settleFirstArrangement() } }
        .confirmationDialog("Kein Zugriff mehr", isPresented: $decidesOnRemoved, titleVisibility: .visible) {
            Button("Als eigene Liste behalten") {
                model.perform {
                    try model.store.copyAsOwnList(list.id)
                    try model.store.leaveList(list.id)
                }
            }
            Button("Entfernen", role: .destructive) { model.perform { try model.store.leaveList(list.id) } }
        } message: { Text("Eine eigene Kopie enthält auch, was noch nicht abgeglichen war.") }
    }

    private var bottom: some View {
        VStack(spacing: 8) {
            if let undo {
                UndoNotice(undo.message) { revert(undo) }
                .id(undo.id)
                .transition(.opacity)
            }
            if list.isWritable {
                EntryBar(
                    text: $text, focus: $isTyping, onSubmit: submit, onRecent: recentAction, onShop: shopAction, onClose: closeAction)
            }
        }
        .modifier(WideBar(screen: self))
        .animation(.easeInOut(duration: 0.2), value: undo)
        .task(id: undo) {
            guard undo != nil else { return }
            try? await Task.sleep(for: .seconds(voiceOver ? 20 : 5))
            if !Task.isCancelled { undo = nil }
        }
    }

    var isEntering: Bool { isTyping || !text.isEmpty || recents != nil }

    /// Bei großer Schrift liegt die Eingabe hinter dieser Taste, dann braucht es sie auch ohne frühere Käufe.
    private var recentAction: (() -> Void)? {
        guard !isEntering, !sections.isEmpty, library.hasUsage || dynamicTypeSize > .xLarge else { return nil }
        // Im breiten Layout bleibt das Feld immer stehen, „Zuletzt gekauft“ zieht bei großer Schrift in die Symbolleiste.
        if isWide, dynamicTypeSize > .xLarge { return nil }
        return { openRecents() }
    }

    private var shopAction: (() -> Void)? {
        guard !isEntering, !sections.isEmpty else { return nil }
        return { startTrip() }
    }

    private var closeAction: (() -> Void)? {
        guard isEntering else { return nil }
        return { closeEntry() }
    }

    private func header(_ detail: String) -> some View {
        let sum = PriceSum(sections.flatMap(\.entries), model.visiblePrices)
        return ScreenHeader(list.state.name, detail: detail, sum: sum.text.map { sum.isComplete ? "zusammen \($0)" : $0 }) {
            if list.status == .active {
                GlassIconButton("Liste teilen", systemImage: "person.2", action: openSharing).disabled(isPreparingShare)
            }
        }
        .onTitle(showLists)
    }

    // MARK: - Liste

    private var bands: some View {
        ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
            // In groß steht der Preis am Artikel.
            let sum = arrangement.isDense ? PriceSum(section.entries, model.visiblePrices).text : nil
            DepartmentBand(
                section.department, edge: .at(index), title: index == 0 ? nil : section.department.title, sum: sum,
                isLast: index == sections.count - 1
            ) {
                if index == 0 {
                    header(countText(openCount))
                    notices
                    DepartmentLabel(section.department.title, sum: sum).padding(.top, isPlain ? 24 : arrangement.isDense ? 8 : 16)
                }
                ItemGrid {
                    ForEach(Array(section.entries.enumerated()), id: \.element.id) { position, entry in
                        tile(entry, spansRow: position == 0 && spansRow(section, entry))
                            .id(entry.id)
                            .transition(Motion.itemGrowth(reduceMotion: reduceMotion))
                    }
                }
            }
        }
    }

    /// Einzelware behält ihre Reihe, Neues steht darunter. Eine neue Abteilung beginnt mit Einzelware.
    private func spansRow(_ section: ListSection, _ entry: ListEntry) -> Bool {
        arrangement.fullRows.contains(entry.id) || !arrangement.departments.contains(section.department)
    }

    @ViewBuilder private func tile(_ entry: ListEntry, spansRow: Bool) -> some View {
        Group {
            if arrangement.isDense {
                DenseItem(entry.content(prices: model.visiblePrices)) { edit(entry) }
            } else {
                LargeItem(entry.content(prices: model.visiblePrices), spansRow: spansRow) { edit(entry) }
            }
        }
        .accessibilityIdentifier("item")
        .contextMenu {
            if list.isWritable { entryActions(entry) }
        }
        .accessibilityActions {
            if list.isWritable { entryActions(entry) }
        }
    }

    @ViewBuilder func entryActions(_ entry: ListEntry) -> some View {
        Button("Abhaken", systemImage: "checkmark") { check(entry) }
        Button("Löschen", systemImage: "trash", role: .destructive) { delete(entry.items) }
    }

    @ViewBuilder var notices: some View {
        let all = items ?? []
        let blocked = all.filter { $0.isBlocked && $0.state.isOpen }
        let noted = all.filter { $0.notice != nil }
        VStack(alignment: .leading, spacing: 4) {
            if list.status == .removed {
                NoticeLine("Du hast keinen Zugriff mehr auf diese Liste.", actionTitle: "Behalten oder entfernen") { decidesOnRemoved = true }
            } else if list.readOnly {
                NoticeLine("Du kannst diese Liste ansehen, aber nicht ändern.")
            }
            if !blocked.isEmpty {
                NoticeLine("Nicht abgeglichen, nur auf diesem \(Platform.device): \(blocked.map(\.state.name).joined(separator: ", ")).")
            }
            ForEach(noted.prefix(3)) { item in
                NoticeLine("\(item.state.name): \(item.notice?.replacing("\n", with: " ") ?? "")", actionTitle: "Verstanden") {
                    model.perform { try model.store.dismissNotice(itemID: item.id, in: list.id) }
                }
            }
            if noted.count > 3 { NoticeLine("Danach noch \(noted.count - 3) weitere Hinweise.") }
        }
        .padding(.top, blocked.isEmpty && noted.isEmpty && list.isWritable ? 0 : 8)
    }

    // MARK: - Leer und „Zuletzt gekauft“

    @ViewBuilder private var empty: some View {
        let recent = list.isWritable ? library.recent(limit: 8, excluding: []) : []
        DepartmentBand(.produce, edge: .flat, isLast: !list.isWritable || isPlain && recent.isEmpty) {
            header(countText(0))
            notices
            if list.isWritable {
                EmptyListPrompt(isFirstLaunch: recent.isEmpty)
                    .padding(.top, 34)
                    .padding(.bottom, recent.isEmpty ? 74 : 22)
            }
        }
        if list.isWritable {
            if recent.isEmpty, isPlain {
                EmptyView()
            } else if recent.isEmpty {
                ForEach(Array([Department.bakery, .chilled, .pantry, .drugstore].enumerated()), id: \.element) {
                    DepartmentBand($1, edge: .at($0 + 1), isLast: $0 == 3) { Color.clear.frame(height: 70) }
                }
            } else {
                let groups = grouped(recent)
                DepartmentBand(groups[0].department, edge: .rising, title: "Zuletzt gekauft") {}
                recentBands(groups, startIndex: 2) { suggestion in
                    recents = recent
                    toggleRecent(suggestion)
                }
            }
        }
    }

    @ViewBuilder func recentScreen(_ recents: [Suggestion]) -> some View {
        let groups = grouped(recents)
        let hasTapped = recents.contains { openEntry(named: $0.request.name) != nil }
        let first = groups.first
        DepartmentBand(first?.department ?? .produce, edge: .flat, isLast: groups.count < 2) {
            ScreenHeader(
                "Zuletzt gekauft",
                detail: recents.isEmpty ? "Hier steht bald, was du oft kaufst"
                    : hasTapped ? "Drauf, jetzt \(countText(openCount))" : "Antippen, steht drauf")
            if let first {
                ItemGrid { ForEach(first.suggestions) { recentItem($0, action: toggleRecent) } }.padding(.top, 8)
            }
        }
        recentBands(Array(groups.dropFirst()), startIndex: 1, action: toggleRecent)
    }

    private typealias RecentGroup = (department: Department, suggestions: [Suggestion])

    private func grouped(_ recents: [Suggestion]) -> [RecentGroup] {
        library.departments.all.compactMap { department in
            let matching = recents.filter { $0.department == department }
            return matching.isEmpty ? nil : (department, matching)
        }
    }

    /// Zwei benachbarte Einzelwaren teilen sich eine Reihe.
    private func recentRows(_ groups: [RecentGroup]) -> [[RecentGroup]] {
        groups.reduce(into: []) { rows, group in
            if group.suggestions.count == 1, let last = rows.last, last.count == 1, last[0].suggestions.count == 1 {
                rows[rows.count - 1].append(group)
            } else {
                rows.append([group])
            }
        }
    }

    private func recentBands(_ groups: [RecentGroup], startIndex: Int, action: @escaping (Suggestion) -> Void) -> some View {
        let rows = recentRows(groups)
        return ForEach(Array(rows.enumerated()), id: \.element.first?.department) { index, row in
            let edge = BandEdge.at(index + startIndex)
            let isLast = index == rows.count - 1
            if row.count == 2 {
                DepartmentPairBand(row[0].department, row[1].department, edge: edge, isLast: isLast) {
                    recentItem(row[0].suggestions[0], action: action)
                } trailing: {
                    recentItem(row[1].suggestions[0], action: action)
                }
            } else {
                DepartmentBand(row[0].department, edge: edge, isLast: isLast) {
                    ItemGrid { ForEach(row[0].suggestions) { recentItem($0, action: action) } }.padding(.top, 8)
                }
            }
        }
    }

    private func recentItem(_ suggestion: Suggestion, action: @escaping (Suggestion) -> Void) -> some View {
        let request = suggestion.request
        return DenseItem(ItemContent(
            id: suggestion.id, name: request.name, quantity: request.initial?.text ?? "",
            artwork: .of(library.artwork(for: request.name)),
            state: openEntry(named: request.name) == nil ? .available : .added)) { action(suggestion) }
            .accessibilityIdentifier("recent")
    }

    private func toggleRecent(_ suggestion: Suggestion) {
        model.perform {
            if let entry = openEntry(named: suggestion.request.name) {
                try model.store.delete(entry.items)
            } else {
                try model.store.add([suggestion.request], to: list.id)
            }
        }
    }

    func openRecents() {
        recents = library.recent(limit: 16, excluding: Set(sections.flatMap(\.entries).map { articleKey(for: $0.name) }))
        if recents?.isEmpty == true { isTyping = true }
    }

    // MARK: - Eingabe

    var suggestions: some View {
        SuggestionBoard(
            draft.suggestions.map(content),
            ownTitle: draft.requests.count > 1 ? "Alle \(draft.requests.count) hinzufügen"
                : (draft.literal ?? (draft.offersOwn ? draft.requests.last : nil)).map { "„\($0.name)“ hinzufügen" },
            ownDepartment: (draft.requests.count > 1 ? draft.requests.last : draft.literal ?? draft.requests.last)
                .map { library.department(for: $0.name) } ?? .other,
            isFlat: hasFlatSuggestions,
            choose: { chosen in
                guard let suggestion = draft.suggestions.first(where: { $0.id == chosen.id }) else { return }
                add(draft.requests(choosing: suggestion))
            },
            addOwn: {
                // Mehrere auf einmal werden verbessert, ein einzelner Artikel kommt auf Wunsch wie getippt.
                if draft.requests.count == 1, let literal = draft.literal { add([literal]) } else { submit() }
            })
    }

    private func content(_ suggestion: Suggestion) -> SuggestionContent {
        let request = suggestion.request
        var content = SuggestionContent(
            id: suggestion.id, name: request.name, department: suggestion.department,
            artwork: .of(library.artwork(for: request.name)))
        if let entry = openEntry(named: request.name) {
            let existing = entry.items[0].state.quantity
            content.status = entry.items.count > 1 ? "Steht mit \(entry.detail) drauf"
                : existing.map { "\($0.text) \($0.amount == 1 ? "steht" : "stehen") schon drauf" } ?? "Steht schon drauf"
            content.amount = request.increment(on: existing).text
            content.result = request.total(on: existing).map { "macht \($0.text)" }
        } else {
            content.amount = request.initial?.text
        }
        return content
    }

    private func openEntry(named name: String) -> ListEntry? {
        let key = articleKey(for: name)
        return sections.lazy.flatMap(\.entries).first { articleKey(for: $0.name) == key }
    }

    private func search() async {
        guard !text.isEmpty else { return endTyping() }
        let (text, library) = (text, library)
        let result = await Task.detached(priority: .userInitiated) {
            Signposts.poster.withIntervalSignpost(Signposts.search) { library.draft(for: text) }
        }.value
        // Inzwischen weitergetippt: Das neuere Ergebnis kommt.
        guard !Task.isCancelled else { return }
        draft = result
        endTyping()
    }

    private func endTyping() {
        if let typing { Signposts.poster.endInterval(Signposts.typing, typing) }
        typing = nil
    }

    private func submit() {
        // iOS nimmt dem Feld beim Bestätigen den Fokus.
        isTyping = true
        // Nicht `draft`: Die Suche hinkt womöglich hinterher.
        add(library.requests(for: text))
    }

    func add(_ requests: [ArticleRequest]) {
        guard !requests.isEmpty else { return }
        adding = Signposts.poster.beginInterval(Signposts.adding)
        model.perform {
            addedID = try model.store.add(requests, to: list.id).last
            // Erst nach dem Speichern leeren, sonst ginge die Eingabe bei einem Fehler verloren.
            text = ""
        }
        AccessibilityNotification.Announcement("\(requests.map(\.name).formatted(.list(type: .and))) drauf").post()
    }

    func closeEntry() {
        text = ""
        isTyping = false
        recents = nil
        settleFirstArrangement()
        if isWide { rebuildPlan() }
    }

    // MARK: - Stand

    private func observeItems() async {
        do {
            for try await new in model.store.items(in: list.id) {
                items = new
            }
        } catch {
            model.store.addLog("Artikel nicht lesbar", error: error)
            model.message = "Diese Liste lässt sich gerade nicht lesen. Starte die App neu."
        }
    }

    private func refresh() {
        let new = MarktstandStore.sections(of: (items ?? []).filter(\.state.isOpen), library: library)
        guard new != sections else { return }
        withAnimation(sections.isEmpty ? nil : Motion.layout(reduceMotion: reduceMotion)) { sections = new }
        if let adding { Signposts.poster.endInterval(Signposts.adding, adding) }
        adding = nil
    }

    /// Entscheidet beim Öffnen über die Stufe und merkt sich Einzelwaren.
    private func arrange() {
        let key = "dense-\(list.id)"
        let isDense = isDense(openCount: openCount, before: UserDefaults.standard.bool(forKey: key))
        UserDefaults.standard.set(isDense, forKey: key)
        arrangement = Arrangement(
            isDense: isDense, wasEmpty: sections.isEmpty, departments: Set(sections.map(\.department)),
            fullRows: Set(sections.filter { $0.entries.count == 1 }.map { $0.entries[0].id }))
        if isWide { rebuildPlan() }
    }

    /// Einzige Ausnahme von `arrange` beim Öffnen: Eine leere Liste kennt ihre Stufe erst, wenn die Eingabe schließt.
    private func settleFirstArrangement() {
        guard arrangement.wasEmpty, !sections.isEmpty else { return }
        withAnimation(Motion.layout(reduceMotion: reduceMotion)) { arrange() }
    }

    // MARK: - Handlungen

    func act(_ message: String, on items: [Item], from department: Department? = nil, _ action: () throws -> Void) {
        model.perform {
            try action()
            let new = Undo(message: message, items: items, department: department)
            undo = new
            registerUndo(new)
        }
    }

    func delete(_ items: [Item]) {
        guard let first = items.first else { return }
        inspectorLink.commit()
        act("\(first.state.name) von der Liste genommen", on: items) { try model.store.delete(items) }
    }

    func edit(_ entry: ListEntry) {
        if list.isWritable { editing = entry } else { model.message = "Diese Liste ist schreibgeschützt." }
    }

    func openSharing() {
        isPreparingShare = true
        Task {
            share = await model.share(for: list)
            isPreparingShare = false
        }
    }

    func startTrip() {
        undo = nil
        // Wer kurz auf die Liste schaut und weiter einkauft, behält seine Löcher.
        var new = StoredTrip.load(for: list.id).flatMap { $0.isRecent ? $0 : nil }
            ?? ShoppingTrip(listID: list.id, items: items ?? [], isDense: arrangement.isDense)
        new.isActive = true
        new.isDense = arrangement.isDense
        StoredTrip.save(new)
        withAnimation(.easeInOut(duration: 0.2)) { trip = new }
    }

    /// „Einkauf starten“ über Siri. Vor dem Laden der Artikel gälten alte Haken als Teil dieses Einkaufs.
    private func startRequestedTrip() {
        guard model.requestedTrip == list.id, items != nil else { return }
        model.requestedTrip = nil
        editing = nil
        guard trip == nil, !sections.isEmpty else { return }
        closeEntry()
        startTrip()
    }

    func endTrip() {
        if var ended = trip {
            ended.isActive = false
            StoredTrip.save(sections.isEmpty ? nil : ended, for: list.id)
        }
        arrange()
        withAnimation(.easeInOut(duration: 0.2)) { trip = nil }
    }
}

struct Undo: Equatable {
    let id = UUID()
    let message: String
    let items: [Item]
    /// Nach dem Umsortieren die vorherige Abteilung.
    var department: Department?
}
