import MarktstandCore
import MarktstandDesign
import MarktstandStore
import SwiftUI

/// Einkaufsmodus: Jeder Artikel ist gleich groß und direkt abhakbar.
struct ShoppingScreen: View {
    let model: AppModel
    let list: ShoppingList
    let library: ArticleLibrary
    let trip: ShoppingTrip
    let isWide: Bool
    /// Offenes und alles, was bei diesem Einkauf in den Korb kam.
    let items: [Item]
    let close: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Folgt `inCart` 0,8 s nach dem letzten Tipp. Nur danach klappen fertige Abteilungen zu.
    @State private var settled: Set<String> = []
    @State private var lastTap: (id: String, department: Department)?
    @State private var expanded: Set<Department> = []
    @State private var finished = 0
    @State private var frames = RowFrames()

    /// Absichtlich nicht beobachtet: Rahmen ändern sich beim Scrollen ständig und sollen nichts neu zeichnen.
    private final class RowFrames {
        var rows: [String: CGRect] = [:]
        var viewport: CGFloat = 0
        /// Wartet auf das Layout nach `settle`.
        var scroll: (() -> Void)?
    }

    init(
        model: AppModel, list: ShoppingList, library: ArticleLibrary, trip: ShoppingTrip, isWide: Bool, items: [Item],
        close: @escaping () -> Void
    ) {
        self.model = model
        self.list = list
        self.library = library
        self.trip = trip
        self.isWide = isWide
        self.items = items
        self.close = close
        _settled = State(initialValue: Self.inCart(sections(of: items, library: library)))
    }

    private static func inCart(_ sections: [ListSection]) -> Set<String> {
        Set(sections.flatMap(\.entries).filter { !$0.isOpen }.map(\.id))
    }

    var body: some View {
        let sections = sections(of: items, library: library)
        let entries = sections.flatMap(\.entries)
        let inCart = Self.inCart(sections)
        Group {
            if isWide {
                WideShopping(sections: sections, prices: model.visiblePrices, toggle: toggle, close: close)
                    // Wird das Fenster schmal, sind fertige Abteilungen schon zugeklappt.
                    .onChange(of: inCart) {
                        settled = inCart
                        lastTap = nil
                    }
            } else {
                bands(sections, entries, inCart: inCart)
            }
        }
        .sensoryFeedback(Haptics.departmentDone, trigger: finished)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private func bands(_ sections: [ListSection], _ entries: [ListEntry], inCart: Set<String>) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    DepartmentBand(sections.first?.department ?? .produce, edge: .flat, isLast: sections.isEmpty) {
                        ScreenHeader(
                            "\(inCart.count) von \(entries.count)",
                            sum: PriceSum(entries, model.visiblePrices).text.map { "noch \($0)" }, isInline: true
                        ) {
                            GlassIconButton("Einkauf beenden", systemImage: "xmark", action: close)
                        }
                        if inCart.count == entries.count {
                            NoticeLine("Alles im Korb.", actionTitle: "Einkauf beenden", action: close)
                        }
                    }
                    ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                        band(section, index: index, isLast: index == sections.count - 1)
                    }
                }
                // Meldet sich erst, wenn die neue Anordnung steht. Vorher rechnet `scrollTo` noch mit der alten.
                .onGeometryChange(for: Set<String>.self) { [settled] _ in settled } action: { _ in
                    frames.scroll?()
                    frames.scroll = nil
                }
            }
            .coordinateSpace(.named("shopping"))
            .scrollEdgeEffectHidden()
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { frames.viewport = $0 }
            .task(id: inCart) {
                guard inCart != settled else { return }
                try? await Task.sleep(for: Motion.settleDelay)
                guard !Task.isCancelled else { return }
                settle(inCart, sections, proxy)
            }
        }
    }

    @ViewBuilder private func band(_ section: ListSection, index: Int, isLast: Bool) -> some View {
        let edge = BandEdge.at(index + 1)
        let isDone = section.entries.allSatisfy { settled.contains($0.id) }
        if isDone {
            FinishedDepartmentStrip(
                section.department, count: section.entries.count, edge: edge,
                isExpanded: expanded.contains(section.department), isLast: isLast
            ) {
                withAnimation(Motion.layout(reduceMotion: reduceMotion)) { expanded.formSymmetricDifference([section.department]) }
            }
            .id(section.department)
        }
        if !isDone || expanded.contains(section.department) {
            DepartmentBand(section.department, edge: edge, title: isDone ? nil : section.department.title, isLast: isLast) {
                ItemGrid {
                    ForEach(section.entries) { entry in
                        let content = entry.content(entry.isOpen ? .open : .inCart, prices: model.visiblePrices)
                        tracked(entry.id) {
                            if trip.isDense {
                                DenseItem(content) { toggle(entry, in: section) }
                            } else {
                                LargeItem(content) { toggle(entry, in: section) }
                            }
                        }
                        .accessibilityIdentifier("shopping-item")
                    }
                }
            }
        }
    }

    private func tracked(_ id: String, @ViewBuilder content: () -> some View) -> some View {
        content()
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("shopping")) } action: { frames.rows[id] = $0 }
            .id(id)
    }

    private func toggle(_ entry: ListEntry, in section: ListSection) {
        lastTap = (entry.id, section.department)
        model.perform {
            if entry.isOpen {
                try model.store.check(entry.items)
                if section.entries.allSatisfy({ !$0.isOpen || $0.id == entry.id }) { finished += 1 }
            } else {
                try model.store.takeBack(entry.items)
            }
        }
    }

    /// Klappt Fertiges zu. Die angetippte Reihe bleibt dabei, wo sie ist.
    private func settle(_ inCart: Set<String>, _ sections: [ListSection], _ proxy: ScrollViewProxy) {
        let tap = lastTap
        withAnimation(Motion.layout(reduceMotion: reduceMotion)) { settled = inCart }
        lastTap = nil
        guard let tap, let frame = frames.rows[tap.id], let section = sections.first(where: { $0.department == tap.department })
        else { return }
        // Was nach dem Umbau an der Stelle des Fingers stehen soll: die Reihe selbst oder der Streifen einer fertigen Abteilung.
        let target: (id: AnyHashable, height: CGFloat)
        if section.isDone {
            guard !expanded.contains(tap.department) else { return }
            target = (tap.department, FinishedDepartmentStrip.minHeight)
        } else {
            target = (tap.id, frame.height)
        }
        guard frames.viewport > target.height else { return }
        let anchor = UnitPoint(x: 0, y: min(max(frame.minY / (frames.viewport - target.height), 0), 1))
        frames.scroll = {
            withAnimation(Motion.layout(reduceMotion: reduceMotion)) { proxy.scrollTo(target.id, anchor: anchor) }
        }
    }
}
