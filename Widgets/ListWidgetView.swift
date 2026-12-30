import MarktstandDesign
import MarktstandStore
import SwiftUI
import WidgetKit

/// Wie in der App gewählt. Den Hintergrund des Widgets erreicht die Umgebung des Inhalts nicht sicher, deshalb setzt ihn jede Fläche selbst.
private var isPlain: Bool { SharedState.look == .plain }

struct ListWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: WidgetEntry

    var body: some View {
        content
            .environment(\.isMonochrome, renderingMode != .fullColor)
            .environment(\.isPlain, isPlain)
            // Die Fläche wächst nicht mit, größere Schrift schnitte nur mehr ab.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    @ViewBuilder private var content: some View {
        switch entry.content {
        case .hint(let text):
            HintView(text: text).widgetURL(URL(string: "marktstand://"))
        case .glance(let glance):
            Group {
                switch family {
                case .accessoryCircular: CircularView(glance: glance)
                case .accessoryRectangular: RectangularView(glance: glance)
                case .accessoryInline: InlineView(glance: glance)
                case .systemLarge where glance.openCount > 0: LargeView(glance: glance)
                case _ where glance.openCount > 0: ColumnsView(glance: glance)
                default: DoneView(glance: glance)
                }
            }
            .widgetURL(SharedState.url(forList: glance.listID))
        }
    }
}

// MARK: - Bausteine

/// Ring, der sich beim Tippen sofort füllt. Das Ziel ist größer als das Zeichen, daneben öffnet der Tipp die Liste.
private struct CheckRing: View {
    let entry: ListEntry
    var size: CGFloat = 26
    var width: CGFloat = 44

    var body: some View {
        Toggle(isOn: false, intent: CheckEntryIntent(entry)) { Text("\(entry.name) abhaken") }
            .toggleStyle(RingStyle(size: size, width: width))
            // Sonst liefe die Animation des alten Hakens am nachgerückten Artikel weiter.
            .id(entry.id)
    }

    private struct RingStyle: ToggleStyle {
        let size: CGFloat
        let width: CGFloat

        func makeBody(configuration: Configuration) -> some View {
            ZStack {
                Circle().strokeBorder(lineWidth: size * 0.1)
                if configuration.isOn { Image(systemName: "checkmark").font(.system(size: size * 0.5, weight: .bold)) }
            }
            .frame(width: size, height: size)
            .frame(width: width, height: 44)
            .contentShape(.rect)
            .accessibilityElement(children: .ignore)
            .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
        }
    }
}

/// Name und Menge. Beides verschwindet, wenn das gesperrte iPhone Inhalte verbergen soll.
private struct EntryText: View {
    let entry: ListEntry
    var scale: CGFloat = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(entry.name).typeRole(.nameDense, scale: scale).lineLimit(1).minimumScaleFactor(0.65)
            if !entry.detail.isEmpty { Text(entry.detail).typeRole(.quantityDense).lineLimit(1).minimumScaleFactor(0.8) }
        }
        .privacySensitive()
        .accessibilityElement(children: .combine)
    }
}

/// Abteilungsflächen. Auf Glas und in Einfarbig entfernt das System sie, dann trennen sie sich nur noch durch Helligkeit.
private struct Surfaces<Shapes: View>: ViewModifier {
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @ViewBuilder let shapes: (_ isTinted: Bool) -> Shapes

    func body(content: Content) -> some View {
        content
            .background { if !showsBackground { shapes(true) } }
            .containerBackground(for: .widget) { shapes(false).environment(\.isPlain, isPlain) }
    }
}

extension Department {
    fileprivate func fill(_ index: Int, isTinted: Bool) -> AnyShapeStyle {
        isTinted ? AnyShapeStyle(.white.opacity(index.isMultiple(of: 2) ? 0 : 0.12)) : AnyShapeStyle(surface)
    }
}

// MARK: - Klein und mittel

/// Eine bis drei Waren nebeneinander, getrennt durch einen steilen Schnitt, wo die Abteilung wechselt.
private struct ColumnsView: View {
    @Environment(\.widgetFamily) private var family
    let glance: Glance

    private var entries: [ListEntry] { Array(glance.entries.prefix(family == .systemSmall ? 1 : 3)) }

    /// Die erste Spalte trägt auch den Stand und ist breiter.
    private func widths(in width: CGFloat) -> [CGFloat] {
        switch entries.count {
        case 1: [width]
        case 2: [width / 2, width / 2]
        default: [width * 0.4, width * 0.3, width * 0.3]
        }
    }

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                ForEach(Array(zip(entries, widths(in: proxy.size.width)).enumerated()), id: \.element.0.id) { index, column in
                    self.column(column.0, isFirst: index == 0).frame(width: column.1)
                }
            }
        }
        .modifier(Surfaces { isTinted in
            GeometryReader { proxy in
                let widths = widths(in: proxy.size.width)
                ForEach(Array(cuts.enumerated()), id: \.offset) { index, cut in
                    SteepCut(x: widths.prefix(cut).reduce(0, +)).fill(entries[cut].department.fill(index, isTinted: isTinted))
                }
            }
        })
    }

    /// Spalten, an denen eine neue Abteilung beginnt.
    private var cuts: [Int] { entries.indices.filter { $0 == 0 || entries[$0].department != entries[$0 - 1].department } }

    private func column(_ entry: ListEntry, isFirst: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                if isFirst { Text(glance.countText).typeRole(.nameDense, scale: 0.9).lineLimit(1).minimumScaleFactor(0.7) }
                Spacer(minLength: 0)
                if glance.isWritable { CheckRing(entry: entry).padding(.trailing, -9) }
            }
            .frame(height: 44)
            Spacer(minLength: 0)
            GeometryReader { proxy in
                ItemImage(.of(entry.artwork), fitting: CGSize(width: min(proxy.size.width, 96), height: proxy.size.height))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
            .privacySensitive()
            EntryText(entry: entry).padding(.top, 6)
        }
        .padding(EdgeInsets(top: 6, leading: isFirst ? 16 : 12, bottom: 13, trailing: 10))
        .department(entry.department)
    }
}

/// Fläche ab `x` bis zum rechten Rand mit steiler linker Kante.
private struct SteepCut: Shape {
    let x: CGFloat

    nonisolated func path(in rect: CGRect) -> Path {
        guard x > 0 else { return Path(rect) }
        return Path {
            $0.addLines([
                CGPoint(x: x + 5, y: 0), CGPoint(x: rect.width, y: 0), CGPoint(x: rect.width, y: rect.height), CGPoint(x: x - 5, y: rect.height),
            ])
            $0.closeSubpath()
        }
    }
}

// MARK: - Groß

/// Kopf und bis zu fünf Reihen in den Flächen der Abteilungen.
private struct LargeView: View {
    let glance: Glance

    private typealias Row = (department: Department, entries: [ListEntry])
    private typealias Band = (department: Department, rows: Int)

    private static let header: CGFloat = 50

    /// Einzelware bekommt die ganze Reihe, sonst stehen zwei nebeneinander.
    private func rows(in height: CGFloat) -> [Row] {
        let all = glance.sections.flatMap { section in
            stride(from: 0, to: section.entries.count, by: 2).map {
                (section.department, Array(section.entries[$0..<min($0 + 2, section.entries.count)]))
            }
        }
        return Array(all.prefix(max(1, Int((height - Self.header) / 56))))
    }

    private func bands(_ rows: [Row]) -> [Band] {
        rows.reduce(into: []) { bands, row in
            if bands.last?.department == row.department { bands[bands.count - 1].rows += 1 } else { bands.append((row.department, 1)) }
        }
    }

    private func rowHeight(_ count: Int, in height: CGFloat) -> CGFloat { min(80, (height - Self.header - 6) / CGFloat(count)) }

    var body: some View {
        GeometryReader { proxy in
            let rows = rows(in: proxy.size.height)
            let height = rowHeight(rows.count, in: proxy.size.height)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(glance.listName).typeRole(.name).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer()
                    Text(glance.countText).typeRole(.quantity).layoutPriority(1)
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .frame(height: Self.header)
                .department(rows[0].department)
                ForEach(rows, id: \.entries[0].id) { row in
                    HStack(spacing: 0) {
                        ForEach(row.entries) { tile($0, rowHeight: height).frame(maxWidth: .infinity) }
                    }
                    .padding(.leading, 16)
                    .padding(.trailing, 6)
                    .frame(height: height)
                    .department(row.department)
                }
            }
        }
        .modifier(Surfaces { isTinted in
            GeometryReader { proxy in
                let rows = rows(in: proxy.size.height)
                let height = rowHeight(rows.count, in: proxy.size.height)
                let bands = bands(rows)
                ForEach(Array(bands.enumerated()), id: \.offset) { index, band in
                    let top = index == 0 ? 0 : Self.header + height * CGFloat(bands.prefix(index).reduce(0) { $0 + $1.rows }) - 8
                    // Deckende Flächen laufen bis unten durch, durchscheinende dürfen sich nicht überlagern.
                    let bottom = isTinted && index < bands.count - 1
                        ? Self.header + height * CGFloat(bands.prefix(index + 1).reduce(0) { $0 + $1.rows }) : proxy.size.height
                    BandShape(edge: .at(index))
                        .fill(band.department.fill(index, isTinted: isTinted))
                        .frame(height: bottom - top)
                        .offset(y: top)
                }
            }
        })
    }

    private func tile(_ entry: ListEntry, rowHeight: CGFloat) -> some View {
        HStack(spacing: 0) {
            ItemImage(.of(entry.artwork), fitting: CGSize(width: 42, height: min(rowHeight - 12, 50)))
                .frame(width: 42)
                .privacySensitive()
            EntryText(entry: entry, scale: 0.9).padding(.leading, 7).frame(maxWidth: .infinity, alignment: .leading)
            if glance.isWritable { CheckRing(entry: entry, size: 24, width: 38) }
        }
    }
}

// MARK: - Leer und Hinweis

private struct DoneView: View {
    let glance: Glance

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Image(systemName: "checkmark").font(.system(size: 28, weight: .bold)).widgetAccentable()
            Spacer(minLength: 0)
            Text(glance.countText).typeRole(.nameDense)
            Text(glance.listName).typeRole(.quantityDense).lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(16)
        .department(.produce)
        .containerBackground(for: .widget) { Rectangle().fill(Department.produce.surface).environment(\.isPlain, isPlain) }
    }
}

private struct HintView: View {
    @Environment(\.widgetFamily) private var family
    let text: String

    var body: some View {
        switch family {
        case .accessoryInline: Label("Einkaufsliste öffnen", systemImage: "cart")
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "cart").font(.title2)
            }
            .accessibilityLabel(text)
            .containerBackground(.clear, for: .widget)
        case .accessoryRectangular:
            Text(text).font(.caption).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .containerBackground(.clear, for: .widget)
        default:
            VStack(alignment: .leading) {
                Image(systemName: "cart").font(.system(size: 26, weight: .semibold))
                Spacer(minLength: 0)
                Text(text).typeRole(.quantityDense).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(16)
            .department(.other)
            .containerBackground(for: .widget) { Rectangle().fill(Department.other.surface).environment(\.isPlain, isPlain) }
        }
    }
}

// MARK: - Sperrbildschirm

/// Nur Zahlen, die dürfen auch gesperrt zu sehen sein.
private struct CircularView: View {
    let glance: Glance

    var body: some View {
        Group {
            if let trip = glance.tripCount {
                Gauge(value: Double(trip - glance.openCount), in: 0...Double(max(trip, 1))) {
                    Image(systemName: "cart")
                } currentValueLabel: {
                    Text("\(glance.openCount)")
                }
                .gaugeStyle(.accessoryCircularCapacity)
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        Image(systemName: glance.openCount == 0 ? "checkmark" : "cart").font(.system(size: 15, weight: .semibold))
                        if glance.openCount > 0 { Text("\(glance.openCount)").font(.system(size: 22, weight: .bold)).fontWidth(.condensed) }
                    }
                }
            }
        }
        .widgetAccentable()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(glance.listName)
        .accessibilityValue(glance.countText)
        .containerBackground(.clear, for: .widget)
    }
}

private struct RectangularView: View {
    let glance: Glance

    var body: some View {
        HStack(spacing: 10) {
            if let entry = glance.entries.first {
                ItemImage(.of(entry.artwork), fitting: CGSize(width: 52, height: 48)).privacySensitive()
                VStack(alignment: .leading, spacing: 0) {
                    Text(glance.countText).font(.system(size: 13, weight: .medium))
                    Text(entry.name).font(.system(size: 18, weight: .bold)).fontWidth(.condensed)
                        .minimumScaleFactor(0.7).widgetAccentable().privacySensitive()
                    if !entry.detail.isEmpty { Text(entry.detail).font(.system(size: 13)).privacySensitive() }
                }
                .lineLimit(1)
            } else {
                Image(systemName: "checkmark").font(.title2).widgetAccentable()
                VStack(alignment: .leading) {
                    Text(glance.countText).font(.headline)
                    Text(glance.listName).font(.caption).lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .containerBackground(.clear, for: .widget)
    }
}

private struct InlineView: View {
    @Environment(\.redactionReasons) private var redactionReasons
    let glance: Glance

    var body: some View {
        // In einer Zeile bliebe von einem verborgenen Namen nichts übrig, dann steht dort nur die Zahl.
        if let entry = glance.entries.first, !redactionReasons.contains(.privacy) {
            Label(glance.openCount == 1 ? entry.name : "\(entry.name) und \(glance.openCount - 1) mehr", systemImage: "cart")
        } else {
            Label(glance.countText, systemImage: glance.openCount == 0 ? "checkmark" : "cart")
        }
    }
}
