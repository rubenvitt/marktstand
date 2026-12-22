import Foundation
@testable import MarktstandStore

/// Nachgestellte Anbieter. Jeder Test hat eigene Schlüssel, daran erkennt das Protokoll seine Antworten.
final class StubAPI: @unchecked Sendable {
    enum Reply {
        case json(String), status(Int, [String: String] = [:], body: String = ""), hang, offline, redirect(String)

        static func jev(_ probabilities: [String: Double]) -> Reply {
            let list = probabilities.map { "\"\($0)\":\($1)" }.joined(separator: ",")
            return .json(#"{"model":"jev-1.16.0","answers":{"abteilung":{"type":"choice","choice":"x","probabilities":{\#(list)},"confidence":0.5}},"usage":{"input_tokens":600,"output_tokens":0}}"#)
        }

        static func claude(_ svg: String, stop: String = "end_turn") -> Reply {
            let inner = String(decoding: try! JSONEncoder().encode(["svg": svg]), as: UTF8.self)
            let text = String(decoding: try! JSONEncoder().encode(inner), as: UTF8.self)
            return .json(#"{"stop_reason":"\#(stop)","content":[{"type":"thinking","thinking":""},{"type":"text","text":\#(text)}],"usage":{"input_tokens":2000,"output_tokens":1000}}"#)
        }
    }

    struct Request { var url: URL, method: String, headers: [String: String], body: String }

    nonisolated(unsafe) private static var active: [String: StubAPI] = [:]
    private static let lock = NSLock()

    let keys: [SmartService: APIKey]
    private var log: [Request] = []
    private var answer: @Sendable (Request) -> Reply

    init(_ answer: @escaping @Sendable (Request) -> Reply) {
        self.answer = answer
        keys = Dictionary(uniqueKeysWithValues: SmartService.allCases.map { ($0, APIKey("geheim-\($0)-\(UUID().uuidString)")!) })
        for key in keys.values { Self.lock.withLock { Self.active["Bearer \(key.secret)"] = self } }
    }

    var requests: [Request] { Self.lock.withLock { log } }
    func calls(_ service: SmartService) -> [Request] { requests.filter { $0.url.host() == service.host && $0.method == "POST" } }
    func respond(_ answer: @escaping @Sendable (Request) -> Reply) { Self.lock.withLock { self.answer = answer } }

    fileprivate static func reply(to request: Request) -> Reply {
        lock.withLock {
            guard let api = active[request.headers["Authorization"] ?? ""] else { return .status(599) }
            api.log.append(request)
            return api.answer(request)
        }
    }

    func client(timeout: TimeInterval = 20) -> SmartClient { SmartClient(protocolClasses: [StubProtocol.self], timeout: timeout) }
}

final class StubProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        var body = Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 65_536)
            while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { body.append(contentsOf: buffer[0..<count]) }
            stream.close()
        }
        let reply = StubAPI.reply(to: .init(
            url: request.url!, method: request.httpMethod!, headers: request.allHTTPHeaderFields ?? [:],
            body: String(decoding: body, as: UTF8.self)))
        func finish(_ status: Int, _ headers: [String: String], _ body: String) {
            client?.urlProtocol(
                self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!,
                cacheStoragePolicy: .allowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
        switch reply {
        case .json(let text): finish(200, [:], text)
        case .status(let status, let headers, let body): finish(status, headers, body)
        case .hang: break
        case .offline: client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
        case .redirect(let target):
            var next = request
            next.url = URL(string: target)
            let response = HTTPURLResponse(url: request.url!, statusCode: 307, httpVersion: nil, headerFields: ["Location": target])!
            client?.urlProtocol(self, wasRedirectedTo: next, redirectResponse: response)
            finish(307, ["Location": target], "")
        }
    }
}

final class MemoryKeyStore: APIKeyStore, @unchecked Sendable {
    private let lock = NSLock()
    private var keys: [SmartService: APIKey]
    init(_ keys: [SmartService: APIKey]) { self.keys = keys }
    func key(for service: SmartService) -> APIKey? { lock.withLock { keys[service] } }
    func set(_ key: APIKey?, for service: SmartService) { lock.withLock { keys[service] = key } }
}
