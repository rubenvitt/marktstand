import MarktstandCore
import MarktstandDesign
import MarktstandStore
import SwiftUI

/// Eingabe im Artikelblatt. Gespeichert wird nur, was jemand angefasst hat: Bloßes Öffnen macht keinen alten Preis neu.
struct PriceDraft {
    private(set) var amount: String
    private(set) var packAmount: String
    private(set) var unit: String?
    private(set) var isTouched = false
    private var date: Date
    /// Ausdrücklich gewählt, dann ändert Tippen das Datum nicht mehr.
    private var hasChosenDate = false

    init(_ price: Price?, for item: ItemState, library: ArticleLibrary) {
        let pack = price?.pack ?? Self.likelyPack(for: item, library: library)
        amount = price?.input ?? ""
        packAmount = Quantity(pack.amount).text
        unit = pack.unit
        date = price?.date ?? .now
    }

    /// Bei Gramm und Milliliter ist die gewünschte Menge meist die Packung, sonst ist es ein Stück, ein Liter, eine Flasche.
    private static func likelyPack(for item: ItemState, library: ArticleLibrary) -> Quantity {
        let unit = item.quantity?.unit ?? (item.quantity == nil ? library.requests(for: item.name).first?.unit : nil)
        guard unit == "g" || unit == "ml" else { return Quantity(1, unit) }
        return item.quantity ?? Quantity(500, unit)
    }

    /// `nil` ohne Betrag, dann wird ein gemerkter Preis vergessen.
    var price: Price? {
        Price.cents(from: amount).map { Price(cents: $0, pack: Quantity(pack ?? 1, unit), date: date) }
    }

    private var pack: Decimal? {
        Decimal(string: packAmount.replacing(",", with: "."), locale: Locale(identifier: "en_US_POSIX")).flatMap { $0 > 0 ? $0 : nil }
    }

    // Felder melden auch unveränderten Text, das gilt nicht als Eingabe.
    var amountInput: String {
        get { amount }
        set { if newValue != amount { amount = newValue; touch() } }
    }

    var packInput: String {
        get { packAmount }
        set { if newValue != packAmount { packAmount = newValue; touch() } }
    }

    var unitInput: String? {
        get { unit }
        set { if newValue != unit { unit = newValue; touch() } }
    }

    var dateInput: Date {
        get { date }
        set {
            guard !Calendar.current.isDate(newValue, inSameDayAs: date) else { return }
            (date, hasChosenDate, isTouched) = (newValue, true, true)
        }
    }

    private mutating func touch() {
        isTouched = true
        if !hasChosenDate { date = .now }
    }
}

#if os(iOS)
struct PriceFields: View {
    private enum Field { case amount, pack }

    @Environment(\.department) private var department
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Binding var draft: PriceDraft
    let quantity: Quantity?
    let units: [String]
    @FocusState private var focus: Field?

    var body: some View {
        // Kein `ViewThatFits`: Beim Umschalten während des Tippens verlöre das Feld den Fokus.
        let layout = dynamicTypeSize > .xLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        VStack(alignment: .leading, spacing: 8) {
            layout {
                HStack(spacing: 4) {
                    TextField("Preis", text: $draft.amountInput, prompt: prompt("Preis"))
                        .keyboardType(.decimalPad)
                        .focused($focus, equals: .amount)
                        .accessibilityLabel("Preis in Euro")
                        .accessibilityIdentifier("edit-price")
                    Text("€").accessibilityHidden(true)
                }
                .typeRole(.quantity)
                .editorField()
                HStack(spacing: 4) {
                    Text("für").accessibilityHidden(true)
                    TextField("Packung", text: $draft.packInput, prompt: prompt("1"))
                        .keyboardType(.decimalPad)
                        .focused($focus, equals: .pack)
                        .multilineTextAlignment(.trailing)
                        .accessibilityLabel("Packungsgröße")
                        .accessibilityIdentifier("edit-pack")
                    unitMenu
                }
                .typeRole(.quantity)
                .editorField()
            }
            if let price = draft.price {
                Text(result(price))
                    .typeRole(.quantity, weight: .regular)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("price-result")
                layout {
                    Text(price.age().map { "Preis \($0), vom" } ?? "Preis vom").typeRole(.quantity)
                    DatePicker("Preis vom", selection: $draft.dateInput, in: ...Date.now, displayedComponents: .date)
                        .labelsHidden()
                        .accessibilityIdentifier("edit-price-date")
                }
            }
        }
        .padding(.horizontal, Metrics.margin)
        // Vorbelegtes ist ausgewählt und wird beim Tippen ersetzt, SwiftUI bietet das nicht an.
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { notification in
            let field = notification.object as? UITextField
            DispatchQueue.main.async { if focus != nil { field?.selectAll(nil) } }
        }
        // SwiftUI verschluckt Tasten, die in eine laufende Aktualisierung fallen: Das Feld zeigte 125, gemerkt wären 12.
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidChangeNotification)) { notification in
            let field = notification.object as? UITextField
            DispatchQueue.main.async {
                guard let text = field?.text else { return }
                if focus == .amount { draft.amountInput = text } else if focus == .pack { draft.packInput = text }
            }
        }
        .onChange(of: draft.amount) { old, new in
            if !Price.isInput(new) { draft.amountInput = old }
        }
        .onChange(of: draft.packAmount) { old, new in
            if new.wholeMatch(of: /[0-9]{0,6}([.,][0-9]{0,3})?/) == nil { draft.packInput = old }
        }
    }

    private var unitMenu: some View {
        Menu {
            Picker("Einheit der Packung", selection: $draft.unitInput) {
                Text("ohne Einheit").tag(String?.none)
                ForEach(units, id: \.self) { Text($0).tag(String?.some($0)) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(draft.unit ?? "Einheit").lineLimit(1).fixedSize()
                Image(systemName: "chevron.up.chevron.down")
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
            .padding(.vertical, -2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Einheit der Packung")
        .accessibilityValue(draft.unit ?? "ohne")
    }

    private func prompt(_ text: String) -> Text { Text(text).foregroundStyle(department.ink.opacity(0.8)) }

    private func result(_ price: Price) -> String {
        guard let packs = price.packs(for: [quantity]), let cost = price.cost(of: [quantity]) else {
            return "Passt nicht zu „\(quantity?.text ?? "")“ und fehlt deshalb in der Summe."
        }
        return "\(quantity?.text ?? "Ohne Menge"): \(packs == 1 ? "1 Packung" : "\(packs) Packungen"), \(priceText(cents: cost))"
    }
}
#endif
