import MarktstandCore
import MarktstandDesign
import MarktstandStore
import SwiftUI

/// Die Liste zum Abhaken. Oben steht immer groß, was als Nächstes kommt, Erledigtes sammelt sich ganz unten.
struct WatchListView: View {
    let model: WatchModel
    let list: ShoppingList
    let baseLibrary: ArticleLibrary

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @Environment(\.scenePhase) private var scenePhase

    @State private var items: [Item]?
    @State private var generated: GeneratedArticles?
    /// Beginnt mit dem ersten eigenen Haken, sonst zählte früher Erledigtes mit, das erst der Abgleich bringt.
    @State private var trip: ShoppingTrip?
    /// Folgt den Haken 0,8 s nach dem letzten Tipp. Bis dahin bleibt alles an seinem Platz.
    @State private var settled: Set<String> = []
    @State private var lastDepartment: Department?
    @State private var tappedDepartment: Department?
    @State private var decidesOnRemoved = false
    @State private var undo: Undo?
    @State private var added: String?
    @State private var finished = 0
    @State private var showsLists = false

    private static let doneID = "done"

    private struct Undo: Equatable {
        let id = UUID()
        let name: String
        let items: [Item]
    }

    var body: some View {
        content
            // Die Uhr ist immer dunkel. Im Always-On passen die dunklen Flächen des Entwurfs, sonst die hellen.
            .environment(\.colorScheme, isLuminanceReduced ? .dark : .light)
            .sensoryFeedback(Haptics.departmentDone, trigger: finished)
            .sheet(isPresented: $showsLists) { NavigationStack { WatchListPicker(model: model) } }
            .confirmationDialog("Kein Zugriff mehr", isPresented: $decidesOnRemoved, titleVisibility: .visible) {
                Button("Als eigene Liste behalten") {
                    model.perform {
                        try model.store.copyAsOwnList(list.id)
                        try model.store.leaveList(list.id)
                    }
                }
                Button("Entfernen", role: .destructive) { model.perform { try model.store.leaveList(list.id) } }
            } message: { Text("Eine eigene Kopie enthält auch, was nur auf dieser Uhr steht.") }
            .task { await observeItems() }
            .task { await observeGenerated() }
            .onChange(of: scenePhase) { if scenePhase == .background { closeTrip() } }
    }

    // MARK: - Aufbau

    @ViewBuilder private var content: some View {
        if let items {
            var library = baseLibrary
            let _ = library.generated = generated
            let progress = ShoppingProgress(items: items, trip: trip, settled: settled, after: lastDepartment, library: library)
            let open = progress.open
            let checked = progress.checked
            let current = progress.current
            let barDepartment = open.first { $0.entries.contains { $0.id == current } }?.department ?? .produce
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        if open.isEmpty {
                            DepartmentBand(.produce, edge: .flat, isLast: progress.inCart.isEmpty) {
                                header
                                done(isEmpty: progress.total == 0).id(Self.doneID)
                            }
                        }
                        ForEach(Array(open.enumerated()), id: \.element.id) { index, section in
                            band(section, index: index, isLast: index == open.count - 1 && progress.inCart.isEmpty, current: current)
                        }
                        if !progress.inCart.isEmpty { cart(progress.inCart, edge: .at(max(open.count, 1))) }
                    }
                }
                // Der Randeffekt des Systems dunkelt helle Flächen ab. Der eigene Streifen hält Uhrzeit und Fortschritt lesbar.
                .scrollEdgeEffectHidden()
                .safeAreaInset(edge: .top, spacing: 0) {
                    Color.clear.frame(height: 0).background(barDepartment.surface, ignoresSafeAreaEdges: [.top, .horizontal])
                }
                .ignoresSafeArea(edges: .horizontal)
                .task(id: checked) {
                    guard checked != settled else { return }
                    try? await Task.sleep(for: Motion.settleDelay)
                    guard !Task.isCancelled else { return }
                    withAnimation(Motion.layout(reduceMotion: reduceMotion || isLuminanceReduced)) {
                        settled = checked
                        lastDepartment = tappedDepartment
                    }
                }
                .onChange(of: settled) { old, new in
                    // Nur nach einem Haken: Wer etwas zurücklegt, bleibt, wo er ist.
                    if new.count > old.count { scroll(proxy, to: current) }
                }
                .onChange(of: isLuminanceReduced) { if isLuminanceReduced { scroll(proxy, to: current) } }
            }
            .overlay(alignment: .bottom) { addedNotice }
            .navigationTitle { Text("\(checked.count) von \(progress.total)").foregroundStyle(barDepartment.ink) }
            .toolbarColorScheme(isLuminanceReduced ? .dark : .light, for: .navigationBar)
            .toolbar { ToolbarItem(placement: .topBarLeading) { leadingButton } }
        } else {
            ProgressView()
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, to id: String?) {
        // Erst im nächsten Durchlauf: `scrollTo` rechnet sonst noch mit der alten Anordnung.
        DispatchQueue.main.async {
            withAnimation(Motion.layout(reduceMotion: reduceMotion || isLuminanceReduced)) { proxy.scrollTo(id ?? Self.doneID, anchor: .top) }
        }
    }

    /// „Rückgängig“ steht oben statt unten: Dort läge es genau unter dem Daumen, der schnell weiter abhakt.
    @ViewBuilder private var leadingButton: some View {
        if let undo {
            Button("\(undo.name) zurücklegen", systemImage: "arrow.uturn.backward") {
                model.perform { try model.store.takeBack(undo.items) }
                self.undo = nil
            }
            .accessibilityIdentifier("undo")
            .task(id: undo.id) {
                try? await Task.sleep(for: .seconds(voiceOver ? 20 : 5))
                if !Task.isCancelled { self.undo = nil }
            }
        } else if list.isWritable {
            TextFieldLink(prompt: Text("Was brauchen wir?")) {
                Label("Hinzufügen", systemImage: "plus")
            } onSubmit: { add($0) }
        }
    }

    @ViewBuilder private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            if model.lists.count > 1 {
                Button { showsLists = true } label: {
                    HStack(spacing: 4) {
                        Text(list.state.name)
                        Image(systemName: "chevron.down").font(.footnote.bold())
                    }
                    .typeRole(.quantity, weight: .semibold)
                    .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Liste wechseln")
                .accessibilityIdentifier("lists")
            }
            if list.status == .removed {
                notice("Du hast keinen Zugriff mehr auf diese Liste.", action: "Behalten oder entfernen") { decidesOnRemoved = true }
            } else if list.readOnly {
                Text("Du kannst diese Liste ansehen, aber nicht ändern.").typeRole(.quantityDense)
            }
            let blocked = (items ?? []).filter { $0.isBlocked && $0.state.isOpen }
            if !blocked.isEmpty {
                Text("Nur auf dieser Uhr: \(blocked.map(\.state.name).joined(separator: ", ")).").typeRole(.quantityDense)
            }
            // Beim Abgleich entstandene Hinweise kennt nur das Gerät, das zusammengeführt hat.
            if let noted = items?.first(where: { $0.notice != nil }) {
                notice("\(noted.state.name): \(noted.notice?.replacing("\n", with: " ") ?? "")", action: "Verstanden") {
                    try model.store.dismissNotice(itemID: noted.id, in: list.id)
                }
            }
        }
        .padding(.horizontal, WatchMetrics.margin)
    }

    private func notice(_ text: String, action: String, _ perform: @escaping () throws -> Void) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(text).typeRole(.quantityDense)
            Button { model.perform(perform) } label: {
                Text(action).underline().typeRole(.quantity, weight: .bold)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    private func done(isEmpty: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ItemImage(.placeholder, size: 56)
            Text(isEmpty ? "Nichts zu holen" : "Alles im Korb").typeRole(.name)
            if list.isWritable { Text("Mit ＋ kommt etwas dazu.").typeRole(.quantityDense) }
        }
        .padding(.horizontal, WatchMetrics.margin)
        .padding(.bottom, 20)
    }

    private func band(_ section: ListSection, index: Int, isLast: Bool, current: String?) -> some View {
        DepartmentBand(section.department, edge: .at(index), isLast: isLast) {
            if index == 0 { header }
            label(section.department.title, isFirst: index == 0)
            ForEach(section.entries) { entry in
                let content = entry.content(entry.isOpen ? .open : .inCart)
                Group {
                    if entry.id == current {
                        WatchCurrentItem(content, isDimmed: isLuminanceReduced) { toggle(entry, in: section) }
                            .accessibilityIdentifier("current")
                    } else {
                        WatchItemRow(content) { toggle(entry, in: section) }
                            .accessibilityIdentifier("item")
                    }
                }
                .id(entry.id)
                .transition(.opacity)
            }
        }
    }

    private func cart(_ entries: [ListEntry], edge: BandEdge) -> some View {
        DepartmentBand(.other, edge: edge, isLast: true) {
            label("Im Korb", isFirst: false)
            ForEach(entries) { entry in
                WatchItemRow(entry.content(.inCart)) { model.perform { try model.store.takeBack(entry.items) } }
                    .accessibilityIdentifier("in-cart")
            }
        }
    }

    private func label(_ title: String, isFirst: Bool) -> some View {
        Text(title)
            .typeRole(.section)
            .padding(.horizontal, WatchMetrics.margin)
            .padding(.top, isFirst ? 0 : 19)
            .accessibilityAddTraits(.isHeader)
    }

    /// Bestätigt, was das Diktat verstanden hat. Nimmt keine Tipps an.
    @ViewBuilder private var addedNotice: some View {
        if let added {
            Text(added)
                .typeRole(.quantity, weight: .semibold)
                .lineLimit(2)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .foregroundStyle(AdaptiveColor.onControl)
                .background(AdaptiveColor.control, in: .rect(cornerRadius: 18))
                .allowsHitTesting(false)
                .transition(.opacity)
                .task(id: added) {
                    try? await Task.sleep(for: .seconds(3))
                    if !Task.isCancelled { withAnimation { self.added = nil } }
                }
        }
    }

    // MARK: - Stand

    private func observeItems() async {
        do {
            for try await new in model.store.items(in: list.id) {
                if items == nil {
                    trip = StoredTrip.load(for: list.id).flatMap { $0.isRecent ? $0 : nil }
                    // Schon Erledigtes steht gleich unten, statt nach dem Öffnen dorthin zu wandern.
                    settled = ShoppingProgress(items: new, trip: trip, settled: [], after: nil, library: baseLibrary).checked
                }
                items = new
            }
        } catch {
            model.store.addLog("Artikel nicht lesbar", error: error)
            model.message = "Diese Liste lässt sich gerade nicht lesen. Starte die App neu."
        }
    }

    private func observeGenerated() async {
        do {
            for try await results in model.store.smartResults(in: list.id) { generated = GeneratedArticles(results) }
        } catch { model.store.addLog("Bilder und Abteilungen nicht lesbar", error: error) }
    }

    /// Ein fertiger oder alter Einkauf ist beim nächsten Öffnen vorbei.
    private func closeTrip() {
        guard let trip, !trip.isRecent || items?.contains(where: \.state.isOpen) != true else { return }
        self.trip = nil
        StoredTrip.save(nil, for: list.id)
    }

    // MARK: - Handlungen

    private func toggle(_ entry: ListEntry, in section: ListSection) {
        guard entry.isOpen else {
            model.perform { try model.store.takeBack(entry.items) }
            undo = nil
            return
        }
        model.perform {
            let current = trip ?? ShoppingTrip(listID: list.id, items: items ?? [], isDense: true)
            try model.store.check(entry.items)
            if trip == nil {
                trip = current
                StoredTrip.save(current)
            }
            tappedDepartment = section.department
            undo = Undo(name: entry.name, items: entry.items)
            if section.entries.allSatisfy({ !$0.isOpen || $0.id == entry.id }) { finished += 1 }
        }
    }

    private func add(_ text: String) {
        let requests = baseLibrary.requests(for: text)
        guard !requests.isEmpty else { return }
        model.perform {
            try model.store.add(requests, to: list.id)
            withAnimation { added = "\(requests.map(\.name).formatted(.list(type: .and))) drauf" }
        }
    }
}
