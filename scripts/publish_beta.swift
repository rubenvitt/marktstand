// Gibt einen hochgeladenen Build der öffentlichen TestFlight-Gruppe und reicht ihn bei Apple zur Prüfung ein.
// Aufruf: swift scripts/publish_beta.swift <Buildnummer|latest> [--check]   (--check liest nur)
// „latest“ nimmt den neuesten fertig verarbeiteten Build und wartet nicht: so holt der Zeitplan in
// .github/workflows/beta-review.yml Einreichungen nach, die Apple wegen einer laufenden Prüfung abgewiesen hat.
// Umgebung: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH
import CryptoKit
import Foundation

let bundleID = "dev.rubeen.marktstand"
let groupName = "Öffentlich"
let whatToTest = "Neue Testversion der Einkaufsliste. Bitte probiere Listen, Einkaufsmodus und Widgets aus und melde, was hakt."

func fail(_ message: String) -> Never {
    print("::error::\(message)")
    exit(1)
}

let environment = ProcessInfo.processInfo.environment
guard let keyID = environment["ASC_KEY_ID"], let issuer = environment["ASC_ISSUER_ID"], let keyPath = environment["ASC_KEY_PATH"],
    let key = try? P256.Signing.PrivateKey(pemRepresentation: String(contentsOfFile: keyPath, encoding: .utf8))
else { fail("ASC_KEY_ID, ASC_ISSUER_ID oder ASC_KEY_PATH fehlt oder ist nicht lesbar") }
guard CommandLine.arguments.count > 1 else { fail("Buildnummer oder „latest“ fehlt") }
var buildNumber = CommandLine.arguments[1]
let isLatest = buildNumber == "latest"
let isCheck = CommandLine.arguments.contains("--check")

func base64URL(_ data: Data) -> String {
    data.base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
}

func token() throws -> String {
    let now = Int(Date.now.timeIntervalSince1970)
    let header = try JSONSerialization.data(withJSONObject: ["alg": "ES256", "kid": keyID, "typ": "JWT"])
    let claims = try JSONSerialization.data(
        withJSONObject: ["iss": issuer, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"] as [String: Any])
    let content = base64URL(header) + "." + base64URL(claims)
    return try content + "." + base64URL(key.signature(for: Data(content.utf8)).rawRepresentation)
}

typealias Object = [String: Any]

func call(_ method: String, _ path: String, _ query: [String: String] = [:], body: Object? = nil) async throws -> (status: Int, json: Object) {
    var url = URL(string: "https://api.appstoreconnect.apple.com/v1/\(path)")!
    url.append(queryItems: query.map { URLQueryItem(name: $0.key, value: $0.value) })
    var request = URLRequest(url: url)
    request.httpMethod = method
    request.setValue("Bearer \(try token())", forHTTPHeaderField: "Authorization")
    if let body {
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    let (data, response) = try await URLSession.shared.data(for: request)
    return ((response as! HTTPURLResponse).statusCode, (try? JSONSerialization.jsonObject(with: data)) as? Object ?? [:])
}

func errors(_ json: Object) -> String {
    (json["errors"] as? [Object] ?? []).map { "\($0["code"] ?? ""): \($0["detail"] ?? "")" }.joined(separator: " | ")
}

func list(_ path: String, _ query: [String: String] = [:]) async throws -> [Object] {
    let (status, json) = try await call("GET", path, query)
    guard status == 200, let data = json["data"] as? [Object] else { fail("\(path): \(status) \(errors(json))") }
    return data
}

func attribute(_ object: Object, _ name: String) -> String? { (object["attributes"] as? Object)?[name] as? String }
func reference(_ type: String, _ id: String) -> Object { ["type": type, "id": id] }

guard let app = try await list("apps", ["filter[bundleId]": bundleID]).first?["id"] as? String else { fail("App nicht gefunden") }
guard let group = try await list("apps/\(app)/betaGroups").first(where: { attribute($0, "name") == groupName })?["id"] as? String
else { fail("Gruppe „\(groupName)“ nicht gefunden") }

// Die letzten Builds mit ihrem Stand bei TestFlight, der neueste zuerst.
func recentBuilds() async throws -> [(build: Object, state: String)] {
    let (status, json) = try await call(
        "GET", "builds",
        ["filter[app]": app, "sort": "-uploadedDate", "limit": "10", "include": "buildBetaDetail"])
    guard status == 200, let data = json["data"] as? [Object] else { fail("builds: \(status) \(errors(json))") }
    let details = (json["included"] as? [Object] ?? []).filter { $0["type"] as? String == "buildBetaDetails" }
    return data.map { build in
        let detailID = ((build["relationships"] as? Object)?["buildBetaDetail"] as? Object)?["data"] as? Object
        let detail = details.first { $0["id"] as? String == detailID?["id"] as? String }
        return (build, detail.flatMap { attribute($0, "externalBuildState") } ?? "unbekannt")
    }
}

func printReviewState() async throws {
    for (build, state) in try await recentBuilds()
    where ["WAITING_FOR_BETA_REVIEW", "IN_BETA_REVIEW", "BETA_REJECTED"].contains(state) {
        print("Build \(attribute(build, "version") ?? "?"): \(state)")
    }
}

if isLatest {
    let recent = try await recentBuilds()
    guard let newest = recent.first(where: { attribute($0.build, "processingState") == "VALID" }) else {
        print("Noch kein fertig verarbeiteter Build")
        exit(0)
    }
    buildNumber = attribute(newest.build, "version") ?? ""
    // Freigegeben oder schon in der Prüfung: nichts nachzuholen.
    guard newest.state == "READY_FOR_BETA_SUBMISSION" || isCheck else {
        print("Neuester Build \(buildNumber): \(newest.state), nichts nachzuholen")
        try await printReviewState()
        exit(0)
    }
}

// Apple verarbeitet einen neuen Build meist in Minuten.
let deadline = Date.now.addingTimeInterval(isCheck || isLatest ? 0 : 40 * 60)
var found: String?
while true {
    let build = try await list("builds", ["filter[app]": app, "filter[version]": buildNumber]).first
    let state = build.flatMap { attribute($0, "processingState") }
    if state == "VALID" { found = build?["id"] as? String; break }
    if state == "FAILED" || state == "INVALID" { fail("Apple hat Build \(buildNumber) abgelehnt: \(state!)") }
    if Date.now >= deadline { break }
    try await Task.sleep(for: .seconds(30))
}
guard let build = found else { fail("Build \(buildNumber) ist nicht rechtzeitig fertig geworden") }

let detail = try await call("GET", "builds/\(build)/buildBetaDetail").json["data"] as? Object ?? [:]
print("Build \(buildNumber): \(attribute(detail, "externalBuildState") ?? "unbekannt")")
if isCheck {
    try await printReviewState()
    exit(0)
}

let localizations = try await list("builds/\(build)/betaBuildLocalizations")
let german = localizations.first { attribute($0, "locale") == "de-DE" }?["id"] as? String
var data: Object = ["type": "betaBuildLocalizations", "attributes": ["whatsNew": whatToTest]]
if let german {
    data["id"] = german
} else {
    data["attributes"] = ["whatsNew": whatToTest, "locale": "de-DE"]
    data["relationships"] = ["build": ["data": reference("builds", build)]]
}
let text = try await call(
    german == nil ? "POST" : "PATCH", "betaBuildLocalizations" + (german.map { "/\($0)" } ?? ""), body: ["data": data])
guard text.status < 300 else { fail("Testhinweis: \(text.status) \(errors(text.json))") }

let added = try await call("POST", "betaGroups/\(group)/relationships/builds", body: ["data": [reference("builds", build)]])
guard added.status < 300 else { fail("Gruppe: \(added.status) \(errors(added.json))") }

guard attribute(detail, "externalBuildState") == "READY_FOR_BETA_SUBMISSION" else {
    print("In „\(groupName)“, keine neue Prüfung nötig")
    exit(0)
}
let review = try await call(
    "POST", "betaAppReviewSubmissions",
    body: ["data": ["type": "betaAppReviewSubmissions", "relationships": ["build": ["data": reference("builds", build)]]] as Object])
// Kein Fehler des Builds: Apple prüft je Version nur einen zur Zeit.
if errors(review.json).contains("ANOTHER_BUILD_IN_REVIEW") {
    print("::warning::In „\(groupName)“, aber noch nicht eingereicht: Apple prüft gerade einen anderen Build. Der Zeitplan (beta-review.yml) reicht ihn danach selbst ein.")
    try await printReviewState()
    exit(0)
}
guard review.status < 300 else { fail("Prüfung durch Apple: \(review.status) \(errors(review.json))") }
print("In „\(groupName)“ und zur Prüfung eingereicht")
