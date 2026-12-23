import SwiftUI

/// Ansicht der App. `plain` lässt Farbflächen, Schnitte und schmale Schrift weg.
public enum MarketLook: String, CaseIterable, Sendable {
    case colorful, plain

    public var title: String {
        switch self {
        case .colorful: "Bunt"
        case .plain: "Schlicht"
        }
    }
}

extension EnvironmentValues {
    /// Schlichte Ansicht. Farben, Schrift und Flächen richten sich selbst danach.
    @Entry public var isPlain = false
}

/// Feine Linie zwischen Abteilungen, nur in der schlichten Ansicht.
struct PlainDivider: View {
    @Environment(\.isPlain) private var isPlain
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.department) private var department

    var body: some View {
        if isPlain {
            Rectangle().fill(department.ink).opacity(contrast == .increased ? 0.5 : 0.13).frame(height: 1).padding(.horizontal, Metrics.margin)
        }
    }
}

/// Punkt in der Farbe der Abteilung. Mehr Farbe behält die schlichte Ansicht nicht.
public struct DepartmentDot: View {
    @Environment(\.isPlain) private var isPlain
    let department: Department

    public init(_ department: Department) { self.department = department }

    public var body: some View {
        if isPlain { Circle().fill(department.accent).frame(width: 9, height: 9).accessibilityHidden(true) }
    }
}

/// Kleine Ware auf zarter Unterlage in der Farbe der Abteilung.
public struct PlainImage: View {
    let artwork: Artwork
    let department: Department
    let size: CGFloat

    public init(_ artwork: Artwork, department: Department, size: CGFloat = 40) {
        self.artwork = artwork
        self.department = department
        self.size = size
    }

    public var body: some View {
        ItemImage(artwork, fitting: CGSize(width: size * 0.74, height: size * 0.74))
            // Auf der Unterlage darf Weiß weiß bleiben.
            .environment(\.isPlain, false)
            .frame(width: size, height: size)
            .background(department.tile, in: .rect(cornerRadius: size * 0.26))
    }
}

/// Artikel der schlichten Ansicht: eine Zeile, links Zeichen und kleine Ware, rechts die Menge.
struct PlainRow: View {
    static let minHeight: CGFloat = 52
    let item: ItemContent

    @Environment(\.department) private var department

    var body: some View {
        HStack(spacing: 12) {
            if item.state != .listed { StateMark(state: item.state) }
            PlainImage(item.artwork, department: department)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    name.lineLimit(1).fixedSize()
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 0) { details }.fixedSize()
                }
                // Lange Mengen wie „1 Stück, geschnitten“ stehen in schmalen Spalten unter dem Namen.
                VStack(alignment: .leading, spacing: 0) {
                    FittingName(name: item.name, role: .nameDense, isStruck: item.state == .inCart)
                    details
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .opacity(item.isHole ? 0.6 : 1)
        // Die große Idealbreite gibt der Zeile in `ItemGrid` immer die ganze Reihe.
        .frame(minWidth: 0, idealWidth: 2000, maxWidth: .infinity, minHeight: item.state == .open || item.state == .inCart ? Metrics.shoppingTarget : Self.minHeight, alignment: .leading)
    }

    private var name: some View { Text(item.name).strikethrough(item.state == .inCart).typeRole(.nameDense) }

    @ViewBuilder private var details: some View {
        if !detail.isEmpty { Text(detail).typeRole(.quantity) }
        if let price = item.price, !item.isHole { Text(price).typeRole(.quantityDense, weight: .regular) }
        if let age = item.priceAge, item.price != nil, !item.isHole { Text(age).typeRole(.quantityDense, weight: .regular) }
    }

    private var detail: String { item.state == .added ? item.secondLine : item.quantity }
}

/// Kleines Bild einer Ansicht zum Auswählen, gebaut aus den echten Bausteinen.
public struct LookPreview: View {
    let look: MarketLook
    let items: [(department: Department, items: [ItemContent])]

    public init(_ look: MarketLook, items: [(department: Department, items: [ItemContent])]) {
        self.look = look
        self.items = items
    }

    public var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, group in
                DepartmentBand(group.department, edge: .at(index), title: group.department.title, isLast: index == items.count - 1) {
                    ItemGrid { ForEach(group.items) { DenseItem($0) {} } }
                }
                .padding(.top, index == 0 ? 18 : 0)
            }
        }
        .frame(width: 330, height: 420, alignment: .top)
        .environment(\.isPlain, look == .plain)
        .dynamicTypeSize(.large)
        .scaleEffect(0.48, anchor: .topLeading)
        .frame(width: 158.4, height: 201.6, alignment: .topLeading)
        .clipShape(.rect(cornerRadius: 18))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
