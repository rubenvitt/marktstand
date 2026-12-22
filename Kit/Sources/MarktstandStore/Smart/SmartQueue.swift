import Foundation
import GRDB
import MarktstandCore

struct SmartJob: Hashable, Sendable {
    var listID: String
    /// Name des Records.
    var id: String
    var kind: EnrichmentKind
    var article: String
    var department: Department?
    /// Katalog und Regeln kennen den Artikel nicht, zuerst antwortet Jev, falls eingerichtet.
    var needsJev = false
    var wish: SmartWish?

    var service: SmartService { kind == .category ? .jev : .claude }
}

public enum KeyCheck: Equatable, Sendable { case accepted, rejected, unreachable, missing }

/// Ordnet unbekannte Artikel ein und zeichnet ihre Bilder, einen nach dem anderen.
/// Eigene Korrektur, Katalog und lokale Regeln gehen immer vor. Bleibt es danach bei „Sonstiges“, entscheidet Claude.
public actor SmartQueue {
    /// Gespeichert statt eines Bildes: Es bleibt beim Platzhalter, und kein Gerät bezahlt noch einmal.
    /// Nicht leer: Ob CloudKit einen leeren verschlüsselten Text zurückgibt, ist ungeprüft, und ohne Text gälte das Ergebnis als gescheitert.
    static let placeholder = "platzhalter"
    /// Nach so vielen gezählten Aufrufen beginnt für einen Artikel kein neuer Durchlauf, auch über Abstürze hinweg. Danach bleibt er, wie er ist, bis zum „Neu zeichnen“.
    static let maxAttempts = 4

    let store: ListStore
    let keys: any APIKeyStore
    let client: SmartClient
    private let loadCatalog: @Sendable () throws -> [CatalogItem]
    private var loadedCatalog: (items: [CatalogItem], index: ArticleIndex)?
    let icon: @Sendable (String) -> String?
    /// `nil` ohne iCloud-Berechtigung, dann ruht die Warteschlange.
    private let coordinator: SyncCoordinator?
    private let corrections: @Sendable () -> [String: Department]
    private let now: @Sendable () -> Date
    private var running: Task<Void, Never>?
    private var runAgain = false
    private var isSuspended = false
    private var watchers: [Task<Void, Never>] = []

    /// - Parameters:
    ///   - corrections: eigene Korrekturen, nach `articleKey` geschlüsselt.
    ///   - icon: SVG-Text des mitgelieferten Bildes zu einer Katalog-`id`.
    public init(
        store: ListStore, coordinator: SyncCoordinator?, keys: any APIKeyStore = KeychainKeyStore(),
        client: SmartClient = SmartClient(),
        catalog: @escaping @Sendable () throws -> [CatalogItem] = { try Catalog.bundled().items },
        corrections: @escaping @Sendable () -> [String: Department] = { [:] },
        icon: @escaping @Sendable (String) -> String?, now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.store = store
        self.coordinator = coordinator
        loadCatalog = catalog
        self.keys = keys
        self.client = client
        self.corrections = corrections
        self.icon = icon
        self.now = now
    }

    deinit { for watcher in watchers { watcher.cancel() } }

    // MARK: - Bedienung

    /// Sobald die App im Vordergrund ist. Ein weiterer Aufruf setzt nach `suspend()` fort.
    public func start() {
        isSuspended = false
        guard watchers.isEmpty else {
            Task { await run() }
            return
        }
        let changes = ValueObservation.tracking { db in
            try Row.fetchAll(db, sql: """
                SELECT listID, name, category FROM item WHERE deletedRound < round AND checkedRound < round
                UNION ALL SELECT listID, id, wish FROM smartJob WHERE wish IS NOT NULL
                UNION ALL SELECT service, isEnabled, pause FROM smartService
                UNION ALL SELECT calls, cost, NULL FROM smartLimit
                """).map(\.description)
        }.removeDuplicates().values(in: store.db)
        watchers = [
            Task { [weak self, store] in
                do {
                    for try await _ in changes { await self?.run() }
                } catch {
                    store.addLog("Bilder und Abteilungen: Beobachten abgebrochen")
                }
            },
            // Für alles, was die Datenbank nicht meldet: Netz wieder da, Pause vorbei, Claim eines anderen Geräts verfallen, neuer Tag.
            Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60))
                    await self?.run()
                }
            },
        ]
    }

    /// Vor dem Anhalten der App: Der laufende Aufruf darf zu Ende gehen, ein neuer beginnt nicht. Sonst ginge Bezahltes verloren.
    public func suspend() async {
        isSuspended = true
        await running?.value
    }

    /// Arbeitet alles ab, was gerade möglich ist. Bricht der Aufrufer ab, läuft ein bezahlter Aufruf trotzdem zu Ende.
    public func run() async {
        if let running {
            runAgain = true
            return await running.value
        }
        let task = Task {
            repeat {
                runAgain = false
                await drain()
            } while runAgain
            running = nil
        }
        running = task
        await task.value
    }

    /// Verwirft das Bild erst, wenn ein neues da ist. Hebt auch „Platzhalter behalten“ auf.
    public func redraw(article: String, in listID: String) async throws {
        try store.setWish(.redraw, article: article, listID: listID)
        await run()
    }

    /// Gilt sofort und nach dem Abgleich für alle.
    public func keepPlaceholder(article: String, in listID: String) async throws {
        try store.setWish(.placeholder, article: article, listID: listID)
        await run()
    }

    public nonisolated func hasKey(for service: SmartService) throws -> Bool { try keys.key(for: service) != nil }

    /// `nil` entfernt den Schlüssel.
    public func setKey(_ key: APIKey?, for service: SmartService) throws {
        try keys.set(key, for: service)
        try store.resume(service)
        // Ein bloßer Schlüsselwechsel ändert die beobachteten Tabellen nicht.
        Task { await run() }
    }

    /// Kostenlos: fragt nur die Modellliste ab.
    public func checkKey(for service: SmartService) async -> KeyCheck {
        do {
            guard let key = try keys.key(for: service) else { return .missing }
            _ = try await client.send(nil, to: service, key: key)
            try store.resume(service)
            Task { await run() }
            return .accepted
        } catch SmartFailure.http(401, _, _), SmartFailure.http(403, _, _) {
            return .rejected
        } catch {
            return .unreachable
        }
    }

    // MARK: - Ablauf

    private func drain() async {
        guard let coordinator else { return }
        do {
            let ready = Set(SmartService.allCases.filter(isReady))
            var brokenLists: Set<String> = []
            for job in try jobs(ready) where !brokenLists.contains(job.listID) && !isSuspended {
                // Ein früherer Auftrag kann den Dienst angehalten oder das Limit erreicht haben.
                guard job.wish == .placeholder || (isReady(job.service) && hasBudget(job)) else { continue }
                do {
                    try await perform(job, coordinator)
                } catch SmartFailure.offline {
                    return
                } catch is CloudError {
                    // Ohne iCloud kein Claim und damit kein Aufruf.
                    brokenLists.insert(job.listID)
                } catch is SmartFailure, is SmartStop {
                    // Bereits verbucht. Der nächste Durchlauf versucht es, sobald die Pause vorbei ist.
                }
            }
        } catch {
            store.addLog("Bilder und Abteilungen", error: error)
        }
    }

    private func isReady(_ service: SmartService) -> Bool {
        do {
            let status = try store.db.read { try ListStore.smartStatus($0, at: now()) }.services[service]
            guard let status, status.isEnabled, status.pause == nil else { return false }
            return try keys.key(for: service) != nil
        } catch {
            // Vor dem ersten Entsperren ist der Schlüsselbund zu: später wieder.
            return false
        }
    }

    /// Mit Jev-Schlüssel bekommt Jev immer das erste Wort, auch wenn es gerade pausiert.
    private func usesJev() -> Bool {
        do {
            let isEnabled = try store.db.read { try ListStore.smartStatus($0, at: now()) }.services[.jev]?.isEnabled ?? false
            return try isEnabled && keys.key(for: .jev) != nil
        } catch {
            return true
        }
    }

    private func hasBudget(_ job: SmartJob) -> Bool {
        (try? store.db.read { try ListStore.requireBudget($0, job.service, listID: job.listID, at: now()) }) != nil
    }

    /// Erst beim ersten Durchlauf, damit das Laden nicht den Start der App bremst. Ohne Katalog wird nichts bezahlt.
    private func catalog() throws -> (items: [CatalogItem], index: ArticleIndex) {
        if let loadedCatalog { return loadedCatalog }
        let items = try loadCatalog()
        let catalog = (items, ArticleIndex(items))
        loadedCatalog = catalog
        return catalog
    }

    /// Offene Artikel ohne Antwort. Abteilungen vor Bildern, eigene Listen vor fremden.
    private func jobs(_ ready: Set<SmartService>) throws -> [SmartJob] {
        let (corrections, usesJev, now, index) = (corrections(), usesJev(), now(), try catalog().index)
        return try store.db.read { db in
            var jobs: [SmartJob] = []
            for list in try ListStore.visibleLists(db) where list.isWritable {
                let states = try ListStore.jobStates(db, listID: list.id)
                if ready.isEmpty, !states.values.contains(where: { $0.wish == .placeholder }) { continue }
                let done = try String.fetchSet(
                    db, sql: "SELECT id FROM enrichment WHERE listID = ? AND status = 'done' AND result IS NOT NULL", arguments: [list.id])
                let results = try ListStore.results(db, listID: list.id)
                let departments = results.departments
                var seen: Set<String> = []
                for item in try ListStore.visibleItems(db, listID: list.id) {
                    let article = item.state.name
                    let known = category(for: article, corrections: corrections, index: index, departments: departments)
                    let local = departments.resolve(item.state.category) ?? known?.department
                    // Nur wer selbst „Sonstiges“ gewählt hat, meint es auch so.
                    let isUndecided = departments.resolve(item.state.category) == nil
                        && (known == nil || known?.department == .other && known?.source != .correction)

                    func add(_ kind: EnrichmentKind, isNeeded: Bool) {
                        let id = kind.recordName(for: article)
                        let state = states[id] ?? SmartJobState()
                        guard state.wish == .placeholder || ready.contains(kind == .category ? .jev : .claude) else { return }
                        guard state.wish != nil || (isNeeded && item.state.isOpen && !done.contains(id)) else { return }
                        guard state.attempts < Self.maxAttempts, state.notBefore.map({ $0 <= now }) ?? true, seen.insert(id).inserted else { return }
                        jobs.append(SmartJob(
                            listID: list.id, id: id, kind: kind, article: article,
                            department: isUndecided ? nil : local, needsJev: local == nil && usesJev, wish: state.wish))
                    }
                    add(.category, isNeeded: local == nil)
                    add(.choice, isNeeded: isUndecided)
                    add(.image, isNeeded: index.item(named: article) == nil)
                }
            }
            let foreign = Set(try ListStore.visibleLists(db).filter { $0.scope == .shared }.map(\.id))
            // In dieser Folge baut jede Stufe schon auf der Antwort der vorigen auf.
            let stages: [EnrichmentKind] = [.category, .choice, .image]
            func rank(_ job: SmartJob) -> Int { (foreign.contains(job.listID) ? stages.count : 0) + stages.firstIndex(of: job.kind)! }
            return (0..<2 * stages.count).flatMap { wanted in jobs.filter { rank($0) == wanted } }
        }
    }

    private func perform(_ job: SmartJob, _ coordinator: SyncCoordinator) async throws {
        let outcome: EnrichmentOutcome
        switch (job.wish, job.kind) {
        case (.placeholder, _):
            outcome = try await coordinator.replaceResult(.image, article: job.article, listID: job.listID) { Self.placeholder }
        case (.redraw, _):
            let old = try await store.db.read {
                try String.fetchOne($0, sql: "SELECT result FROM enrichment WHERE listID = ? AND id = ?", arguments: [job.listID, job.id])
            }
            outcome = try await coordinator.replaceResult(.image, article: job.article, listID: job.listID) {
                // Misslingt es, bleibt das alte Bild.
                try await self.draw(job).svg ?? old ?? Self.placeholder
            }
        case (nil, .category):
            outcome = try await coordinator.enrich(.category, article: job.article, listID: job.listID) {
                try await self.categorize(job.article, for: job).department()?.rawValue ?? Jev.unclear
            }
        case (nil, .choice):
            let results = try await store.db.read { try ListStore.results($0, listID: job.listID) }
            guard !job.needsJev || results.isUndecidedByJev(job.article) else { return }
            outcome = try await coordinator.enrich(.choice, article: job.article, listID: job.listID) {
                try await self.chooseDepartment(job, coordinator)?.rawValue ?? Jev.unclear
            }
        case (nil, .department):
            // Wird nie ein Auftrag.
            return
        case (nil, .image):
            outcome = try await coordinator.enrich(.image, article: job.article, listID: job.listID) {
                try await self.draw(job).svg ?? Self.placeholder
            }
        }
        if case .done = outcome { try store.finish(job) }
    }

    private func draw(_ job: SmartJob) async throws -> DrawnIcon {
        // Die Abteilung kann in diesem Durchlauf gerade erst dazugekommen sein.
        let results = try await store.db.read { try ListStore.results($0, listID: job.listID) }
        return try await draw(job.article, job.department ?? results.department(for: job.article), for: job)
    }

    func draw(_ article: String, _ department: Department?, for job: SmartJob?) async throws -> DrawnIcon {
        try await drawIcon(article: article, department: department, examples: examples(for: article, department)) { prompt in
            try await self.pay(.claude, Claude.body(prompt), for: job) { try Claude.reply(from: $0) }
        }
    }

    public func examples(for article: String, _ department: Department?) throws -> [IconExample] {
        IconPrompt.examples(for: article, department: department, catalog: try catalog().items, svg: icon)
    }

    func categorize(_ article: String, for job: SmartJob?) async throws -> Jev.Answer {
        try await pay(.jev, Jev.body(article: article, corrections: corrections()), for: job) {
            let answer = try Jev.answer(from: $0)
            return (answer, SmartService.jev.cost(input: answer.inputTokens, output: 0))
        }
    }

    private func chooseDepartment(_ job: SmartJob, _ coordinator: SyncCoordinator) async throws -> Department? {
        let departments = try await store.db.read { try ListStore.departments($0, listID: job.listID) }
        let choice = try await pay(.claude, DepartmentPrompt.body(article: job.article, departments: departments), for: job) {
            try DepartmentPrompt.choice(from: $0, article: job.article)
        }
        guard let choice else { return nil }
        // Prüft Namen und Obergrenze noch einmal: Während des Aufrufs kann sich die Liste geändert haben.
        let department = try store.addDepartment(named: choice.name, color: choice.color, after: choice.after ?? .pet, to: job.listID)
        // Vor der Zuordnung, sonst zeigt sie bei den anderen kurz ins Leere.
        if department?.isOwn == true { await coordinator.uploadEnrichments() }
        return department
    }

    /// Jeder bezahlte Aufruf geht hier durch: erst buchen, dann senden, dann abrechnen.
    private func pay<Value: Sendable>(
        _ service: SmartService, _ body: Data, for job: SmartJob?, read: (Data) throws -> (Value, Int)
    ) async throws -> Value {
        guard body.count <= SmartService.maxRequestBytes else { throw SmartStop.tooLarge }
        guard let key = try keys.key(for: service) else { throw SmartStop.noKey }
        let booking = try store.book(service, for: job, at: now())
        do {
            let (value, cost) = try read(try await client.send(body, to: service, key: key))
            // Misslingt nur das Abrechnen, bleibt der Höchstpreis gebucht. Das bezahlte Ergebnis geht vor.
            try? store.settle(booking, service, cost: cost)
            return value
        } catch let failure as SmartFailure {
            try store.recordFailure(failure, booking, service, for: job, at: now())
            store.addLog("\(service.rawValue): \(failure.logText)")
            throw failure
        }
    }
}

extension SmartFailure {
    var logText: String {
        switch self {
        case .offline: "kein Netz"
        case .interrupted: "abgebrochen"
        case .http(let status, _, _): "HTTP \(status)"
        case .unreadable: "Antwort unlesbar"
        }
    }
}
