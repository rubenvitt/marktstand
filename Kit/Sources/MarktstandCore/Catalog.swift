/// Inhalt der Katalogdatei.
public struct Catalog: Codable, Sendable {
    public var version: Int
    public var items: [CatalogItem]
}

/// Ein Artikel aus dem Katalog oder ein eigener Artikel. Das Bild heißt wie die `id`.
public struct CatalogItem: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var plural: String?
    public var synonyms: [String]
    public var unit: String?
    public var department: Department

    public init(
        id: String, name: String, plural: String? = nil, synonyms: [String] = [],
        unit: String? = nil, department: Department
    ) {
        self.id = id
        self.name = name
        self.plural = plural
        self.synonyms = synonyms
        self.unit = unit
        self.department = department
    }
}
