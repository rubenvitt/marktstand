import Foundation

public enum CategorySource: Sendable { case correction, catalog, rule }

/// Eigene Korrektur vor Katalog vor Wortregeln. `nil` heißt: unklar, die App fragt nach.
/// `corrections` ist nach `articleKey` geschlüsselt und gilt für alle Listen: Eine Abteilung, die diese nicht hat, zählt nicht.
public func category(
    for name: String, corrections: [String: Department], index: ArticleIndex, departments: ListDepartments = ListDepartments()
) -> (department: Department, source: CategorySource)? {
    if let department = departments.resolve(corrections[articleKey(for: name)]) { return (department, .correction) }
    if let item = index.item(named: name) { return (item.department, .catalog) }
    if let department = departmentByRule(name, index: index) { return (department, .rule) }
    return nil
}

private func departmentByRule(_ name: String, index: ArticleIndex) -> Department? {
    // Der Bindestrich hält ein Kompositum zusammen: „Blumenkohl-Pizzaboden“ ist kein Kohl.
    let words = articleKey(for: name.replacingOccurrences(of: "-", with: "")).split(separator: " ").map(String.init)

    // Längste bekannte Wortfolge zuerst: „saure Sahne“, „Toiletten Papier“, „Eis am Stiel“.
    var known: [Department] = []
    var unknown: [String] = []
    var position = 0
    while position < words.count, !prepositions.contains(words[position]) {
        let lengths = stride(from: min(4, words.count - position), through: 2, by: -1)
        if let (length, department) = lengths.lazy.compactMap({ length -> (Int, Department)? in
            let phrase = words[position..<position + length].joined()
            return (index.departmentsByWord[phrase] ?? vocabulary.whole[phrase]).map { (length, $0) }
        }).first {
            known.append(department)
            position += length
            continue
        }
        let word = words[position]
        position += 1
        let isKnownWord = (index.departmentsByWord[word] ?? vocabulary.whole[word]) != nil
        if !isKnownWord, isDescription(word) { continue }
        // „Creme“ oder „Gebäck“ sagt erst allein etwas aus, neben anderen Wörtern nicht: „Crème fraîche“.
        let isAmbiguous = words.count > 1 && vocabulary.ambiguous.contains(word)
        if !isAmbiguous, let department = department(ofWord: word, index: index) {
            known.append(department)
        } else if !vocabulary.ambiguous.contains(where: word.hasSuffix) {
            unknown.append(word)
        }
    }
    // Tippfehler nur suchen, wenn sonst nichts passt: Unbekanntes neben Bekanntem ist meist eine Marke.
    if known.isEmpty { known = unknown.compactMap { departmentForTypo($0, index: index) } }

    // „Joghurt mit Erdbeeren“ ist Joghurt: Was nach dem Verhältniswort steht, ändert höchstens die Aufbewahrung.
    return combine(Set(known), words: words, trailing: words[position...])
}

private func combine(_ found: Set<Department>, words: [String], trailing: ArraySlice<String>) -> Department? {
    var departments = found
    func mentions(_ prefixes: [String]) -> Bool { words.contains { word in prefixes.contains { word.hasPrefix($0) } } }

    if mentions(frozenPrefixes) { return departments == [.household] ? .household : .frozen }
    if trailing.contains(where: { petOwners.contains($0) }) { return .pet }
    // Zum Aufbacken gibt es frisch, haltbar und gefroren.
    if trailing.contains("aufbacken"), departments != [.bakery] { return nil }

    // Obst neben einer Ware ist die Sorte: „Joghurt Erdbeere“, „Tomaten Ketchup“. Ebenso „Pizza Salami“.
    if departments.count > 1 { departments.remove(.produce) }
    if departments == [.meat, .frozen] || departments == [.meat, .sweets] { departments.remove(.meat) }
    guard departments.count == 1, let department = departments.first else { return nil }

    switch department {
    case .produce where mentions(["tomate"]) && mentions(["gehackt", "geschaelt", "stueckig"]): return .pantry
    case .produce where mentions(preservedPrefixes) || words.contains(where: containers.contains): return .pantry
    case .meat where mentions(["dosen"]) || words.contains(where: containers.contains): return .pantry
    case .meat where mentions(["vegan", "vegetarisch", "veggie", "tofu", "soja", "pflanzlich"]): return .chilled
    case .pantry where mentions(["gebrannt", "kandiert", "gesalzen", "schokoliert"]): return .sweets
    default: return department
    }
}

/// Das Grundwort steht hinten, das längste passende Ende gewinnt: „Käsekuchen“ ist Kuchen, „Basmatireis“ kein Eis.
private func department(ofWord word: String, index: ArticleIndex) -> Department? {
    if let department = index.departmentsByWord[word] ?? vocabulary.whole[word] { return department }
    if word.count >= 5, let department = index.departmentsBySound[soundKey(word)] ?? vocabulary.sounds[soundKey(word)] { return department }
    if petPrefixes.contains(where: { word.hasPrefix($0) }) { return .pet }
    for start in word.indices.dropFirst() {
        let ending = String(word[start...])
        if vocabulary.ambiguous.contains(ending) { break }
        if let department = vocabulary.endings[ending] { return department }
        // Kurze Katalognamen stecken zufällig in anderen Wörtern: „Rum“, „Eis“, „Tee“.
        if ending.count >= 5, let department = index.departmentsByWord[ending] { return department }
    }
    // „Hühnerherzen“ sind Fleisch, „Schokoherzen“ nicht.
    let isAnimalPart = animals.contains { animal in
        word.hasPrefix(animal) && animalParts.contains { word.dropFirst(animal.count).hasSuffix($0) }
    }
    return isAnimalPart ? .meat : nil
}

/// Gleicht häufige Schreibfehler an: „Mozarella“, „Avokado“, „Hänchen“. „ruccola“ endet so auch nicht auf Cola.
func soundKey(_ word: String) -> String {
    var key = ""
    for (character, next) in zip(word, Array(word.dropFirst()) + [" "]) {
        var character = character
        if character == "c", next != "h" { character = "k" }
        if character == "h", let last = key.last, last != "c", last != "s" { continue }
        if character != key.last { key.append(character) }
    }
    return key
}

/// Klingen Wörter verschiedener Abteilungen gleich, fällt der Eintrag weg.
func departmentsBySound(_ departments: [String: Department]) -> [String: Department] {
    Dictionary(grouping: departments.filter { $0.key.count >= 5 }) { soundKey($0.key) }
        .compactMapValues { Set($0.map(\.value)).count == 1 ? $0[0].value : nil }
}

/// Ein Fehler ab 5, zwei ab 12 Zeichen, erster Buchstabe richtig. Kommen mehrere Abteilungen infrage, gilt keine.
private func departmentForTypo(_ word: String, index: ArticleIndex) -> Department? {
    let query = Array(word.utf8)
    guard (5...40).contains(query.count) else { return nil }
    var rows = Array(repeating: Array(repeating: 0, count: 64), count: 3)

    func candidates(edits: Int, asEnding: Bool) -> Set<Department> {
        var found: Set<Department> = []
        for (term, department) in [index.departmentsByWord, vocabulary.whole].joined() {
            let term = Array(term.utf8)
            guard term.count >= (asEnding ? 7 : 5), term.count < 60 else { continue }
            // Als Ende eines Kompositums („Erdbeermarmelde“) bleiben davor mindestens drei Zeichen.
            let lengths = asEnding ? max(1, term.count - edits)...(term.count + edits) : query.count...query.count
            for length in lengths where length <= query.count && (!asEnding || length + 3 <= query.count) {
                let part = query.suffix(length)
                // Kurze Wörter mit anderem Buchstaben sind oft echte: „Kerze“ und „Kerne“, „Sprudel“ und „Strudel“.
                if part.count <= 7, part.count == term.count, part.sorted() != term.sorted() { continue }
                if part.first == term.first, abs(part.count - term.count) <= edits,
                   isWithin(edits, part, of: term[...], wholeWord: true, rows: &rows) {
                    found.insert(department)
                    break
                }
            }
        }
        return found
    }

    for (edits, asEnding) in [(1, false), (2, false), (1, true)] where edits == 1 || query.count >= 12 {
        let found = candidates(edits: edits, asEnding: asEnding)
        if !found.isEmpty { return found.count == 1 ? found.first : nil }
    }
    return nil
}

/// Eigenschaften ohne Einfluss auf die Abteilung, auch gebeugt. Sie dürfen nicht als Tippfehler gelten („frisch“, „Fisch“).
private func isDescription(_ word: String) -> Bool {
    if word.allSatisfy(\.isNumber) || descriptions.contains(word) { return true }
    return ["e", "er", "es", "en", "em"].contains { word.hasSuffix($0) && descriptions.contains(String(word.dropLast($0.count))) }
}

private func keys(_ words: String) -> Set<String> {
    Set(words.split(separator: " ").map { articleKey(for: String($0)) })
}

private let descriptions = keys("""
    frisch natur naturell bio regional ganz halb gemahlen gerieben geraspelt geschnitten gehackt gewürfelt gehobelt gestiftelt \
    geräuchert gekocht gegart gebraten geröstet gesalzen ungesalzen gesüßt ungesüßt gemischt mariniert gewürzt gefüllt entsteint \
    getrocknet passiert stückig geschält ungeschält gebrannt kandiert eingelegt paniert portioniert abgepackt lose reif unreif \
    groß große klein kleine mittel mittelgroß dick dünn fein grob lang kurz rund weich hart fest zart kernig cremig flüssig \
    rot gelb grün weiß schwarz braun blau orangefarben bunt hell dunkel rosa violett süß sauer edelsüß rosenscharf scharf mild \
    mittelscharf pikant herb würzig medium still classic klassisch spritzig trocken halbtrocken lieblich alkoholfrei alt jung \
    mittelalt gereift fettarm fettreduziert mager entrahmt laktosefrei glutenfrei zuckerfrei zuckerreduziert light zero leicht \
    vegan vegetarisch extra nativ kaltgepresst raffiniert original pur neutral sensitiv günstig billig gut lecker neu \
    haltbar kernlos bissfest festkochend mehligkochend vorwiegend nachfüllbar parfümfrei nass und oder bitte viel wenig etwas \
    packung packungen pack flasche flaschen becher tüte tüten stück scheiben groesse xl xxl doppelt dreilagig
    """)
private let prepositions = keys("mit ohne aus in im am an auf für von vom nach zu zum zur bei à")
private let containers = keys("dose dosen glas gläser konserve")
private let frozenPrefixes = ["tk", "tiefkuehl", "tiefgekuehlt", "tiefgefroren", "gefroren"]
private let preservedPrefixes = ["dosen", "getrocknet", "gemahlen", "eingelegt", "passiert", "eingekocht"]
private let petPrefixes = ["hunde", "katzen", "welpen", "kitten", "hamster", "wellensittich", "aquarium"]
private let petOwners = keys("hund hunde katze katzen kater welpen kitten hamster kaninchen meerschweinchen vögel wellensittich fische")
private let animals = [
    "huhn", "huehner", "haehnchen", "puten", "truthahn", "enten", "gaense", "rinder", "rinds", "ochsen", "kalbs", "schweine",
    "schweins", "lamm", "wild", "hirsch", "reh", "kaninchen", "hasen",
]
private let animalParts = [
    "herz", "herzen", "zunge", "zungen", "schwanz", "brust", "brueste", "fluegel", "hals", "haelse", "ruecken", "magen", "maegen",
    "niere", "nieren", "nacken", "bauch", "backe", "backen", "baeckchen", "schulter", "lende", "oberkeule", "fuesse", "karree",
    "wuerfel", "streifen", "spiesse", "knochen",
]

/// Echtes Wort, auch wenn es kein Artikel ist: „Salbe“ ist kein vertippter Salbei.
func isInVocabulary(_ name: String) -> Bool { vocabulary.whole[articleKey(for: name).replacingOccurrences(of: " ", with: "")] != nil }

private let vocabulary: (whole: [String: Department], sounds: [String: Department], endings: [String: Department], ambiguous: Set<String>) = {
    var whole: [String: Department] = [:], endings: [String: Department] = [:]
    for (department, words) in departmentWords {
        for word in words.split(separator: " ") {
            let key = articleKey(for: word.replacingOccurrences(of: "-", with: ""))
            if !word.hasPrefix("-") { whole[key] = department }
            if !word.hasPrefix("=") { endings[key] = department }
        }
    }
    return (whole, departmentsBySound(whole), endings, keys(ambiguousEndings.replacingOccurrences(of: "-", with: "")))
}()
