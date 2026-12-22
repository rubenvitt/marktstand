import OSLog

/// Messpunkte für Instruments (Vorlage „os_signpost“) und `XCTOSSignpostMetric`. Nie mit Artikelnamen.
enum Signposts {
    static let poster = OSSignposter(subsystem: "dev.rubeen.marktstand", category: "Eingabe")

    /// Vom Buchstaben bis die Vorschläge feststehen.
    static let typing: StaticString = "Tippen"
    /// Nur die Suche selbst.
    static let search: StaticString = "Suche"
    /// Vom Antippen bis der Artikel in der Liste steht.
    static let adding: StaticString = "Hinzufügen"
}
