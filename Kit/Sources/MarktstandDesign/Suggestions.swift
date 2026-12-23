import SwiftUI

/// Ein Vorschlag beim Tippen. Texte kommen fertig formatiert.
public struct SuggestionContent: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var department: Department
    public var artwork: Artwork
    /// „500 g stehen schon drauf“
    public var status: String?
    /// Was ein Tipp drauflegt: „500 g“
    public var amount: String?
    /// „macht 1 kg“
    public var result: String?

    public init(
        id: String, name: String, department: Department, artwork: Artwork = .placeholder, status: String? = nil,
        amount: String? = nil, result: String? = nil
    ) {
        self.id = id
        self.name = name
        self.department = department
        self.artwork = artwork
        self.status = status
        self.amount = amount
        self.result = result
    }

    fileprivate var spokenValue: String {
        [department.title, status, amount.map { "legt \($0) drauf" }, result].compactMap(\.self).joined(separator: ", ")
    }
}

/// Vorschläge beim Tippen: der beste groß, bis zu drei weitere klein in einer Reihe, darunter der eigene Artikel.
public struct SuggestionBoard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.isPlain) private var isPlain
    let suggestions: [SuggestionContent]
    let ownTitle: String?
    let ownDepartment: Department
    let isFlat: Bool
    let choose: (SuggestionContent) -> Void
    let addOwn: () -> Void

    /// - Parameters:
    ///   - ownTitle: „„Tom“ hinzufügen“, `nil` wenn die Eingabe schon ein Vorschlag ist.
    ///   - isFlat: Der beste Vorschlag in einer Zeile, wenn die Tastatur quer wenig Höhe lässt.
    public init(
        _ suggestions: [SuggestionContent], ownTitle: String?, ownDepartment: Department = .other, isFlat: Bool = false,
        choose: @escaping (SuggestionContent) -> Void, addOwn: @escaping () -> Void
    ) {
        self.suggestions = suggestions
        self.ownTitle = ownTitle
        self.ownDepartment = ownDepartment
        self.isFlat = isFlat
        self.choose = choose
        self.addOwn = addOwn
    }

    public var body: some View {
        let others = Array(suggestions.dropFirst().prefix(3))
        VStack(spacing: 0) {
            if isPlain, !dynamicTypeSize.isAccessibilitySize {
                if !suggestions.isEmpty { plainRows }
            } else if let first = suggestions.first {
                LeadSuggestion(suggestion: first, isLast: others.isEmpty && ownTitle == nil, isFlat: isFlat) { choose(first) }
            }
            if !others.isEmpty, !isPlain || dynamicTypeSize.isAccessibilitySize {
                if dynamicTypeSize.isAccessibilitySize {
                    ForEach(Array(others.enumerated()), id: \.element.id) { index, suggestion in
                        DepartmentBand(suggestion.department, edge: .at(index + 1), isLast: index == others.count - 1 && ownTitle == nil) {
                            ItemGrid {
                                DenseItem(ItemContent(
                                    id: suggestion.id, name: suggestion.name, quantity: suggestion.amount ?? "Auf die Liste",
                                    artwork: suggestion.artwork, state: .available)) { choose(suggestion) }
                            }
                            .padding(.top, 12)
                        }
                    }
                } else {
                    SmallSuggestions(suggestions: others, isLast: ownTitle == nil, choose: choose)
                }
            }
            if let ownTitle {
                DepartmentBand(ownDepartment, edge: suggestions.isEmpty ? .flat : .falling, isLast: true) {
                    AddButton(name: ownTitle, value: "", action: addOwn) {
                        HStack(spacing: 8) {
                            StateMark(state: .available)
                            Text(ownTitle).typeRole(.nameDense).lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                        }
                        .padding(.horizontal, Metrics.margin)
                        .padding(.top, 10)
                        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                    }
                    .accessibilityIdentifier("suggestion-own")
                }
            }
        }
    }
}

extension SuggestionBoard {
    fileprivate var plainRows: some View {
        DepartmentBand(suggestions[0].department, edge: .flat, isLast: ownTitle == nil) {
            ForEach(Array(suggestions.prefix(4).enumerated()), id: \.element.id) { index, suggestion in
                AddButton(name: suggestion.name, value: suggestion.spokenValue, action: { choose(suggestion) }) {
                    PlainSuggestion(suggestion: suggestion, isFirst: index == 0)
                }
                .accessibilityIdentifier(index == 0 ? "suggestion-first" : "suggestion")
            }
        }
    }
}

/// Vorschlag der schlichten Ansicht: eine Zeile, der beste hinterlegt.
private struct PlainSuggestion: View {
    @Environment(\.department) private var department
    let suggestion: SuggestionContent
    let isFirst: Bool

    var body: some View {
        HStack(spacing: 12) {
            PlainImage(suggestion.artwork, department: suggestion.department, size: 44)
            VStack(alignment: .leading, spacing: 1) {
                FittingName(name: suggestion.name, role: .nameDense)
                HStack(spacing: 6) {
                    if suggestion.status == nil { DepartmentDot(suggestion.department) }
                    Text(suggestion.status ?? suggestion.department.title).lineLimit(2)
                }
                .typeRole(.quantityDense)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 1) {
                if let amount = suggestion.amount { Text(amount).typeRole(.quantity, weight: .semibold) }
                if let result = suggestion.result { Text(result).typeRole(.quantityDense) }
            }
            .lineLimit(1)
            StateMark(state: .available)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 60)
        .background(department.ink.opacity(isFirst ? 0.07 : 0), in: .rect(cornerRadius: 16))
        .padding(.horizontal, 8)
    }
}

private struct AddButton<Label: View>: View {
    @State private var taps = 0
    let name: String
    let value: String
    let action: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        Button(action: tap) { label.contentShape(.rect) }
            .buttonStyle(.plain)
            .sensoryFeedback(Haptics.add, trigger: taps)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(name)
            .accessibilityValue(value)
            .accessibilityAction(.default, tap)
    }

    private func tap() {
        taps += 1
        action()
    }
}

private struct LeadSuggestion: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let suggestion: SuggestionContent
    let isLast: Bool
    let isFlat: Bool
    let action: () -> Void

    private var item: ItemContent {
        ItemContent(id: suggestion.id, name: suggestion.name, quantity: "", artwork: suggestion.artwork)
    }

    var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        DepartmentBand(suggestion.department, edge: .flat, isLast: isLast) {
            AddButton(name: suggestion.name, value: suggestion.spokenValue, action: action) {
                Group {
                    if isLarge {
                        VStack(alignment: .leading, spacing: 6) {
                            title
                            HStack(alignment: .bottom, spacing: 14) {
                                ItemImage(item, size: Metrics.accessibilityImage)
                                status
                            }
                            button
                        }
                    } else if isFlat {
                        HStack(spacing: 16) {
                            VStack(alignment: .leading, spacing: 3) {
                                title
                                status
                            }
                            Spacer(minLength: 0)
                            button.layoutPriority(1)
                            ItemImage(item, fitting: CGSize(width: 96, height: 84))
                        }
                    } else {
                        HStack(alignment: .center, spacing: 4) {
                            VStack(alignment: .leading, spacing: 3) {
                                title
                                status
                                Spacer(minLength: 10)
                                button
                            }
                            .layoutPriority(1)
                            Spacer(minLength: 0)
                            ItemImage(item, fitting: CGSize(width: 150, height: 140))
                        }
                        .frame(minHeight: 176)
                    }
                }
                .padding(.leading, Metrics.margin)
                .padding(.trailing, 14)
                .padding(.bottom, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityIdentifier("suggestion-first")
        }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(suggestion.department.title).typeRole(.section)
            FittingName(name: suggestion.name, role: .title, scales: [1, 0.85, 0.7])
        }
    }

    @ViewBuilder private var status: some View {
        if let status = suggestion.status {
            Text(status).typeRole(.quantity).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var button: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            HStack(spacing: 10) {
                Image(systemName: "plus").fontWeight(.medium)
                Text(suggestion.amount ?? "Auf die Liste").lineLimit(1)
            }
            .typeRole(.currentDetail, scale: 0.9, weight: .semibold)
            .foregroundStyle(AdaptiveColor.onControl)
            .fixedSize()
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .frame(minHeight: 56)
            .background(AdaptiveColor.control, in: .capsule)
            if let result = suggestion.result { Text(result).typeRole(.quantity).lineLimit(2) }
        }
    }
}

/// Bis zu drei Spalten. Wechselt die Abteilung, trennt sie derselbe steile Schnitt wie bei `DepartmentPairBand`.
private struct SmallSuggestions: View {
    @State private var width: CGFloat = 402
    let suggestions: [SuggestionContent]
    let isLast: Bool
    let choose: (SuggestionContent) -> Void

    var body: some View {
        let column = (width - Metrics.margin) / 3
        HStack(alignment: .top, spacing: 0) {
            ForEach(suggestions) { suggestion in
                AddButton(name: suggestion.name, value: suggestion.spokenValue, action: { choose(suggestion) }) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .bottom, spacing: 6) {
                            ItemImage(
                                ItemContent(id: suggestion.id, name: suggestion.name, quantity: "", artwork: suggestion.artwork),
                                fitting: CGSize(width: 66, height: 60)
                            )
                            .frame(height: 60, alignment: .bottomLeading)
                            StateMark(state: .available).scaleEffect(1.25).padding(4)
                        }
                        FittingName(name: suggestion.name, role: .nameDense, scales: [1, 0.92, 0.85, 0.78])
                    }
                    .padding(.trailing, 8)
                    .frame(width: column, alignment: .topLeading)
                    .frame(minHeight: 116, alignment: .topLeading)
                }
                .department(suggestion.department)
                .accessibilityIdentifier("suggestion")
            }
        }
        .padding(.leading, Metrics.margin)
        .padding(.top, 16)
        // `minWidth`, damit die festen Spalten ein schmaler werdendes Fenster nicht aufhalten.
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .background {
            ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, suggestion in
                if index == 0 {
                    BandBackground(department: suggestion.department, edge: .rising, isLast: isLast)
                } else if suggestion.department != suggestions[index - 1].department {
                    BandBackground(
                        department: suggestion.department, edge: .rising, isLast: isLast,
                        cut: Metrics.margin + CGFloat(index) * column - 16)
                }
            }
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
    }
}
