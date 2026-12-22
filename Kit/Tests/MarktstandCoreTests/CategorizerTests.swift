import MarktstandCore
import Testing

private let index = ArticleIndex([
    CatalogItem(id: "tofu", name: "Tofu", synonyms: ["Räuchertofu"], department: .chilled),
    CatalogItem(id: "eistee", name: "Eistee", department: .other),
])

private func guess(_ name: String, corrections: [String: Department] = [:]) -> (department: Department, source: CategorySource)? {
    category(for: name, corrections: corrections, index: index)
}

struct CategorizerTests {
    @Test func correctionBeatsCatalogBeatsRule() throws {
        #expect(try #require(guess("EISTEE", corrections: ["eistee": .sweets])) == (.sweets, .correction))
        #expect(try #require(guess("Eistee")) == (.other, .catalog))
        #expect(try #require(guess("Pfirsicheistee")) == (.drinks, .rule))
        #expect(guess("Räuchertofu")?.source == .catalog)
    }

    @Test(arguments: [
        ("Apfelsaft", Department.drinks), ("Bergkäse", .chilled), ("Käsekuchen", .bakery), ("Kaesekuchen", .bakery),
        ("Leberkäse", .meat), ("Basmatireis", .pantry), ("Milchreis", .pantry), ("Vanilleeis", .frozen),
        ("Erdbeereis", .frozen), ("Wassereis", .frozen), ("Rucola", .produce), ("Schwein", .meat), ("Weißwein", .drinks),
        ("Erdnussbutter", .pantry), ("Sonnenmilch", .drugstore), ("Kokosmilch", .pantry), ("Zahnpasta", .drugstore),
        ("Glühbirnen", .household), ("Olivenöl", .pantry), ("Hundekuchen", .pet), ("Mundwasser", .drugstore),
        ("Tiefkühlpizza", .frozen), ("tiefkühl-Erbsen", .frozen), ("TK Spinat", .frozen), ("TK-Spinat", .frozen), ("Bio-Milch", .chilled), ("Gefrierbeutel", .household),
        ("Joghurt mit Erdbeeren", .chilled), ("Shampoo für Babys", .drugstore), ("Frische Vollmilch 3,5 %", .chilled),
        ("Kartoffelsalat", .chilled), ("Eier", .chilled), ("Kirschen im Glas", .pantry), ("Dosenpfirsiche", .pantry),
        ("Bier in der Dose", .drinks), ("Cola aus der Dose", .drinks), ("Dosenbier", .drinks),
        ("Katzenfutter in der Dose", .pet), ("Joghurt im Glas", .chilled), ("Vegane Bratwürste", .chilled), ("Müllbeutel", .household),
    ])
    func rules(name: String, department: Department) throws {
        #expect(try #require(guess(name)) == (department, .rule))
    }

    @Test(arguments: ["", "Geschenk", "Alkohol", "Joghurt Erdbeere", "Käse Kuchen", "Teebeutel", "Dosenöffner", "Gefrierdosen", "Blumenkohl-Pizzaboden", "mit Milch", "🥛"])
    func unclearStaysNil(name: String) {
        #expect(guess(name) == nil)
    }
}
