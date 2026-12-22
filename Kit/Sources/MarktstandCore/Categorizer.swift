import Foundation

public enum CategorySource: Sendable { case correction, catalog, rule }

/// Eigene Korrektur vor Katalog vor Wortregeln. `nil` heißt: unklar, die App fragt nach.
/// `corrections` ist nach `articleKey` geschlüsselt.
public func category(
    for name: String, corrections: [String: Department], index: ArticleIndex
) -> (department: Department, source: CategorySource)? {
    let key = articleKey(for: name)
    if let department = corrections[key] { return (department, .correction) }
    if let item = index.item(named: name) { return (item.department, .catalog) }
    // Der Bindestrich hält ein Kompositum zusammen: „Blumenkohl-Pizzaboden“ ist kein Kohl.
    if let department = departmentByRule(articleKey(for: name.replacingOccurrences(of: "-", with: ""))) { return (department, .rule) }
    return nil
}

private func departmentByRule(_ key: String) -> Department? {
    // „Joghurt mit Erdbeeren“ ist Joghurt: Was nach dem Verhältniswort kommt, zählt nicht.
    let allWords = key.split(separator: " ")
    let words = allWords.prefix { !prepositions.contains($0) }
    let departments = Set(words.compactMap(departmentByEnding))
    // Gefrierbeutel sind keine Tiefkühlware.
    if words.contains(where: { word in frozenPrefixes.contains { word.hasPrefix($0) } }) {
        return departments == [.household] ? .household : .frozen
    }
    // „Kirschen im Glas“, „Dosenpfirsiche“; Dosenbier bleibt Getränk.
    let isPreserved = allWords.dropFirst(words.count).contains { $0 == "glas" || $0 == "dose" }
        || words.contains { $0.hasPrefix("dosen") }
    if isPreserved, departments == [.produce] || departments == [.meat] { return .pantry }
    if departments == [.meat], words.contains(where: { word in meatlessPrefixes.contains { word.hasPrefix($0) } }) { return .chilled }
    // Widersprechen sich die Wörter („Joghurt Erdbeere“), lieber nachfragen als raten.
    return departments.count == 1 ? departments.first : nil
}

/// Das Grundwort steht hinten, das längste passende Ende gewinnt: „Käsekuchen“ ist Kuchen, „Basmatireis“ kein Eis.
private func departmentByEnding(_ word: Substring) -> Department? {
    word.indices.lazy.compactMap { endings[word[$0...]] }.first
}

private let prepositions: Set<Substring> = ["mit", "ohne", "aus", "in", "im", "fuer", "von", "vom", "nach", "zum", "zur"]
private let frozenPrefixes = ["tk", "tiefkuehl", "tiefgekuehlt", "tiefgefroren", "gefroren"]
private let meatlessPrefixes = ["vegan", "vegetarisch", "veggie", "tofu"]

private let endings: [Substring: Department] = {
    // Ausnahmen stehen als längeres Ende in ihrer eigenen Abteilung.
    let rules: [(Department, String)] = [
        (.produce, """
            apfel äpfel birne birnen banane bananen beere beeren traube trauben kirsche kirschen orange orangen \
            zitrone zitronen melone melonen pfirsich pfirsiche tomate tomaten gurke gurken paprika möhre möhren karotte \
            karotten kartoffel kartoffeln zwiebel zwiebeln salat kohl spinat rucola zucchini champignons pilze kürbis \
            lauch spargel
            """),
        (.bakery, """
            brot brote brötchen toast baguette kuchen torte croissant croissants brezel brezeln semmel semmeln
            """),
        (.meat, """
            fleisch hack wurst würstchen schinken salami schnitzel steak steaks filet filets hähnchen schwein \
            leberkäse fleischkäse lachs forelle fisch garnelen aufschnitt bratwürste
            """),
        (.chilled, """
            milch käse butter joghurt jogurt quark sahne schmand margarine mozzarella eier kartoffelsalat nudelsalat \
            fleischsalat krautsalat wurstsalat eiersalat
            """),
        (.frozen, "eis beereis wassereis zuckereis pommes flammkuchen"),
        (.pantry, """
            reis nudeln spaghetti mehl zucker salz essig olivenöl rapsöl sonnenblumenöl speiseöl sesamöl kokosöl leinöl \
            kernöl bratöl soße sauce senf ketchup mayonnaise marmelade konfitüre honig müsli haferflocken linsen \
            gewürz tomatenmark kokosmilch kondensmilch erdnussbutter mandelbutter gewürzgurken essiggurken \
            röstzwiebeln dicksaft zitronensaft thunfisch kartoffelmehl backpulver
            """),
        (.sweets, """
            schokolade chips kekse keks bonbons gummibärchen lakritz pralinen studentenfutter überraschungseier \
            schokoladeneier schokoeier ostereier lebkuchen
            """),
        (.drinks, "saft wasser bier wein sekt limonade limo cola schorle eistee"),
        (.drugstore, """
            shampoo seife zahnpasta zahncreme zahnbürste zahnbürsten zahnseide deo duschgel haarwaschmittel handcreme sonnencreme \
            gesichtscreme hautcreme nachtcreme tagescreme windeln pflaster taschentücher kosmetiktücher feuchttücher \
            sonnenmilch körpermilch reinigungsmilch körperbutter mundwasser rasierwasser gesichtswasser hustensaft \
            badesalz babyöl körperöl hautöl haaröl massageöl
            """),
        (.household, """
            reiniger waschmittel spülmittel putzmittel weichspüler müllbeutel gefrierbeutel frischhaltebeutel backpapier küchenpapier küchenrolle \
            küchenrollen alufolie frischhaltefolie batterie batterien glühbirne glühbirnen schwämme \
            spülmaschinensalz geschirrspülersalz fleckensalz scheuermilch regeneriersalz spülmaschinentabs kerzen
            """),
        (.pet, """
            hundefutter katzenfutter tierfutter vogelfutter fischfutter trockenfutter nassfutter katzenstreu \
            hundekuchen
            """),
    ]
    var endings: [Substring: Department] = [:]
    for (department, words) in rules {
        for word in words.split(separator: " ") { endings[Substring(articleKey(for: String(word)))] = department }
    }
    return endings
}()
