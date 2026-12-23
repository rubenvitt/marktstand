import MarktstandCore
import MarktstandDesign
import MarktstandStore
import SwiftUI

/// Die Liste im breiten Fenster: der ganze Marktstand, darüber schwebend Eingabe und Vorschläge.
/// Zustand und Handlungen teilt sie mit der schmalen Ansicht, deshalb übersteht die Eingabe jede Fenstergröße.
extension ListScreen {
    private var stands: [MarketStand<ListEntry>] {
        sections.map { MarketStand($0.department, sum: PriceSum($0.entries, model.visiblePrices).text, items: $0.entries) }
    }

    /// Platz der schwebenden Leiste samt Abstand.
    private var barSpace: CGFloat { list.isWritable ? (dynamicTypeSize.isAccessibilitySize ? 100 : 80) : 0 }

    // MARK: - Marktstand

    @ViewBuilder var wideBoard: some View {
        if items != nil {
            VStack(spacing: 0) {
                let department = plan.rows.first?.first?.department ?? .produce
                wideHeader
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { headerHeight = $0 }
                    // Reicht bis unter Seitenleiste und Inspector.
                    .background { Rectangle().fill(department.surface).padding(EdgeInsets(top: -1000, leading: -1000, bottom: 0, trailing: -1000)) }
                    .department(department)
                    .zIndex(1)
                if sections.isEmpty { wideEmpty } else { wideMarket }
            }
            // Der Marktstand hat eine feste Breite. Ohne `minWidth` hielte er das Fenster offen, wenn der Inspector Platz braucht.
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .onChange(of: PlanInput(size: boardSize, header: headerHeight, textScale: textScale, isLarge: dynamicTypeSize.isAccessibilitySize, isPlain: isPlain), initial: true) {
                rebuildPlan()
            }
            .onChange(of: sections) {
                // Abgehaktes räumt keinen Stand ab, nur Neues baut um.
                if !Set(sections.map(\.department)).isSubset(of: plan.rows.flatMap { $0.map(\.department) }) { rebuildPlan() }
                if let editing, !sections.contains(where: { $0.entries.contains { $0.id == editing.id } }) { self.editing = nil }
            }
        }
    }

    struct PlanInput: Equatable {
        var size: CGSize
        var header: CGFloat
        var textScale: CGFloat
        var isLarge: Bool
        var isPlain: Bool
    }

    func rebuildPlan() {
        guard boardSize.width > 0 else { return }
        let new = MarketPlan(
            sections.map { ($0.department, $0.entries.count) },
            in: CGSize(width: boardSize.width, height: boardSize.height - headerHeight - barSpace),
            textScale: textScale, isPlain: isPlain, isAccessibilitySize: dynamicTypeSize.isAccessibilitySize)
        guard new != plan else { return }
        withAnimation(plan.rows.isEmpty ? nil : Motion.layout(reduceMotion: reduceMotion)) { plan = new }
    }

    private var wideHeader: some View {
        let sum = PriceSum(sections.flatMap(\.entries), model.visiblePrices)
        return VStack(alignment: .leading, spacing: 0) {
            ScreenHeader(list.state.name, detail: countText(openCount), sum: sum.text.map { sum.isComplete ? "zusammen \($0)" : $0 }, isInline: true)
            notices
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var wideMarket: some View {
        let matches = searchMatches
        return MarketBoard(stands, plan: plan, width: boardSize.width) { department in
            StandDropTarget(department: department, isEnabled: list.isWritable, drop: drop)
        } tile: { entry in
            MarketTile(
                entry.content(prices: model.visiblePrices), plan: plan, isSelected: editing?.id == entry.id,
                check: list.isWritable ? { check(entry) } : nil
            ) {
                if editing?.id == entry.id { editing = nil } else { select(entry) }
            }
            .opacity(matches?.contains(entry.id) == false ? 0.35 : 1)
            .accessibilityIdentifier("item")
            .accessibilityAddTraits(editing?.id == entry.id ? .isSelected : [])
            .contextMenu { if list.isWritable { wideActions(entry) } }
            .accessibilityActions { if list.isWritable { entryActions(entry) } }
            .modifier(Draggable(entry: list.isWritable ? entry : nil))
            .id(entry.id)
            .transition(Motion.itemGrowth(reduceMotion: reduceMotion))
        }
    }

    private struct Draggable: ViewModifier {
        let entry: ListEntry?

        func body(content: Content) -> some View {
            if let entry {
                content.draggable(MarketDrop(entry)) { ItemImage(.of(entry.artwork), size: 96) }
            } else {
                content
            }
        }
    }

    @ViewBuilder private func wideActions(_ entry: ListEntry) -> some View {
        Button("Bearbeiten", systemImage: "slider.horizontal.3") { select(entry) }
        Menu("Abteilung", systemImage: "arrow.left.arrow.right") {
            ForEach(library.departments.all, id: \.self) { department in
                Button(department.title) { move(entry, to: department) }.disabled(department == entry.department)
            }
        }
        entryActions(entry)
    }

    /// Während des Tippens tritt zurück, was nicht passt. `nil`, wenn nichts zu suchen ist.
    private var searchMatches: Set<String>? {
        let key = articleKey(for: text)
        guard !key.isEmpty else { return nil }
        let matches = sections.flatMap(\.entries).filter { articleKey(for: $0.name).contains(key) }
        return matches.isEmpty ? nil : Set(matches.map(\.id))
    }

    private var wideEmpty: some View {
        let recent = list.isWritable ? library.recent(limit: 8, excluding: []) : []
        return VStack(spacing: 0) {
            DepartmentBand(.produce, edge: .flat, isLast: true) {
                if list.isWritable {
                    EmptyListPrompt(isFirstLaunch: true)
                        .frame(width: min(boardSize.width, 460))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 24)
                    if !recent.isEmpty {
                        Button("Zuletzt gekauft", systemImage: "clock", action: openRecents)
                            .typeRole(.quantity, weight: .bold)
                            .buttonStyle(.plain)
                            .frame(maxWidth: .infinity, minHeight: 60)
                    }
                }
            }
            .padding(.horizontal, -1000)
        }
        .frame(minHeight: max(0, boardSize.height - headerHeight - barSpace), alignment: .top)
        .contentShape(.rect)
        .modifier(StandDropTarget(department: .produce, isEnabled: list.isWritable) { drops, _ in drop(drops, on: nil) })
    }

    // MARK: - Schwebendes

    /// Vorschläge oder „Zuletzt gekauft“ über der Leiste. Der Marktstand bleibt sichtbar, Neues landet vor den Augen.
    @ViewBuilder var widePanel: some View {
        if !text.isEmpty, !draft.suggestions.isEmpty {
            panel { suggestions }
        } else if let recents {
            panel { recentScreen(recents) }
        }
    }

    private var panelHeight: CGFloat { max(160, visibleHeight - barSpace + 40) }
    /// So viel brauchen drei Reihen Vorschläge in voller Höhe.
    var hasFlatSuggestions: Bool { isWide && panelHeight < 400 }

    private func panel(@ViewBuilder content: () -> some View) -> some View {
        ScrollView { VStack(spacing: 0, content: content) }
            .scrollEdgeEffectHidden()
            .scrollBounceBehavior(.basedOnSize)
            .contentMargins(.top, 14, for: .scrollContent)
            // Darf in die Höhe der Symbolleiste ragen, deren Mitte leer ist: Quer lässt die Tastatur wenig übrig.
            .frame(maxHeight: panelHeight)
            .fixedSize(horizontal: false, vertical: true)
            .clipShape(.rect(cornerRadius: 32))
            .shadow(color: .black.opacity(0.22), radius: 24, y: 8)
            .padding(.horizontal, Metrics.barHorizontalMargin)
    }

    // MARK: - Handlungen

    func select(_ entry: ListEntry) {
        inspectorLink.commit()
        edit(entry)
    }

    func check(_ entry: ListEntry) {
        inspectorLink.commit()
        act("\(entry.name) abgehakt", on: entry.items) { try model.store.check(entry.items) }
    }

    func move(_ entry: ListEntry, to department: Department) {
        guard department != entry.department else { return }
        inspectorLink.commit()
        // Der Inspector zeigt sonst weiter die alte Abteilung.
        if editing?.id == entry.id { editing = nil }
        act("\(entry.name) steht jetzt bei \(department.title)", on: entry.items, from: entry.department) {
            try setDepartment(department, of: entry.items)
        }
    }

    private func setDepartment(_ department: Department, of items: [Item]) throws {
        for item in items {
            // Ohne Abteilung im Original gilt auch die Rückkehr zur alten als Korrektur.
            var original = item
            original.state.category = nil
            var state = original.state
            state.category = department
            try model.store.update(original, to: state)
        }
    }

    func revert(_ undo: Undo) {
        model.perform {
            if let department = undo.department {
                try setDepartment(department, of: undo.items)
            } else {
                try model.store.takeBack(undo.items)
            }
        }
        self.undo = nil
    }

    /// Für ⌘Z, Schütteln und das Menü „Bearbeiten“. Nur im breiten Layout, das iPhone behält seinen Hinweis.
    func registerUndo(_ undo: Undo) {
        guard isWide else { return }
        undoManager?.registerUndo(withTarget: model) { _ in MainActor.assumeIsolated { revert(undo) } }
        undoManager?.setActionName(undo.message)
    }

    private func drop(_ drops: [MarketDrop], on department: Department?) -> Bool {
        var texts: [String] = []
        for drop in drops {
            if case .entry(let id, let listID, _) = drop, listID == list.id {
                // Der eigene Artikel zieht nur um.
                if let department, let entry = sections.lazy.flatMap(\.entries).first(where: { $0.id == id }) { move(entry, to: department) }
            } else {
                texts.append(drop.text)
            }
        }
        let requests = library.requests(for: texts.joined(separator: "\n"))
        if !requests.isEmpty { add(requests) }
        return true
    }

    // MARK: - Menü

    var menu: ListMenu {
        menuTarget.perform = perform
        var enabled: Set<ListCommand> = []
        if trip != nil {
            enabled = [.toggleShopping]
        } else if list.isWritable, isWide {
            enabled = [.focusEntry, .openRecents]
            if isEntering { enabled.insert(.closeEntry) }
            if !sections.isEmpty { enabled.formUnion([.toggleShopping, .selectNext, .selectPrevious]) }
            if editing != nil { enabled.formUnion([.check, .delete]) }
        }
        return ListMenu(enabled: enabled, isShopping: trip != nil, target: menuTarget)
    }

    private func perform(_ command: ListCommand) {
        let entries = sections.flatMap(\.entries)
        let index = editing.flatMap { editing in entries.firstIndex { $0.id == editing.id } }
        switch command {
        case .focusEntry: isTyping = true
        case .openRecents: openRecents()
        case .closeEntry: closeEntry()
        case .selectNext, .selectPrevious:
            let next = command == .selectNext ? index.map { $0 + 1 } ?? 0 : index.map { $0 - 1 } ?? entries.count - 1
            if entries.indices.contains(next) { select(entries[next]) }
        case .check:
            guard let index else { return }
            check(entries[index])
            // Weiter zum nächsten, damit sich eine Liste ganz mit der Tastatur abhaken lässt.
            editing = entries.indices.contains(index + 1) ? entries[index + 1] : nil
        case .delete: if let index { delete(entries[index].items) }
        case .toggleShopping:
            guard trip == nil else { return endTrip() }
            closeEntry()
            editing = nil
            startTrip()
        }
    }
}
