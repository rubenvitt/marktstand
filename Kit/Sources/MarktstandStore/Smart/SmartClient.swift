import Foundation

/// Bewusst ohne Text des Servers: Er kann Artikelnamen oder Teile der Anfrage wiederholen.
enum SmartFailure: Error, Equatable {
    /// Die Anfrage hat das Gerät nicht verlassen, es ist nichts bezahlt.
    case offline
    /// Abgebrochen oder zu langsam. Vielleicht bezahlt.
    case interrupted
    /// Der Dienst hat abgelehnt. Fehlerantworten kosten nichts.
    case http(Int, retryAfter: TimeInterval? = nil, isSpendCap: Bool = false)
    /// Erfolgreich, aber nicht zu verstehen.
    case unreadable
}

/// Einzige Stelle, an der ein Schlüssel das Gerät verlässt.
public struct SmartClient: Sendable {
    /// Antworten sind wenige KB groß.
    private static let maxResponseBytes = 256 * 1_024
    private let session: URLSession

    /// - Parameter protocolClasses: nur für Tests.
    public init(protocolClasses: [AnyClass]? = nil, timeout: TimeInterval = 90) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        // Zwei Versuche bleiben damit deutlich unter den zehn Minuten, nach denen ein anderes Gerät übernimmt.
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        configuration.tlsMinimumSupportedProtocolVersion = .TLSv12
        if let protocolClasses { configuration.protocolClasses = protocolClasses }
        session = URLSession(configuration: configuration, delegate: RedirectBlocker(), delegateQueue: nil)
    }

    /// `body == nil` fragt die kostenlose Modellliste ab.
    func send(_ body: Data?, to service: SmartService, key: APIKey) async throws -> Data {
        var components = URLComponents()
        components.scheme = "https"
        components.host = service.host
        components.path = body == nil ? "/v1/models" : service.callPath
        var request = URLRequest(url: components.url!)
        request.httpMethod = body == nil ? "GET" : "POST"
        request.httpBody = body
        for (name, value) in service.headers { request.setValue(value, forHTTPHeaderField: name) }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        request.setValue("Bearer \(key.secret)", forHTTPHeaderField: "Authorization")

        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where Self.neverSent.contains(error.code) {
            throw SmartFailure.offline
        } catch {
            throw SmartFailure.interrupted
        }
        guard let response = response as? HTTPURLResponse else { throw SmartFailure.unreadable }
        guard response.statusCode == 200 else {
            struct ErrorBody: Decodable {
                struct Detail: Decodable { struct Code: Decodable { var error_code: String? }; var details: Code? }
                var error: Detail?
            }
            let code = try? JSONDecoder().decode(ErrorBody.self, from: data).error?.details?.error_code
            throw SmartFailure.http(
                response.statusCode, retryAfter: response.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init),
                isSpendCap: code == "enforced_spend_limit_reached")
        }
        guard data.count <= Self.maxResponseBytes else { throw SmartFailure.unreadable }
        return data
    }

    private static let neverSent: Set<URLError.Code> = [
        .notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed,
        .internationalRoamingOff, .callIsActive, .secureConnectionFailed, .serverCertificateUntrusted,
        .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid,
        .appTransportSecurityRequiresSecureConnection,
    ]
}

/// Beide Schnittstellen leiten nie weiter. Eine Weiterleitung kommt deshalb als Fehler 3xx an, statt den Schlüssel mitzunehmen.
private final class RedirectBlocker: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
    ) async -> URLRequest? { nil }
}

/// Artikelname für eine Anfrage: fremder Text, also einzeilig und kurz.
func requestText(_ name: String) -> String {
    name.split { $0.isWhitespace || $0.unicodeScalars.contains { $0.properties.generalCategory == .control } }
        .joined(separator: " ").limited(toBytes: 120)
}

func jsonBody(_ value: some Encodable) throws -> Data {
    let encoder = JSONEncoder()
    // Feste Reihenfolge: Die Antwort von Jev hängt auch von der Reihenfolge der Optionen ab.
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(value)
}
