import SwiftUI

/// Was ein Baustein über einen Artikel wissen muss. Preise kommen fertig formatiert („ca. 1,99 €“).
public struct ItemContent: Identifiable, Equatable, Sendable {
    public enum State: Sendable {
        /// Steht auf der Liste.
        case listed
        /// Einkaufsmodus: noch holen (Ring) oder im Korb (Haken, Loch).
        case open, inCart
        /// Zuletzt gekauft: antippen legt drauf (Plus) oder schon drauf (Haken, Loch).
        case available, added
    }

    public var id: String
    public var name: String
    public var quantity: String
    public var price: String?
    /// Nur bei alten Preisen: „3 Monate alt“.
    public var priceAge: String?
    public var artwork: Artwork
    public var state: State

    public init(
        id: String, name: String, quantity: String, price: String? = nil, priceAge: String? = nil, artwork: Artwork = .placeholder,
        state: State = .listed
    ) {
        self.id = id
        self.name = name
        self.quantity = quantity
        self.price = price
        self.priceAge = priceAge
        self.artwork = artwork
        self.state = state
    }

    var isHole: Bool { state == .inCart || state == .added }

    var secondLine: String {
        switch state {
        case .inCart: "im Korb"
        case .added: "drauf"
        case .listed, .open, .available: quantity
        }
    }

    var spokenValue: String {
        let status: String? = switch state {
        case .listed: nil
        case .open: "noch holen"
        case .inCart: "im Korb"
        case .available: "nicht auf der Liste"
        case .added: "steht drauf"
        }
        return [quantity, price?.spokenPrice, priceAge, status].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: ", ")
    }

    var actionName: String {
        switch state {
        case .listed: "Bearbeiten"
        case .open: "In den Korb legen"
        case .inCart: "Aus dem Korb nehmen"
        case .available: "Auf die Liste setzen"
        case .added: "Von der Liste nehmen"
        }
    }

    var feedback: SensoryFeedback {
        switch state {
        case .listed: .selection
        case .open: Haptics.check
        case .available: Haptics.add
        case .inCart, .added: Haptics.takeBack
        }
    }
}

/// Macht Ware samt Text zum Ziel: ein Element für VoiceOver, Haptik nur beim Antippen.
struct ItemButton<Label: View>: View {
    @State private var taps = 0
    @State private var feedback = SensoryFeedback.selection
    let item: ItemContent
    let action: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        Button(action: tap) { label.contentShape(.rect) }
            .buttonStyle(.plain)
            .sensoryFeedback(trigger: taps) { feedback }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(item.name)
            .accessibilityValue(item.spokenValue)
            .accessibilityAction(.default, tap)
            .accessibilityAction(named: item.actionName, tap)
    }

    private func tap() {
        feedback = item.feedback
        taps += 1
        action()
    }
}

/// Zeichen vor der zweiten Zeile: Ring, Haken oder Plus.
struct StateMark: View {
    @Environment(\.department) private var department
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .subheadline) private var scaledSize: CGFloat = 22
    let state: ItemContent.State

    var body: some View {
        let size = dynamicTypeSize.isAccessibilitySize ? min(scaledSize, 46) : scaledSize
        Group {
            switch state {
            case .listed:
                EmptyView()
            case .open:
                Circle().strokeBorder(department.ink, lineWidth: size * 0.1)
            case .inCart, .added:
                Image(systemName: "checkmark").font(.system(size: size * 0.74, weight: .bold))
            case .available:
                Circle().fill(department.ink).overlay {
                    Image(systemName: "plus")
                        .font(.system(size: size * 0.56, weight: .heavy))
                        .foregroundStyle(department.surface)
                }
            }
        }
        .frame(width: state == .listed ? 0 : size, height: state == .listed ? 0 : size)
    }
}

struct SecondLine: View {
    let item: ItemContent
    let role: TypeRole

    var body: some View {
        HStack(spacing: 6) {
            if item.state != .listed { StateMark(state: item.state) }
            Text(item.secondLine).typeRole(role)
        }
    }
}

private struct PriceAge: View {
    let item: ItemContent
    let role: TypeRole

    var body: some View {
        if let age = item.priceAge, item.price != nil, !item.isHole { Text(age).typeRole(role, weight: .regular) }
    }
}

extension String {
    /// Ausgeschrieben, damit VoiceOver nicht über „ca.“ stolpert.
    var spokenPrice: String { replacing("ca.", with: "etwa") }
}

/// Artikel der dichten Stufe: Ware links, Name und Menge rechts. In einen `ItemGrid` stellen.
public struct DenseItem: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.isPlain) private var isPlain
    let item: ItemContent
    let action: () -> Void

    public init(_ item: ItemContent, action: @escaping () -> Void) {
        self.item = item
        self.action = action
    }

    private var rowHeight: CGFloat {
        switch item.state {
        case .listed: 58
        case .available, .added: 61
        case .open, .inCart: 64
        }
    }

    public var body: some View {
        ItemButton(item: item, action: action) {
            if dynamicTypeSize.isAccessibilitySize {
                AccessibilityItem(item: item)
            } else if isPlain {
                PlainRow(item: item).padding(.trailing, Metrics.margin - ItemGrid.trailing)
            } else {
                HStack(alignment: .bottom, spacing: 8) {
                    // Das Bild darf nach oben und zur Seite über seinen Platz hinausragen.
                    ItemImage(item, size: Metrics.denseImage)
                        .frame(width: Metrics.denseImage - 8, height: 40, alignment: .bottom)
                        .padding(.bottom, 4)
                    VStack(alignment: .leading, spacing: 1) {
                        FittingName(name: item.name, role: .nameDense, isStruck: item.state == .inCart)
                        SecondLine(item: item, role: .quantityDense)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .frame(minHeight: 22)
                    }
                    .padding(.bottom, 5)
                }
                .frame(maxWidth: .infinity, minHeight: rowHeight, alignment: .bottomLeading)
            }
        }
        .spansGridRow(dynamicTypeSize.isAccessibilitySize)
    }
}

/// Artikel der großen Stufe: Ware über dem Namen, als Einzelware mit `spansRow` rechts daneben.
public struct LargeItem: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.isPlain) private var isPlain
    let item: ItemContent
    let spansRow: Bool
    let action: () -> Void

    public init(_ item: ItemContent, spansRow: Bool = false, action: @escaping () -> Void) {
        self.item = item
        self.spansRow = spansRow
        self.action = action
    }

    public var body: some View {
        ItemButton(item: item, action: action) {
            if dynamicTypeSize.isAccessibilitySize {
                AccessibilityItem(item: item)
            } else if isPlain {
                PlainRow(item: item).padding(.trailing, Metrics.margin - ItemGrid.trailing)
            } else if spansRow {
                HStack(alignment: .center, spacing: 8) {
                    text
                    Spacer(minLength: 0)
                    // Ragt wie im Entwurf neben die Beschriftung der Abteilung.
                    ItemImage(item, fitting: CGSize(width: 160, height: 112))
                        .frame(height: 88, alignment: .bottom)
                }
                .padding(.bottom, 6)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ItemImage(item, fitting: CGSize(width: 112, height: 88))
                        .frame(height: 88, alignment: .bottomLeading)
                    text
                }
                .padding(.bottom, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .spansGridRow(spansRow || dynamicTypeSize.isAccessibilitySize)
        .layoutValue(key: HasImageOnTop.self, value: !spansRow && !isPlain && !dynamicTypeSize.isAccessibilitySize)
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 3) {
            FittingName(name: item.name, role: .name, isStruck: item.state == .inCart)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { details }.fixedSize()
                VStack(alignment: .leading, spacing: 0) { details }
            }
            PriceAge(item: item, role: .quantity)
        }
    }

    @ViewBuilder private var details: some View {
        SecondLine(item: item, role: .quantity)
        if let price = item.price, !item.isHole { Text(price).typeRole(.quantity, weight: .regular) }
    }
}

/// Artikel ab AX1. Auf der Liste steht der Name über die volle Breite, sonst neben der Ware, wenn er passt.
private struct AccessibilityItem: View {
    let item: ItemContent

    var body: some View {
        Group {
            if item.state == .listed {
                stacked
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .bottom, spacing: 12) {
                        image
                        VStack(alignment: .leading, spacing: 0) {
                            Text(item.name)
                                .strikethrough(item.state == .inCart)
                                .typeRole(.nameDense)
                                .lineLimit(1)
                            SecondLine(item: item, role: .quantityDense)
                        }
                    }
                    stacked
                }
            }
        }
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var image: some View {
        ItemImage(item, size: Metrics.accessibilityImage).frame(width: 100)
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 0) {
            FittingName(name: item.name, role: .nameDense, isStruck: item.state == .inCart)
            HStack(alignment: .bottom, spacing: 14) {
                image
                VStack(alignment: .leading, spacing: 0) {
                    SecondLine(item: item, role: .quantityDense)
                    if let price = item.price, !item.isHole { Text(price).typeRole(.quantityDense, weight: .regular) }
                    PriceAge(item: item, role: .quantityDense)
                }
            }
        }
    }
}
