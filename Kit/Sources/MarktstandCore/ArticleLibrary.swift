import Foundation

/// Was dieses Gerät über Käufe eines Artikels weiß.
public struct ArticleUsage: Hashable, Sendable {
    public var name: String
    public var count: Int
    public var lastBought: Date
    public var quantity: Quantity?

    public init(name: String, count: Int, lastBought: Date, quantity: Quantity? = nil) {
        self.name = name
        self.count = count
        self.lastBought = lastBought
        self.quantity = quantity
    }
}

public struct Suggestion: Identifiable, Hashable, Sendable {
    public var id: String
    public var department: Department
    public var request: ArticleRequest
}

/// Getippter Text, zerlegt und mit Vorschlägen für das letzte Stück.
public struct EntryDraft: Hashable, Sendable {
    public var text = ""
    /// Alles, was die Eingabetaste übernimmt.
    public var requests: [ArticleRequest] = []
    /// Vorschläge samt eigenem Artikel, falls nichts passt. Bester zuerst.
    public var suggestions: [Suggestion] = []
    /// Das letzte Stück steht so noch nicht an erster Stelle der Vorschläge.
    public var offersOwn = false
    /// Das letzte Stück genau wie getippt, falls es verbessert wurde.
    public var literal: ArticleRequest?

    public init() {}

    /// Ein Vorschlag ersetzt nur das letzte Stück: „Eier, mil“ und ein Tipp auf Milch ergeben beides.
    public func requests(choosing suggestion: Suggestion) -> [ArticleRequest] { requests.dropLast() + [suggestion.request] }
}

/// Woher das Bild eines Artikels kommt.
public enum ArtworkSource: Hashable, Sendable {
    /// Mitgeliefert, nach Katalog-ID.
    case catalog(String)
    /// Von einem Modell gezeichnet, geprüftes SVG.
    case drawn(String)
}

/// Von Modellen ergänzte Abteilungen und Bilder einer Liste.
public struct GeneratedArticles: Sendable {
    let version = UUID()
    let department: @Sendable (String) -> Department?
    let svg: @Sendable (String) -> String?
    let departments: ListDepartments

    public init(
        departments: ListDepartments = ListDepartments(), department: @escaping @Sendable (String) -> Department?,
        svg: @escaping @Sendable (String) -> String?
    ) {
        self.departments = departments
        self.department = department
        self.svg = svg
    }
}

/// Katalog, eigene Artikel, Korrekturen und Käufe in einem unveränderlichen Stand. Außerhalb des Hauptthreads bauen.
public struct ArticleLibrary: Sendable {
    /// Ändert sich mit jedem Stand, damit die Oberfläche nicht den ganzen Index vergleichen muss.
    public var version: [UUID?] { [base, generated?.version] }
    private var base = UUID()
    /// Gilt nur für die gezeigte Liste.
    public var generated: GeneratedArticles?
    private let catalog: [CatalogItem]
    private let catalogIndex: ArticleIndex
    private var index: ArticleIndex
    private var corrections: [String: Department] = [:]
    private var usage: [String: ArticleUsage] = [:]
    private var usageByID: [String: Int] = [:]

    public init(catalog: [CatalogItem]) {
        self.catalog = catalog
        catalogIndex = ArticleIndex(catalog)
        index = catalogIndex
    }

    /// - Parameters:
    ///   - knownNames: Namen aller je eingetragenen Artikel.
    ///   - corrections: Eigene Abteilungen nach `articleKey`.
    ///   - usage: Käufe nach `articleKey`.
    public func updated(knownNames: [String], corrections: [String: Department], usage: [String: ArticleUsage]) -> ArticleLibrary {
        var library = self
        library.base = UUID()
        library.corrections = corrections
        // Käufe unter falscher Schreibweise zählen für den richtigen Artikel.
        library.usage = usage.sorted { $0.key < $1.key }.reduce(into: [:]) { result, entry in
            var usage = entry.value
            usage.name = catalogName(forMisspelled: usage.name) ?? usage.name
            let key = articleKey(for: usage.name)
            if let other = result[key] {
                usage = usage.lastBought > other.lastBought ? usage : other
                usage.count = entry.value.count + other.count
            }
            result[key] = usage
        }
        var seen: Set<String> = []
        // Falschschreibungen bleiben draußen. Sonst wären sie eigene Artikel und würden nie mehr verbessert.
        let own = (library.usage.values.map(\.name).sorted() + knownNames).filter {
            catalogIndex.item(named: $0) == nil && seen.insert(articleKey(for: $0)).inserted && catalogName(forMisspelled: $0) == nil
        }
        library.index = own.isEmpty ? catalogIndex : ArticleIndex(own.map {
            CatalogItem(id: "own-" + articleKey(for: $0), name: $0, department: library.department(for: $0))
        } + catalog)
        library.usageByID = library.usage.values.reduce(into: [:]) { counts, usage in
            if let item = library.index.item(named: usage.name) { counts[item.id, default: 0] += usage.count }
        }
        return library
    }

    public var hasUsage: Bool { !usage.isEmpty }

    /// Alle Abteilungen der gezeigten Liste.
    public var departments: ListDepartments { generated?.departments ?? ListDepartments() }

    /// Eigene Korrektur, Katalog, Wortregel, Modell, sonst „Sonstiges“.
    /// Kennt der Katalog nur „Sonstiges“, darf ein Modell genauer sein, der Nutzer meint es so.
    public func department(for name: String) -> Department {
        let local = category(for: name, corrections: corrections, index: catalogIndex, departments: departments)
        if let local, local.department != .other || local.source == .correction { return local.department }
        return generated?.department(name) ?? .other
    }

    /// `nil` heißt Platzhalter.
    public func artwork(for name: String) -> ArtworkSource? {
        catalogIndex.item(named: name).map { .catalog($0.id) } ?? generated?.svg(name).map { .drawn($0) }
    }

    /// „milch“ wird Milch, „Apfel“ Äpfel, „Tomatne“ Tomaten. Andere Synonyme bleiben stehen: Wer „Tabasco“ schreibt, will nicht irgendeine Chilisoße.
    public func canonicalName(for typed: String) -> String {
        let typed = correction(of: typed)?.text ?? typed
        guard let item = index.item(named: typed), Self.isSameWord(typed, item) else { return typed }
        return item.name
    }

    /// Unter gleich guten Artikeln gewinnt der schon einmal gekaufte.
    private func correction(of typed: String) -> Spelling? { index.correction(of: typed) { usageByID[$0.id] != nil } }

    /// „Creme fresh“ heißt im Katalog „Crème fraîche“. `nil`, wenn es nichts zu verbessern gibt.
    public func catalogName(forMisspelled name: String) -> String? {
        guard let spelling = catalogIndex.correction(of: name, prefers: { _ in false }) else { return nil }
        return Self.isSameWord(spelling.text, spelling.item) ? spelling.item.name : spelling.text
    }

    private static func isSameWord(_ typed: String, _ item: CatalogItem) -> Bool {
        let key = articleKey(for: typed)
        if key == articleKey(for: item.name) || key == item.plural.map(articleKey) { return true }
        // Einzahl steht als Synonym im Katalog: „Haselnuss“, „Haselnüsse“.
        func stem(_ key: String) -> String {
            [("ae", "a"), ("oe", "o"), ("ue", "u")].reduce(key) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
        }
        let (a, b) = (stem(key), stem(articleKey(for: item.name)))
        return abs(a.count - b.count) <= 2 && (a.hasPrefix(b) || b.hasPrefix(a))
    }

    public func request(for name: String, quantity: Quantity? = nil, note: String = "") -> ArticleRequest {
        request(named: canonicalName(for: name), quantity: quantity, note: note)
    }

    private func request(named name: String, quantity: Quantity?, note: String) -> ArticleRequest {
        let unit = catalogIndex.item(named: name)?.unit
        var quantity = quantity
        // „10 Eier“ sind 10 Stück, bei „2 Milch“ bleibt offen, ob Liter oder Flaschen gemeint sind.
        if unit == "Stück", quantity?.unit == nil { quantity?.unit = unit }
        return ArticleRequest(
            name: name, typed: quantity, unit: unit,
            last: usage[articleKey(for: name)]?.quantity, note: note)
    }

    public func requests(for text: String) -> [ArticleRequest] {
        pieces(of: text).map { request(for: $0.name, quantity: $0.quantity, note: $0.note) }
    }

    private func pieces(of text: String) -> [ParsedEntry] { parseEntries(text) { index.item(named: $0) != nil } }

    public func draft(for text: String, limit: Int = 4) -> EntryDraft {
        var draft = EntryDraft()
        draft.text = text
        let pieces = pieces(of: text)
        draft.requests = pieces.map { request(for: $0.name, quantity: $0.quantity, note: $0.note) }
        // Nach einem Komma beginnt etwas Neues, dazu gibt es noch nichts vorzuschlagen.
        guard let typed = pieces.last, let last = draft.requests.last, let end = text.last(where: { !$0.isWhitespace }), !",;".contains(end) else { return draft }
        // Gesucht wird das Getippte, aber was die Eingabetaste nimmt, steht vorn.
        let correction = correction(of: typed.name)
        if correction != nil { draft.literal = request(named: typed.name, quantity: typed.quantity, note: typed.note) }
        let found = index.search(correction == nil ? last.name : typed.name, usage: usageByID, limit: limit)
        let items = ([correction?.item].compactMap(\.self) + found.filter { $0.id != correction?.item.id }).prefix(limit)
        draft.suggestions = items.map { item in
            Suggestion(
                id: item.id, department: department(for: item.name),
                request: request(for: item.name, quantity: last.typed, note: last.note))
        }
        draft.offersOwn = draft.suggestions.first.map { articleKey(for: $0.request.name) != articleKey(for: last.name) } ?? false
        if draft.suggestions.isEmpty {
            draft.suggestions = [Suggestion(id: "own-" + articleKey(for: last.name), department: department(for: last.name), request: last)]
        }
        return draft
    }

    /// Zuletzt und häufig Gekauftes, je zur Hälfte, ohne das, was schon draufsteht.
    public func recent(limit: Int, excluding keys: Set<String>) -> [Suggestion] {
        let candidates = usage.filter { !keys.contains($0.key) }
        let latest = candidates.sorted { ($0.value.lastBought, $1.key) > ($1.value.lastBought, $0.key) }
        let frequent = candidates.sorted { ($0.value.count, $0.value.lastBought, $1.key) > ($1.value.count, $1.value.lastBought, $0.key) }
        var seen: Set<String> = []
        return (latest.prefix(limit / 2) + frequent + latest).filter { seen.insert($0.key).inserted }.prefix(limit).map {
            Suggestion(id: $0.key, department: department(for: $0.value.name), request: request(for: $0.value.name))
        }
    }
}
