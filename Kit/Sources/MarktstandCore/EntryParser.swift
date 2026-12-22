import Foundation

public struct ParsedEntry: Hashable, Sendable {
    public var name: String
    public var quantity: Quantity?
    public var note: String

    public init(name: String, quantity: Quantity? = nil, note: String = "") {
        self.name = name
        self.quantity = quantity
        self.note = note
    }
}

/// Zerlegt getippten oder eingefügten Text. Im Zweifel bleibt der Text ganz als Name stehen.
/// `isKnown` sagt, ob ein Name im Katalog steht; nur dann trennt auch „und“.
public func parseEntries(_ text: String, isKnown: (String) -> Bool = { _ in false }) -> [ParsedEntry] {
    splitItems(text).flatMap { piece in
        let whole = parseEntry(piece, isKnown: isKnown)
        guard !isKnown(whole.name) else { return [whole] }
        let parts = piece.split(separator: /\s+und\s+/.ignoresCase()).map { parseEntry(String($0), isKnown: isKnown) }
        return parts.count > 1 && parts.allSatisfy { isKnown($0.name) } ? parts : [whole]
    }
}

/// Trennt an Zeilenumbruch, Semikolon und Komma, aber nicht in Klammern oder zwischen Ziffern („1,5“).
private func splitItems(_ text: String) -> [String] {
    var items: [String] = []
    for line in text.split(whereSeparator: \.isNewline) {
        let characters = Array(line)
        var current = ""
        var depth = 0
        for (i, character) in characters.enumerated() {
            if character == "(" { depth += 1 }
            if character == ")" { depth = max(0, depth - 1) }
            let isDecimalComma = character == "," && i > 0 && characters[i - 1].isNumber
                && i + 1 < characters.count && characters[i + 1].isNumber
            // Eine nie geschlossene Klammer hält nichts zusammen.
            if character == "," || character == ";", !isDecimalComma, depth == 0 || !characters[i...].contains(")") {
                items.append(current)
                current = ""
                depth = 0
            } else {
                current.append(character)
            }
        }
        items.append(current)
    }
    return items
        .map { $0.replacing(/^\s*[-–•*]\s+/, with: "").trimmingCharacters(in: .whitespaces) }
        .filter { $0.contains { $0.isLetter || $0.isNumber || $0.isSymbol } }
}

private func parseEntry(_ text: String, isKnown: (String) -> Bool) -> ParsedEntry {
    // Lange Absätze sind keine Mengenangabe und ließen die Muster unten zu lange suchen.
    if isKnown(text) || text.count > 200 { return ParsedEntry(name: text) }
    let notes = text.matches(of: /(?:^|\s)\(([^()]+)\)(?=\s|$)/).map { $0.1.trimmingCharacters(in: .whitespaces) }
    let rest = text.replacing(/(?:^|\s)\([^()]+\)(?=\s|$)/, with: "").trimmingCharacters(in: .whitespaces)
    guard !rest.isEmpty else { return ParsedEntry(name: text) }

    var entry = ParsedEntry(name: rest, note: notes.joined(separator: ", "))
    if isKnown(rest) { return entry }
    if let (name, quantity, size) = splitMultipack(rest) {
        entry.name = name
        entry.quantity = quantity
        entry.note = ([size] + notes).joined(separator: ", ")
        return entry
    }
    // Steckt im Rest noch eine Menge („6 Cola 1,5 l“), ist unklar, welche gemeint ist.
    if let (name, quantity) = splitQuantity(rest), isKnown(name) || splitQuantity(name) == nil {
        entry.name = name
        entry.quantity = quantity
    }
    return entry
}

/// „6 x 1,5 l Wasser“ → 6, „je 1,5 l“
private func splitMultipack(_ text: String) -> (name: String, quantity: Quantity, size: String)? {
    guard let match = text.wholeMatch(of: /([1-9][0-9]?)\s*[xX×]\s*([0-9½¼¾].*)/), let count = Decimal(string: String(match.1)),
          let (name, size) = splitQuantity(String(match.2)), let unit = size.unit, measures.contains(unit),
          splitQuantity(name) == nil
    else { return nil }
    return (name, Quantity(count), "je \(size.amount) \(unit)".replacingOccurrences(of: ".", with: ","))
}

private func splitQuantity(_ text: String) -> (name: String, quantity: Quantity)? {
    if let match = text.wholeMatch(of: /(.*\p{L}.*?)\s+([0-9.,\/½¼¾]+)\s*(\p{L}+\.?|×)/),
       let quantity = quantity(match.2, unit: match.3) {
        return (String(match.1), quantity)
    }
    let key = articleKey(for: text)
    if numberedNames.contains(where: { key == $0 || key.hasPrefix($0 + " ") }) { return nil }

    if let match = text.wholeMatch(of: /([0-9.,\/½¼¾]+)\s*(\p{L}+\.?|×)\s+(.*\p{L}.*)/),
       let quantity = quantity(match.1, unit: match.2) {
        return (String(match.3), quantity)
    }
    // Bloße Anzahl nur vorn und klein: „Mehl 405“ und „1000 Blatt“ bleiben Namen, „2 l“ ohne Ware auch.
    if let match = text.wholeMatch(of: /([1-9][0-9]?)\s+([\p{L}0-9].*)/), let count = Decimal(string: String(match.1)),
       match.2.contains(where: \.isLetter), !measures.contains(match.2.lowercased()) {
        return (String(match.2), Quantity(count))
    }
    return nil
}

private func quantity(_ number: Substring, unit: Substring) -> Quantity? {
    // „1.000 g“ ist mehrdeutig, deshalb hat ein Punkt höchstens zwei Nachkommastellen.
    guard fractions[number] != nil || number.wholeMatch(of: /[0-9]{1,5}(,[0-9]{1,3}|\.[0-9]{1,2})?/) != nil,
          let amount = Decimal(string: fractions[number] ?? String(number.replacing(",", with: ".")), locale: Locale(identifier: "en_US_POSIX")),
          amount > 0
    else { return nil }
    let unit = unit.lowercased().trimmingCharacters(in: ["."])
    if ["x", "×", "mal"].contains(unit) { return Quantity(amount) }
    return units[unit].map { Quantity(amount, $0) }
}

/// Namen, die mit einer Zahl beginnen, als `articleKey`. Weitere kommen über `isKnown` aus dem Katalog.
private let numberedNames = ["7 up", "3 wetter taft", "5 minuten terrine", "4 kaese pizza"]

private let fractions: [Substring: String] = [
    "1/2": "0.5", "½": "0.5", "1/4": "0.25", "¼": "0.25", "3/4": "0.75", "¾": "0.75",
]

private let measures: Set<String> = ["g", "kg", "ml", "cl", "l"]

private let units: [String: String] = {
    let spellings = [
        "g": "g gr gramm", "kg": "kg kilo kilogramm", "ml": "ml milliliter", "cl": "cl", "l": "l liter",
        "Stück": "stück stk stck", "Packung": "packung packungen pack pck pkg", "Päckchen": "päckchen",
        "Dose": "dose dosen", "Flasche": "flasche flaschen fl", "Glas": "glas gläser", "Becher": "becher",
        "Beutel": "beutel", "Tüte": "tüte tüten", "Netz": "netz netze", "Bund": "bund", "Kopf": "kopf köpfe",
        "Kiste": "kiste kisten", "Kasten": "kasten kästen", "Karton": "karton kartons", "Tafel": "tafel tafeln",
        "Rolle": "rolle rollen", "Tube": "tube tuben", "Scheibe": "scheibe scheiben", "Stange": "stange stangen",
    ]
    var units: [String: String] = [:]
    for (unit, words) in spellings {
        for word in words.split(separator: " ") { units[String(word)] = unit }
    }
    return units
}()
