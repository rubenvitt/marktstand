import SwiftUI

/// Schnittrichtung der Oberkante. Sie wechselt je Abteilung, die erste Fläche ist gerade.
public enum BandEdge: Sendable {
    case flat, rising, falling

    public static func at(_ index: Int) -> BandEdge {
        index == 0 ? .flat : index.isMultiple(of: 2) ? .falling : .rising
    }

    var flipped: BandEdge {
        switch self {
        case .flat: .flat
        case .rising: .falling
        case .falling: .rising
        }
    }

    /// Höhe der Kante links, bei 38 % der Breite und rechts.
    fileprivate var drops: (left: CGFloat, middle: CGFloat, right: CGFloat) {
        switch self {
        case .flat: (0, 0, 0)
        case .rising: (16, 9, 0)
        case .falling: (0, 4, 15)
        }
    }
}

/// Schräg geschnittene Fläche. Mit `cut` beginnt sie erst dort, mit steiler linker Kante.
public struct BandShape: Shape {
    let edge: BandEdge
    var cut: CGFloat?

    public init(edge: BandEdge, cut: CGFloat? = nil) {
        self.edge = edge
        self.cut = cut
    }

    public nonisolated func path(in rect: CGRect) -> Path {
        let drops = edge.drops
        let kink = rect.width * 0.38
        func top(_ x: CGFloat) -> CGFloat {
            x < kink
                ? drops.left + (drops.middle - drops.left) * x / kink
                : drops.middle + (drops.right - drops.middle) * (x - kink) / (rect.width - kink)
        }
        var points = [CGPoint(x: rect.width, y: drops.right), CGPoint(x: rect.width, y: rect.height)]
        if let cut {
            points += [
                CGPoint(x: cut, y: rect.height),
                CGPoint(x: cut + 4, y: min(60, rect.height)),
                CGPoint(x: cut + 16, y: top(cut + 16)),
            ]
        } else {
            points += [
                CGPoint(x: 0, y: rect.height), CGPoint(x: 0, y: drops.left), CGPoint(x: kink, y: drops.middle),
            ]
        }
        return Path { $0.addLines(points); $0.closeSubpath() }
            .offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

/// Abteilungsfläche. Untereinander in einen `VStack(spacing: 0)` stellen: Jede läuft 30 pt unter die nächste.
/// Kein `LazyVStack`, sonst fehlt der Unterstand, sobald eine Fläche ausgeladen wird.
public struct DepartmentBand<Content: View>: View {
    let department: Department
    let edge: BandEdge
    let title: String?
    let sum: String?
    let isLast: Bool
    let content: Content

    /// - Parameters:
    ///   - title: Beschriftung, bei der ersten (geraden) Fläche `nil` und stattdessen `DepartmentLabel` unter dem Kopf.
    ///   - isLast: Fläche läuft unten weiter, damit unter der Liste nichts durchscheint.
    public init(
        _ department: Department, edge: BandEdge, title: String? = nil, sum: String? = nil,
        isLast: Bool = false, @ViewBuilder content: () -> Content
    ) {
        self.department = department
        self.edge = edge
        self.title = title
        self.sum = sum
        self.isLast = isLast
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                DepartmentLabel(title, sum: sum).padding(.top, edge == .flat ? 0 : 19)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 6)
        .background { BandBackground(department: department, edge: edge, isLast: isLast) }
        .department(department)
    }
}

/// Zwei Einzelwaren benachbarter Abteilungen in einer Reihe, getrennt durch einen steilen Schnitt.
/// Ab AX1 und in der schlichten Ansicht stehen sie als zwei Flächen untereinander.
public struct DepartmentPairBand<Leading: View, Trailing: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.isPlain) private var isPlain
    @State private var width: CGFloat = 0
    let leadingDepartment: Department
    let trailingDepartment: Department
    let edge: BandEdge
    let isLast: Bool
    let leading: Leading
    let trailing: Trailing

    public init(
        _ leadingDepartment: Department, _ trailingDepartment: Department, edge: BandEdge, isLast: Bool = false,
        @ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing
    ) {
        self.leadingDepartment = leadingDepartment
        self.trailingDepartment = trailingDepartment
        self.edge = edge
        self.isLast = isLast
        self.leading = leading()
        self.trailing = trailing()
    }

    public var body: some View {
        if isPlain || dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: 0) {
                DepartmentBand(leadingDepartment, edge: edge) { ItemGrid { leading } }
                DepartmentBand(trailingDepartment, edge: edge.flipped, isLast: isLast) { ItemGrid { trailing } }
            }
        } else {
            ItemGrid(keepsColumns: true) {
                leading.department(leadingDepartment)
                trailing.department(trailingDepartment)
            }
            .padding(.bottom, 2)
            .background {
                BandBackground(department: leadingDepartment, edge: edge, isLast: isLast)
                BandBackground(
                    department: trailingDepartment, edge: edge, isLast: isLast,
                    cut: Metrics.secondColumn(in: width) - 20)
            }
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        }
    }
}

struct BandBackground: View {
    @Environment(\.isPlain) private var isPlain
    let department: Department
    let edge: BandEdge
    let isLast: Bool
    var cut: CGFloat?

    var body: some View {
        BandShape(edge: isPlain ? .flat : edge, cut: cut)
            .fill(department.surface)
            .padding(.top, edge == .flat ? -Metrics.overscroll : 0)
            .padding(.bottom, isLast ? -Metrics.overscroll : -Metrics.underlap)
            .overlay(alignment: .top) { if edge != .flat { PlainDivider() } }
    }
}

/// Name der Abteilung, rechts die Summe.
public struct DepartmentLabel: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.department) private var department
    let title: String
    let sum: String?

    public init(_ title: String, sum: String? = nil) {
        self.title = title
        self.sum = sum
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if title == department.title { DepartmentDot(department) }
            Text(title)
            if let sum, !dynamicTypeSize.isAccessibilitySize {
                Spacer()
                Text(sum).fontWeight(.regular)
            }
        }
        .typeRole(.section)
        .padding(.leading, Metrics.margin)
        .padding(.trailing, 16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(sum?.spokenPrice ?? "")
        .accessibilityAddTraits(.isHeader)
    }
}

/// Fertige Abteilung im Einkaufsmodus, zugeklappt auf einen Streifen.
public struct FinishedDepartmentStrip: View {
    public static let minHeight: CGFloat = 66
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let department: Department
    let count: Int
    let edge: BandEdge
    let isExpanded: Bool
    let isLast: Bool
    let toggle: () -> Void

    public init(
        _ department: Department, count: Int, edge: BandEdge, isExpanded: Bool = false, isLast: Bool = false,
        toggle: @escaping () -> Void
    ) {
        self.department = department
        self.count = count
        self.edge = edge
        self.isExpanded = isExpanded
        self.isLast = isLast
        self.toggle = toggle
    }

    public var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark").fontWeight(.semibold)
                Text(department.title)
                Spacer(minLength: 0)
                // Ab AX1 nur Haken und Name, sonst füllen fertige Abteilungen den Schirm. VoiceOver nennt den Rest.
                if !dynamicTypeSize.isAccessibilitySize {
                    Text("\(count) im Korb").fontWeight(.regular)
                    Image(systemName: "chevron.down")
                        .fontWeight(.medium)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                        .animation(Motion.layout(reduceMotion: reduceMotion), value: isExpanded)
                }
            }
            .typeRole(.section)
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 8)
            .frame(maxWidth: .infinity, minHeight: Self.minHeight)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits([.isButton, .isHeader])
        .accessibilityLabel("\(department.title), fertig")
        .accessibilityValue("\(count) im Korb, \(isExpanded ? "aufgeklappt" : "zugeklappt")")
        .accessibilityAction(named: isExpanded ? "Zuklappen" : "Aufklappen", toggle)
        .accessibilityAction(.default, toggle)
        .background { BandBackground(department: department, edge: edge, isLast: isLast) }
        .department(department)
    }
}
