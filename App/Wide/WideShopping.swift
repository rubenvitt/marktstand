import MarktstandCore
import MarktstandDesign
import MarktstandStore
import SwiftUI

/// Einkaufsmodus im breiten Fenster: der ganze Marktstand, alle Artikel gleich groß.
/// Nichts wandert unter dem Finger weg, Löcher und fertige Stände bleiben stehen.
struct WideShopping: View {
    let sections: [ListSection]
    let prices: [String: Price]
    let toggle: (ListEntry, ListSection) -> Void
    let close: () -> Void

    @Environment(\.isPlain) private var isPlain
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .title3) private var textScale: CGFloat = 1
    @State private var board = CGSize.zero

    var body: some View {
        let department = sections.first?.department ?? .produce
        VStack(spacing: 0) {
            header
                .background { Rectangle().fill(department.surface).padding(EdgeInsets(top: -1000, leading: -1000, bottom: 0, trailing: -1000)) }
                .department(department)
                .zIndex(1)
            boardView
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onGeometryChange(for: CGSize.self, of: \.size) { board = $0 }
        }
    }

    private var header: some View {
        let entries = sections.flatMap(\.entries)
        let done = entries.count { !$0.isOpen }
        return VStack(alignment: .leading, spacing: 0) {
            ScreenHeader("\(done) von \(entries.count)", sum: PriceSum(entries, prices).text.map { "noch \($0)" }, isInline: true) {
                GlassIconButton("Einkauf beenden", systemImage: "xmark", action: close)
            }
            if done == entries.count {
                NoticeLine("Alles im Korb.", actionTitle: "Einkauf beenden", action: close)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var boardView: some View {
        // Abgehaktes zählt mit: So bleibt die Aufteilung während des ganzen Einkaufs dieselbe.
        let plan = MarketPlan(
            sections.map { ($0.department, $0.entries.count) }, in: board, textScale: textScale,
            isPlain: isPlain, isAccessibilitySize: dynamicTypeSize.isAccessibilitySize, denseWidth: 235)
        return ScrollView {
            if board.width > 0 {
                MarketBoard(
                    sections.map { MarketStand($0.department, isDone: $0.isDone, items: $0.entries) }, plan: plan, width: board.width,
                    decoration: { _ in EmptyModifier() }
                ) { entry in
                    MarketTile(entry.content(entry.isOpen ? .open : .inCart, prices: prices), plan: plan) {
                        if let section = sections.first(where: { $0.department == entry.department }) { toggle(entry, section) }
                    }
                    .accessibilityIdentifier("shopping-item")
                }
            }
        }
        .scrollEdgeEffectHidden()
        .scrollClipDisabled()
        .scrollBounceBehavior(.basedOnSize)
    }
}
