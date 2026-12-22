import MarktstandCore
import MarktstandDesign
import MarktstandStore
import SwiftUI

/// Zustand eines Fensters: welche Liste, was davon zu sehen und was ausgewählt ist. Jede Handlung läuft hier durch und lässt sich widerrufen.
@MainActor @Observable
final class ListWindow {
    enum Focus: Hashable { case list, entry, search }

    let model: AppModel
    let entry = EntryModel()
    private(set) var list: ShoppingList?
    /// `nil`, bis die Artikel geladen sind.
    private(set) var items: [Item]?
    /// Offene Artikel nach Laden, gefiltert durch die Suche.
    private(set) var sections: [ListSection] = []
    private(set) var openCount = 0
    private(set) var isDense = false

    private(set) var selection: Set<String> = []
    /// Zuletzt gewählter Artikel. Von ihm aus bewegen die Pfeiltasten.
    private(set) var cursor: String?
    /// Festes Ende einer Auswahl mit der Umschalttaste.
    private var anchor: String?
    var search = "" { didSet { refresh() } }
    var isInspectorShown = false
    /// Wunsch der Menüs, das Fenster setzt ihn um.
    var focusRequest: Focus?
    var isCreatingList = false
    var renaming: String?

    @ObservationIgnored weak var undoManager: UndoManager?
    /// Zählt mit, weil `UndoManager` selbst nicht beobachtbar ist.
    private var changes = 0
    var canUndo: Bool { changes > 0 && undoManager?.canUndo == true }
    /// Speichert die unfertige Eingabe im Inspector. Muss vor Abhaken und Löschen laufen: Danach gespeichert, holte sie den Artikel zurück.
    @ObservationIgnored var openForm: (itemID: String, commit: () -> Void)?
    /// Rahmen der Kacheln für die Pfeiltasten. Ändern sich beim Scrollen und sollen nichts neu zeichnen.
    @ObservationIgnored var frames: [String: CGRect] = [:]
    @ObservationIgnored private var generated: (listID: String, articles: GeneratedArticles)?
    /// Eben hinzugefügt und noch nicht in der Anzeige.
    @ObservationIgnored private var addedID: String?
    private(set) var library: ArticleLibrary?

    init(_ model: AppModel) { self.model = model }

    var entries: [ListEntry] { sections.flatMap(\.entries) }
    var selected: [ListEntry] { entries.filter { selection.contains($0.id) } }
    var isWritable: Bool { list?.isWritable == true }
    var prices: [String: Price] { model.visiblePrices }

    /// Alle Abteilungen zur Auswahl.
    var departments: [Department] { library?.departments.all ?? Department.allCases }

    // MARK: - Stand

    func show(_ list: ShoppingList?) {
        let isOther = list?.id != self.list?.id
        // Gehört noch zur bisherigen Liste.
        if isOther { openForm?.commit() }
        self.list = list
        guard isOther else { return }
        (items, sections, openCount, selection, cursor, anchor) = (nil, [], 0, [], nil, nil)
        frames = [:]
        if !search.isEmpty { search = "" }
    }

    /// Läuft, solange das Fenster diese Liste zeigt.
    func observe(_ listID: String) async {
        async let articles: Void = observeGenerated(listID)
        do {
            for try await new in model.store.items(in: listID) {
                guard list?.id == listID else { break }
                let isFirst = items == nil
                items = new
                refresh()
                if isFirst { arrange(listID) }
            }
        } catch {
            model.store.addLog("Artikel nicht lesbar", error: error)
            model.message = "Diese Liste lässt sich gerade nicht lesen. Starte die App neu."
        }
        await articles
    }

    private func observeGenerated(_ listID: String) async {
        do {
            for try await results in model.store.smartResults(in: listID) {
                generated = (listID, GeneratedArticles(results))
                updateLibrary()
            }
        } catch { model.store.addLog("Bilder und Abteilungen nicht lesbar", error: error) }
    }

    /// Nach jedem neuen Stand des Katalogs aufrufen.
    func updateLibrary() {
        var new = model.library
        if let generated, generated.listID == list?.id { new?.generated = generated.articles }
        library = new
        refresh()
    }

    /// Wie auf dem iPhone entscheidet nur das Öffnen der Liste über die Stufe.
    private func arrange(_ listID: String) {
        let key = "dense-\(listID)"
        isDense = MarktstandCore.isDense(openCount: openCount, before: UserDefaults.standard.bool(forKey: key))
        UserDefaults.standard.set(isDense, forKey: key)
    }

    private func refresh() {
        guard let library, let items else { return }
        let all = MarktstandStore.sections(of: items.filter(\.state.isOpen), library: library)
        openCount = all.reduce(0) { $0 + $1.entries.count }
        let query = search.trimmingCharacters(in: .whitespaces)
        let new = query.isEmpty ? all : all.compactMap { section in
            var section = section
            section.entries.removeAll { !"\($0.name) \($0.detail)".localizedStandardContains(query) }
            return section.entries.isEmpty ? nil : section
        }
        guard new != sections else { return }
        let old = entries.map(\.id)
        let animation = sections.isEmpty ? nil : Motion.layout(reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        withAnimation(animation) { sections = new }

        let ids = Set(entries.map(\.id))
        frames = frames.filter { ids.contains($0.key) }
        let hadSelection = !selection.isEmpty
        selection.formIntersection(ids)
        if let addedID, let added = entries.first(where: { $0.items.contains { $0.id == addedID } }) {
            self.addedID = nil
            select(added.id)
        } else if let cursor, !ids.contains(cursor) {
            // Nach dem Abhaken steht die Auswahl auf dem Nächsten, so geht es mit der Leertaste weiter.
            let next = neighbor(of: cursor, in: old, remaining: ids)
            if hadSelection, selection.isEmpty { select(next) } else { self.cursor = next }
        }
    }

    // MARK: - Auswahl

    func select(_ id: String?) {
        selection = id.map { [$0] } ?? []
        (cursor, anchor) = (id, id)
    }

    /// Klick mit Befehls- oder Umschalttaste wie im Finder.
    func click(_ id: String, _ modifiers: EventModifiers) {
        if modifiers.contains(.command) {
            selection.formSymmetricDifference([id])
            (cursor, anchor) = (id, id)
        } else if modifiers.contains(.shift) {
            extend(to: id)
        } else {
            select(id)
        }
    }

    private func extend(to id: String) {
        let ids = entries.map(\.id)
        guard let from = ids.firstIndex(of: anchor ?? id), let to = ids.firstIndex(of: id) else { return select(id) }
        selection = Set(ids[min(from, to)...max(from, to)])
        cursor = id
    }

    func selectAll() { selection = Set(entries.map(\.id)) }

    func move(_ direction: MoveCommandDirection, extending: Bool) {
        let ids = entries.map(\.id)
        guard let cursor else { return select(ids.first) }
        guard let next = nextTile(from: cursor, direction, order: ids, frames: frames) else { return }
        if extending { extend(to: next) } else { select(next) }
    }

    /// Ein Rechtsklick außerhalb der Auswahl meint nur diesen Artikel.
    func targets(of entry: ListEntry) -> [ListEntry] { selection.contains(entry.id) ? selected : [entry] }

    // MARK: - Handlungen

    private func change(_ name: String, _ action: (ListStore, String) throws -> Void) {
        guard let listID = list?.id else { return }
        model.perform { register(try model.store.recording(in: listID) { try action(model.store, listID) }, name) }
    }

    private func register(_ change: ListChange, _ name: String) {
        guard !change.isEmpty, let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { window in
            MainActor.assumeIsolated {
                window.model.perform { window.register(try window.model.store.revert(change), name) }
            }
        }
        undoManager.setActionName(name)
        changes += 1
    }

    /// `true`, wenn alles gespeichert ist. Sonst bleibt die Eingabe stehen.
    @discardableResult
    func add(_ requests: [ArticleRequest]) -> Bool {
        guard !requests.isEmpty else { return false }
        let names = requests.map(\.name).formatted(.list(type: .and))
        var isSaved = false
        change("Hinzufügen") { store, listID in
            addedID = try store.add(requests, to: listID).last
            isSaved = true
        }
        if isSaved {
            AccessibilityNotification.Announcement("\(names) drauf").post()
            // Stand der Artikel schon da und fiel nur durch die Suche weg, wäre das Neue sonst unsichtbar.
            if !search.isEmpty { search = "" }
        }
        return isSaved
    }

    /// Eingefügter oder abgelegter Text, auch mehrere Zeilen.
    @discardableResult
    func add(text: String) -> Bool { add(library?.requests(for: text) ?? []) }

    func check(_ entries: [ListEntry]) {
        guard !entries.isEmpty else { return }
        commitForm()
        change("Abhaken") { store, _ in try store.check(entries.flatMap(\.items)) }
        AccessibilityNotification.Announcement("\(names(entries)) abgehakt").post()
    }

    /// Ohne eigenen Schritt: Er landete im selben wie das Löschen, und Rückgängig nähme die Eingabe gleich mit zurück.
    private func commitForm() {
        undoManager?.disableUndoRegistration()
        openForm?.commit()
        undoManager?.enableUndoRegistration()
    }

    func delete(_ entries: [ListEntry]) { delete(entries.flatMap(\.items)) }

    func delete(_ items: [Item]) {
        guard !items.isEmpty else { return }
        commitForm()
        change("Löschen") { store, _ in try store.delete(items) }
    }

    /// Gilt ab jetzt als eigene Korrektur, auch für spätere Einkäufe.
    func move(_ entries: [ListEntry], to department: Department) {
        let moving = entries.filter { $0.department != department }
        guard !moving.isEmpty else { return }
        change("Abteilung ändern") { store, _ in
            for item in moving.flatMap(\.items) {
                var state = item.state
                state.category = department
                try store.update(item, to: state)
            }
        }
        AccessibilityNotification.Announcement("\(names(moving)) in \(department.title)").post()
    }

    /// Eine übliche Stufe mehr oder weniger, etwa 500 g oder ein Stück. Bei mehreren Einträgen eines Artikels ist unklar, welcher gemeint ist.
    func step(_ entries: [ListEntry], up: Bool) { step(entries.compactMap { $0.items.count == 1 ? $0.items[0] : nil }, up: up) }

    func step(_ items: [Item], up: Bool) {
        guard let library else { return }
        change(up ? "Menge erhöhen" : "Menge verringern") { store, _ in
            for item in items {
                var state = item.state
                if up {
                    guard let total = library.request(for: state.name).total(on: state.quantity) else { continue }
                    state.quantity = total
                } else {
                    guard var quantity = state.quantity else { continue }
                    let step = library.request(for: state.name).increment(on: quantity)
                    guard quantity.amount > step.amount else { continue }
                    quantity.amount -= step.amount
                    state.quantity = quantity
                }
                try store.update(item, to: state)
            }
        }
    }

    func update(_ item: Item, to state: ItemState, price: PriceDraft? = nil) {
        change("Bearbeiten") { store, _ in
            if let price { try store.setPrice(price.price, for: state.name) }
            if state != item.state { try store.update(item, to: state) }
        }
    }

    func combine(_ items: [Item], quantity: Quantity?) {
        change("Zusammenlegen") { store, _ in try store.combine(items, quantity: quantity) }
    }

    // MARK: - Ziehen

    func dragged(_ entry: ListEntry) -> DraggedEntries {
        let entries = targets(of: entry)
        return DraggedEntries(listID: list?.id ?? "", ids: entries.map(\.id), text: Self.text(entries))
    }

    func drop(_ payloads: [DropPayload], on department: Department) -> Bool {
        guard isWritable else { return false }
        var isAccepted = false
        for payload in payloads {
            switch payload {
            case .entries(let dragged) where dragged.listID == list?.id:
                move(entries.filter { dragged.ids.contains($0.id) }, to: department)
                isAccepted = true
            // Aus dem Fenster einer anderen Liste: kommt dazu und bleibt dort stehen.
            case .entries(let dragged): isAccepted = add(text: dragged.text) || isAccepted
            case .text(let text): isAccepted = add(text: text) || isAccepted
            }
        }
        return isAccepted
    }

    /// Eine Zeile je Artikel, so wie `parseEntries` sie wieder liest.
    static func text(_ entries: [ListEntry]) -> String {
        entries.flatMap(\.items).map { item in
            let note = item.state.note.isEmpty ? nil : "(\(item.state.note))"
            return [item.state.quantity?.text, item.state.name, note].compactMap(\.self).joined(separator: " ")
        }.joined(separator: "\n")
    }

    private func names(_ entries: [ListEntry]) -> String {
        entries.count > 3 ? "\(entries.count) Artikel" : entries.map(\.name).formatted(.list(type: .and))
    }
}

/// Der nächste, der noch dasteht, sonst der letzte davor.
func neighbor(of id: String, in order: [String], remaining: Set<String>) -> String? {
    guard let index = order.firstIndex(of: id) else { return nil }
    return order[index...].first(where: remaining.contains) ?? order[..<index].last(where: remaining.contains)
}

/// Pfeiltasten: links und rechts in Lesereihenfolge, auf und ab zur nächstgelegenen Kachel der Nachbarreihe, auch über Abteilungen hinweg.
func nextTile(from id: String, _ direction: MoveCommandDirection, order: [String], frames: [String: CGRect]) -> String? {
    guard let index = order.firstIndex(of: id) else { return order.first }
    switch direction {
    case .left: return index > 0 ? order[index - 1] : nil
    case .right: return index + 1 < order.count ? order[index + 1] : nil
    case .up, .down:
        guard let origin = frames[id] else { return nil }
        let candidates = order.compactMap { id in frames[id].map { (id: id, frame: $0) } }
            .filter { direction == .down ? $0.frame.minY >= origin.maxY - 1 : $0.frame.maxY <= origin.minY + 1 }
        let row = direction == .down ? candidates.map(\.frame.minY).min() : candidates.map(\.frame.maxY).max()
        guard let row else { return nil }
        return candidates.filter { direction == .down ? $0.frame.minY < row + 8 : $0.frame.maxY > row - 8 }
            .min { abs($0.frame.minX - origin.minX) < abs($1.frame.minX - origin.minX) }?.id
    @unknown default: return nil
    }
}
