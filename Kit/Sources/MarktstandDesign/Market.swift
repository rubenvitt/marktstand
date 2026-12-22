#if !os(watchOS)
import SwiftUI

/// Ein Stand im breiten Layout. Ohne Artikel bleibt er bis zur nächsten Aufteilung stehen, damit nichts verrutscht.
public struct MarketStand<Item: Identifiable>: Identifiable {
    public var department: Department
    public var sum: String?
    /// Fertig eingekauft: Haken vor dem Namen.
    public var isDone: Bool
    public var items: [Item]
    public var id: Department { department }

    public init(_ department: Department, sum: String? = nil, isDone: Bool = false, items: [Item]) {
        self.department = department
        self.sum = sum
        self.isDone = isDone
        self.items = items
    }
}

/// Der Marktstand als Ganzes: mehrere Abteilungen je Reihe, getrennt durch steile Schnitte.
/// Flächen laufen seitlich weiter, auch unter eine schwebende Seitenleiste.
public struct MarketBoard<Item: Identifiable, Tile: View, Decoration: ViewModifier>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let stands: [MarketStand<Item>]
    let plan: MarketPlan
    let width: CGFloat
    let tile: (Item) -> Tile
    let decoration: (Department) -> Decoration

    /// - Parameter decoration: Etwa das Ziel beim Ablegen, je Stand.
    public init(
        _ stands: [MarketStand<Item>], plan: MarketPlan, width: CGFloat, decoration: @escaping (Department) -> Decoration,
        @ViewBuilder tile: @escaping (Item) -> Tile
    ) {
        self.stands = stands
        self.plan = plan
        self.width = width
        self.decoration = decoration
        self.tile = tile
    }

    public var body: some View {
        let byDepartment = Dictionary(stands.map { ($0.department, $0) }) { first, _ in first }
        VStack(spacing: 0) {
            ForEach(Array(plan.rows.enumerated()), id: \.element.first?.department) { index, row in
                let edge = MarketEdge(isRising: index.isMultiple(of: 2), width: width)
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(row.enumerated()), id: \.element.department) { position, stand in
                        let start = offset(of: position, in: row)
                        let standWidth = unit * CGFloat(stand.columns)
                        standView(byDepartment[stand.department] ?? MarketStand(stand.department, items: []), columns: stand.columns)
                            .padding(.top, max(edge.height(at: start), edge.height(at: start + standWidth)) + 14)
                            .padding(.leading, position == 0 ? 0 : MarketEdge.lean)
                            .padding(.bottom, 16)
                            .frame(width: standWidth, alignment: .topLeading)
                            .frame(maxHeight: .infinity, alignment: .top)
                            .contentShape(.rect)
                            .modifier(decoration(stand.department))
                            .department(stand.department)
                            .id(stand.department)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: width, alignment: .topLeading)
                .frame(minHeight: plan.rowHeights.indices.contains(index) ? plan.rowHeights[index] : 0, alignment: .top)
                .background {
                    ForEach(Array(row.enumerated()), id: \.element.department) { position, stand in
                        MarketShape(edge: edge, cut: position == 0 ? nil : offset(of: position, in: row))
                            .fill(stand.department.surface)
                            .padding(.bottom, index == plan.rows.count - 1 ? -Metrics.overscroll : -Metrics.underlap - edge.drop)
                    }
                }
                // Unter der schrägen Kante der ersten Reihe und bis zum oberen Fensterrand.
                .background {
                    if index == 0, let first = row.first {
                        Rectangle().fill(first.department.surface)
                            .padding(EdgeInsets(top: -Metrics.overscroll, leading: -Metrics.overscroll, bottom: 0, trailing: -Metrics.overscroll))
                    }
                }
            }
        }
    }

    private var unit: CGFloat { width / CGFloat(plan.columns) }

    private func offset(of position: Int, in row: [MarketPlan.Stand]) -> CGFloat {
        unit * CGFloat(row.prefix(position).reduce(0) { $0 + $1.columns })
    }

    @ViewBuilder private func label(_ stand: MarketStand<Item>) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if stand.isDone { Image(systemName: "checkmark").fontWeight(.bold).accessibilityHidden(true) }
            Text(stand.department.title).minimumScaleFactor(0.8)
        }
        .lineLimit(1)
        .typeRole(.section, scale: 1.15, weight: .semibold)
        if let sum = stand.sum { Text(sum).typeRole(.section, weight: .regular) }
    }

    private func standView(_ stand: MarketStand<Item>, columns: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) { label(stand) }
                VStack(alignment: .leading, spacing: 0) { label(stand) }
            }
            .padding(.horizontal, Metrics.margin)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(stand.isDone ? "\(stand.department.title), fertig" : stand.department.title)
            .accessibilityValue(stand.sum?.spokenPrice ?? "")
            .accessibilityAddTraits(.isHeader)
            StandGrid(columns: columns, alignsTop: plan.imageHeight != nil || dynamicTypeSize.isAccessibilitySize) {
                ForEach(stand.items) { tile($0) }
            }
            .padding(.horizontal, Metrics.margin - MarketTile.inset)
        }
    }
}

/// Oberkante einer Reihe. Gefälle wie bei `DepartmentBand`, nur über das ganze Fenster gezogen.
struct MarketEdge {
    static let lean: CGFloat = 24
    var isRising: Bool
    var width: CGFloat
    var drop: CGFloat { min(width * 0.032, 38) }

    func height(at x: CGFloat) -> CGFloat {
        let share = width > 0 ? x / width : 0
        return drop * (isRising ? 1 - share : share)
    }
}

private struct MarketShape: Shape {
    let edge: MarketEdge
    let cut: CGFloat?

    nonisolated func path(in rect: CGRect) -> Path {
        let far = Metrics.overscroll
        let left = cut ?? -far
        let lean = cut == nil ? 0 : MarketEdge.lean
        // Über den Rand hinaus gerade weiter, sonst stiege die Kante unter der Seitenleiste ins Leere.
        func top(_ x: CGFloat) -> CGFloat { edge.height(at: min(max(x, 0), edge.width)) }
        var points = [CGPoint(x: left + lean, y: top(left + lean))]
        if cut == nil { points.append(CGPoint(x: 0, y: top(0))) }
        points += [
            CGPoint(x: edge.width, y: top(edge.width)), CGPoint(x: edge.width + far, y: top(edge.width)),
            CGPoint(x: edge.width + far, y: rect.height), CGPoint(x: left, y: rect.height),
        ]
        return Path { $0.addLines(points); $0.closeSubpath() }.offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

/// Gleich breite Spalten, jede Zeile auf gemeinsamer Standlinie.
private struct StandGrid: Layout {
    let columns: Int
    let alignsTop: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        return CGSize(width: width, height: lineHeights(width, subviews).reduce(0, +))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let column = bounds.width / CGFloat(columns)
        let heights = lineHeights(bounds.width, subviews)
        for (index, subview) in subviews.enumerated() {
            let line = index / columns
            let top = bounds.minY + heights.prefix(line).reduce(0, +)
            subview.place(
                at: CGPoint(x: bounds.minX + CGFloat(index % columns) * column, y: alignsTop ? top : top + heights[line]),
                anchor: alignsTop ? .topLeading : .bottomLeading, proposal: ProposedViewSize(width: column, height: nil))
        }
    }

    private func lineHeights(_ width: CGFloat, _ subviews: Subviews) -> [CGFloat] {
        stride(from: 0, to: subviews.count, by: columns).map { start in
            subviews[start..<min(start + columns, subviews.count)]
                .map { $0.sizeThatFits(ProposedViewSize(width: width / CGFloat(columns), height: nil)).height }.max() ?? 0
        }
    }
}

/// Artikel im breiten Layout. Unter dem Zeiger erscheint die Taste zum Abhaken.
public struct MarketTile: View {
    static let inset: CGFloat = 10
    @Environment(\.department) private var department
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var isHovered = false
    let item: ItemContent
    let plan: MarketPlan
    let isSelected: Bool
    let check: (() -> Void)?
    let action: () -> Void

    /// - Parameter check: Zusätzliche Taste unter dem Zeiger, `nil` wenn schon `action` abhakt.
    public init(_ item: ItemContent, plan: MarketPlan, isSelected: Bool = false, check: (() -> Void)? = nil, action: @escaping () -> Void) {
        self.item = item
        self.plan = plan
        self.isSelected = isSelected
        self.check = check
        self.action = action
    }

    public var body: some View {
        Group {
            if let height = plan.imageHeight, !dynamicTypeSize.isAccessibilitySize {
                ItemButton(item: item, action: action) {
                    VStack(alignment: .leading, spacing: 6) {
                        ViewThatFits(in: .horizontal) {
                            ItemImage(item, fitting: CGSize(width: height * 1.5, height: height))
                            ItemImage(item, fitting: CGSize(width: height, height: height))
                            ItemImage(item, fitting: CGSize(width: height * 0.75, height: height))
                        }
                        .frame(height: height, alignment: .bottomLeading)
                        text
                    }
                    .padding(.horizontal, Self.inset)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if dynamicTypeSize.isAccessibilitySize {
                DenseItem(item, action: action).padding(.horizontal, Self.inset)
            } else {
                ItemButton(item: item, action: action) {
                    HStack(spacing: 10 * plan.scale) {
                        ItemImage(item, fitting: CGSize(width: 54 * plan.scale, height: 54 * plan.scale))
                            .frame(width: 54 * plan.scale, height: 54 * plan.scale, alignment: .bottom)
                        VStack(alignment: .leading, spacing: 1) {
                            FittingName(
                                name: item.name, role: .nameDense, scales: [1, 0.92, 0.85, 0.78].map { $0 * plan.scale }, isStruck: item.state == .inCart)
                            SecondLine(item: item, role: .quantityDense).lineLimit(3)
                        }
                    }
                    .padding(.horizontal, Self.inset)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, minHeight: 66 * plan.scale, alignment: .leading)
                }
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 18)
                .fill(department.ink)
                .opacity(isSelected ? 0.16 : isHovered ? 0.08 : 0)
        }
        .overlay {
            // Nicht nur Farbe: Die Auswahl bleibt auch mit erhöhtem Kontrast und ohne Farbsehen erkennbar.
            if isSelected { RoundedRectangle(cornerRadius: 18).strokeBorder(department.ink, lineWidth: 2) }
        }
        .overlay(alignment: .topTrailing) {
            if isHovered, let check {
                Button(action: check) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(department.surface)
                        .frame(width: 34, height: 34)
                        .background(department.ink, in: .circle)
                        .padding(5)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true)
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .onHover { isHovered = $0 }
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 2) {
            FittingName(name: item.name, role: .name, scales: [1, 0.88, 0.76, 0.68].map { $0 * plan.scale }, isStruck: item.state == .inCart)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { details }.fixedSize()
                VStack(alignment: .leading, spacing: 0) { details }
            }
        }
    }

    @ViewBuilder private var details: some View {
        SecondLine(item: item, role: .quantity)
        if let price = item.price, !item.isHole { Text(price).typeRole(.quantity, weight: .regular) }
    }
}

/// Der nächste Artikel auf der eigenen Fläche neben oder über dem Marktstand. Steht fest, damit der Haken unter dem Daumen bleibt.
public struct StageItem: View {
    @Environment(\.department) private var department
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let item: ItemContent
    let isTall: Bool
    let action: () -> Void

    /// - Parameter isTall: Ware unter dem Namen (quer), sonst daneben (hoch).
    public init(_ item: ItemContent, isTall: Bool, action: @escaping () -> Void) {
        self.item = item
        self.isTall = isTall
        self.action = action
    }

    public var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            ScrollView { CurrentItem(item, isDense: false, action: action) }.scrollBounceBehavior(.basedOnSize)
        } else {
            ItemButton(item: item, action: action) {
                VStack(alignment: .leading, spacing: 0) {
                    FittingName(name: item.name, role: .current, scales: [1.35, 1.15, 1, 0.85, 0.7], isStruck: item.state == .inCart)
                    HStack(spacing: 10) {
                        Text(item.secondLine).typeRole(.currentDetail, scale: 1.2)
                        if let price = item.price, !item.isHole { Text(price).typeRole(.currentDetail, scale: 1.2, weight: .regular) }
                    }
                    if isTall {
                        Spacer(minLength: 12)
                        picture.frame(maxWidth: .infinity)
                        Spacer(minLength: 12)
                        checkmark.frame(maxWidth: .infinity, alignment: .trailing)
                    } else {
                        HStack(alignment: .bottom) {
                            picture
                            Spacer(minLength: 12)
                            checkmark
                        }
                        .padding(.top, 10)
                    }
                }
                .padding(.horizontal, Metrics.margin)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    private var picture: some View {
        GeometryReader { proxy in
            ItemImage(item, fitting: proxy.size)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isTall ? .center : .bottomLeading)
        }
    }

    private var checkmark: some View {
        Image(systemName: "checkmark")
            .font(.system(size: 48, weight: .semibold))
            .foregroundStyle(department.surface)
            .frame(width: 120, height: 120)
            .background(department.ink, in: .circle)
    }
}
#endif
