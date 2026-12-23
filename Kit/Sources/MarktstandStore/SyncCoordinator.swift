import Foundation
import GRDB
import MarktstandCore

/// Verbindet die lokale Datenbank mit zwei Engines (private und geteilte Datenbank). Regeln: `docs/sync.md`.
public actor SyncCoordinator {
    let store: ListStore
    let transport: any CloudTransport
    private let environment: CloudEnvironment
    let now: @Sendable () -> Date
    /// Verstrichene Sekunden, unabhängig von der Uhrzeit des Geräts.
    let uptime: @Sendable () -> TimeInterval

    private var epochs: [CloudScope: Int] = [:]
    /// Empfangenes ließ sich nicht speichern: Neuere Engine-Zustände würden es für immer überspringen.
    private var failedToPersist: Set<CloudScope> = []
    private var tokenExpired: Set<CloudScope> = []
    private var isAutomatic = false
    private var observation: Task<Void, Never>?
    private var isSyncing = false
    private var syncAgain = false
    private var waitingForSync: [CheckedContinuation<Void, Never>] = []

    var claimsInFlight: Set<RecordID> = []
    var claimSightings: [RecordID: (tag: String?, since: TimeInterval)] = [:]

    public init(
        store: ListStore, transport: any CloudTransport, environment: CloudEnvironment = .current,
        now: @escaping @Sendable () -> Date = { Date() },
        uptime: @escaping @Sendable () -> TimeInterval = { TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9 }
    ) {
        self.store = store
        self.transport = transport
        self.environment = environment
        self.now = now
        self.uptime = uptime
    }

    deinit { observation?.cancel() }

    // MARK: - Ablauf

    /// Früh beim Start der App aufrufen, auch wenn sie im Hintergrund geweckt wird.
    public func start(automatically: Bool = true) async {
        do {
            try store.move(to: environment)
        } catch {
            // Ohne Umzug hielte die Engine die Listen für gelöscht. Der nächste Start versucht es erneut.
            store.addLog("Umzug in die andere iCloud-Umgebung fehlgeschlagen, kein Abgleich")
            return
        }
        for scope in CloudScope.allCases { await startEngine(scope) }
        isAutomatic = automatically
        guard automatically else { return }
        // Meldet jede lokale Änderung der Engine, die das Senden selbst plant.
        observation = Task { [weak self, store] in
            let pending = ValueObservation.tracking { db in
                try CloudScope.allCases.map { try ListStore.pendingChanges(db, $0) }
            }.removeDuplicates()
            do {
                for try await changes in pending.values(in: store.db) {
                    for (scope, changes) in zip(CloudScope.allCases, changes) { await self?.transport.enqueue(changes, scope: scope) }
                }
            } catch {
                store.addLog("Beobachten der Datenbank abgebrochen")
            }
        }
        await syncNow()
    }

    /// Beim Start, bei jeder Rückkehr in den Vordergrund und nach einem Beitritt.
    /// Läuft schon ein Abgleich, folgt ein weiterer. Kehrt erst danach zurück, sonst endete die Hintergrundzeit der App zu früh.
    public func syncNow() async {
        guard !isSyncing else {
            syncAgain = true
            await withCheckedContinuation { waitingForSync.append($0) }
            return
        }
        isSyncing = true
        defer {
            isSyncing = false
            for waiting in waitingForSync { waiting.resume() }
            waitingForSync = []
        }
        repeat {
            syncAgain = false
            for scope in CloudScope.allCases { await fetch(scope) }
            await reconcileFlaggedLists()
            for scope in CloudScope.allCases { await send(scope) }
            await uploadEnrichments()
        } while syncAgain
    }

    /// Simuliert den Verlust des Engine-Zustands. `base_*` und Änderungsmarken bleiben erhalten.
    public func discardEngineState() async {
        store.addLog("Engine-Zustand verworfen")
        for scope in CloudScope.allCases { await resetEngine(scope) }
        await syncNow()
    }

    private func startEngine(_ scope: CloudScope) async {
        let epoch = (epochs[scope] ?? 0) + 1
        epochs[scope] = epoch
        failedToPersist.remove(scope)
        do {
            let state = try await store.db.read { db in
                try Data.fetchOne(db, sql: "SELECT state FROM engine WHERE scope = ?", arguments: [scope.rawValue])
            }
            await transport.start(scope, state: state, epoch: epoch, coordinator: self)
        } catch {
            failedToPersist.insert(scope)
            store.addLog("\(scope.title): Datenbank nicht lesbar, Engine startet später")
        }
    }

    private func resetEngine(_ scope: CloudScope) async {
        // Zuerst die Epoche, damit die alte Engine ihren Zustand nicht zurückschreibt.
        epochs[scope, default: 0] += 1
        do {
            try await store.db.write { db in
                try db.execute(sql: "UPDATE engine SET state = NULL WHERE scope = ?", arguments: [scope.rawValue])
                try Self.flagAllForReconcile(db, scope)
            }
            tokenExpired.remove(scope)
            await startEngine(scope)
        } catch {
            failedToPersist.insert(scope)
            store.addLog("\(scope.title): Zurücksetzen fehlgeschlagen")
        }
    }

    private func fetch(_ scope: CloudScope) async {
        do {
            let weekAgo = now().addingTimeInterval(-7 * 24 * 3600)
            let account = try await store.db.write { db in
                let last = try Date.fetchOne(db, sql: "SELECT lastFetchAt FROM engine WHERE scope = ?", arguments: [scope.rawValue])
                if let last, last < weekAgo { try Self.flagAllForReconcile(db, scope) }
                return try ListStore.accountID(db, scope)
            }
            if failedToPersist.contains(scope) { await startEngine(scope) }
            do {
                try await transport.fetch(scope)
            } catch CloudError.tokenExpired {
                tokenExpired.insert(scope)
            }
            if tokenExpired.contains(scope) {
                store.addLog("\(scope.title): Token abgelaufen, Vollabgleich")
                await resetEngine(scope)
                try await transport.fetch(scope)
            }
            guard !failedToPersist.contains(scope) else { return }
            let date = now()
            try await store.db.write { db in
                // Kam die Anmeldung erst währenddessen, hat die Engine womöglich noch gar nichts abgeholt.
                try db.execute(
                    sql: "UPDATE engine SET lastFetchAt = ? WHERE scope = ? AND accountID IS ?",
                    arguments: [date, scope.rawValue, account])
            }
        } catch {
            log(scope, "Abholen fehlgeschlagen", error)
        }
    }

    private func send(_ scope: CloudScope) async {
        do {
            let pending = try await store.db.read { try ListStore.pendingChanges($0, scope) }
            guard !pending.isEmpty else { return }
            await transport.enqueue(pending, scope: scope)
            try await transport.send(scope)
        } catch {
            log(scope, "Senden fehlgeschlagen", error)
        }
    }

    // MARK: - Ereignisse der Engines

    /// Nie `fetch` oder `send` von hier aus aufrufen, die Engine wartet auf das Ende dieser Methode.
    func handle(_ event: CloudEvent, scope: CloudScope, epoch: Int) async {
        guard epochs[scope] == epoch else { return }
        do {
            await transport.enqueue(try apply(event, scope), scope: scope)
        } catch {
            failedToPersist.insert(scope)
            store.addLog("\(scope.title): Speichern fehlgeschlagen, wird erneut abgeholt")
        }
    }

    /// Verarbeitet ein Ereignis in einer Transaktion und liefert, was danach zu senden ist.
    private func apply(_ event: CloudEvent, _ scope: CloudScope) throws -> [PendingChange] {
        switch event {
        case .stateUpdate(let state):
            // Der Zustand kommt immer nach den zugehörigen Daten. Fehlen sie, muss der alte Zustand gelten.
            guard !failedToPersist.contains(scope) else { return [] }
            try store.db.write { db in
                try db.execute(sql: "UPDATE engine SET state = ? WHERE scope = ?", arguments: [state, scope.rawValue])
            }
            return []

        case .accountChange(let user):
            store.addLog("\(scope.title): \(user == nil ? "abgemeldet" : "angemeldet")")
            // Die Engine hat ihre Liste ausstehender Änderungen geleert.
            let pending = try store.db.write { db in
                try db.execute(sql: "UPDATE engine SET accountID = ?, lastFetchAt = NULL WHERE scope = ?", arguments: [user, scope.rawValue])
                if let user, scope == .private {
                    // Ohne Anmeldung angelegte Listen gehörten noch keinem Konto.
                    try db.execute(sql: "UPDATE list SET accountID = ? WHERE accountID IS NULL", arguments: [user])
                    try ListStore.removeUntouchedDefault(db)
                }
                try Self.flagAllForReconcile(db, scope)
                return try ListStore.pendingChanges(db, scope)
            }
            syncSoon()
            return pending

        case .zonesFetched(let modified, let deleted):
            try store.db.write { db in
                for zone in modified where zone.isList { _ = try Self.findOrCreateList(db, zone, scope) }
                for (zone, reason) in deleted { try lose(db, zone, scope, reason) }
            }
            return []

        case .recordsFetched(let modified, let deleted):
            store.addLog("\(scope.title): \(modified.count) empfangen")
            return try store.db.write { db in
                for record in modified { try applyServerRecord(db, record, scope) }
                for id in deleted { try applyServerDeletion(db, id, scope) }
                return try Self.pending(db, scope, among: Set(modified.map(\.id) + deleted))
            }

        case .zoneFetchFailed(let zone, let error):
            log(scope, "Zone nicht abgeholt", error)
            switch error {
            case .tokenExpired:
                tokenExpired.insert(scope)
                // Während eines Abgleichs kümmert sich `fetch` darum. Eine Wiederholung ergäbe bei Dauerfehlern eine Endlosschleife.
                if !isSyncing { syncSoon() }
            case .zonePurged: try store.db.write { try lose($0, zone, scope, .purged) }
            default: break
            }
            return []

        case .zonesSent(let saved, let failedSaves, let deleted, let failedDeletes):
            for error in failedSaves.values { log(scope, "Zone nicht angelegt", error) }
            return try store.db.write { db in
                for zone in saved {
                    guard var list = try Self.list(db, zone, scope) else { continue }
                    list.zoneSaved = true
                    try list.update(db)
                }
                for zone in deleted { try finishLeaving(db, zone, scope) }
                for (zone, error) in failedDeletes {
                    switch error {
                    case .zoneNotFound, .zonePurged, .unknownItem: try finishLeaving(db, zone, scope)
                    default: log(scope, "Zone nicht gelöscht", error)
                    }
                }
                return try ListStore.pendingChanges(db, scope).filter {
                    if case .saveRecord(let id) = $0 { saved.contains(id.zone) } else { false }
                }
            }

        case .recordsSent(let saved, let failedSaves, let deleted, let failedDeletes):
            store.addLog("\(scope.title): \(saved.count) gesendet, \(failedSaves.count) abgelehnt")
            return try store.db.write { db in
                for record in saved { try confirm(db, record, scope) }
                var retry = Set(saved.map(\.id))
                for (id, error) in failedSaves {
                    if let again = try handleFailedSave(db, id, error, scope) { retry.insert(again) }
                }
                for id in deleted where id.name == RecordID.shareName { try finishLeaving(db, id.zone, scope) }
                for (id, error) in failedDeletes {
                    switch error {
                    case .zoneNotFound, .zonePurged, .unknownItem: try finishLeaving(db, id.zone, scope)
                    default: log(scope, "Verlassen fehlgeschlagen", error)
                    }
                }
                // Nur diese IDs: Endgültig Abgelehntes erneut zu melden, ergäbe eine Endlosschleife.
                return try Self.pending(db, scope, among: retry)
            }
        }
    }

    /// Aktueller Stand für die Engine, `nil`, wenn nichts mehr zu senden ist.
    func recordToSend(_ id: RecordID, scope: CloudScope) -> CloudRecord? {
        do {
            return try store.db.write { db in
                guard let list = try Self.list(db, id.zone, scope), list.isWritable else { return nil }
                if id.name == RecordID.listName {
                    guard list.state != list.base else { return nil }
                    return CloudRecord(id: id, content: .list(list.state), systemFields: list.systemFields)
                }
                guard var item = try Item.fetchOne(db, key: ["listID": list.id, "id": id.name]), item.isUnsent, !item.isBlocked else { return nil }
                if item.base == nil {
                    // Geht die Antwort verloren, ist dieser Stand die gemeinsame Basis für den Merge.
                    item.base = item.state
                    try item.update(db)
                }
                return CloudRecord(id: id, content: .item(item.state), systemFields: item.systemFields)
            }
        } catch {
            store.addLog("\(scope.title): Datenbank nicht lesbar, Artikel bleibt ungesendet")
            return nil
        }
    }

    // MARK: - Serverstände übernehmen

    /// Für normal Empfangenes, Konflikte und den Vollabgleich. Alle Felder können manipuliert sein.
    /// `false`, wenn der Record nichts Verwertbares enthält. `isCurrent`: sicher der neueste Stand, ohne Vergleich der Zeit.
    @discardableResult
    private func applyServerRecord(_ db: Database, _ record: CloudRecord, _ scope: CloudScope, isCurrent: Bool = false) throws -> Bool {
        guard record.id.zone.isList, var list = try Self.findOrCreateList(db, record.id.zone, scope), list.status == .active else { return false }
        func isOutdated(_ known: Date?) -> Bool {
            guard !isCurrent, let known, let date = record.modifiedAt else { return false }
            return date < known
        }
        let name = record.id.name

        switch record.content {
        case .share(let canWrite):
            list.isShared = true
            list.readOnly = !canWrite
            try list.update(db)

        case .list(let server) where name == RecordID.listName:
            if isOutdated(list.baseModifiedAt) { return true }
            if let clean = server?.clamped {
                list.state = ListState(
                    name: Self.merge(\.name, list, clean), color: Self.merge(\.color, list, clean))
            }
            // Ohne lesbaren Namen bleibt `base` leer, dann repariert der nächste Versand den Record.
            list.base = server
            list.systemFields = record.systemFields
            list.baseModifiedAt = record.modifiedAt
            try list.update(db)

        case .item(let raw, let unreadable) where name != RecordID.listName && !record.id.isEnrichment:
            var item = try Item.fetchOne(db, key: ["listID": list.id, "id": name])
            if isOutdated(item?.baseModifiedAt) { return true }

            var server = raw.clamped
            var base = raw
            let fallback = item?.base ?? item?.state
            if unreadable.contains(.name) { server.name = fallback?.name ?? "Unlesbarer Artikel" }
            if unreadable.contains(.note) { server.note = fallback?.note ?? "" }
            if unreadable.contains(.category) {
                // Vielleicht eine Abteilung aus einer neueren Version: nicht von selbst überschreiben.
                server.category = fallback?.category
                base.category = fallback?.category
            }
            if let old = item {
                let merged = mergeItem(base: (old.base ?? server).clamped, local: old.state, server: server)
                item?.state = merged.item.clamped
                let notices = try merged.notices.map { notice in
                    // Hier steht nur die Kennung, der Hinweis braucht den Namen.
                    guard case .category(let other?) = notice, other.isOwn else { return notice }
                    return .category(other: try ListStore.departments(db, listID: list.id).resolve(other))
                }
                item?.notice = Self.notice(old.notice, adding: notices)
            } else {
                item = Item(listID: list.id, id: name, state: server.sanitized(fallback: nil))
            }
            // Rohwerte: Eine Korrektur weicht davon ab und wird dadurch gesendet.
            item?.base = base
            item?.systemFields = record.systemFields
            item?.baseModifiedAt = record.modifiedAt
            try item?.save(db)

        case .enrichment(let state) where record.id.isEnrichment:
            var row = try Enrichment.fetchOne(db, key: ["listID": list.id, "id": name])
                ?? Enrichment(listID: list.id, id: name, state: state)
            // Ein fertiges Ergebnis ist endgültig, auch das eigene noch nicht hochgeladene.
            if row.state.status == .done, state.status != .done { return true }
            // Neu gezeichnet und noch nicht hochgeladen.
            if row.needsUpload, row.state.generation > state.generation { return true }
            row.state = state
            row.systemFields = record.systemFields
            row.needsUpload = false
            try row.save(db)

        default:
            log(scope, "Unbekannter Record übersprungen", nil)
            return false
        }
        return true
    }

    /// Artikel werden nie hart gelöscht. Passiert es doch, wird der lokale Stand neu gesendet.
    private func applyServerDeletion(_ db: Database, _ id: RecordID, _ scope: CloudScope) throws {
        guard var list = try Self.list(db, id.zone, scope) else { return }
        if id.name == RecordID.shareName {
            list.isShared = false
            try list.update(db)
        } else {
            try Self.forgetServerVersion(db, list.id, id.name)
        }
    }

    private func confirm(_ db: Database, _ record: CloudRecord, _ scope: CloudScope) throws {
        guard var list = try Self.list(db, record.id.zone, scope) else { return }
        // Basis ist der gespeicherte Record, nicht die Zeile: Sie kann sich während des Sendens geändert haben.
        switch record.content {
        case .list(let saved):
            if let known = list.baseModifiedAt, let date = record.modifiedAt, date < known { return }
            list.base = saved
            list.systemFields = record.systemFields
            list.baseModifiedAt = record.modifiedAt
            try list.update(db)
        case .item(let saved, _):
            guard var item = try Item.fetchOne(db, key: ["listID": list.id, "id": record.id.name]) else { return }
            if let known = item.baseModifiedAt, let date = record.modifiedAt, date < known { return }
            item.base = saved
            item.systemFields = record.systemFields
            item.baseModifiedAt = record.modifiedAt
            try item.update(db)
        default: break
        }
    }

    /// Liefert die ID, die sofort erneut gesendet werden soll. Netz- und Lastfehler wiederholt die Engine selbst.
    private func handleFailedSave(_ db: Database, _ id: RecordID, _ error: CloudError, _ scope: CloudScope) throws -> RecordID? {
        guard var list = try Self.list(db, id.zone, scope) else { return nil }
        switch error {
        case .conflict(let server):
            if try applyServerRecord(db, server, scope, isCurrent: true) { return id }
            return try replaceID(db, list, id, scope)
        case .unknownItem:
            let known = id.name == RecordID.listName
                ? list.systemFields != nil
                : try Item.fetchOne(db, key: ["listID": list.id, "id": id.name])?.systemFields != nil
            try Self.forgetServerVersion(db, list.id, id.name)
            return known ? id : nil
        case .zoneNotFound:
            try lose(db, id.zone, scope, .deleted)
        case .zonePurged:
            try lose(db, id.zone, scope, .purged)
        case .permission:
            list.readOnly = true
            try list.update(db)
        case .tokenExpired, .other:
            break
        }
        log(scope, "Nicht gesendet", error)
        return nil
    }

    /// Unter dieser ID liegt etwas Fremdes: Der Artikel zieht auf eine neue ID um, statt still zu verschwinden.
    /// Nach `Item.maxRejections` Umzügen ist Schluss, sonst liefe ein manipulierter Client uns endlos hinterher.
    private func replaceID(_ db: Database, _ list: ShoppingList, _ id: RecordID, _ scope: CloudScope) throws -> RecordID? {
        let new = RecordID(zone: id.zone, name: UUID().uuidString)
        // Der Name der Liste hat eine feste ID: Er wartet bis zum nächsten Abgleich.
        try db.execute(sql: """
            UPDATE item SET id = ?, base_name = NULL, systemFields = NULL, baseModifiedAt = NULL, rejections = rejections + 1
            WHERE listID = ? AND id = ?
            """, arguments: [new.name, list.id, id.name])
        guard db.changesCount > 0 else { return nil }
        log(scope, "Artikel erhält eine neue ID", nil)
        return new
    }

    /// Zugriff auf eine Zone verloren. Ungesendetes bleibt stehen, bis der Nutzer entscheidet.
    private func lose(_ db: Database, _ zone: ZoneID, _ scope: CloudScope, _ reason: ZoneDeletionReason) throws {
        guard var list = try Self.list(db, zone, scope) else { return }
        if list.status == .leaving {
            try list.delete(db)
        } else if reason == .deleted {
            store.addLog("\(scope.title): Liste entfernt, bleibt schreibgeschützt")
            list.status = .removed
            try list.update(db)
        } else {
            // Der Header verlangt: lokal löschen und nicht neu senden.
            store.addLog("\(scope.title): iCloud-Daten vom Besitzer gelöscht, Liste lokal gelöscht")
            try list.delete(db)
        }
    }

    private func finishLeaving(_ db: Database, _ zone: ZoneID, _ scope: CloudScope) throws {
        guard let list = try Self.list(db, zone, scope), list.status == .leaving else { return }
        try list.delete(db)
    }

    // MARK: - Vollabgleich

    private func reconcileFlaggedLists() async {
        do {
            let flagged = try await store.db.read { db in
                try ShoppingList.fetchAll(db, sql: """
                    SELECT list.* FROM list JOIN engine ON engine.scope = list.scope AND engine.accountID = list.accountID
                    WHERE needsReconcile AND zoneSaved AND status = 'active'
                    """)
            }
            for list in flagged { await reconcile(list) }
        } catch {
            store.addLog("Vollabgleich fehlgeschlagen")
        }
    }

    private func reconcile(_ list: ShoppingList) async {
        let scope = list.scope
        do {
            // Nur was vor dem Abholen bestätigt war, kann auf dem Server fehlen.
            let known = try await store.db.read { db in
                try String.fetchSet(db, sql: """
                    SELECT id FROM item WHERE listID = :id AND systemFields IS NOT NULL
                    UNION SELECT id FROM enrichment WHERE listID = :id AND systemFields IS NOT NULL
                    UNION SELECT 'list' FROM list WHERE id = :id AND systemFields IS NOT NULL
                    """, arguments: ["id": list.id])
            }
            let records = try await transport.allRecords(in: list.zone, scope: scope)
            try applyReconcile(list, known: known, records)
            store.addLog("\(scope.title): Vollabgleich mit \(records.count) Records")
        } catch CloudError.zoneNotFound {
            loseAfterReconcile(list, .deleted)
        } catch CloudError.zonePurged {
            loseAfterReconcile(list, .purged)
        } catch {
            log(scope, "Vollabgleich fehlgeschlagen", error)
        }
    }

    private func loseAfterReconcile(_ list: ShoppingList, _ reason: ZoneDeletionReason) {
        do {
            try store.db.write { try lose($0, list.zone, list.scope, reason) }
        } catch {
            // `needsReconcile` bleibt gesetzt, der nächste Abgleich versucht es erneut.
            log(list.scope, "Vollabgleich nicht gespeichert", error)
        }
    }

    private func applyReconcile(_ list: ShoppingList, known: Set<String>, _ records: [CloudRecord]) throws {
        try store.db.write { db in
            // Während des Abholens kann die Liste verlassen oder das Konto gewechselt worden sein.
            guard let current = try Self.list(db, list.zone, list.scope), current.id == list.id, current.status == .active else { return }
            for record in records { try applyServerRecord(db, record, list.scope) }
            for name in known.subtracting(records.map(\.id.name)) { try Self.forgetServerVersion(db, list.id, name) }
            let isShared = records.contains { $0.id.name == RecordID.shareName }
            try db.execute(sql: "UPDATE list SET needsReconcile = 0, isShared = ? WHERE id = ?", arguments: [isShared, list.id])
        }
    }

    // MARK: - Teilen

    /// Sorgt dafür, dass Zone und Inhalt auf dem Server sind, bevor die Freigabe entsteht.
    func prepareForSharing(listID: String) async throws -> (zone: ZoneID, title: String) {
        try await store.db.write { try ListStore.keepDefaultList($0, listID) }
        // Der erste Durchlauf legt womöglich erst die Zone an.
        for _ in 0..<2 { await send(.private) }
        guard let list = try await store.db.read({ try ShoppingList.fetchOne($0, key: listID) }) else { throw StoreError.notFound }
        guard list.status == .active, list.zoneSaved, list.scope == .private else { throw StoreError.notWritable }
        return (list.zone, list.state.name)
    }

    /// Nach der Annahme einer Einladung, auch beim Wiederbeitritt: immer ein eigener Vollabgleich.
    func didJoin(_ zone: ZoneID) async {
        store.addLog("Einladung angenommen")
        do {
            try await store.db.write { db in
                // Ohne bekanntes Konto holt die Engine die neue Zone nach der Anmeldung selbst.
                guard var list = try Self.findOrCreateList(db, zone, .shared) else { return }
                list.status = .active
                list.needsReconcile = true
                try list.update(db)
            }
        } catch {
            store.addLog("Beitritt nicht gespeichert, Liste kommt mit dem nächsten Abholen")
        }
        await syncNow()
    }

    // MARK: - Hilfen

    private func syncSoon() {
        guard isAutomatic else { return }
        Task { await syncNow() }
    }

    func log(_ scope: CloudScope, _ text: String, _ error: (any Error)?) {
        let reason = error.map { ": " + (($0 as? CloudError)?.logText ?? "lokaler Fehler") } ?? ""
        store.addLog("\(scope.title): \(text)\(reason)")
    }

    static func list(_ db: Database, _ zone: ZoneID, _ scope: CloudScope) throws -> ShoppingList? {
        try ShoppingList.fetchOne(db, sql: """
            SELECT * FROM list WHERE scope = :scope AND zoneName = :name AND ownerName = :owner
              AND accountID = (SELECT accountID FROM engine WHERE scope = :scope)
            """, arguments: ["scope": scope.rawValue, "name": zone.name, "owner": zone.owner])
    }

    /// `nil` nur ohne angemeldetes Konto. Eine entfernte Liste lebt wieder auf, wenn der Server sie erneut liefert.
    private static func findOrCreateList(_ db: Database, _ zone: ZoneID, _ scope: CloudScope) throws -> ShoppingList? {
        if var list = try list(db, zone, scope) {
            list.zoneSaved = true
            let isBack = list.status == .removed
            if isBack { list.status = .active }
            try list.update(db)
            if isBack { try ListStore.removeUntouchedDefault(db) }
            return list
        }
        guard let accountID = try ListStore.accountID(db, scope) else { return nil }
        // Gleicher Platzhalter in `base`, damit er nie den echten Namen auf dem Server überschreibt.
        let placeholder = ListState(name: scope == .shared ? "Geteilte Liste" : "Liste")
        let list = ShoppingList(
            accountID: accountID, scope: scope, zone: zone, state: placeholder, base: placeholder, zoneSaved: true,
            isShared: scope == .shared)
        try list.insert(db)
        try ListStore.removeUntouchedDefault(db)
        return list
    }

    /// Der Record fehlt auf dem Server: Der lokale Stand gilt wieder als ungesendet.
    private static func forgetServerVersion(_ db: Database, _ listID: String, _ name: String) throws {
        if name == RecordID.listName, var list = try ShoppingList.fetchOne(db, key: listID) {
            list.base = nil
            list.systemFields = nil
            list.baseModifiedAt = nil
            try list.update(db)
        } else if var item = try Item.fetchOne(db, key: ["listID": listID, "id": name]) {
            item.base = nil
            item.systemFields = nil
            item.baseModifiedAt = nil
            try item.update(db)
        } else {
            try db.execute(
                sql: "UPDATE enrichment SET systemFields = NULL, needsUpload = (status = 'done') WHERE listID = ? AND id = ?",
                arguments: [listID, name])
        }
    }

    private static func pending(_ db: Database, _ scope: CloudScope, among ids: Set<RecordID>) throws -> [PendingChange] {
        try ListStore.pendingChanges(db, scope).filter {
            if case .saveRecord(let id) = $0 { ids.contains(id) } else { false }
        }
    }

    private static func flagAllForReconcile(_ db: Database, _ scope: CloudScope) throws {
        try db.execute(sql: "UPDATE list SET needsReconcile = 1 WHERE scope = ?", arguments: [scope.rawValue])
    }

    /// Listenfelder: Bei beidseitiger Änderung gilt der Serverwert. Ohne Basis war es die eigene, unbestätigte Liste.
    private static func merge<Value: Equatable>(_ field: KeyPath<ListState, Value>, _ list: ShoppingList, _ server: ListState) -> Value {
        let local = list.state[keyPath: field]
        guard let base = list.base?[keyPath: field] else { return local }
        return local != base && server[keyPath: field] == base ? local : server[keyPath: field]
    }

    private static func notice(_ old: String?, adding notices: [MergeNotice]) -> String? {
        var lines = old?.components(separatedBy: "\n") ?? []
        for text in notices.map(\.text) where !lines.contains(text) { lines.append(text) }
        // Ein manipulierter Client könnte sonst beliebig viele Hinweise ansammeln.
        return lines.isEmpty ? nil : lines.suffix(5).joined(separator: "\n")
    }
}

extension CloudScope {
    var title: String { self == .private ? "Privat" : "Geteilt" }
}

extension MergeNotice {
    /// Ganze Sätze, die nach dem Artikelnamen stehen. `other` ist der Wert, der sich nicht durchgesetzt hat.
    var text: String {
        switch self {
        case .quantity(let other?): "Zwei haben gleichzeitig die Menge geändert, die andere war \(other.text)."
        case .quantity(nil): "Zwei haben gleichzeitig die Menge geändert, einmal wurde sie entfernt."
        case .checkedDespiteNewQuantity(let other?): "Schon abgehakt, aber jemand wollte noch \(other.text)."
        case .checkedDespiteNewQuantity(nil): "Schon abgehakt, aber jemand hat noch die Menge entfernt."
        case .name(let other): "Zwei haben gleichzeitig den Namen geändert, der andere war „\(other)“."
        case .category(let other?): "Zwei haben gleichzeitig die Abteilung geändert, die andere war \(other.title)."
        case .category(nil): "Zwei haben gleichzeitig die Abteilung geändert."
        case .note(let other): "Zwei haben gleichzeitig die Notiz geändert, die andere war „\(other)“."
        case .keptDespiteDeletion: "Wurde gelöscht und gleichzeitig geändert, darum steht es noch hier."
        }
    }
}
