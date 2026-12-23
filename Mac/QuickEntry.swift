import MarktstandCore
import MarktstandDesign
import MarktstandStore
import SwiftUI

/// Getippter Text samt Vorschlägen.
@MainActor @Observable
final class EntryModel {
    var text = "" {
        didSet {
            guard text != oldValue else { return }
            highlighted = nil
            // Sofort, damit nach dem Hinzufügen kein alter Vorschlag stehen bleibt.
            if text.isEmpty { draft = EntryDraft() }
        }
    }
    private(set) var draft = EntryDraft()
    /// Mit den Pfeiltasten gewählter Vorschlag.
    private(set) var highlighted: Int?

    func search(_ library: ArticleLibrary?) async {
        guard !text.isEmpty, let library else { return }
        let text = text
        let result = await Task.detached(priority: .userInitiated) { library.draft(for: text) }.value
        guard !Task.isCancelled else { return }
        draft = result
        if let highlighted, highlighted >= draft.suggestions.count { self.highlighted = nil }
    }

    /// Getippt, bevor das Feld den Fokus hatte.
    @ObservationIgnored private var isAppended = false

    func append(_ characters: String) {
        text += characters
        isAppended = true
    }

    /// Beim Fokussieren wählt AppKit alles aus, der nächste Buchstabe ersetzte also den ersten.
    func moveCaretToEnd() {
        guard isAppended else { return }
        isAppended = false
        DispatchQueue.main.async { [self] in
            let editor = NSApp.windows.lazy.compactMap { $0.firstResponder as? NSTextView }.first { $0.string == self.text }
            editor?.setSelectedRange(NSRange(location: text.utf16.count, length: 0))
        }
    }

    func moveHighlight(by offset: Int) {
        let next = (highlighted ?? -1) + offset
        highlighted = draft.suggestions.indices.contains(next) ? next : next < 0 ? nil : highlighted
    }

    /// Die Eingabetaste nimmt den gewählten Vorschlag, ohne Wahl den Text, wie er dasteht.
    func requests(_ library: ArticleLibrary) -> [ArticleRequest] {
        if let highlighted, draft.text == text, draft.suggestions.indices.contains(highlighted) {
            return draft.requests(choosing: draft.suggestions[highlighted])
        }
        // Nicht `draft`: Die Suche hinkt womöglich hinterher.
        return library.requests(for: text)
    }
}

/// Eingabefeld „Was brauchen wir?“ mit Vorschlägen. Dasselbe im Fenster, in der Menüleiste und im Schnellfenster.
struct EntryField: View {
    let window: ListWindow
    let focus: FocusState<ListWindow.Focus?>.Binding
    /// Mit leerem Feld, etwa um ein Fenster zu schließen.
    var onEscape: () -> Void = {}

    var body: some View {
        @Bindable var entry = window.entry
        HStack(spacing: 10) {
            Image(systemName: "plus").font(.system(size: 16, weight: .semibold)).accessibilityHidden(true)
            // Senkrecht, sonst machte das Feld aus einer eingefügten Liste eine einzige Zeile.
            TextField("Was brauchen wir?", text: $entry.text, prompt: Text("Was brauchen wir? „2 l Milch, Eier, Brot“"), axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 17, weight: entry.text.isEmpty ? .regular : .medium))
                .lineLimit(1...5)
                .autocorrectionDisabled()
                .focused(focus, equals: .entry)
                .onChange(of: focus.wrappedValue) { if focus.wrappedValue == .entry { entry.moveCaretToEnd() } }
                .onSubmit(submit)
                .onKeyPress(.downArrow) { move(1) }
                .onKeyPress(.upArrow) { move(-1) }
                .onKeyPress(.tab) {
                    guard let first = entry.draft.suggestions.first, !entry.text.isEmpty else { return .ignored }
                    choose(first)
                    return .handled
                }
                .onExitCommand { if entry.text.isEmpty { onEscape() } else { entry.text = "" } }
                .accessibilityHint("Pfeiltasten wählen einen Vorschlag, Tabulator nimmt den ersten")
            if !entry.text.isEmpty {
                Button("Eingabe löschen", systemImage: "xmark.circle.fill") { entry.text = "" }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: SearchInput(text: entry.text, known: window.library?.version)) { await entry.search(window.library) }
    }

    private struct SearchInput: Equatable {
        var text: String
        var known: [UUID?]?
    }

    private func move(_ offset: Int) -> KeyPress.Result {
        guard !window.entry.draft.suggestions.isEmpty else { return .ignored }
        window.entry.moveHighlight(by: offset)
        return .handled
    }

    private func submit() {
        guard let library = window.library else { return }
        if window.add(window.entry.requests(library)) { window.entry.text = "" }
        focus.wrappedValue = .entry
    }

    private func choose(_ suggestion: Suggestion) {
        if window.add(window.entry.draft.requests(choosing: suggestion)) { window.entry.text = "" }
    }
}

/// Vorschläge als kleine Abteilungsbänder untereinander.
struct SuggestionList: View {
    let window: ListWindow
    var body: some View {
        let entry = window.entry
        VStack(spacing: 0) {
            ForEach(Array(entry.draft.suggestions.enumerated()), id: \.element.id) { index, suggestion in
                SuggestionRow(
                    window: window, suggestion: suggestion, isHighlighted: entry.highlighted == index, key: index == 0 ? "⇥" : nil,
                    edge: index.isMultiple(of: 2) ? .falling : .rising, isFirst: index == 0
                ) {
                    if window.add(entry.draft.requests(choosing: suggestion)) { entry.text = "" }
                }
            }
            if let title = ownTitle {
                Button {
                    if window.add(literal.map { [$0] } ?? entry.draft.requests) { entry.text = "" }
                } label: {
                    HStack {
                        Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        Spacer()
                        // Die Eingabetaste nimmt das Verbesserte.
                        if literal == nil { KeyCap("↩") }
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 38)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Vertippt: Die Schreibweise wie getippt bleibt wählbar. Mehrere auf einmal werden immer verbessert.
    private var literal: ArticleRequest? { window.entry.draft.requests.count == 1 ? window.entry.draft.literal : nil }

    private var ownTitle: String? {
        let draft = window.entry.draft
        if draft.requests.count > 1 { return "Alle \(draft.requests.count) hinzufügen" }
        return (literal ?? (draft.offersOwn ? draft.requests.last : nil)).map { "„\($0.name)“ hinzufügen" }
    }
}

struct KeyCap: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .frame(minWidth: 22, minHeight: 20)
            .background(.primary.opacity(0.1), in: .rect(cornerRadius: 5))
            .accessibilityHidden(true)
    }
}

private struct SuggestionRow: View {
    let window: ListWindow
    let suggestion: Suggestion
    let isHighlighted: Bool
    let key: String?
    let edge: Slant.Edge
    let isFirst: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        let request = suggestion.request
        let existing = window.items?.first { $0.state.isOpen && articleKey(for: $0.state.name) == articleKey(for: request.name) }
        Button(action: action) {
            HStack(spacing: 12) {
                ItemImage(.of(window.library?.artwork(for: request.name)), fitting: CGSize(width: 46, height: 40)).frame(width: 50)
                VStack(alignment: .leading, spacing: 0) {
                    Text(request.name).font(.system(size: 19, weight: .bold)).marketWidth().lineLimit(1)
                    Text(status(existing)).font(.system(size: 12, weight: .medium)).lineLimit(1)
                }
                Spacer(minLength: 8)
                if let amount = existing.map({ "+ " + request.increment(on: $0.state.quantity).text }) ?? request.initial?.text {
                    Text(amount).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                }
                if isHighlighted { KeyCap("↩") } else if let key { KeyCap(key) }
            }
            .padding(.horizontal, 14)
            .padding(.top, isFirst ? 2 : 6)
            .frame(minHeight: 54)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .background {
            SlantedSurface(edge: isFirst ? .flat : edge, height: 7, color: suggestion.department.surface, highlight: isHighlighted ? 0.18 : isHovered ? 0.08 : 0)
                .padding(.bottom, -8)
        }
        .department(suggestion.department)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isHighlighted ? [.isButton, .isSelected] : .isButton)
    }

    private func status(_ existing: Item?) -> String {
        guard let existing else { return suggestion.department.title }
        let total = suggestion.request.total(on: existing.state.quantity)
        return "Steht drauf" + (total.map { ", macht \($0.text)" } ?? "")
    }
}

/// Fläche einer Abteilung. In der schlichten Ansicht gerade, mit feiner Linie statt Farbwechsel.
struct SlantedSurface: View {
    @Environment(\.isPlain) private var isPlain
    @Environment(\.department) private var department
    let edge: Slant.Edge
    let height: CGFloat
    let color: AdaptiveColor
    var highlight = 0.0

    var body: some View {
        let shape = Slant(edge: isPlain ? .flat : edge, height: height)
        shape.fill(color)
            .overlay { if highlight > 0 { shape.fill(department.ink.opacity(highlight)) } }
            .overlay(alignment: .top) {
                if isPlain, edge != .flat { Rectangle().fill(department.ink.opacity(0.13)).frame(height: 1).padding(.horizontal, 14) }
            }
    }
}

/// Fläche mit schräger Oberkante, wie `BandShape`, aber mit Gefälle passend zur Breite.
struct Slant: Shape {
    enum Edge { case flat, rising, falling }
    let edge: Edge
    let height: CGFloat

    static func edge(at index: Int) -> Edge { index == 0 ? .flat : index.isMultiple(of: 2) ? .falling : .rising }

    nonisolated func path(in rect: CGRect) -> Path {
        let (left, middle, right): (CGFloat, CGFloat, CGFloat) = switch edge {
        case .flat: (0, 0, 0)
        case .rising: (1, 0.56, 0)
        case .falling: (0, 0.27, 1)
        }
        return Path { path in
            path.addLines([
                CGPoint(x: rect.minX, y: rect.minY + left * height), CGPoint(x: rect.minX + rect.width * 0.38, y: rect.minY + middle * height),
                CGPoint(x: rect.maxX, y: rect.minY + right * height), CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY),
            ])
            path.closeSubpath()
        }
    }
}
