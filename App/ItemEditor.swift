import MarktstandCore
import MarktstandDesign
import MarktstandStore
import SwiftUI

/// Bearbeitet einen Artikel. Gespeichert wird beim Schließen, auch beim Herunterwischen.
struct ItemEditor: View {
    let model: AppModel
    let library: ArticleLibrary
    let entry: ListEntry
    let delete: ([Item]) -> Void

    @Environment(\.dismiss) private var dismissSheet
    @Environment(\.inspectorLink) private var inspector
    @State private var selected: Item?
    @State private var asksForQuantity = false

    var body: some View {
        let item = selected ?? (entry.items.count == 1 ? entry.items[0] : nil)
        Group {
            if let item {
                ItemForm(model: model, library: library, item: item) {
                    dismiss()
                    delete([item])
                }
                .id(item.id)
            } else {
                duplicates
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func dismiss() { if let inspector { inspector.close() } else { dismissSheet() } }

    /// Mehrere Personen haben denselben Artikel eingetragen. Zusammengelegt wird nur auf Wunsch.
    private var duplicates: some View {
        EditorPage(department: entry.department) {
            ScreenHeader(entry.name, detail: entry.detail) {
                GlassIconButton("Fertig", systemImage: "checkmark") { dismiss() }
            }
            ForEach(entry.items) { item in
                Button { selected = item } label: {
                    HStack {
                        Text(item.detail.isEmpty ? "Ohne Menge" : item.detail).typeRole(.name)
                        Spacer()
                        Image(systemName: "pencil").fontWeight(.semibold)
                    }
                    .frame(minHeight: 52)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Bearbeiten")
                .padding(.horizontal, Metrics.margin)
            }
            EditorButton("Zu einem Eintrag zusammenlegen", systemImage: "arrow.triangle.merge") {
                if quantities.count > 1 { asksForQuantity = true } else { combine(quantities.first) }
            }
            .confirmationDialog("Welche Menge soll gelten?", isPresented: $asksForQuantity, titleVisibility: .visible) {
                ForEach(quantities, id: \.self) { quantity in Button(quantity.text) { combine(quantity) } }
            }
            EditorButton("Alle löschen", systemImage: "trash") {
                dismiss()
                delete(entry.items)
            }
        }
    }

    /// Jede eingetragene Menge und, wenn die Einheiten passen, die Summe.
    private var quantities: [Quantity] {
        let all = entry.items.compactMap(\.state.quantity)
        let sum = all.dropFirst().reduce(all.first) { $0?.adding($1) }
        var seen: Set<Quantity> = []
        return (all + [sum].compactMap(\.self)).filter { seen.insert($0).inserted }
    }

    private func combine(_ quantity: Quantity?) {
        model.perform { try model.store.combine(entry.items, quantity: quantity) }
        dismiss()
    }
}

private struct ItemForm: View {
    let model: AppModel
    let library: ArticleLibrary
    let delete: () -> Void

    @Environment(\.dismiss) private var dismissSheet
    @Environment(\.inspectorLink) private var inspector
    @Environment(\.scenePhase) private var scenePhase
    /// Zuletzt gespeicherter Stand. Nur was davon abweicht, wird geschrieben.
    @State private var item: Item
    @State private var name: String
    @State private var amount: String
    @State private var unit: String?
    @State private var note: String
    /// `nil`, solange niemand eine andere gewählt hat.
    @State private var chosen: Department?
    @State private var isDeleted = false
    @State private var price: PriceDraft

    init(model: AppModel, library: ArticleLibrary, item: Item, delete: @escaping () -> Void) {
        self.model = model
        self.library = library
        _item = State(initialValue: item)
        self.delete = delete
        _name = State(initialValue: item.state.name)
        _amount = State(initialValue: item.state.quantity.map { Quantity($0.amount).text } ?? "")
        _unit = State(initialValue: item.state.quantity?.unit)
        _note = State(initialValue: item.state.note)
        _price = State(initialValue: PriceDraft(model.prices[articleKey(for: item.state.name)], for: item.state, library: library))
    }

    private var isRenamed: Bool { articleKey(for: name) != articleKey(for: item.state.name) }

    private var department: Department {
        chosen ?? (isRenamed ? nil : library.departments.resolve(item.state.category)) ?? library.department(for: name)
    }

    /// Bereits Eingetragenes bleibt, wenn die Eingabe keine Zahl ist.
    private var quantity: Quantity? {
        let text = amount.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        guard text.wholeMatch(of: /[0-9]{1,6}([.,][0-9]{1,3})?/) != nil,
              let value = Decimal(string: text.replacing(",", with: "."), locale: Locale(identifier: "en_US_POSIX")), value > 0
        else { return item.state.quantity }
        return Quantity(value, unit)
    }

    private var edited: ItemState {
        var state = item.state
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { state.name = trimmed }
        state.quantity = quantity
        state.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        // Die alte Abteilung gehörte zum alten Namen.
        if isRenamed { state.category = nil }
        if let chosen { state.category = chosen }
        return state
    }

    var body: some View {
        EditorPage(department: department) {
            HStack(alignment: .center, spacing: 12) {
                ItemImage(.of(library.artwork(for: name)), size: 84)
                TextField("Name", text: $name, axis: .vertical)
                    .typeRole(.name)
                    .frame(minHeight: 44)
                    .submitLabel(.done)
                    .accessibilityIdentifier("edit-name")
                GlassIconButton("Fertig", systemImage: "checkmark") { dismiss() }
            }
            .padding(.leading, Metrics.margin)
            .padding(.trailing, 12)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { quantityFields }
                VStack(alignment: .leading, spacing: 10) { quantityFields }
            }
            .padding(.horizontal, Metrics.margin)

            if model.showsPrices { PriceFields(draft: $price, quantity: quantity, units: units) }

            TextField("Notiz, etwa „laktosefrei“", text: $note, prompt: Text("Notiz, etwa „laktosefrei“").foregroundStyle(department.ink.opacity(0.8)), axis: .vertical)
                .typeRole(.quantity)
                .editorField()
                .accessibilityIdentifier("edit-note")
                .padding(.horizontal, Metrics.margin)

            Menu {
                Picker("Abteilung", selection: Binding { department } set: { chosen = $0 }) {
                    ForEach(library.departments.all, id: \.self) { Text($0.title).tag($0) }
                }
            } label: {
                HStack {
                    Text(department.title)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.up.chevron.down")
                }
                .typeRole(.quantity)
                .editorField()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Abteilung")
            .accessibilityValue(department.title)
            .accessibilityIdentifier("edit-department")
            .padding(.horizontal, Metrics.margin)

            if canDraw {
                EditorButton(hasDrawing ? "Bild neu zeichnen" : "Bild zeichnen", systemImage: "paintbrush") {
                    draw { try await $0.redraw(article: $1, in: $2) }
                }
                if hasDrawing {
                    EditorButton("Lieber die Papiertüte", systemImage: "bag") {
                        draw { try await $0.keepPlaceholder(article: $1, in: $2) }
                    }
                }
            }

            EditorButton("Von der Liste nehmen", systemImage: "trash") {
                isDeleted = true
                delete()
            }
        }
        .onChange(of: articleKey(for: name)) { _, key in
            // Der angezeigte Preis gehört zum Namen, Eingetipptes bleibt.
            if !price.isTouched { price = PriceDraft(model.prices[key], for: item.state, library: library) }
        }
        .onDisappear {
            if price.isTouched { model.perform { try model.store.setPrice(price.price, for: edited.name) } }
            save()
        }
        // Der Inspector steht neben der Liste: Dort soll jede Änderung gleich zu sehen sein. Ein halb getippter Name
        // wartet bis zum Schließen, sonst suchte die App für jeden Buchstaben ein Bild.
        .task(id: edited) {
            guard inspector != nil, !isRenamed else { return }
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { save() }
        }
        .onChange(of: scenePhase) { if inspector != nil, scenePhase != .active { save() } }
        .onAppear { inspector?.commit = save }
    }

    private func dismiss() { if let inspector { inspector.close() } else { dismissSheet() } }

    private func save() {
        let state = edited
        guard !isDeleted, state != item.state else { return }
        model.perform {
            try model.store.update(item, to: state)
            item.state = state
        }
    }

    private var hasDrawing: Bool { if case .drawn = library.artwork(for: name) { true } else { false } }

    /// Nur für Artikel ohne Katalogbild und mit Schlüssel. Ein neuer Name wird erst mit dem Schließen gespeichert.
    private var canDraw: Bool {
        if case .catalog = library.artwork(for: name) { return false }
        return !isRenamed && (try? model.smart.hasKey(for: .claude)) == true
    }

    private func draw(_ action: @escaping @Sendable (SmartQueue, String, String) async throws -> Void) {
        let (model, article, listID) = (model, item.state.name, item.listID)
        Task {
            do {
                try await action(model.smart, article, listID)
            } catch {
                model.message = "Das Bild wurde nicht geändert."
            }
        }
        dismiss()
    }

    @ViewBuilder private var quantityFields: some View {
        HStack(spacing: 4) {
            stepButton("Weniger", systemImage: "minus", by: -1)
            TextField("Menge", text: $amount, prompt: Text("Menge").foregroundStyle(department.ink.opacity(0.8)))
                .typeRole(.currentDetail, weight: .semibold)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.center)
                .frame(minWidth: 76)
                .accessibilityIdentifier("edit-amount")
            stepButton("Mehr", systemImage: "plus", by: 1)
        }
        .background(department.ink.opacity(0.12), in: .rect(cornerRadius: 18))
        Menu {
            Picker("Einheit", selection: $unit) {
                Text("ohne Einheit").tag(String?.none)
                ForEach(units, id: \.self) { Text($0).tag(String?.some($0)) }
            }
        } label: {
            HStack {
                Text(unit ?? "Einheit")
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down")
            }
            .typeRole(.quantity)
            .editorField()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Einheit")
        .accessibilityValue(unit ?? "ohne")
    }

    /// Eine unbekannte Einheit von anderen bleibt wählbar.
    private var units: [String] {
        Quantity.units + Set([unit, price.unit]).compactMap(\.self).filter { !Quantity.units.contains($0) }
    }

    private func stepButton(_ title: String, systemImage: String, by direction: Decimal) -> some View {
        Button(title, systemImage: systemImage) {
            let step: Decimal = switch unit {
            case "g", "ml": 100
            case "kg", "l": Decimal(string: "0.5")!
            default: 1
            }
            let value = (quantity?.amount ?? 0) + direction * step
            if value > 0 { amount = Quantity(value).text } else if direction < 0 { amount = "" }
        }
        .labelStyle(.iconOnly)
        .font(.system(size: 20, weight: .semibold))
        .frame(width: 56, height: 56)
        .contentShape(.rect)
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: amount)
    }
}

/// Blatt in der Farbe der Abteilung.
struct EditorPage<Content: View>: View {
    let department: Department
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) { content }
                .padding(.top, 28)
                .padding(.bottom, 24)
        }
        .scrollEdgeEffectHidden()
        .department(department)
        .tint(department.ink)
        .presentationBackground(department.surface)
    }
}

struct EditorButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    init(_ title: String, systemImage: String, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .typeRole(.quantity, weight: .semibold)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Metrics.margin)
    }
}

extension View {
    func editorField() -> some View { modifier(EditorField()) }
}

private struct EditorField: ViewModifier {
    @Environment(\.department) private var department

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(department.ink.opacity(0.12), in: .rect(cornerRadius: 18))
            .contentShape(.rect)
    }
}
