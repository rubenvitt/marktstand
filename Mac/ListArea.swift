import MarktstandCore
import MarktstandDesign
import MarktstandStore
import SwiftUI

/// Listenbereich des Fensters: Bänder über die ganze Breite, auch unter Seitenleiste und Inspector hindurch.
/// Kennt nur `ListWindow`. Wer ihn gegen ein anderes Layout tauscht, ändert eine Zeile in `MainWindow`.
struct ListArea: View {
    let window: ListWindow
    let focus: FocusState<ListWindow.Focus?>.Binding
    @AppStorage(Preferences.zoomKey) private var zoom = 1.0

    var body: some View {
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 0) {
                        if window.items == nil {
                            Color.clear.frame(height: 1)
                        } else if window.sections.isEmpty {
                            EmptyShelf(window: window, insets: insets, focus: focus)
                        } else {
                            ForEach(Array(window.sections.enumerated()), id: \.element.id) { index, section in
                                Shelf(
                                    window: window, section: section, index: index, isLast: index == window.sections.count - 1,
                                    width: proxy.size.width, insets: insets, zoom: zoom, isFocused: focus.wrappedValue == .list,
                                    focusList: { focus.wrappedValue = .list })
                            }
                        }
                    }
                    .frame(minHeight: proxy.size.height, alignment: .top)
                    .coordinateSpace(.named(Tile.space))
                }
                .contentMargins(.bottom, 96, for: .scrollContent)
                .ignoresSafeArea(.container, edges: .horizontal)
                .background { background.ignoresSafeArea() }
                .onChange(of: window.cursor) { _, id in
                    guard let id else { return }
                    withAnimation(.easeOut(duration: 0.15)) { scroll.scrollTo(id) }
                }
            }
            .focusable()
            .focused(focus, equals: .list)
            .focusEffectDisabled()
            .modifier(ListKeys(window: window, focus: focus))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Liste \(window.list?.state.name ?? "")")
    }

    /// Unter dem letzten Band läuft dessen Farbe weiter.
    private var background: some View {
        Rectangle().fill((window.sections.last?.department ?? .produce).surface)
    }
}

/// Tasten, solange die Liste den Fokus hat. Nicht in den Menüs: Dort nähmen Leertaste und Pfeile sie auch den Textfeldern weg.
private struct ListKeys: ViewModifier {
    let window: ListWindow
    let focus: FocusState<ListWindow.Focus?>.Binding

    func body(content: Content) -> some View {
        content
            .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow]) { press in
                guard !press.modifiers.contains(.command) else { return .ignored }
                let direction: MoveCommandDirection = switch press.key {
                case .upArrow: .up
                case .downArrow: .down
                case .leftArrow: .left
                default: .right
                }
                window.move(direction, extending: press.modifiers.contains(.shift))
                return .handled
            }
            .onKeyPress(.space) { act { window.check(window.selected) } }
            .onKeyPress(.return) { act { window.isInspectorShown = true } }
            .onKeyPress(characters: ["+", "-"]) { press in act { window.step(window.selected, up: press.characters == "+") } }
            .onKeyPress(.escape) {
                window.select(nil)
                return .handled
            }
            .onKeyPress(characters: .alphanumerics) { press in
                guard press.modifiers.isSubset(of: .shift), window.isWritable else { return .ignored }
                type(press.characters)
                return .handled
            }
            .onDeleteCommand { window.delete(window.selected) }
            .onCommand(#selector(NSResponder.selectAll(_:))) { window.selectAll() }
            .copyable(window.selection.isEmpty ? [] : [ListWindow.text(window.selected)])
            .pasteDestination(for: String.self) { texts in window.add(text: texts.joined(separator: "\n")) }
    }

    private func act(_ action: () -> Void) -> KeyPress.Result {
        guard !window.selection.isEmpty else { return .ignored }
        action()
        return .handled
    }

    /// Wer einfach lostippt, will etwas hinzufügen.
    private func type(_ characters: String) {
        window.entry.append(characters)
        focus.wrappedValue = .entry
    }
}

/// Ein Band: links der Name der Abteilung, rechts die Ware.
private struct Shelf: View {
    let window: ListWindow
    let section: ListSection
    let index: Int
    let isLast: Bool
    let width: CGFloat
    let insets: EdgeInsets
    let zoom: Double
    let isFocused: Bool
    let focusList: () -> Void
    @Environment(\.isPlain) private var isPlain
    @State private var isTargeted = false

    var body: some View {
        let isWide = width >= 620 * zoom
        let slope = isPlain ? 0 : Shelf.slope(width + insets.leading + insets.trailing)
        let layout = isWide ? AnyLayout(HStackLayout(alignment: .top, spacing: 12)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
        VStack(alignment: .leading, spacing: 0) {
            if index == 0 { ListHeader(window: window, zoom: zoom) }
            layout {
                label.frame(width: isWide ? 168 * zoom : nil, alignment: .leading)
                TileGrid(minimum: (isPlain ? 260 : window.isDense ? 216 : 172) * zoom) {
                    ForEach(section.entries) { entry in
                        Tile(window: window, entry: entry, zoom: zoom, isFocused: isFocused, focusList: focusList)
                            .id(entry.id)
                            .transition(Motion.itemGrowth(reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion))
                    }
                }
                // Schmal stehen die Bilder bündig unter dem Namen der Abteilung.
                .padding(.leading, isWide ? 0 : -8)
            }
            .padding(.top, index == 0 ? 14 : slope * 0.6 + 14)
            .padding(.bottom, 18)
        }
        .padding(.leading, insets.leading + 28)
        .padding(.trailing, insets.trailing + 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            SlantedSurface(edge: Slant.edge(at: index), height: slope, color: section.department.surface, highlight: isTargeted ? 0.16 : 0)
                .padding(.top, index == 0 ? -1000 : 0)
                .padding(.bottom, isLast ? -1000 : -slope)
        }
        .contentShape(.rect)
        .onTapGesture {
            window.select(nil)
            focusList()
        }
        .dropDestination(for: DropPayload.self) { payloads, _ in window.drop(payloads, on: section.department) } isTargeted: { isTargeted = $0 }
        .department(section.department)
    }

    /// 2,3° wie auf dem iPhone, bei großer Breite gedeckelt, damit keine leeren Keile entstehen.
    static func slope(_ width: CGFloat) -> CGFloat { min(width * 0.04, 40) }

    private var label: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                DepartmentDot(section.department)
                Text(section.department.title)
                    .font(.system(size: (isPlain ? 16 : 21) * zoom, weight: isPlain ? .semibold : .bold))
                    .marketWidth()
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(isTargeted ? "Hierher" : PriceSum(section.entries, window.prices).text ?? countText(section.entries.count))
                .font(.system(size: 13 * zoom, weight: .medium))
        }
        .padding(.top, 8)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Name der Liste, Zahl, Summe und Hinweise.
private struct ListHeader: View {
    @Environment(\.isPlain) private var isPlain
    let window: ListWindow
    let zoom: Double

    var body: some View {
        let sum = PriceSum(window.sections.flatMap(\.entries), window.prices)
        VStack(alignment: .leading, spacing: 2) {
            Text(window.list?.state.name ?? "")
                .font(.system(size: (isPlain ? 34 : 54) * zoom, weight: isPlain ? .bold : .heavy))
                .marketWidth()
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
            Text(window.search.isEmpty
                ? [countText(window.openCount), sum.text].compactMap(\.self).joined(separator: ", ")
                : "\(window.entries.count) von \(window.openCount) Artikeln")
                .font(.system(size: 16 * zoom, weight: .medium))
            Notices(window: window).padding(.top, 4)
        }
        .padding(.top, 6)
    }
}

private struct Notices: View {
    let window: ListWindow
    @State private var decidesOnRemoved = false

    var body: some View {
        let items = window.items ?? []
        let blocked = items.filter { $0.isBlocked && $0.state.isOpen }
        VStack(alignment: .leading, spacing: 4) {
            if let list = window.list {
                if list.status == .removed {
                    line("Du hast keinen Zugriff mehr auf diese Liste.", "Behalten oder entfernen") { decidesOnRemoved = true }
                } else if list.readOnly {
                    line("Du kannst diese Liste ansehen, aber nicht ändern.")
                }
                if !blocked.isEmpty { line("Nicht abgeglichen, nur auf diesem Mac: \(blocked.map(\.state.name).joined(separator: ", ")).") }
                ForEach(items.filter { $0.notice != nil }) { item in
                    line("\(item.state.name): \(item.notice?.replacing("\n", with: " ") ?? "")", "Verstanden") {
                        window.model.perform { try window.model.store.dismissNotice(itemID: item.id, in: list.id) }
                    }
                }
            }
        }
        .confirmationDialog("Kein Zugriff mehr", isPresented: $decidesOnRemoved) {
            Button("Als eigene Liste behalten") { leave(keepingCopy: true) }
            Button("Entfernen", role: .destructive) { leave(keepingCopy: false) }
        } message: { Text("Eine eigene Kopie enthält auch, was noch nicht abgeglichen war.") }
    }

    private func line(_ message: String, _ title: String? = nil, action: @escaping () -> Void = {}) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(message).fixedSize(horizontal: false, vertical: true)
            if let title { Button(title, action: action).buttonStyle(.plain).underline().fontWeight(.bold) }
        }
        .font(.system(size: 14, weight: .medium))
    }

    private func leave(keepingCopy: Bool) {
        guard let list = window.list else { return }
        window.model.perform {
            if keepingCopy { try window.model.store.copyAsOwnList(list.id) }
            try window.model.store.leaveList(list.id)
        }
    }
}

/// Gleich breite Spalten, so viele wie passen. Kein `LazyVGrid`: Die Pfeiltasten brauchen die Rahmen aller Kacheln.
struct TileGrid: Layout {
    let minimum: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? minimum * 3
        return CGSize(width: width, height: frames(width, subviews).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(bounds.width, subviews)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(_ width: CGFloat, _ subviews: Subviews) -> [CGRect] {
        let spacing: CGFloat = 6
        let columns = max(1, Int((width + spacing) / (minimum + spacing)))
        let column = (width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
        var frames: [CGRect] = []
        var y: CGFloat = 0
        for start in stride(from: 0, to: subviews.count, by: columns) {
            let row = subviews[start..<min(start + columns, subviews.count)]
            let height = row.map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height }.max() ?? 0
            for position in 0..<row.count { frames.append(CGRect(x: CGFloat(position) * (column + spacing), y: y, width: column, height: height)) }
            y += height + spacing
        }
        return frames
    }
}

/// Ein Artikel. Klick wählt aus, Doppelklick öffnet den Inspector, der Ring hakt ab.
struct Tile: View {
    nonisolated static let space = "tiles"
    let window: ListWindow
    let entry: ListEntry
    let zoom: Double
    let isFocused: Bool
    let focusList: () -> Void
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isPlain) private var isPlain
    @State private var isHovered = false

    /// Schlicht bleibt jeder Artikel eine Zeile, auch in einer kurzen Liste.
    private var isRow: Bool { window.isDense || isPlain }
    private var isSelected: Bool { window.selection.contains(entry.id) }

    var body: some View {
        let content = entry.content(prices: window.prices)
        let ink = entry.department.ink
        let shape = RoundedRectangle(cornerRadius: 16)
        Group {
            if isRow {
                HStack(spacing: 10) {
                    if isPlain {
                        PlainImage(content.artwork, department: entry.department, size: 40 * zoom)
                    } else {
                        ItemImage(content.artwork, fitting: CGSize(width: 58 * zoom, height: 50 * zoom)).frame(width: 60 * zoom, height: 52 * zoom)
                    }
                    text(content, name: isPlain ? 16 : 20, detail: isPlain ? 13 : 14)
                    Spacer(minLength: 0)
                    checkButton
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top) {
                        ItemImage(content.artwork, fitting: CGSize(width: 122 * zoom, height: 96 * zoom)).frame(height: 98 * zoom, alignment: .bottomLeading)
                        Spacer(minLength: 0)
                        checkButton
                    }
                    text(content, name: 27, detail: 16)
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isRow ? .leading : .topLeading)
        .background { shape.fill(ink.opacity(isSelected ? 0.16 : isHovered ? 0.07 : 0)) }
        .overlay {
            if isSelected, isFocused || contrast == .increased { shape.strokeBorder(ink, lineWidth: contrast == .increased ? 3 : 2) }
        }
        .contentShape(shape)
        .onHover { isHovered = $0 }
        .onTapGesture {
            focusList()
            window.click(entry.id, EventModifiers(NSEvent.modifierFlags))
            if NSApp.currentEvent?.clickCount == 2 { window.isInspectorShown = true }
        }
        .draggable(window.dragged(entry)) {
            ItemImage(content.artwork, size: 72).padding(12).background(entry.department.surface, in: shape)
        }
        .contextMenu { EntryActions(window: window, entries: window.targets(of: entry)) }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Tile.space)) } action: { window.frames[entry.id] = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.name)
        .accessibilityValue([content.quantity, content.price, content.priceAge].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction {
            window.select(entry.id)
            window.isInspectorShown = true
        }
        .accessibilityActions { EntryActions(window: window, entries: [entry]) }
    }

    private func text(_ content: ItemContent, name: CGFloat, detail: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            // Erst etwas kleiner, dann mit Silbentrennung umbrechen, nie abschneiden.
            ViewThatFits(in: .horizontal) {
                ForEach([1, 0.9], id: \.self) { scale in
                    Text(content.name).font(.system(size: name * zoom * scale, weight: isPlain ? .semibold : .bold)).lineLimit(1)
                }
                Text(content.name.softHyphenated).font(.system(size: name * zoom * 0.9, weight: isPlain ? .semibold : .bold)).fixedSize(horizontal: false, vertical: true)
            }
            .marketWidth()
            // In dicht steht der Preis nur je Abteilung und gesamt.
            let details = [content.quantity, window.isDense ? nil : content.price].compactMap(\.self).filter { !$0.isEmpty }
            if !details.isEmpty { Text(details.joined(separator: " · ")).font(.system(size: detail * zoom, weight: .medium)).lineLimit(2) }
            if !window.isDense, let age = content.priceAge { Text(age).font(.system(size: detail * zoom)) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Hält seinen Platz immer frei, damit beim Überfahren nichts springt.
    private var checkButton: some View {
        Button { window.check([entry]) } label: {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 20 * zoom, weight: .medium))
                .frame(width: 28 * zoom, height: 28 * zoom)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help("Abhaken (Leertaste)")
        .opacity(window.isWritable && (isHovered || isSelected) ? 1 : 0)
    }
}

extension EventModifiers {
    fileprivate init(_ flags: NSEvent.ModifierFlags) {
        self = []
        if flags.contains(.command) { insert(.command) }
        if flags.contains(.shift) { insert(.shift) }
    }
}

/// Handlungen für ausgewählte Artikel, im Kontextmenü und in der Menüleiste.
struct EntryActions: View {
    let window: ListWindow
    let entries: [ListEntry]
    var hasShortcuts = false

    var body: some View {
        Group {
            Button("Abhaken", systemImage: "checkmark") { window.check(entries) }
                .keyboardShortcut(hasShortcuts ? KeyboardShortcut(.return) : nil)
            Button("Bearbeiten", systemImage: "slider.horizontal.3") {
                if entries.count == 1 { window.select(entries[0].id) }
                window.isInspectorShown = true
            }
            Divider()
            Button("Menge erhöhen", systemImage: "plus") { window.step(entries, up: true) }
            Button("Menge verringern", systemImage: "minus") { window.step(entries, up: false) }
            Menu("Abteilung") {
                ForEach(window.departments, id: \.self) { department in
                    Toggle(department.title, isOn: Binding { entries.allSatisfy { $0.department == department } } set: { _ in
                        window.move(entries, to: department)
                    })
                }
            }
            Divider()
            Button("Löschen", systemImage: "trash", role: .destructive) { window.delete(entries) }
        }
        .disabled(entries.isEmpty || !window.isWritable)
    }
}

/// Leere Liste, oder die Suche findet nichts.
private struct EmptyShelf: View {
    let window: ListWindow
    let insets: EdgeInsets
    let focus: FocusState<ListWindow.Focus?>.Binding

    var body: some View {
        let recent = window.isWritable && window.search.isEmpty ? window.library?.recent(limit: 12, excluding: []) ?? [] : []
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                ListHeader(window: window, zoom: 1)
                if window.search.isEmpty, window.isWritable {
                    HStack(alignment: .bottom, spacing: 28) {
                        ItemImage(.placeholder, size: 190)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Was soll mit?").font(.system(size: 34, weight: .bold)).marketWidth()
                            Text("Tipp einfach los oder füg eine ganze Liste ein. Text aus anderen Apps kannst du hierher ziehen.")
                                .font(.system(size: 16, weight: .medium))
                                .frame(maxWidth: 340, alignment: .leading)
                        }
                        .padding(.bottom, 14)
                    }
                    .accessibilityElement(children: .combine)
                } else if !window.search.isEmpty {
                    Text("Nichts gefunden für „\(window.search)“.").font(.system(size: 20, weight: .medium))
                }
            }
            .padding(.leading, insets.leading + 28)
            .padding(.trailing, insets.trailing + 20)
            .padding(.bottom, 34)
            .frame(maxWidth: .infinity, alignment: .leading)
            .department(.produce)
            if !recent.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Zuletzt gekauft").font(.system(size: 21, weight: .bold)).marketWidth().accessibilityAddTraits(.isHeader)
                    TileGrid(minimum: 180) { ForEach(recent) { RecentTile(window: window, suggestion: $0) } }
                }
                .padding(.top, 34)
                .padding(.leading, insets.leading + 28)
                .padding(.trailing, insets.trailing + 20)
                .padding(.bottom, 400)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { SlantedSurface(edge: .rising, height: 36, color: Department.bakery.surface).padding(.bottom, -1000) }
                .department(.bakery)
            }
        }
        .contentShape(.rect)
        .dropDestination(for: DropPayload.self) { payloads, _ in _ = window.drop(payloads, on: .other) }
    }
}

/// Früher Gekauftes: Ein Klick setzt es auf die Liste, ein zweiter nimmt es wieder herunter.
struct RecentTile: View {
    let window: ListWindow
    let suggestion: Suggestion
    @State private var isHovered = false

    var body: some View {
        let request = suggestion.request
        let onList = window.items?.filter { $0.state.isOpen && articleKey(for: $0.state.name) == suggestion.id } ?? []
        Button {
            if onList.isEmpty { window.add([request]) } else { window.delete(onList) }
        } label: {
            HStack(spacing: 10) {
                ItemImage(.of(window.library?.artwork(for: request.name)), fitting: CGSize(width: 46, height: 42), state: onList.isEmpty ? .available : .added)
                    .frame(width: 50, height: 46)
                VStack(alignment: .leading, spacing: 0) {
                    Text(request.name).font(.system(size: 18, weight: .bold)).marketWidth().lineLimit(1)
                    Label(onList.isEmpty ? request.initial?.text ?? "Hinzufügen" : "drauf", systemImage: onList.isEmpty ? "plus.circle.fill" : "checkmark")
                        .font(.system(size: 13, weight: .medium))
                }
                Spacer(minLength: 0)
            }
            .padding(6)
            .background(.primary.opacity(isHovered ? 0.08 : 0), in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .combine)
    }
}
