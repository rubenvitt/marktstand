import Foundation

/// Ein bekannter Name, bereit zum Vergleich mit Vertipptem.
struct Spelling: Sendable {
    let text: String
    let key: [UInt8]
    /// `nil`, wenn der Name zu kurz ist, um am Klang erkannt zu werden.
    let sound: String?
    let item: CatalogItem

    /// `heard` ist eine Schreibweise nach Gehör, die `text` meint.
    init(_ text: String, heard: String? = nil, item: CatalogItem) {
        self.text = text
        key = searchBytes(heard ?? text)
        sound = wholeSound(heard ?? text)
        self.item = item
    }

    /// Bekannter Name, der gemeint war, oder `nil`. Vorsichtig, denn hier wird ohne Rückfrage ersetzt:
    /// gleicher erster Buchstabe, gleiche Ziffern, nur übliche Vertipper, und bei mehreren gleich guten Artikeln keiner.
    /// Beginnt ein bekannter Name so, ist das Wort nur nicht fertig: „Apfels“ wird zu keinem Apfel, „Tomat“ schon zur Tomate.
    /// `prefers` entscheidet einen Gleichstand.
    static func correction(of typed: String, in spellings: [Spelling], prefers: (CatalogItem) -> Bool) -> Spelling? {
        let query = searchBytes(typed)
        // Nur ein Umlaut fehlt („Kase“) oder eine Schreibweise nach Gehör.
        if let same = spellings.first(where: { $0.key == query }) { return same }
        guard (4...40).contains(query.count), !isInVocabulary(typed) else { return nil }
        let sound = wholeSound(typed)
        // „Mozarela“ hat zwei Fehler, klingt aber genau gleich.
        let sameSound = sound == nil ? [] : spellings.filter { $0.sound == sound }
        if !sameSound.isEmpty, Set(sameSound.map(\.item.id)).count == 1, sameSound[0].key.filter(isDigit) == query.filter(isDigit) {
            return sameSound[0]
        }
        let unfinished = spellings.filter { $0.key.starts(with: query) }
        let spellings = unfinished.isEmpty ? spellings : unfinished
        let digits = query.filter(isDigit)
        var limit = query.count >= 12 ? 2 : 1
        var best: [Spelling] = []
        for spelling in spellings where spelling.key.first == query[0] && abs(spelling.key.count - query.count) <= limit {
            // Bei vier Buchstaben ist fast jedes Wort das nächste: nur Dreher und ein fehlender Buchstabe („Eire“, „Mich“).
            if query.count == 4, spelling.key.count < 5, spelling.key.sorted() != query.sorted() { continue }
            guard spelling.key.count >= 4, let distance = typingDistance(query, spelling.key, limit: limit),
                  spelling.key.filter(isDigit) == digits else { continue }
            if distance < limit { (limit, best) = (distance, []) }
            best.append(spelling)
        }
        if Set(best.map(\.item.id)).count > 1 { best = best.filter { prefers($0.item) } }
        guard Set(best.map(\.item.id)).count == 1 else { return nil }
        return best.min { ($0.key.count, $0.text) < ($1.key.count, $1.text) }
    }
}

private func wholeSound(_ name: String) -> String? {
    let key = articleKey(for: name).replacingOccurrences(of: " ", with: "")
    return key.count >= 6 ? soundKey(key) : nil
}

/// Nach Gehör geschrieben und zu weit weg für `typingDistance`. Vertipper darin werden ebenfalls erkannt.
let heardSpellings: [(name: String, heard: [String])] = [
    ("Crème fraîche", ["creme fresh", "creme fresch", "creme frech", "creme fraish", "creme fraisch", "creme frais", "creme fraiche", "kreme fresch", "krem fresch", "crem fresh"]),
    ("Champignons", ["schampinions", "schampinjons", "champinions", "champinjons", "schampignons"]),
    ("Baguette", ["baget", "bagett", "bagette", "bagete"]),
    ("Croissants", ["krossants", "kroasongs", "croissongs", "croisants", "krossant", "kroassant"]),
    ("Gnocchi", ["njoki", "nocki", "nokki", "gnotschi", "gnoki"]),
    ("Zucchini", ["zutschini", "sukini", "tsukini"]),
    ("Ciabatta", ["tschabatta", "schiabatta", "chabatta", "tschiabatta"]),
    ("Chicorée", ["schikore", "chikoree"]),
    ("Joghurt", ["jogurth", "yoghurt", "yogurt", "jogurd"]),
    ("Mozzarella", ["motzarella", "mozarela", "mozerella"]),
    ("Mascarpone", ["maskapone", "marscapone", "mascapone"]),
    ("Camembert", ["kamenbär", "camenbert", "kamembär", "camembär"]),
    ("Gorgonzola", ["gorgonsola"]),
    ("Halloumi", ["halumi", "haloumi", "hallumi"]),
    ("Hummus", ["humus", "houmous"]),
    ("Gyros", ["güros", "jiros"]),
    ("Chorizo", ["schoriso", "tschoriso", "choriso"]),
    ("Guacamole", ["guakamole", "wakamole", "quacamole"]),
    ("Couscous", ["kuskus", "cuscus", "kouskous"]),
    ("Quinoa", ["kinoa", "chinoa", "kinwa"]),
    ("Smoothie", ["smuthie", "smusi", "smoothi", "smuvie"]),
    ("Cornflakes", ["kornfleks", "cornflacks", "kornflakes", "cornfleks"]),
    ("Ketchup", ["ketschup", "ketschap", "catchup"]),
    ("Mayonnaise", ["majonese", "mayonese", "majonaise"]),
    ("Hollandaise", ["hollondaise", "holondes", "hollandes"]),
    ("Balsamico", ["balsamiko"]),
    ("Prosecco", ["prosseko", "proseko"]),
    ("Champagner", ["schampagner", "schampanjer"]),
    ("Shampoo", ["schampo", "schampu", "shampo", "champoo"]),
    ("Lasagne", ["lasanje", "lasanja", "lasagna"]),
]

private func isDigit(_ byte: UInt8) -> Bool { (48...57).contains(byte) }

/// Vertauschte Nachbarn, ein Buchstabe zu viel oder zu wenig und ein plausibel verwechselter zählen je eins.
/// Andere Ersetzungen kosten zwei: „Kerze“ ist keine vertippte „Kerne“.
private func typingDistance(_ a: [UInt8], _ b: [UInt8], limit: Int) -> Int? {
    var (beforePrevious, previous) = ([Int](), Array(0...b.count))
    for i in 1...a.count {
        var current = [i]
        for j in 1...b.count {
            let (x, y) = (a[i - 1], b[j - 1])
            var cost = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (x == y ? 0 : isMixUp(x, y) ? 1 : 2))
            if i > 1, j > 1, x == b[j - 2], a[i - 2] == y { cost = min(cost, beforePrevious[j - 2] + 1) }
            current.append(cost)
        }
        if current.min()! > limit { return nil }
        (beforePrevious, previous) = (previous, current)
    }
    return previous[b.count] <= limit ? previous[b.count] : nil
}

/// Nachbarn auf der deutschen Tastatur oder ähnlich klingende Buchstaben.
private func isMixUp(_ a: UInt8, _ b: UInt8) -> Bool { mixUps.contains([a, b]) || mixUps.contains([b, a]) }

private let mixUps: Set<[UInt8]> = {
    var pairs: Set<[UInt8]> = []
    let rows = ["qwertzuiop", "asdfghjkl", "yxcvbnm"].map { Array($0.utf8) }
    for (r, row) in rows.enumerated() {
        for (i, key) in row.enumerated() {
            if i + 1 < row.count { pairs.insert([key, row[i + 1]]) }
            // Die nächste Reihe ist nach rechts versetzt.
            if r + 1 < rows.count { for k in [i - 1, i] where rows[r + 1].indices.contains(k) { pairs.insert([key, rows[r + 1][k]]) } }
        }
    }
    for sound in ["ae", "ei", "ou", "bp", "dt", "gk", "ck", "sz", "cz", "vf", "vw", "iy"] { pairs.insert(Array(sound.utf8)) }
    return pairs
}()
