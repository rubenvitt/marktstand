import SwiftUI

/// Schriftrollen. Bis xxxL wächst das Entwurfsmaß mit der Systemrolle, ab AX1 gilt die Systemgröße direkt.
public enum TypeRole: Sendable {
    case title, current, currentDetail, name, nameDense, quantity, quantityDense, section

    var size: CGFloat {
        switch self {
        case .title: 40
        case .current: 60
        case .currentDetail: 21
        case .name: 26
        case .nameDense: 20
        case .quantity: 16
        case .quantityDense, .section: 15
        }
    }

    var weight: Font.Weight {
        switch self {
        case .title: .heavy
        case .current, .name, .nameDense: .bold
        case .currentDetail, .quantity, .quantityDense, .section: .medium
        }
    }

    var isCondensed: Bool { weight != .medium }

    var textStyle: Font.TextStyle {
        switch self {
        case .title, .current: .largeTitle
        case .currentDetail, .name: .title2
        case .nameDense: .title3
        case .quantity: .callout
        case .quantityDense, .section: .subheadline
        }
    }

    /// Ohne schmale Schrift braucht ein Name mehr Breite, die schlichte Ansicht setzt ihn kleiner.
    var plainScale: CGFloat {
        switch self {
        case .title: 0.8
        case .name: 0.77
        case .nameDense: 0.9
        default: 1
        }
    }

    var plainWeight: Font.Weight {
        switch self {
        case .title: .bold
        case .current, .name, .nameDense, .section: .semibold
        case .currentDetail: .medium
        case .quantity, .quantityDense: .regular
        }
    }

    /// AX5: Titel 60, Namen 56, alles Übrige 49.
    var accessibilityTextStyle: Font.TextStyle {
        switch self {
        case .title: .largeTitle
        case .current, .name, .nameDense: .title2
        case .currentDetail, .quantity, .quantityDense, .section: .subheadline
        }
    }
}

private struct TypeRoleModifier: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.isPlain) private var isPlain
    @ScaledMetric private var size: CGFloat
    let role: TypeRole
    let weight: Font.Weight?

    init(role: TypeRole, scale: CGFloat, weight: Font.Weight?) {
        self.role = role
        self.weight = weight
        _size = ScaledMetric(wrappedValue: role.size * scale, relativeTo: role.textStyle)
    }

    func body(content: Content) -> some View {
        let accessible = dynamicTypeSize.isAccessibilitySize
        let isCondensed = accessible || role.isCondensed && !isPlain
        content
            .font(accessible ? .system(role.accessibilityTextStyle) : .system(size: isPlain ? size * role.plainScale : size))
            .fontWeight(weight ?? (isPlain ? role.plainWeight : role.weight))
            .fontWidth(isCondensed ? .condensed : .standard)
            .lineHeight(isCondensed ? .multiple(factor: 1.05) : nil)
    }
}

extension View {
    public func typeRole(_ role: TypeRole, scale: CGFloat = 1, weight: Font.Weight? = nil) -> some View {
        modifier(TypeRoleModifier(role: role, scale: scale, weight: weight))
    }
}

private struct MarketWidth: ViewModifier {
    @Environment(\.isPlain) private var isPlain
    func body(content: Content) -> some View { content.fontWidth(isPlain ? .standard : .condensed) }
}

extension View {
    /// Schmale Schrift, außer in der schlichten Ansicht. Für eigene Größen, sonst `typeRole`.
    public func marketWidth() -> some View { modifier(MarketWidth()) }
}

/// Name, der erst stufenweise kleiner wird und dann mit Silbentrennung umbricht. Nie abgeschnitten.
struct FittingName: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let name: String
    let role: TypeRole
    var scales: [CGFloat] = [1, 0.92, ItemGrid.minimumScale]
    var isStruck = false

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            wrapped(scale: 1)
        } else {
            ViewThatFits(in: .horizontal) {
                ForEach(scales, id: \.self) { scale in
                    Text(name).strikethrough(isStruck).typeRole(role, scale: scale).lineLimit(1)
                }
                wrapped(scale: scales.last ?? 1)
            }
        }
    }

    private func wrapped(scale: CGFloat) -> some View {
        Text(name.softHyphenated)
            .strikethrough(isStruck)
            .typeRole(role, scale: scale)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(name)
    }
}

extension String {
    /// Setzt weiche Trennstellen nach deutschen Regeln: `Text` trennt von sich aus nicht.
    public var softHyphenated: String {
        let locale = Locale(identifier: "de_DE") as CFLocale
        let result = NSMutableString(string: self)
        var limit = result.length
        while limit > 0 {
            let position = CFStringGetHyphenationLocationBeforeIndex(
                self as CFString, limit, CFRange(location: 0, length: utf16.count), 0, locale, nil)
            guard position > 0, position < limit else { break }
            result.insert("\u{AD}", at: position)
            limit = position
        }
        return result as String
    }
}
