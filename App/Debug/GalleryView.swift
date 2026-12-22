#if DEBUG
import MarktstandDesign
import SwiftUI

/// Alle Bausteine in den Bildschirmen des Entwurfs. Direktstart: `-gallery liste-dicht`.
struct GalleryView: View {
    enum Screen: String, CaseIterable, Identifiable {
        case largeList = "liste-gross"
        case denseList = "liste-dicht"
        case recent = "zuletzt-gekauft"
        case shopping = "einkaufen"
        case shoppingLarge = "einkaufen-gross"
        case empty = "leer"
        case firstLaunch = "leer-erster-start"
        case undo = "rueckgaengig"
        case typing = "eingabe"
        case longNames = "lange-namen"
        case artwork = "bilder"

        var id: String { rawValue }
    }

    @State private var screen = UserDefaults.standard.string(forKey: "gallery").flatMap(Screen.init)

    var body: some View {
        if let screen {
            GalleryScreen(screen: screen) { self.screen = nil }.id(screen)
        } else {
            List(Screen.allCases) { screen in Button(screen.rawValue) { self.screen = screen } }
        }
    }
}

private struct Sample {
    let item: ItemContent
    let department: Department
    let cents: Int

    init(_ id: String, _ name: String, _ quantity: String, _ cents: Int, _ department: Department) {
        item = ItemContent(
            id: id, name: name, quantity: quantity, price: euro(cents), artwork: .seed(id) ?? .placeholder)
        self.department = department
        self.cents = cents
    }

    static let all = [
        Sample("tomaten", "Tomaten", "500 g", 199, .produce),
        Sample("bananen", "Bananen", "6 Stück", 179, .produce),
        Sample("aepfel", "Äpfel", "1 kg", 249, .produce),
        Sample("moehren", "Möhren", "1 kg", 129, .produce),
        Sample("gurke", "Gurke", "1 Stück", 89, .produce),
        Sample("vollkornbrot", "Vollkornbrot", "1, geschnitten", 249, .bakery),
        Sample("broetchen", "Brötchen", "8 Stück", 232, .bakery),
        Sample("haehnchenkeulen", "Hähnchenkeulen", "4 Stück", 549, .meat),
        Sample("salami", "Salami", "200 g", 279, .meat),
        Sample("milch", "Milch", "2 l", 238, .chilled),
        Sample("eier", "Eier", "10 Stück", 229, .chilled),
        Sample("butter", "Butter", "250 g", 199, .chilled),
        Sample("gouda", "Gouda", "400 g", 349, .chilled),
        Sample("joghurt", "Joghurt", "4 Becher", 276, .chilled),
        Sample("spaghetti", "Spaghetti", "500 g", 119, .pantry),
        Sample("passierte-tomaten", "Passierte Tomaten", "2 Flaschen", 198, .pantry),
        Sample("tomatenmark", "Tomatenmark", "1 Tube", 95, .pantry),
        Sample("basmatireis", "Basmatireis", "1 kg", 279, .pantry),
        Sample("kaffee", "Kaffee", "500 g", 699, .pantry),
        Sample("olivenoel", "Olivenöl", "750 ml", 799, .pantry),
        Sample("mineralwasser", "Mineralwasser", "6 Flaschen", 294, .drinks),
        Sample("orangensaft", "Orangensaft", "1 l", 219, .drinks),
        Sample("zahnpasta", "Zahnpasta", "1", 145, .drugstore),
        Sample("toilettenpapier", "Toilettenpapier", "8 Rollen", 395, .drugstore),
        Sample("shampoo", "Shampoo", "1", 225, .drugstore),
    ]

    static func groups(_ samples: [Sample]) -> [(department: Department, samples: [Sample])] {
        Department.allCases.compactMap { department in
            let matching = samples.filter { $0.department == department }
            return matching.isEmpty ? nil : (department, matching)
        }
    }
}

private func euro(_ cents: Int) -> String { "ca.\u{A0}\(cents / 100),\(String(format: "%02d", cents % 100))\u{A0}€" }

private struct GalleryScreen: View {
    let screen: GalleryView.Screen
    let close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var text = ""
    @FocusState private var isTyping: Bool
    /// Im Korb oder draufgelegt.
    @State private var marked: Set<String> = []
    /// Folgt `marked` 0,8 s nach dem letzten Tipp.
    @State private var settled: Set<String> = []
    @State private var expanded: Set<Department> = []
    @State private var showsUndo = false

    private static let largeIDs = ["tomaten", "bananen", "vollkornbrot", "milch", "eier", "zahnpasta"]
    private static let recentIDs = [
        "aepfel", "moehren", "gurke", "broetchen", "salami", "butter", "gouda", "joghurt", "spaghetti",
        "basmatireis", "kaffee", "olivenoel", "mineralwasser", "orangensaft", "toilettenpapier", "shampoo",
    ]
    private static let emptyIDs = [
        "broetchen", "salami", "butter", "gouda", "kaffee", "olivenoel", "toilettenpapier", "shampoo",
    ]
    private static let inCart: Set = [
        "tomaten", "bananen", "aepfel", "moehren", "gurke", "vollkornbrot", "broetchen", "butter",
    ]

    init(screen: GalleryView.Screen, close: @escaping () -> Void) {
        self.screen = screen
        self.close = close
        let marked: Set<String> = switch screen {
        case .recent: ["aepfel"]
        case .shopping: Self.inCart
        case .shoppingLarge: ["tomaten", "bananen"]
        default: []
        }
        _marked = State(initialValue: marked)
        _settled = State(initialValue: marked)
        _showsUndo = State(initialValue: screen == .undo)
    }

    private func samples(_ ids: [String]) -> [Sample] { Sample.all.filter { ids.contains($0.item.id) } }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                switch screen {
                case .largeList, .undo, .typing: list(samples(Self.largeIDs), isDense: false)
                case .denseList: list(Sample.all, isDense: true)
                case .longNames: longNames
                case .recent: recent
                case .shopping: shopping(Sample.all, isDense: true)
                case .shoppingLarge: shopping(samples(Self.largeIDs), isDense: false)
                case .empty, .firstLaunch: empty
                case .artwork: artwork
                }
            }
        }
        .scrollEdgeEffectHidden()
        .safeAreaInset(edge: .bottom, spacing: 0) { bottom }
        .task(id: marked) {
            guard marked != settled else { return }
            try? await Task.sleep(for: Motion.settleDelay)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.layout(reduceMotion: reduceMotion)) { settled = marked }
        }
    }

    @ViewBuilder private var bottom: some View {
        VStack(spacing: 8) {
            if showsUndo {
                UndoNotice("Milch von der Liste genommen") { showsUndo = false }
            }
            switch screen {
            case .largeList, .denseList, .undo:
                EntryBar(text: $text, focus: $isTyping, onSubmit: {}, onRecent: {}, onShop: {})
            case .typing:
                EntryBar(text: $text, focus: $isTyping, onSubmit: {}, onClose: { isTyping = false })
                    .onAppear { isTyping = true }
            case .recent:
                EntryBar(text: $text, focus: $isTyping, onSubmit: {}, onClose: close)
            case .empty, .firstLaunch:
                EntryBar(text: $text, focus: $isTyping, onSubmit: {})
            case .shopping, .shoppingLarge, .longNames, .artwork:
                EmptyView()
            }
        }
    }

    private func toggle(_ id: String) { marked.formSymmetricDifference([id]) }

    private func content(_ sample: Sample, unmarked: ItemContent.State, marked markedState: ItemContent.State)
        -> ItemContent
    {
        var item = sample.item
        item.state = marked.contains(item.id) ? markedState : unmarked
        return item
    }

    private func sum(_ samples: [Sample]) -> String { euro(samples.reduce(0) { $0 + $1.cents }) }

    // MARK: Liste

    private func list(_ samples: [Sample], isDense: Bool) -> some View {
        let groups = Sample.groups(samples)
        return ForEach(Array(groups.enumerated()), id: \.element.department) { index, group in
            let groupSum = isDense ? sum(group.samples) : nil
            DepartmentBand(
                group.department, edge: .at(index), title: index == 0 ? nil : group.department.title,
                sum: groupSum, isLast: index == groups.count - 1
            ) {
                if index == 0 {
                    ScreenHeader(
                        "Wocheneinkauf", detail: "\(samples.count) Artikel", sum: "zusammen \(sum(samples))"
                    ) {
                        GlassIconButton("Liste teilen", systemImage: "person.2", action: close)
                    }
                    DepartmentLabel(group.department.title, sum: groupSum).padding(.top, isDense ? 8 : 16)
                }
                ItemGrid {
                    ForEach(group.samples, id: \.item.id) { sample in
                        if isDense {
                            DenseItem(sample.item) {}
                        } else {
                            LargeItem(sample.item, spansRow: group.samples.count == 1) {}
                        }
                    }
                }
            }
        }
    }

    // MARK: Zuletzt gekauft

    @ViewBuilder private var recent: some View {
        let count = 6 + marked.count
        let produce = samples(Self.recentIDs).filter { $0.department == .produce }
        DepartmentBand(.produce, edge: .flat) {
            ScreenHeader(
                "Zuletzt gekauft", detail: marked.isEmpty ? "Antippen, steht drauf" : "Drauf, jetzt \(count) Artikel")
            ItemGrid { ForEach(produce, id: \.item.id) { recentItem($0) } }.padding(.top, 8)
        }
        recentBands(samples(Self.recentIDs).filter { $0.department != .produce })
    }

    @ViewBuilder private func recentBands(_ samples: [Sample]) -> some View {
        let groups = Sample.groups(samples)
        DepartmentPairBand(.bakery, .meat, edge: .rising) {
            recentItem(groups[0].samples[0])
        } trailing: {
            recentItem(groups[1].samples[0])
        }
        ForEach(Array(groups.dropFirst(2).enumerated()), id: \.element.department) { index, group in
            DepartmentBand(group.department, edge: .at(index + 2), isLast: index == groups.count - 3) {
                ItemGrid { ForEach(group.samples, id: \.item.id) { recentItem($0) } }.padding(.top, 8)
            }
        }
    }

    private func recentItem(_ sample: Sample) -> some View {
        DenseItem(content(sample, unmarked: .available, marked: .added)) { toggle(sample.item.id) }
    }

    // MARK: Einkaufen

    @ViewBuilder private func shopping(_ samples: [Sample], isDense: Bool) -> some View {
        let groups = Sample.groups(samples)
        let isDone = { (group: [Sample]) in group.allSatisfy { settled.contains($0.item.id) } }
        let current = samples.first { !settled.contains($0.item.id) }?.item.id
        DepartmentBand(.produce, edge: .flat) {
            ScreenHeader(
                "\(marked.count) von \(samples.count)",
                sum: "noch \(sum(samples.filter { !marked.contains($0.item.id) }))", isInline: true
            ) {
                GlassIconButton("Einkauf beenden", systemImage: "xmark", action: close)
            }
        }
        ForEach(Array(groups.enumerated()), id: \.element.department) { index, group in
            let edge = BandEdge.at(index + 1)
            let isLast = index == groups.count - 1
            if isDone(group.samples) {
                FinishedDepartmentStrip(
                    group.department, count: group.samples.count, edge: edge,
                    isExpanded: expanded.contains(group.department), isLast: isLast
                ) {
                    withAnimation(Motion.layout(reduceMotion: reduceMotion)) {
                        expanded.formSymmetricDifference([group.department])
                    }
                }
            }
            if !isDone(group.samples) || expanded.contains(group.department) {
                DepartmentBand(
                    group.department, edge: edge,
                    title: isDone(group.samples) ? nil : group.department.title, isLast: isLast
                ) {
                    if let sample = group.samples.first(where: { $0.item.id == current }) {
                        CurrentItem(content(sample, unmarked: .open, marked: .inCart), isDense: isDense) {
                            toggle(sample.item.id)
                        }
                        .id(sample.item.id)
                        .transition(Motion.itemGrowth(reduceMotion: reduceMotion))
                    }
                    ItemGrid {
                        ForEach(group.samples.filter { $0.item.id != current }, id: \.item.id) { sample in
                            let item = content(sample, unmarked: .open, marked: .inCart)
                            if isDense {
                                DenseItem(item) { toggle(sample.item.id) }
                            } else {
                                LargeItem(item) { toggle(sample.item.id) }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: Leer, Bilder

    @ViewBuilder private var empty: some View {
        let isFirstLaunch = screen == .firstLaunch
        DepartmentBand(.produce, edge: .flat) {
            ScreenHeader("Wocheneinkauf", detail: "Noch nichts drauf") {
                GlassIconButton("Liste teilen", systemImage: "person.2", action: close)
            }
            EmptyListPrompt(isFirstLaunch: isFirstLaunch)
                .padding(.top, 34)
                .padding(.bottom, isFirstLaunch ? 74 : 22)
        }
        if isFirstLaunch {
            ForEach(Array([Department.bakery, .chilled, .pantry, .drugstore].enumerated()), id: \.element) {
                DepartmentBand($1, edge: .at($0 + 1), isLast: $0 == 3) { Color.clear.frame(height: 70) }
            }
        } else {
            DepartmentBand(.bakery, edge: .rising, title: "Zuletzt gekauft") {}
            recentBands(samples(Self.emptyIDs))
        }
    }

    /// Härtefälle: überlange Namen und Mengen in allen Artikelbausteinen.
    @ViewBuilder private var longNames: some View {
        let long = ItemContent(
            id: "lang", name: "Kartoffelpüreepulver", quantity: "3 Familienpackungen", price: "ca. 12,99 €",
            state: marked.contains("lang") ? .inCart : .open)
        let phrase = ItemContent(
            id: "satz", name: "Glutenfreies Vollkorntoastbrot ohne Zuckerzusatz", quantity: "1", state: .available)
        DepartmentBand(.produce, edge: .flat) {
            ScreenHeader("Grillfest bei den Nachbarn", detail: "3 Artikel")
        }
        DepartmentBand(.pantry, edge: .rising, title: "Dicht", sum: "ca. 12,99 €") {
            ItemGrid {
                DenseItem(long) { toggle("lang") }
                DenseItem(phrase) {}
            }
        }
        DepartmentBand(.sweets, edge: .falling, title: "Groß") {
            ItemGrid {
                LargeItem(long) { toggle("lang") }
                LargeItem(phrase, spansRow: true) {}
            }
        }
        DepartmentBand(.frozen, edge: .rising, title: "Aktuell", isLast: true) {
            CurrentItem(long, isDense: false) { toggle("lang") }
            CurrentItem(phrase, isDense: true) {}
        }
    }

    private var artwork: some View {
        let groups = Sample.groups(Sample.all)
        return ForEach(Array(groups.enumerated()), id: \.element.department) { index, group in
            DepartmentBand(group.department, edge: .at(index), isLast: index == groups.count - 1) {
                LazyVGrid(columns: Array(repeating: GridItem(), count: 5)) {
                    ForEach(group.samples, id: \.item.id) { ItemImage($0.item.artwork, size: 60) }
                }
                .padding(.vertical, 20)
            }
        }
    }
}
#endif
