public enum CategorySource: Sendable { case correction, catalog, rule }

/// Eigene Korrektur vor Katalog vor Wortregeln. `nil` heißt: unklar, die App fragt nach.
/// `corrections` ist nach `articleKey` geschlüsselt.
public func category(
    for name: String, corrections: [String: Department], index: ArticleIndex
) -> (department: Department, source: CategorySource)? {
    let key = articleKey(for: name)
    if let department = corrections[key] { return (department, .correction) }
    if let item = index.item(named: name) { return (item.department, .catalog) }
    if let department = departmentByRule(key) { return (department, .rule) }
    return nil
}

private func departmentByRule(_ key: String) -> Department? {
    // „Joghurt mit Erdbeeren“ ist Joghurt: Was nach dem Verhältniswort kommt, zählt nicht.
    let words = key.split(separator: " ").prefix { !prepositions.contains($0) }
    let departments = Set(words.compactMap(departmentByEnding))
    // Gefrierbeutel sind keine Tiefkühlware.
    if words.contains(where: { word in word == "tk" || frozenPrefixes.contains { word.hasPrefix($0) } }) {
        return departments == [.household] ? .household : .frozen
    }
    // Widersprechen sich die Wörter („Joghurt Erdbeere“), lieber nachfragen als raten.
    return departments.count == 1 ? departments.first : nil
}

/// Das Grundwort steht hinten, das längste passende Ende gewinnt: „Käsekuchen“ ist Kuchen, „Basmatireis“ kein Eis.
private func departmentByEnding(_ word: Substring) -> Department? {
    word.indices.lazy.compactMap { endings[word[$0...]] }.first
}

private let prepositions: Set<Substring> = ["mit", "ohne", "aus", "in", "im", "fuer", "von", "vom", "nach", "zum", "zur"]
private let frozenPrefixes = ["tiefkuehl", "tiefgekuehlt", "tiefgefroren", "gefroren", "gefrier"]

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
            leberkäse lachs forelle fisch garnelen aufschnitt bratwürste
            """),
        (.chilled, """
            milch käse butter joghurt jogurt quark sahne schmand margarine mozzarella eier kartoffelsalat nudelsalat \
            fleischsalat krautsalat wurstsalat eiersalat
            """),
        (.frozen, "eis speiseeis beereis wassereis zuckereis pommes"),
        (.pantry, """
            reis nudeln spaghetti mehl zucker salz essig olivenöl rapsöl sonnenblumenöl speiseöl sesamöl kokosöl leinöl \
            kernöl bratöl soße sauce senf ketchup mayonnaise marmelade konfitüre honig müsli haferflocken linsen \
            gewürz tomatenmark kokosmilch kondensmilch erdnussbutter mandelbutter dosentomaten gewürzgurken essiggurken \
            röstzwiebeln trockenfleisch thunfisch kartoffelmehl backpulver
            """),
        (.sweets, """
            schokolade chips kekse keks bonbons gummibärchen lakritz pralinen studentenfutter überraschungseier \
            schokoladeneier ostereier
            """),
        (.drinks, "saft wasser bier wein sekt limonade limo cola schorle eistee"),
        (.drugstore, """
            shampoo seife zahnpasta zahncreme zahnbürste zahnbürsten zahnseide deo duschgel handcreme sonnencreme \
            gesichtscreme hautcreme nachtcreme tagescreme windeln pflaster taschentücher kosmetiktücher feuchttücher \
            sonnenmilch körpermilch reinigungsmilch körperbutter mundwasser rasierwasser gesichtswasser hustensaft \
            badesalz babyöl körperöl hautöl haaröl massageöl
            """),
        (.household, """
            reiniger waschmittel spülmittel putzmittel weichspüler beutel backpapier küchenpapier küchenrolle \
            küchenrollen alufolie frischhaltefolie batterie batterien glühbirne glühbirnen schwämme \
            spülmaschinensalz regeneriersalz spülmaschinentabs kerzen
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
