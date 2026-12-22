import Foundation

/// Bezahlte Dienste. Modelle, Preise und Hosts stehen nur hier.
public enum SmartService: String, CaseIterable, Sendable {
    /// Entscheidungsmodell, ordnet Abteilungen zu.
    case jev
    /// Zeichnet Artikelbilder.
    case claude

    /// Fest auf eine Version: `jev-latest` und `jev-preview` wandern und verschieben damit die Schwelle.
    /// 1.16.0 ist laut docs.typesafe.ai/models mindestens bis 16.12.2028 verfügbar. `claude-haiku-5-5` ist selbst schon eine feste ID.
    public var model: String {
        switch self {
        case .jev: "jev-1.16.0"
        case .claude: "claude-haiku-5-5"
        }
    }

    var host: String {
        switch self {
        case .jev: "api.typesafe.ai"
        case .claude: "api.anthropic.com"
        }
    }

    var callPath: String {
        switch self {
        case .jev: "/v1/systemone"
        case .claude: "/v1/messages"
        }
    }

    var headers: [String: String] {
        switch self {
        case .jev: [:]
        case .claude: ["anthropic-version": "2026-10-21"]
        }
    }

    /// Listenpreise in Nano-USD je Token, geprüft am 22.12.2026: Jev 0,042 USD je Million Eingabe-Token
    /// (bis 31.12.2026 zum halben Preis), Ausgabe frei. Haiku 5.5 0,10 und 0,50 USD je Million bei Anfragen bis 100.000 Token.
    private var price: (input: Int, output: Int) {
        switch self {
        case .jev: (42, 0)
        case .claude: (100, 500)
        }
    }

    /// Obergrenzen einer Anfrage. Ein Token hat mindestens ein Byte, dazu kommt etwas Eigenes des Anbieters.
    static let maxRequestBytes = 12_000
    private static let providerTokens = 2_000
    /// Denken zählt mit, deshalb weit über den rund 600 Token eines Bildes.
    static let maxOutputTokens = 8_000

    /// Üblicher Preis in Nano-USD, aus der Größe unserer Anfragen geschätzt: Jev rund 700 Token Eingabe,
    /// Haiku rund 2.000 Eingabe und 1.600 Ausgabe je Versuch. Erst mit Schlüssel messbar.
    public var typicalCost: Int {
        switch self {
        case .jev: cost(input: 700, output: 0)
        case .claude: cost(input: 2_000, output: 1_600)
        }
    }

    func cost(input: Int, output: Int) -> Int {
        // Aus einer fremden Antwort: Unsinnige Zahlen dürfen weder überlaufen noch gutschreiben.
        let limit = 0...1_000_000
        return min(max(input, 0), limit.upperBound) * price.input + min(max(output, 0), limit.upperBound) * price.output
    }

    /// Teuerster Fall in Nano-USD. Er wird vor dem Aufruf gebucht und danach durch den echten Verbrauch ersetzt.
    public var reserve: Int { cost(input: Self.maxRequestBytes + Self.providerTokens, output: Self.maxOutputTokens) }
}
