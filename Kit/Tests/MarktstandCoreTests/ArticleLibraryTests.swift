import Foundation
@testable import MarktstandCore
import Testing

private let library = ArticleLibrary(catalog: try! Catalog.bundled().items)

@Test func quantitiesReadAsGerman() {
    #expect(Quantity(1500, "g").text == "1,5 kg")
    #expect(Quantity(2, "Flasche").text == "2 Flaschen")
    #expect(Quantity(1, "Packung").text == "1 Packung")
    #expect(Quantity(Decimal(string: "0.5")!, "l").text == "0,5 l")
    #expect(Quantity(3).text == "3")
}

@Test func quantitiesAdd() {
    #expect(Quantity(1, "kg").adding(Quantity(500, "g")) == Quantity(Decimal(string: "1.5")!, "kg"))
    #expect(Quantity(500, "g").adding(Quantity(1, "kg"))?.text == "1,5 kg")
    #expect(Quantity(2).adding(Quantity(3, "Stück")) == Quantity(5, "Stück"))
    #expect(Quantity(2, "l").adding(Quantity(3, "Flasche")) == nil)
    #expect(Quantity(1, "kg").adding(Quantity(1, "l")) == nil)
}

@Test func anotherTapAddsAUsualAmount() {
    let tomatoes = ArticleRequest(name: "Tomaten", unit: "g")
    #expect(tomatoes.initial == nil)
    #expect(tomatoes.total(on: nil) == Quantity(500, "g"))
    #expect(tomatoes.total(on: Quantity(500, "g"))?.text == "1 kg")
    #expect(ArticleRequest(name: "Milch", unit: "l").initial == Quantity(1, "l"))
    #expect(ArticleRequest(name: "Milch", unit: "l").total(on: Quantity(2, "l")) == Quantity(3, "l"))
    #expect(ArticleRequest(name: "Milch", unit: "l", last: Quantity(4, "l")).initial == Quantity(4, "l"))
    #expect(ArticleRequest(name: "Milch", typed: Quantity(2, "l"), unit: "l").total(on: nil) == Quantity(2, "l"))
    #expect(ArticleRequest(name: "Knete").total(on: nil) == Quantity(2))
}

@Test func threeLettersSuggestTheArticle() {
    let draft = library.draft(for: "tom")
    #expect(draft.suggestions.first?.request.name == "Tomaten")
    #expect(draft.suggestions.first?.department == .produce)
    #expect(draft.offersOwn)
    #expect(!library.draft(for: "tomaten").offersOwn)
}

@Test func suggestionKeepsTypedQuantityAndEarlierPieces() throws {
    let draft = library.draft(for: "10 Eier, 2 l milc")
    let milk = try #require(draft.suggestions.first { $0.request.name == "Milch" })
    #expect(draft.requests(choosing: milk).map(\.name) == ["Eier", "Milch"])
    #expect(draft.requests(choosing: milk).last?.typed == Quantity(2, "l"))
    #expect(library.draft(for: "Eier, ").suggestions.isEmpty)
    #expect(library.draft(for: "Eier, ").requests.count == 1)
}

@Test func unknownArticleIsAlwaysOffered() {
    let draft = library.draft(for: "Zauberknete")
    #expect(draft.suggestions.map(\.request.name) == ["Zauberknete"])
    #expect(draft.suggestions.first?.department == .other)
}

@Test func onlyTheSameWordIsNormalized() {
    #expect(library.canonicalName(for: "milch") == "Milch")
    #expect(library.canonicalName(for: "Apfel") == "Äpfel")
    #expect(library.canonicalName(for: "Tabasco") == "Tabasco")
    #expect(library.canonicalName(for: "Cola Zero") == "Cola Zero")
}

@Test(arguments: [
    ("tomatne", "Tomaten"), ("Mlich", "Milch"), ("Mich", "Milch"), ("Eire", "Eier"), ("Banene", "Bananen"), ("Spagetti", "Spaghetti"),
    ("Brokoli", "Brokkoli"), ("Geümse", "Gemüse"), ("Toiletten Papier", "Toilettenpapier"), ("Tomat", "Tomaten"), ("Tabaso", "Tabasco"),
    ("Creme Fresh", "Crème fraîche"), ("Creme fraiche", "Crème fraîche"), ("Creme fersh", "Crème fraîche"), ("Mozarela", "Mozzarella"), ("Schampinions", "Champignons"),
])
func typosBecomeTheKnownArticle(typed: String, expected: String) {
    #expect(library.canonicalName(for: typed) == expected)
}

/// Ein Name ohne Artikel im Katalog fiele sonst still weg.
@Test func heardSpellingsLeadToTheirArticle() {
    for (name, heard) in heardSpellings {
        for typed in heard { #expect(library.artwork(for: library.canonicalName(for: typed)) == library.artwork(for: name), "\(typed)") }
        #expect(library.artwork(for: name) != nil, "\(name)")
    }
}

/// Lieber ein Vertipper zu viel als ein stilles Ersetzen von etwas, das so gemeint war.
@Test(arguments: [
    "Kerne", "Salbe", "Strudel", "Schokoladenei", "Rinde", "Hähnchenwurst", "Dinkelmilch", "Milch 1,5", "Cola Zero", "Zauberknete", "Apfels",
])
func realWordsStay(typed: String) {
    #expect(library.canonicalName(for: typed) == typed)
}

@Test func typosReuseOwnArticles() {
    let own = library.updated(knownNames: ["Zauberknete"], corrections: [:], usage: [:])
    #expect(own.requests(for: "2 Zauberknette").map(\.name) == ["Zauberknete"])
}

/// Schon falsch Eingetragenes, Gekauftes und selbst Einsortiertes darf die Verbesserung nicht verhindern.
@Test func knownMisspellingsAreCorrectedToo() {
    let usage = ArticleUsage(name: "Creme fresh", count: 2, lastBought: .now)
    let own = library.updated(knownNames: ["Creme fresh"], corrections: ["creme fresh": .chilled], usage: ["creme fresh": usage])
    #expect(own.requests(for: "creme fresh").map(\.name) == ["Crème fraîche"])
    #expect(own.draft(for: "creme fre").suggestions.map(\.request.name) == ["Crème fraîche"])
    #expect(own.recent(limit: 4, excluding: []).map(\.request.name) == ["Crème fraîche"])
}

@Test func typedSpellingStaysAvailable() {
    let draft = library.draft(for: "3 tomatne")
    #expect(draft.suggestions.first?.request == draft.requests.last)
    #expect(draft.requests.map(\.name) == ["Tomaten"])
    #expect(draft.literal?.name == "tomatne")
    #expect(draft.literal?.typed?.amount == 3)
    #expect(library.draft(for: "tomaten").literal == nil)
    #expect(library.requests(for: "Eire, Mlich").map(\.name) == ["Eier", "Milch"])
}

@Test func ownArticlesAndUsageShapeTheSearch() {
    let bought = ArticleUsage(name: "Milchzahnpasta", count: 9, lastBought: .now, quantity: Quantity(2, "Tube"))
    let updated = library.updated(
        knownNames: ["Zauberknete"], corrections: ["zauberknete": .sweets], usage: ["milchzahnpasta": bought])
    #expect(updated.draft(for: "zaub").suggestions.first?.department == .sweets)
    #expect(updated.draft(for: "mil").suggestions.first?.request.initial == Quantity(2, "Tube"))
    #expect(library.updated(knownNames: [], corrections: ["milch": .drinks], usage: [:]).department(for: "Milch") == .drinks)
}

@Test func recentMixesLatestAndFrequent() {
    var usage: [String: ArticleUsage] = [:]
    for day in 1...10 {
        usage["neu \(day)"] = ArticleUsage(name: "Neu \(day)", count: 1, lastBought: Date(timeIntervalSince1970: Double(day) * 86400))
    }
    usage["oft"] = ArticleUsage(name: "Oft", count: 20, lastBought: .distantPast)
    let updated = library.updated(knownNames: [], corrections: [:], usage: usage)
    #expect(updated.recent(limit: 4, excluding: ["neu 10"]).map(\.request.name) == ["Neu 9", "Neu 8", "Oft", "Neu 7"])
}

@Test func densityHasHysteresis() {
    #expect(!isDense(openCount: 8, before: false))
    #expect(isDense(openCount: 9, before: false))
    #expect(isDense(openCount: 7, before: true))
    #expect(!isDense(openCount: 6, before: true))
}

@Test func currentItemStaysInTheDepartment() {
    let open: [(department: Department, ids: [String])] = [(.produce, ["Gurke"]), (.chilled, ["Milch", "Eier"])]
    #expect(currentItem(in: open, after: .chilled) == "Milch")
    #expect(currentItem(in: open, after: .bakery) == "Gurke")
    #expect(currentItem(in: [(.produce, []), (.chilled, ["Eier"])], after: .produce) == "Eier")
}
