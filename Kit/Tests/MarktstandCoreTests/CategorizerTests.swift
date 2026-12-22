import Foundation
import MarktstandCore
import Testing

/// Der echte Katalog: Die Wortregeln bauen auf seinen Namen auf.
private let index: ArticleIndex = {
    let file = AcceptanceTests.root.appending(path: "Kit/Sources/MarktstandCore/Resources/catalog.json")
    let catalog = try! JSONDecoder().decode(Catalog.self, from: Data(contentsOf: file))
    return ArticleIndex([CatalogItem(id: "eigen", name: "Zauberpulver", department: .sweets)] + catalog.items)
}()

private func guess(_ name: String, corrections: [String: Department] = [:]) -> (department: Department, source: CategorySource)? {
    category(for: name, corrections: corrections, index: index)
}

struct CategorizerTests {
    @Test func correctionBeatsCatalogBeatsRule() throws {
        #expect(try #require(guess("EISTEE", corrections: ["eistee": .sweets])) == (.sweets, .correction))
        #expect(try #require(guess("Eistee")) == (.drinks, .catalog))
        #expect(try #require(guess("Pfirsicheistee")) == (.drinks, .rule))
        #expect(try #require(guess("Zauberpulver")) == (.sweets, .catalog))
    }

    /// Das Grundwort zählt, längere Ausnahmen gehen vor.
    @Test(arguments: [
        ("Birnensaft", Department.drinks), ("Almkäse", .chilled), ("Kirschkuchen", .bakery), ("Kaesekuchen", .bakery),
        ("Leberkäse", .meat), ("Sushireis", .pantry), ("Pistazieneis", .frozen), ("Erdbeereis", .frozen), ("Schwein", .meat),
        ("Pinot-Weißwein", .drinks), ("Haselnussbutter", .pantry), ("Sonnenmilch", .drugstore), ("Hundekuchen", .pet),
        ("Fischsalat", .chilled), ("Bataviasalat", .produce), ("Dosenöffner", .household), ("Gefrierdosen", .household),
        ("Hühnerherzen", .meat), ("Rinderherz", .meat), ("Lebkuchenherzen", .sweets), ("Fernsehzeitschrift", .other),
        ("Bio-Milch", .chilled), ("Dosenbier", .drinks), ("Katzenklumpstreu", .pet), ("Zuckerstreuer", .household),
    ])
    func headWordDecides(name: String, department: Department) {
        #expect(guess(name)?.department == department)
    }

    /// Zusätze ändern nichts, außer sie ändern die Aufbewahrung.
    @Test(arguments: [
        ("Rote Bete frisch", Department.produce), ("Parmesan am Stück", .chilled), ("Frische Vollmilch 3,5 %", .chilled),
        ("Gehacktes halb und halb", .meat), ("Joghurt mit Erdbeeren", .chilled), ("Joghurt Erdbeere", .chilled),
        ("Toiletten Papier", .drugstore), ("Pizza Salami", .frozen), ("Shampoo für Babys", .drugstore), ("Futter für Hunde", .pet),
        ("Tiefkühl-Erbsen", .frozen), ("Erbsen TK", .frozen), ("TK-Himbeeren", .frozen), ("Gefrierbeutel groß", .household),
        ("Tomaten getrocknet", .pantry), ("Tomaten gehackt", .pantry), ("Birnen im Glas", .pantry), ("Kichererbsen Dose", .pantry),
        ("Bier in der Dose", .drinks), ("Katzenfutter in der Dose", .pet), ("Joghurt im Glas", .chilled), ("Vegane Bratwürste", .chilled),
    ])
    func descriptionsAreIgnored(name: String, department: Department) {
        #expect(guess(name)?.department == department)
    }

    @Test(arguments: [
        ("Zwibeln", Department.produce), ("paprka rot", .produce), ("ruccola", .produce), ("karoten", .produce), ("avokado", .produce),
        ("Mozarella", .chilled), ("sallami am stück", .meat), ("Hänchenschenkel", .meat), ("Erdbeermarmelde", .pantry),
    ])
    func typos(name: String, department: Department) throws {
        #expect(try #require(guess(name)) == (department, .rule))
    }

    /// „frisch“ ist kein vertippter Fisch, „Schlauch“ kein Lauch, „Crème brulee“ keine Hautcreme.
    @Test(arguments: [
        "", "Geschenk", "Alkohol", "frisch", "Fahrradschlauch", "Kaffee Maschine", "Pizza Hefeteig", "Buttercreme", "Eierkarton",
        "Crème brulee", "Wurst Käse", "mit Milch", "Paket abholen", "🥛",
    ])
    func unclearStaysNil(name: String) {
        #expect(guess(name) == nil)
    }
}
