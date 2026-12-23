import MarktstandCore
import MarktstandDesign
import MarktstandStore
import SwiftUI

/// Rechte Spalte: der ausgewählte Artikel, mehrere auf einmal oder ein Hinweis.
struct ItemInspector: View {
    let window: ListWindow
    /// Bei gleichen Artikeln von mehreren Personen der gewählte Eintrag.
    @State private var chosenItem: String?

    var body: some View {
        let selected = window.selected
        Group {
            if selected.count > 1 {
                many(selected)
            } else if let entry = selected.first, let library = window.library {
                if let item = entry.items.count == 1 ? entry.items[0] : entry.items.first(where: { $0.id == chosenItem }) {
                    ItemForm(window: window, library: library, entry: entry, item: item).id(item.id)
                } else {
                    duplicates(entry)
                }
            } else {
                ContentUnavailableView("Kein Artikel ausgewählt", systemImage: "basket", description: Text("Klick einen an, dann änderst du ihn hier."))
            }
        }
        .onChange(of: window.selection) { chosenItem = nil }
    }

    private func many(_ entries: [ListEntry]) -> some View {
        Form {
            Section("\(entries.count) Artikel") {
                Picker("Abteilung", selection: Binding<Department?> {
                    entries.allSatisfy { $0.department == entries[0].department } ? entries[0].department : nil
                } set: { if let department = $0 { window.move(entries, to: department) } }) {
                    Text("Verschiedene").tag(Department?.none)
                    ForEach(window.departments, id: \.self) { Text($0.title).tag(Department?.some($0)) }
                }
            }
            Section {
                Button("Abhaken", systemImage: "checkmark") { window.check(entries) }
                Button("Löschen", systemImage: "trash", role: .destructive) { window.delete(entries) }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .disabled(!window.isWritable)
    }

    /// Zusammengelegt wird nur auf Wunsch.
    private func duplicates(_ entry: ListEntry) -> some View {
        VStack(spacing: 0) {
            InspectorHead(artwork: .of(entry.artwork), department: entry.department) { Text(entry.name) }
            Form {
                Section(entry.detail) {
                    ForEach(entry.items) { item in
                        Button { chosenItem = item.id } label: {
                            LabeledContent(item.detail.isEmpty ? "Ohne Menge" : item.detail) { Image(systemName: "chevron.right") }
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Section {
                    let quantities = quantities(entry)
                    if quantities.count > 1 {
                        Menu("Zusammenlegen") {
                            ForEach(quantities, id: \.self) { quantity in
                                Button("Mit \(quantity.text)") { window.combine(entry.items, quantity: quantity) }
                            }
                        }
                    } else {
                        Button("Zusammenlegen") { window.combine(entry.items, quantity: quantities.first) }
                    }
                }
                .disabled(!window.isWritable)
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        }
    }

    /// Jede eingetragene Menge und, wenn die Einheiten passen, die Summe.
    private func quantities(_ entry: ListEntry) -> [Quantity] {
        let all = entry.items.compactMap(\.state.quantity)
        let sum = all.dropFirst().reduce(all.first) { $0?.adding($1) }
        var seen: Set<Quantity> = []
        return (all + [sum].compactMap(\.self)).filter { seen.insert($0).inserted }
    }
}

/// Bild und Name auf der Farbe der Abteilung, unten schräg geschnitten.
private struct InspectorHead<Name: View>: View {
    let artwork: Artwork
    let department: Department
    @ViewBuilder let name: Name

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ItemImage(artwork, fitting: CGSize(width: 190, height: 130)).frame(maxWidth: .infinity, minHeight: 130)
            name.font(.system(size: 30, weight: .bold)).marketWidth()
            Text(department.title).font(.system(size: 13, weight: .medium))
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 26)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            // Kopfüber, dann liegt der Schnitt unten.
            SlantedSurface(edge: .falling, height: 14, color: department.surface).scaleEffect(y: -1).padding(.top, -400)
        }
        .department(department)
        .tint(department.ink)
    }
}

private struct ItemForm: View {
    private enum Field { case name, amount, note, price, pack }

    let window: ListWindow
    let library: ArticleLibrary
    let entry: ListEntry
    let item: Item
    @State private var draft: ItemDraft
    @FocusState private var focus: Field?

    init(window: ListWindow, library: ArticleLibrary, entry: ListEntry, item: Item) {
        self.window = window
        self.library = library
        self.entry = entry
        self.item = item
        _draft = State(initialValue: ItemDraft(item, prices: window.model.prices, library: library))
    }

    var body: some View {
        VStack(spacing: 0) {
            InspectorHead(artwork: .of(library.artwork(for: draft.name)), department: entry.department) {
                TextField("Name", text: $draft.name, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...3)
                    .focused($focus, equals: .name)
            }
            Form {
                Section {
                    LabeledContent("Menge") {
                        HStack(spacing: 6) {
                            TextField("Menge", text: $draft.amount, prompt: Text("ohne"))
                                .labelsHidden()
                                .multilineTextAlignment(.trailing)
                                .frame(width: 58)
                                .focused($focus, equals: .amount)
                            Stepper("Menge") { step(up: true) } onDecrement: { step(up: false) }.labelsHidden()
                        }
                    }
                    Picker("Einheit", selection: $draft.unit) {
                        Text("ohne").tag(String?.none)
                        ForEach(units, id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    Picker("Abteilung", selection: Binding { entry.department } set: { window.move([entry], to: $0) }) {
                        ForEach(window.departments, id: \.self) { Text($0.title).tag($0) }
                    }
                }
                Section("Notiz") {
                    TextField("Notiz", text: $draft.note, prompt: Text("etwa „laktosefrei“"), axis: .vertical)
                        .labelsHidden()
                        .lineLimit(2...6)
                        .focused($focus, equals: .note)
                }
                if window.model.showsPrices { priceSection }
                if canDraw { drawing }
                Section {
                    Button("Abhaken", systemImage: "checkmark") { window.check([entry]) }
                    Button("Löschen", systemImage: "trash", role: .destructive) { window.delete([item]) }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        }
        .disabled(!window.isWritable)
        .onSubmit(commit)
        .onChange(of: focus) { commit() }
        .onChange(of: draft.unit) { commit() }
        .onChange(of: draft.price.unit) { commit() }
        .onChange(of: draft.price.dateInput) { commit() }
        .onChange(of: item) { draft.rebase(on: item, prices: window.model.prices, library: library) }
        .onChange(of: window.model.prices) { draft.rebase(on: item, prices: window.model.prices, library: library) }
        .onAppear { window.openForm = (item.id, commit) }
        .onDisappear {
            commit()
            // Das Formular des nächsten Artikels kann schon da sein.
            if window.openForm?.itemID == item.id { window.openForm = nil }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in commit() }
    }

    private var priceSection: some View {
        Section("Preis") {
            LabeledContent("Preis in Euro") {
                TextField("Preis", text: $draft.price.amountInput, prompt: Text("0,00"))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .frame(width: 80)
                    .focused($focus, equals: .price)
            }
            LabeledContent("Packung") {
                HStack(spacing: 6) {
                    TextField("Packung", text: $draft.price.packInput)
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                        .frame(width: 58)
                        .focused($focus, equals: .pack)
                    Picker("Einheit der Packung", selection: $draft.price.unitInput) {
                        Text("ohne").tag(String?.none)
                        ForEach(units, id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
            if let price = draft.price.price {
                DatePicker("Stand", selection: $draft.price.dateInput, in: ...Date.now, displayedComponents: .date)
                Text(result(price)).font(.callout).foregroundStyle(.secondary)
            }
        }
        .onChange(of: draft.price.amount) { old, new in if !Price.isInput(new) { draft.price.amountInput = old } }
        .onChange(of: draft.price.packAmount) { old, new in
            if new.wholeMatch(of: /[0-9]{0,6}([.,][0-9]{0,3})?/) == nil { draft.price.packInput = old }
        }
    }

    private func result(_ price: Price) -> String {
        guard let packs = price.packs(for: [draft.quantity]), let cost = price.cost(of: [draft.quantity]) else {
            return "Passt nicht zu „\(draft.quantity?.text ?? "")“ und fehlt deshalb in der Summe."
        }
        return "\(packs == 1 ? "1 Packung" : "\(packs) Packungen"), \(priceText(cents: cost))"
    }

    /// Eine unbekannte Einheit von anderen bleibt wählbar.
    private var units: [String] {
        Quantity.units + Set([draft.unit, draft.price.unit]).compactMap(\.self).filter { !Quantity.units.contains($0) }
    }

    private func step(up: Bool) {
        commit()
        window.step([draft.original], up: up)
    }

    private func commit() {
        guard draft.hasChanges else { return }
        let state = draft.edited
        window.update(draft.original, to: state, price: draft.price.isTouched ? draft.price : nil)
        // Ab hier zählt der neue Stand, sonst gälte 1 → 2 → 1 als unverändert. Der echte Artikel kommt gleich über `onChange`.
        var saved = draft.original
        saved.state = state
        draft = ItemDraft(saved, prices: draft.price.isTouched ? savedPrices(state) : window.model.prices, library: library)
    }

    private func savedPrices(_ state: ItemState) -> [String: Price] {
        var prices = window.model.prices
        prices[articleKey(for: state.name)] = draft.price.price
        return prices
    }

    // MARK: - Bild

    private var hasDrawing: Bool { if case .drawn = library.artwork(for: item.state.name) { true } else { false } }

    /// Nur für Artikel ohne Katalogbild und mit Schlüssel.
    private var canDraw: Bool {
        if case .catalog = library.artwork(for: item.state.name) { return false }
        return (try? window.model.smart.hasKey(for: .claude)) == true
    }

    private var drawing: some View {
        Section("Bild") {
            Button(hasDrawing ? "Neu zeichnen" : "Zeichnen", systemImage: "paintbrush") { draw { try await $0.redraw(article: $1, in: $2) } }
            if hasDrawing {
                Button("Lieber die Papiertüte", systemImage: "bag") { draw { try await $0.keepPlaceholder(article: $1, in: $2) } }
            }
        }
    }

    private func draw(_ action: @escaping @Sendable (SmartQueue, String, String) async throws -> Void) {
        let (model, article, listID) = (window.model, item.state.name, item.listID)
        Task {
            do { try await action(model.smart, article, listID) } catch { model.message = "Das Bild wurde nicht geändert." }
        }
    }
}
