import Foundation

/// Gemeinsamer Merkzettel von App und Komplikation: Die Komplikation öffnet die Datenbank nie selbst.
enum OpenCount {
    static let kind = "OpenCount"
    static let key = "openCount"
    static var defaults: UserDefaults? { UserDefaults(suiteName: "group.dev.rubeen.marktstand") }
}
