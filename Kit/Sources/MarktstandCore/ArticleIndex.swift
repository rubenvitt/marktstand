import Foundation

/// Vorberechneter Suchindex. Eigene Artikel vor die des Katalogs stellen, dann gewinnen sie bei gleichem Namen.
public struct ArticleIndex: Sendable {
    private struct Entry {
        let item: CatalogItem
        let terms: [[UInt8]]
    }

    private enum Match: Int {
        case exact, prefix, wordStart, substring, typo
    }

    private let entries: [Entry]
    private let itemsByKey: [String: CatalogItem]

    public init(_ items: [CatalogItem]) {
        entries = items.map { item in
            Entry(item: item, terms: ([item.name] + [item.plural].compactMap(\.self) + item.synonyms).map(searchBytes))
        }
        // Namen gehen vor Synonymen anderer Artikel.
        var byKey: [String: CatalogItem] = [:]
        for names in [{ [$0.name] }, { [$0.plural].compactMap(\.self) }, \.synonyms] as [(CatalogItem) -> [String]] {
            for item in items {
                for name in names(item) where byKey[articleKey(for: name)] == nil { byKey[articleKey(for: name)] = item }
            }
        }
        itemsByKey = byKey
    }

    /// Genauer Treffer auf Name, Plural oder Synonym.
    public func item(named name: String) -> CatalogItem? {
        itemsByKey[articleKey(for: name)]
    }

    /// Bester Treffer zuerst, bei gleicher Trefferart häufig Gekauftes. `usage` zählt Käufe je Artikel-`id`.
    public func search(_ query: String, usage: [String: Int] = [:], limit: Int = 20) -> [CatalogItem] {
        let query = searchBytes(query)
        guard !query.isEmpty else { return [] }

        var hits: [(item: CatalogItem, match: Match, usage: Int)] = []
        var misses: [Entry] = []
        for entry in entries {
            if let match = entry.terms.compactMap({ Self.match(query, in: $0) }).min(by: { $0.rawValue < $1.rawValue }) {
                hits.append((entry.item, match, usage[entry.item.id] ?? 0))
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
                hits.append((entry.item, .typo, usage[entry.item.id] ?? 0))
            }
        }
        return hits.sorted {
            ($0.match.rawValue, -$0.usage, $0.item.name.count, $0.item.name, $0.item.id)
                < ($1.match.rawValue, -$1.usage, $1.item.name.count, $1.item.name, $1.item.id)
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
            if isWithin(allowedEdits, query, prefixOf: term[start...].prefix(query.count + allowedEdits), rows: &rows) {
                return true
            }
        }
        return false
    }

    /// Abstand zu irgendeinem Anfang des Worts, denn beim Tippen fehlt das Ende noch.
    /// Vertauschte Nachbarn zählen als ein Fehler. `rows` wird wiederverwendet, sonst dominiert das Anlegen die Suche.
    private static func isWithin(
        _ allowedEdits: Int, _ query: [UInt8], prefixOf word: ArraySlice<UInt8>, rows: inout [[Int]]
    ) -> Bool {
        guard word.count + allowedEdits >= query.count else { return false }
        let first = word.startIndex
        for j in 0...word.count { rows[0][j] = j }
        for i in 1...query.count {
            let (current, previous, beforePrevious) = (i % 3, (i + 2) % 3, (i + 1) % 3)
            rows[current][0] = i
            var best = i
            for j in 0..<word.count {
                let (letter, expected) = (query[i - 1], word[first + j])
                var cost = min(
                    rows[previous][j + 1] + 1, rows[current][j] + 1, rows[previous][j] + (letter == expected ? 0 : 1))
                if i > 1, j > 0, letter == word[first + j - 1], query[i - 2] == expected {
                    cost = min(cost, rows[beforePrevious][j - 1] + 1)
                }
                rows[current][j + 1] = cost
                best = min(best, cost)
            }
            if best > allowedEdits { return false }
        }
        return true
    }
}

private let space = UInt8(ascii: " ")

/// Lockerer als `articleKey`: „Möhren“, „Moehren“ und „Mohren“ sind gleich.
private func searchBytes(_ text: String) -> [UInt8] {
    var key = articleKey(for: text)
    for (umlaut, vowel) in [("ae", "a"), ("oe", "o"), ("ue", "u")] { key = key.replacingOccurrences(of: umlaut, with: vowel) }
    return Array(key.utf8)
}
