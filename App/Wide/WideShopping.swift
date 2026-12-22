import MarktstandCore
import MarktstandDesign
import MarktstandStore
import SwiftUI

/// Einkaufsmodus im breiten Fenster: links (hoch: oben) steht der nächste Artikel mit dem großen Haken fest,
/// daneben der ganze Marktstand. Nichts wandert unter dem Finger weg, Löcher und fertige Stände bleiben stehen.
struct WideShopping: View {
    let sections: [ListSection]
    let prices: [String: Price]
    let current: String?
    let toggle: (ListEntry, ListSection, _ isCurrent: Bool) -> Void
    let close: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .title3) private var textScale: CGFloat = 1
    @State private var size = CGSize.zero

    var body: some View {
        let entries = sections.flatMap(\.entries)
        let isLandscape = size.width > size.height
        let stage = isLandscape ? min(max(size.width * 0.32, 320), 460) : max(260, size.height * 0.32)
        let board = isLandscape ? CGSize(width: size.width - stage - StageShape.lean, height: size.height) : CGSize(width: size.width, height: size.height - stage)
        let layout = isLandscape ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        layout {
            stageView(entries, isTall: isLandscape)
                .frame(width: isLandscape ? stage : nil, height: isLandscape ? nil : stage)
                .zIndex(1)
            if size.width > 0 { boardView(board).padding(.leading, isLandscape ? StageShape.lean : 0) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self, of: \.size) { size = $0 }
    }

    private func stageView(_ entries: [ListEntry], isTall: Bool) -> some View {
        let section = sections.first { $0.entries.contains { $0.id == current } }
        let entry = section?.entries.first { $0.id == current }
        let department = section?.department ?? .produce
        let done = entries.count { !$0.isOpen }
        return VStack(alignment: .leading, spacing: 0) {
            ScreenHeader("\(done) von \(entries.count)", sum: PriceSum(entries, prices).text.map { "noch \($0)" }, isInline: true) {
                GlassIconButton("Einkauf beenden", systemImage: "xmark", action: close)
            }
            if let entry, let section {
                DepartmentLabel(department.title).padding(.top, isTall ? 24 : 4)
                StageItem(entry.content(entry.isOpen ? .open : .inCart, prices: prices), isTall: isTall) { toggle(entry, section, true) }
                    .accessibilityIdentifier("current")
                    .id(entry.id)
                    .transition(Motion.itemGrowth(reduceMotion: reduceMotion))
            } else {
                Spacer()
                NoticeLine("Alles im Korb.", actionTitle: "Einkauf beenden", action: close)
                Spacer()
            }
        }
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { StageShape(isTall: isTall).fill(department.surface).ignoresSafeArea() }
        .department(department)
    }

    private func boardView(_ size: CGSize) -> some View {
        // Abgehaktes zählt mit: So bleibt die Aufteilung während des ganzen Einkaufs dieselbe.
        let plan = MarketPlan(
            sections.map { ($0.department, $0.entries.count) }, in: size, textScale: textScale,
            isAccessibilitySize: dynamicTypeSize.isAccessibilitySize, denseWidth: 235)
        return ScrollViewReader { proxy in
            ScrollView {
                MarketBoard(
                    sections.map { MarketStand($0.department, isDone: $0.isDone, items: $0.entries) }, plan: plan, width: size.width,
                    decoration: { _ in EmptyModifier() }
                ) { entry in
                    MarketTile(entry.content(entry.isOpen ? .open : .inCart, prices: prices), plan: plan, isSelected: entry.id == current) {
                        if let section = sections.first(where: { $0.department == entry.department }) { toggle(entry, section, false) }
                    }
                    .accessibilityIdentifier("shopping-item")
                }
            }
            .scrollEdgeEffectHidden()
            // Die Flächen laufen unter die schräge Kante des nächsten Artikels.
            .scrollClipDisabled()
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: current) {
                guard let department = sections.first(where: { $0.entries.contains { $0.id == current } })?.department else { return }
                // Ohne Anker: Scrollt nur, wenn der Stand nicht ganz zu sehen ist.
                withAnimation(Motion.layout(reduceMotion: reduceMotion)) { proxy.scrollTo(department) }
            }
        }
    }
}

/// Fläche des nächsten Artikels, zum Marktstand hin schräg geschnitten.
private struct StageShape: Shape {
    static let lean: CGFloat = 24
    let isTall: Bool

    nonisolated func path(in rect: CGRect) -> Path {
        Path {
            $0.addLines(isTall
                ? [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX + Self.lean, y: rect.minY), CGPoint(x: rect.maxX - 8, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)]
                : [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY + 22), CGPoint(x: rect.minX, y: rect.maxY - 8)])
            $0.closeSubpath()
        }
    }
}
