import CryptoKit
import Foundation
import GRDB
import MarktstandCore

public enum EnrichmentKind: String, CaseIterable, Sendable {
    case image = "img-"
    /// Antwort von Jev.
    case category = "cat-"
    /// Antwort von Claude, wenn Jev keine passende Abteilung kennt. Ältere Versionen überspringen sie.
    case choice = "llm-"
    /// Eigene Abteilung, kein Artikel. Ohne Claim, siehe `ListStore+Departments`.
    case department = "dep-"

    /// Steht im Feld `category` statt im verschlüsselten Text.
    static func isCategory(_ recordName: String) -> Bool { [category, choice].contains { recordName.hasPrefix($0.rawValue) } }

    /// Name des Records, zugleich die `id` in der Datenbank.
    func recordName(for article: String) -> String {
        rawValue + SHA256.hash(data: Data(articleKey(for: article).utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

public enum EnrichmentOutcome: Equatable, Sendable {
    case done(String)
    /// Ein anderes Gerät erzeugt gerade. Später erneut aufrufen.
    case waiting
    /// Liste noch nicht in iCloud, nur lesbar oder entfernt.
    case unavailable
}

public enum EnrichmentError: Error { case resultTooLarge }

/// Claim nach `docs/sync.md`: Nur wer den Record erfolgreich anlegt oder übernimmt, ruft das bezahlte Modell auf.
extension SyncCoordinator {
    static let takeoverDelay: TimeInterval = 10 * 60

    public func enrich(
        _ kind: EnrichmentKind, article: String, listID: String, generate: @Sendable () async throws -> String
    ) async throws -> EnrichmentOutcome {
        guard let list = try await store.db.read({ try ShoppingList.fetchOne($0, key: listID) }), list.isWritable else { return .unavailable }
        let name = kind.recordName(for: article)
        let id = RecordID(zone: list.zone, name: name)
        guard claimsInFlight.insert(id).inserted else { return .waiting }
        defer { claimsInFlight.remove(id) }

        let existing = try await store.db.read { try Enrichment.fetchOne($0, key: ["listID": listID, "id": name]) }
        if let existing, existing.state.status == .done, let result = existing.state.result {
            if existing.needsUpload { await upload(existing, list) }
            return .done(result)
        }

        var row = existing ?? Enrichment(listID: listID, id: name, state: EnrichmentState(status: .claimed, claimToken: ""))
        // Rein lokale Listen brauchen keinen Claim.
        if list.accountID != nil {
            guard list.zoneSaved else { return .unavailable }
            switch try await claim(row, id, list.scope) {
            case .won(let claimed): row = claimed
            case .lost(let outcome): return outcome
            }
        }

        let result: String
        do {
            result = try await generate()
            guard result.utf8.count <= Limits.result else { throw EnrichmentError.resultTooLarge }
        } catch {
            if list.accountID != nil {
                row.state.status = .failed
                await upload(row, list)
            }
            throw error
        }
        // Zuerst lokal sichern: Ab hier darf kein Fehler mehr zu einem zweiten Aufruf führen.
        row.state.status = .done
        row.state.result = result
        row.needsUpload = true
        try await store.db.write { [row] in try row.save($0) }
        if list.accountID != nil { await upload(row, list) }
        return .done(result)
    }

    /// Ersetzt ein fertiges Ergebnis auf ausdrücklichen Wunsch, ohne Claim: Das alte bleibt gültig, bis das neue gespeichert ist.
    /// Tippen zwei Geräte zugleich auf „Neu zeichnen“, zahlen beide.
    func replaceResult(
        _ kind: EnrichmentKind, article: String, listID: String, generate: @Sendable () async throws -> String
    ) async throws -> EnrichmentOutcome {
        guard let list = try await store.db.read({ try ShoppingList.fetchOne($0, key: listID) }), list.isWritable else { return .unavailable }
        let name = kind.recordName(for: article)
        let id = RecordID(zone: list.zone, name: name)
        guard claimsInFlight.insert(id).inserted else { return .waiting }
        defer { claimsInFlight.remove(id) }

        var server: CloudRecord?
        if list.accountID != nil {
            guard list.zoneSaved else { return .unavailable }
            server = try await transport.record(id, scope: list.scope)
        }
        let result = try await generate()
        guard result.utf8.count <= Limits.result else { throw EnrichmentError.resultTooLarge }

        let known = try await store.db.read { try Enrichment.fetchOne($0, key: ["listID": listID, "id": name]) }
        var generation = known?.state.generation ?? 0
        if case .enrichment(let state) = server?.content { generation = max(generation, state.generation) }
        let row = Enrichment(
            listID: listID, id: name,
            state: EnrichmentState(
                status: .done, claimToken: UUID().uuidString, result: result, generation: min(generation + 1, ItemState.maxRound)),
            systemFields: server?.systemFields, needsUpload: true)
        try await store.db.write { try row.save($0) }
        if list.accountID != nil { await upload(row, list) }
        return .done(result)
    }

    func uploadEnrichments() async {
        do {
            let waiting = try await store.db.read { db in
                try Enrichment.fetchAll(db, sql: "SELECT * FROM enrichment WHERE needsUpload").compactMap { row in
                    try ShoppingList.fetchOne(db, key: row.listID).map { (row, $0) }
                }
            }
            for (row, list) in waiting where list.isWritable && list.zoneSaved { await upload(row, list) }
        } catch {
            store.addLog("Ergebnisse nicht lesbar")
        }
    }

    private enum Claim {
        case won(Enrichment)
        case lost(EnrichmentOutcome)
    }

    private func claim(_ row: Enrichment, _ id: RecordID, _ scope: CloudScope) async throws -> Claim {
        var row = row
        let token = row.ownToken ?? UUID().uuidString
        let server = try await transport.record(id, scope: scope)
        if let server, let decided = try await evaluate(server, row, token, scope) { return decided }

        let generation = if case .enrichment(let state) = server?.content, state.generation < ItemState.maxRound { state.generation + 1 } else { 1 }
        row.state = EnrichmentState(status: .claimed, claimToken: token, generation: generation)
        row.ownToken = token
        // Vor dem Senden, damit der eigene Claim nach verlorener Antwort erkennbar bleibt.
        try await store.db.write { [row] in try row.save($0) }
        do {
            let saved = try await transport.saveIfUnchanged(
                CloudRecord(id: id, content: .enrichment(row.state), systemFields: server?.systemFields), scope: scope)
            row.systemFields = saved.systemFields
            store.addLog("Claim gewonnen")
            return .won(row)
        } catch CloudError.conflict(let other) {
            return try await evaluate(other, row, token, scope) ?? .lost(.waiting)
        }
    }

    /// `nil` heißt: Der Claim darf übernommen werden.
    private func evaluate(_ server: CloudRecord, _ row: Enrichment, _ token: String, _ scope: CloudScope) async throws -> Claim? {
        guard case .enrichment(let state) = server.content else { return .lost(.unavailable) }
        var row = row
        row.state = state
        row.systemFields = server.systemFields
        switch state.status {
        case .done:
            guard let result = state.result else { return nil }
            try await store.db.write { [row] in try row.save($0) }
            store.addLog("Claim: Ergebnis liegt schon vor")
            return .lost(.done(result))
        case .failed:
            return nil
        case .claimed where state.claimToken == token:
            store.addLog("Claim: eigener Claim wiedergefunden")
            return .won(row)
        case .claimed:
            if let seen = claimSightings[server.id], seen.tag == server.changeTag {
                if uptime() - seen.since >= Self.takeoverDelay { return nil }
            } else {
                claimSightings[server.id] = (server.changeTag, uptime())
            }
            store.addLog("Claim: anderes Gerät war schneller")
            return .lost(.waiting)
        }
    }

    /// Lädt mit der Änderungsmarke des Claims hoch. Scheitert es, versucht es der nächste Abgleich erneut.
    private func upload(_ row: Enrichment, _ list: ShoppingList) async {
        var row = row
        do {
            for _ in 0..<3 {
                do {
                    let saved = try await transport.saveIfUnchanged(
                        CloudRecord(id: RecordID(zone: list.zone, name: row.id), content: .enrichment(row.state), systemFields: row.systemFields),
                        scope: list.scope)
                    row.systemFields = saved.systemFields
                } catch CloudError.unknownItem {
                    row.systemFields = nil
                    continue
                } catch CloudError.conflict(let server) {
                    guard case .enrichment(let state) = server.content else { return }
                    if state.status == .done && state.generation >= row.state.generation || row.state.status == .failed {
                        // Das zuerst gespeicherte Ergebnis gilt, außer das eigene ersetzt es. Ein fremder Claim läuft weiter.
                        row.state = state
                    } else {
                        row.systemFields = server.systemFields
                        continue
                    }
                    row.systemFields = server.systemFields
                }
                row.needsUpload = false
                try await store.db.write { [row] in try row.save($0) }
                return
            }
        } catch {
            log(list.scope, "Ergebnis nicht hochgeladen", error)
        }
    }
}
