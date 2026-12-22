import Foundation
import GRDB
import MarktstandCore

/// Erzeugte Bilder und Abteilungen einer Liste, von diesem oder einem anderen Gerät.
/// Für die Anzeige: eigene Kategorie des Artikels vor `category(for:corrections:index:)` vor `department(for:)`.
public struct SmartResults: Equatable, Sendable {
    private var values: [String: String] = [:]

    public init() {}

    fileprivate init(raw: [String: String]) {
        // Ergebnisse kommen auch von anderen Geräten.
        values = raw.filter { !$0.key.hasPrefix(EnrichmentKind.image.rawValue) || (try? checkIcon($0.value)) != nil }
    }

    /// Geprüftes SVG, `nil` für den Platzhalter.
    public func svg(for article: String) -> String? { values[EnrichmentKind.image.recordName(for: article)] }

    public func department(for article: String) -> Department? {
        values[EnrichmentKind.category.recordName(for: article)].flatMap(Department.init(rawValue:))
    }
}

extension GeneratedArticles {
    public init(_ results: SmartResults) {
        self.init(department: { results.department(for: $0) }, svg: { results.svg(for: $0) })
    }
}

extension ListStore {
    public func smartResults(in listID: String) -> AsyncValueObservation<SmartResults> {
        ValueObservation.tracking { try Self.rawResults($0, listID: listID) }
            .removeDuplicates().map(SmartResults.init(raw:)).values(in: db)
    }

    static func results(_ db: Database, listID: String) throws -> SmartResults { SmartResults(raw: try rawResults(db, listID: listID)) }

    /// Nur bestimmte Artikel: Bilder zu laden und zu prüfen kostet in einer Erweiterung spürbar Speicher.
    static func results(_ db: Database, listID: String, _ kind: EnrichmentKind, for articles: [String]) throws -> SmartResults {
        let names = Set(articles.map(kind.recordName))
        return SmartResults(raw: try rawResults(db, listID: listID, only: names))
    }

    private static func rawResults(_ db: Database, listID: String, only names: Set<String>? = nil) throws -> [String: String] {
        // „Platzhalter behalten“ gilt sofort, auch bevor es in iCloud steht.
        var arguments: StatementArguments = ["list": listID]
        if let names { arguments += ["names": String(decoding: try JSONEncoder().encode(names), as: UTF8.self)] }
        let filter = names == nil ? "" : "AND id IN (SELECT value FROM json_each(:names))"
        return try Row.fetchAll(db, sql: """
            SELECT id, result FROM enrichment WHERE listID = :list AND status = 'done' AND result IS NOT NULL
              AND id NOT IN (SELECT id FROM smartJob WHERE listID = :list AND wish = 'placeholder') \(filter)
            """, arguments: arguments
        ).reduce(into: [:]) { $0[$1["id"]] = $1["result"] }
    }
}
