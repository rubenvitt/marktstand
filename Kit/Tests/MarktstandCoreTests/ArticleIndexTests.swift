import Foundation
import MarktstandCore
import Testing

private let index = ArticleIndex([
    CatalogItem(id: "eigene-1", name: "Omas Marmelade", department: .pantry),
    CatalogItem(id: "milch", name: "Milch", synonyms: ["Vollmilch"], unit: "l", department: .chilled),
    CatalogItem(id: "milchreis", name: "Milchreis", department: .pantry),
    CatalogItem(id: "haltbare-milch", name: "Haltbare Milch", department: .chilled),
    CatalogItem(id: "buttermilch", name: "Buttermilch", department: .chilled),
    CatalogItem(id: "moehren", name: "Möhre", plural: "Möhren", synonyms: ["Karotten"], department: .produce),
    CatalogItem(id: "suesskartoffel", name: "Süßkartoffel", department: .produce),
    CatalogItem(id: "joghurt", name: "Joghurt", department: .chilled),
    CatalogItem(id: "toilettenpapier", name: "Toilettenpapier", department: .drugstore),
])

struct ArticleIndexTests {
    @Test func decodesCatalogFile() throws {
        let json = #"""
            {"version": 1, "items": [
              {"id": "milch", "name": "Milch", "synonyms": ["Vollmilch"], "unit": "l", "department": "chilled"},
              {"id": "ei", "name": "Ei", "plural": "Eier", "synonyms": [], "department": "chilled"}]}
            """#
        let catalog = try JSONDecoder().decode(Catalog.self, from: Data(json.utf8))
        #expect(catalog.version == 1)
        #expect(catalog.items.map(\.plural) == [nil, "Eier"])
        #expect(catalog.items[0].department == .chilled)
    }

    @Test func ranksByKindOfMatch() {
        #expect(index.search("milch").map(\.id) == ["milch", "milchreis", "haltbare-milch", "buttermilch"])
        #expect(index.search("milch", limit: 2).map(\.id) == ["milch", "milchreis"])
    }

    @Test func usageDecidesOnlyWithinSameKind() {
        let usage = ["milchreis": 5, "buttermilch": 99]
        #expect(index.search("mil", usage: usage).map(\.id) == ["milchreis", "milch", "haltbare-milch", "buttermilch"])
    }

    @Test func nameBeatsSynonymOfSameKind() {
        let index = ArticleIndex([
            CatalogItem(id: "ketchup", name: "Ketchup", synonyms: ["Tomatenketchup"], department: .pantry),
            CatalogItem(id: "tomatenmark", name: "Tomatenmark", department: .pantry),
        ])
        #expect(index.search("toma").map(\.id) == ["tomatenmark", "ketchup"])
        #expect(index.search("toma", usage: ["ketchup": 1]).map(\.id) == ["ketchup", "tomatenmark"])
    }

    @Test(arguments: ["Möh", "moeh", "moh", "MOHREN", "Moehren", "Mo\u{308}hren", "karot", "Mörhen", "Möhrne"])
    func findsCarrots(query: String) {
        #expect(index.search(query).first?.id == "moehren")
    }

    @Test(arguments: [
        ("süss", "suesskartoffel"), ("suess", "suesskartoffel"), ("suß", "suesskartoffel"), ("kartof", "suesskartoffel"),
        ("jogurt", "joghurt"), ("yoghurt", "joghurt"), ("Toiletten Papier", "toilettenpapier"),
        ("toilletenpap", "toilettenpapier"), ("marme", "eigene-1"),
    ])
    func forgivesSpelling(query: String, id: String) {
        #expect(index.search(query).first?.id == id)
    }

    @Test(arguments: ["", "  ", "xyz", "xm", "Schrauben"])
    func findsNothing(query: String) {
        #expect(index.search(query).isEmpty)
    }

    @Test func exactLookupUsesNamePluralAndSynonyms() {
        #expect(index.item(named: "MÖHREN")?.id == "moehren")
        #expect(index.item(named: "Karotten")?.id == "moehren")
        #expect(index.item(named: "Möhr") == nil)
    }

    @Test func ownArticleAndNamesWinLookup() {
        let index = ArticleIndex([
            CatalogItem(id: "a", name: "Sahne", synonyms: ["Schmand"], department: .chilled),
            CatalogItem(id: "eigen", name: "Schmand", department: .other),
            CatalogItem(id: "katalog", name: "Schmand", department: .chilled),
        ])
        #expect(index.item(named: "schmand")?.id == "eigen")
    }

    /// Vorgabe: höchstens 5 ms für 1000 Artikel. Gilt für `swift test -c release`; Debug ist nicht optimiert.
    @Test func searchIsFast() {
        let parts = ["Apfel", "Kirsch", "Bio", "Kräuter", "Nuss", "Weizen", "Butter", "Vollkorn", "Tomaten", "Mandel"]
        let items = (0..<1000).map { n in
            CatalogItem(
                id: "a\(n)", name: "\(parts[n % 10])\(parts[n / 10 % 10].lowercased()) \(parts[n / 100])",
                plural: "\(parts[n % 10])\(parts[n / 10 % 10].lowercased())n",
                synonyms: ["\(parts[n / 100]) \(parts[n % 10])", "Sorte \(n)"], department: .other)
        }
        let index = ArticleIndex(items)
        for query in ["a", "but", "Kräuter", "Xollkornbrotmix", "Weizenbuttre"] {
            let fastest = (0..<10).map { _ in ContinuousClock().measure { _ = index.search(query) } }.min()!
            print("Suche „\(query)“: \(fastest)")
            #if !DEBUG
            #expect(fastest < .milliseconds(5))
            #endif
        }
    }
}
