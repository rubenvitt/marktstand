import Foundation

/// Vorberechneter Suchindex. Eigene Artikel vor die des Katalogs stellen, dann gewinnen sie bei gleichem Namen.
public struct ArticleIndex: Sendable {
    private struct Entry {
        let item: CatalogItem
        let terms: [[UInt8]]
        /// Ab hier stehen Synonyme. „toma“ soll Tomaten vor Ketchup zeigen.
        let firstSynonym: Int
    }

    private enum Match: Int {
        case exact, prefix, wordStart, substring, typo
    }

    private let entries: [Entry]
    private let itemsByKey: [String: CatalogItem]
    private let spellings: [Spelling]
    /// Abteilung je Name ohne Leerzeichen: „Toiletten Papier“ und „Toilettenpapier“ sind für die Regeln gleich.
    let departmentsByWord: [String: Department]
    let departmentsBySound: [String: Department]

    public init(_ items: [CatalogItem]) {
        entries = items.map { item in
            let names = [item.name] + [item.plural].compactMap(\.self)
            return Entry(item: item, terms: (names + item.synonyms).map(searchBytes), firstSynonym: names.count)
        }
        // Namen gehen vor Synonymen anderer Artikel.
        var byKey: [String: CatalogItem] = [:]
        var spellings: [Spelling] = []
        for names in [{ [$0.name] }, { [$0.plural].compactMap(\.self) }, \.synonyms] as [(CatalogItem) -> [String]] {
            for item in items {
                for name in names(item) {
                    let key = articleKey(for: name)
                    guard byKey[key] == nil else { continue }
                    byKey[key] = item
                    spellings.append(Spelling(name, item: item))
                }
            }
        }
        for (name, heard) in heardSpellings {
            guard let item = byKey[articleKey(for: name)] else { continue }
            spellings += heard.map { Spelling(name, heard: $0, item: item) }
        }
        itemsByKey = byKey
        self.spellings = spellings
        departmentsByWord = Dictionary(
            byKey.map { ($0.key.replacingOccurrences(of: " ", with: ""), $0.value.department) }, uniquingKeysWith: { first, _ in first })
        departmentsBySound = MarktstandCore.departmentsBySound(departmentsByWord)
    }

    /// Genauer Treffer auf Name, Plural oder Synonym.
    public func item(named name: String) -> CatalogItem? {
        itemsByKey[articleKey(for: name)]
    }

    /// Name, den ein Vertipper meint, siehe `Spelling`. Auch ein Synonym, dann bleibt es eins.
    func correction(of typed: String, prefers: (CatalogItem) -> Bool) -> Spelling? {
        item(named: typed) == nil ? Spelling.correction(of: typed, in: spellings, prefers: prefers) : nil
    }

    /// Bester Treffer zuerst, bei gleicher Trefferart häufig Gekauftes. `usage` zählt Käufe je Artikel-`id`.
    public func search(_ query: String, usage: [String: Int] = [:], limit: Int = 20) -> [CatalogItem] {
        let query = searchBytes(query)
        guard !query.isEmpty else { return [] }

        var hits: [(item: CatalogItem, match: Match, usage: Int, isSynonym: Bool)] = []
        var misses: [Entry] = []
        for entry in entries {
            var best: (match: Match, term: Int)?
            for (i, term) in entry.terms.enumerated() {
                if let match = Self.match(query, in: term), match.rawValue < best?.match.rawValue ?? .max { best = (match, i) }
            }
            if let best {
                hits.append((entry.item, best.match, usage[entry.item.id] ?? 0, best.term >= entry.firstSynonym))
            } else {
                misses.append(entry)
            }
        }
        // Tippfehler stehen immer hinten, also nur suchen, wenn noch Platz ist.
        let allowedEdits = query.count >= 8 ? 2 : query.count >= 4 ? 1 : 0
        if hits.count < limit, allowedEdits > 0 {
            var rows = Array(repeating: Array(repeating: 0, count: query.count + allowedEdits + 1), count: 3)
            for entry in misses
            where entry.terms.contains(where: { Self.isTypo(query, in: $0, allowedEdits: allowedEdits, rows: &rows) }) {
                hits.append((entry.item, .typo, usage[entry.item.id] ?? 0, false))
            }
        }
        return hits.sorted {
            let (a, b) = ($0, $1)
            return (a.match.rawValue, -a.usage, a.isSynonym ? 1 : 0, a.item.name.count, a.item.name, a.item.id)
                < (b.match.rawValue, -b.usage, b.isSynonym ? 1 : 0, b.item.name.count, b.item.name, b.item.id)
        }
        .prefix(limit).map(\.item)
    }

    private static func match(_ query: [UInt8], in term: [UInt8]) -> Match? {
        guard term.count >= query.count else { return nil }
        var best: Match?
        for start in 0...(term.count - query.count) where term[start] == query[0] {
            guard term[start...].starts(with: query) else { continue }
            if start == 0 { return term.count == query.count ? .exact : .prefix }
            if term[start - 1] == space { return .wordStart }
            best = .substring
        }
        return best
    }

    private static func isTypo(_ query: [UInt8], in term: [UInt8], allowedEdits: Int, rows: inout [[Int]]) -> Bool {
        for start in term.indices where start == 0 || term[start - 1] == space {
            if isWithin(allowedEdits, query[...], of: term[start...].prefix(query.count + allowedEdits), wholeWord: false, rows: &rows) {
                return true
            }
        }
        return false
    }
}

private let space = UInt8(ascii: " ")

/// Lockerer als `articleKey`: „Möhren“, „Moehren“ und „Mohren“ sind gleich.
func searchBytes(_ text: String) -> [UInt8] {
    var key = articleKey(for: text)
    for (umlaut, vowel) in [("ae", "a"), ("oe", "o"), ("ue", "u")] { key = key.replacingOccurrences(of: umlaut, with: vowel) }
    return Array(key.utf8)
}

/// Abstand zum ganzen Wort oder zu irgendeinem Anfang davon, denn beim Tippen fehlt das Ende noch.
/// Vertauschte Nachbarn zählen als ein Fehler. `rows` wird wiederverwendet, sonst dominiert das Anlegen die Suche.
func isWithin(
    _ allowedEdits: Int, _ query: ArraySlice<UInt8>, of word: ArraySlice<UInt8>, wholeWord: Bool, rows: inout [[Int]]
) -> Bool {
    guard word.count + allowedEdits >= query.count else { return false }
    let (first, queryFirst) = (word.startIndex, query.startIndex)
    for j in 0...word.count { rows[0][j] = j }
    for i in 1...query.count {
        let (current, previous, beforePrevious) = (i % 3, (i + 2) % 3, (i + 1) % 3)
        rows[current][0] = i
        var best = i
        for j in 0..<word.count {
            let (letter, expected) = (query[queryFirst + i - 1], word[first + j])
            var cost = min(
                rows[previous][j + 1] + 1, rows[current][j] + 1, rows[previous][j] + (letter == expected ? 0 : 1))
            if i > 1, j > 0, letter == word[first + j - 1], query[queryFirst + i - 2] == expected {
                cost = min(cost, rows[beforePrevious][j - 1] + 1)
            }
            rows[current][j + 1] = cost
            best = min(best, cost)
        }
        if best > allowedEdits { return false }
    }
    return !wholeWord || rows[query.count % 3][word.count] <= allowedEdits
}
