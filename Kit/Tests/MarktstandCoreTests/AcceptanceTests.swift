import Foundation
import MarktstandCore
import Testing

/// Abnahme: 95 von 100 typischen Einkäufen landen ohne Netz in der richtigen Abteilung.
/// Beide Listen dienen inzwischen der Entwicklung, ihr Ergebnis sagt also nichts über unbekannte Eingaben.
struct AcceptanceTests {
    struct Line: Decodable { let input: String; let department: String }

    static let root = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// Falsch einsortiert ist schlimmer als nachgefragt. Die Liste enthält nur Ware, die nicht im Katalog steht.
    @Test func rarelyMissortsUnknownArticles() throws {
        let lines = try JSONDecoder().decode(
            [Line].self, from: Data(contentsOf: Self.root.appending(path: "docs/testliste-unbekannt.json")))
        let catalog = try JSONDecoder().decode(
            Catalog.self, from: Data(contentsOf: Self.root.appending(path: "Kit/Sources/MarktstandCore/Resources/catalog.json")))
        let index = ArticleIndex(catalog.items)
        let guesses = lines.map { (line: $0, guess: category(for: $0.input, corrections: [:], index: index)?.department.rawValue) }
        let wrong = guesses.filter { $0.guess != nil && $0.guess != $0.line.department }.map(\.line.input)
        print("testliste-unbekannt: \(guesses.count { $0.guess == $0.line.department }) richtig, \(wrong.count) falsch: \(wrong)")
        #expect(lines.count == 100)
        #expect(wrong.count <= 4)
    }

    @Test(arguments: ["testliste-einkauf", "testliste-unabhaengig", "testliste-versiegelt"])
    func sortsTypicalPurchasesOffline(list: String) throws {
        let lines = try JSONDecoder().decode([Line].self, from: Data(contentsOf: Self.root.appending(path: "docs/\(list).json")))
        let catalog = try JSONDecoder().decode(
            Catalog.self,
            from: Data(contentsOf: Self.root.appending(path: "Kit/Sources/MarktstandCore/Resources/catalog.json"))
        )
        let index = ArticleIndex(catalog.items)
        var misses: [String] = []
        for line in lines {
            let entries = parseEntries(line.input) { index.item(named: $0) != nil }
            let result = entries.count == 1 ? category(for: entries[0].name, corrections: [:], index: index) : nil
            if result?.department.rawValue != line.department {
                misses.append("\(line.input) → \(result?.department.rawValue ?? "nil"), erwartet \(line.department)")
            }
        }
        print("\(list): \(lines.count - misses.count) von \(lines.count)\n  " + misses.joined(separator: "\n  "))
        #expect(lines.count == 100)
        #expect(misses.count <= 5, "\(misses)")
    }
}
