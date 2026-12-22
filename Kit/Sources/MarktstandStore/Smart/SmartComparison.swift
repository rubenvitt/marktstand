#if DEBUG
import Foundation
import GRDB
import MarktstandCore

/// Auswertung von Jev über docs/testliste-unbekannt.json: ein Aufruf je Artikel, die Schwelle wird danach ohne weitere Kosten variiert.
public struct JevSample: Sendable {
    public struct Entry: Decodable, Sendable {
        public var input: String
        /// Abteilung oder „unklar“.
        public var department: String
    }

    public var entry: Entry
    var answer: Jev.Answer

    public struct Row: Equatable, Sendable, Identifiable {
        public var threshold: Double
        /// Richtige Abteilung, oder zu Recht unklar.
        public var hits = 0
        /// Falsche Abteilung, auch wenn „unklar“ richtig gewesen wäre.
        public var wrong = 0
        /// Unklar, obwohl es eine richtige Abteilung gibt.
        public var unclear = 0
        public var id: Double { threshold }
    }

    public static func rows(_ samples: [JevSample]) -> [Row] {
        [0.4, 0.5, 0.6, Jev.minimumProbability, 0.7, 0.8, 0.9, 0.95].map { threshold in
            samples.reduce(into: Row(threshold: threshold)) { row, sample in
                let found = sample.answer.department(minimumProbability: threshold)?.rawValue ?? Jev.unclear
                if found == sample.entry.department { row.hits += 1 } else if found == Jev.unclear { row.unclear += 1 } else { row.wrong += 1 }
            }
        }
    }
}

/// Feste Artikel, die nicht im Katalog stehen.
public enum ComparisonArticle {
    public static let all: [(name: String, department: Department)] = [
        ("Sternfrucht", .produce), ("Mangostan", .produce), ("Romanesco", .produce),
        ("Panettone", .bakery), ("Fougasse", .bakery),
        ("Oktopus", .meat), ("Kalbsleber", .meat),
        ("Labneh", .chilled), ("Burrata", .chilled),
        ("Edamame gefroren", .frozen),
        ("Kokosblütenzucker", .pantry), ("Tamarindenpaste", .pantry), ("Miso-Paste", .pantry),
        ("Halva", .sweets), ("Türkischer Honig", .sweets),
        ("Holunderblütensirup", .drinks), ("Kwas", .drinks),
        ("Rasierpinsel", .drugstore), ("Fensterabzieher", .household), ("Kaninchenheu", .pet),
    ]
}

extension SmartQueue {
    /// Nur auf Knopfdruck, deshalb außerhalb des Tageslimits, aber mitgezählt.
    public func compare(_ article: String, _ department: Department) async throws -> (icon: DrawnIcon, cost: Int) {
        let before = try comparisonCost(.claude)
        let icon: DrawnIcon
        do {
            icon = try await draw(article, department, for: nil)
        } catch let failure as SmartFailure where failure == .unreadable || failure == .interrupted {
            // Zählt als „kein Bild“, wie beim Modell auf dem Gerät. Der Rest des Vergleichs läuft weiter.
            icon = DrawnIcon(rejections: [failure.logText])
        }
        return (icon, try comparisonCost(.claude) - before)
    }

    public func sample(_ entry: JevSample.Entry) async throws -> JevSample {
        JevSample(entry: entry, answer: try await categorize(entry.input, for: nil))
    }

    private func comparisonCost(_ service: SmartService) throws -> Int {
        try store.db.read {
            try Int.fetchOne($0, sql: "SELECT COALESCE(SUM(cost), 0) FROM smartCall WHERE listID IS NULL AND service = ?", arguments: [service.rawValue])
        } ?? 0
    }
}
#endif
