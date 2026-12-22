import Foundation
import GRDB
import MarktstandCore

/// Grund, aus dem ein Aufruf gar nicht erst stattfindet.
enum SmartStop: Error, Equatable { case noKey, dailyLimit, listLimit, tooLarge }

public enum SmartPause: String, Sendable {
    /// 401 oder 403. Gilt, bis ein Schlüssel gespeichert oder erfolgreich geprüft wird.
    case keyRejected
    case rateLimited
    case spendCap
    case unavailable
}

public struct SmartStatus: Equatable, Sendable {
    public struct Service: Equatable, Sendable {
        public var isEnabled = true
        public var calls = 0
        /// Nano-USD. Bis zur Antwort steht hier der teuerste Fall.
        public var cost = 0
        public var pause: SmartPause?
        public var pausedUntil: Date?

        public init() {}
    }

    public var services: [SmartService: Service] = [:]
    public var limit = SmartLimit()
    /// Zählt nicht mit, was der Vergleichsbildschirm verbraucht.
    public var limitedCalls = 0
    public var limitedCost = 0
    /// Geteilte Listen, deren Anteil für heute aufgebraucht ist.
    public var exhaustedLists: [String] = []

    public var isLimitReached: Bool { limitedCalls >= limit.calls || limitedCost + SmartService.claude.reserve > limit.cost }
}

/// Tageslimit für alle Listen zusammen.
public struct SmartLimit: Equatable, Sendable {
    public var calls = 100
    /// Nano-USD.
    public var cost = 250_000_000

    public init(calls: Int = 100, cost: Int = 250_000_000) {
        self.calls = calls
        self.cost = cost
    }

    /// Eine geteilte Liste bekommt höchstens ein Drittel: Andere können dort beliebig viele Artikel eintragen.
    var perSharedList: SmartLimit { SmartLimit(calls: max(calls / 3, 1), cost: cost / 3) }
}

enum SmartWish: String { case redraw, placeholder }

/// Merkt sich nur Abweichungen. Was zu tun ist, ergibt sich aus Listen und Ergebnissen und übersteht so jeden Neustart.
struct SmartJobState {
    var attempts = 0
    var notBefore: Date?
    var wish: SmartWish?
}

func registerSmartMigration(_ migrator: inout DatabaseMigrator) {
    migrator.registerMigration("smart-1") { db in
        // Ohne Verweis auf die Liste: Verlassen und neu Beitreten darf das Tageslimit nicht zurücksetzen.
        try db.create(table: "smartCall") { t in
            t.autoIncrementedPrimaryKey("id")
            t.column("day", .text).notNull().indexed()
            t.column("service", .text).notNull()
            t.column("listID", .text)
            t.column("cost", .integer).notNull()
        }
        try db.create(table: "smartService") { t in
            t.primaryKey("service", .text)
            t.column("isEnabled", .boolean).notNull()
            t.column("pause", .text)
            t.column("pausedUntil", .datetime)
            t.column("failures", .integer).notNull()
        }
        for service in SmartService.allCases {
            try db.execute(sql: "INSERT INTO smartService VALUES (?, 1, NULL, NULL, 0)", arguments: [service.rawValue])
        }
        try db.create(table: "smartLimit") { t in
            t.column("calls", .integer).notNull()
            t.column("cost", .integer).notNull()
        }
        let limit = SmartLimit()
        try db.execute(sql: "INSERT INTO smartLimit VALUES (?, ?)", arguments: [limit.calls, limit.cost])
        try db.create(table: "smartJob") { t in
            t.column("listID", .text).notNull().references("list", onDelete: .cascade)
            t.column("id", .text).notNull()
            t.column("attempts", .integer).notNull().defaults(to: 0)
            t.column("notBefore", .datetime)
            t.column("wish", .text)
            t.primaryKey(["listID", "id"])
        }
    }
}

extension ListStore {
    /// Kalendertag des Geräts.
    static func day(_ date: Date) -> String {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    // MARK: - Einstellungen und Anzeige

    public func smartStatus() -> AsyncValueObservation<SmartStatus> {
        ValueObservation.tracking { try Self.smartStatus($0, at: Date()) }.removeDuplicates().values(in: db)
    }

    static func smartStatus(_ db: Database, at now: Date) throws -> SmartStatus {
        var status = SmartStatus()
        status.limit = try limit(db)
        (status.limitedCalls, status.limitedCost) = try usage(db, day: day(now), filter: "listID IS NOT NULL")
        for service in SmartService.allCases {
            let (calls, cost) = try usage(db, day: day(now), filter: "service = ?", [service.rawValue])
            let row = try Row.fetchOne(db, sql: "SELECT * FROM smartService WHERE service = ?", arguments: [service.rawValue])!
            let until: Date? = row["pausedUntil"]
            let isPaused = until.map { $0 > now } ?? false
            var entry = SmartStatus.Service()
            (entry.isEnabled, entry.calls, entry.cost) = (row["isEnabled"], calls, cost)
            if isPaused { (entry.pause, entry.pausedUntil) = ((row["pause"] as String?).flatMap(SmartPause.init), until) }
            status.services[service] = entry
        }
        for list in try visibleLists(db) {
            do {
                try requireListBudget(db, .claude, list, status.limit, now)
            } catch SmartStop.listLimit {
                status.exhaustedLists.append(list.state.name)
            }
        }
        return status
    }

    public func setSmartService(_ service: SmartService, enabled: Bool) throws {
        try db.write { db in
            try db.execute(sql: "UPDATE smartService SET isEnabled = ? WHERE service = ?", arguments: [enabled, service.rawValue])
        }
    }

    public func setSmartLimit(_ limit: SmartLimit) throws {
        try db.write { try $0.execute(sql: "UPDATE smartLimit SET calls = ?, cost = ?", arguments: [max(limit.calls, 0), max(limit.cost, 0)]) }
    }

    // MARK: - Buchen

    private static func limit(_ db: Database) throws -> SmartLimit {
        let row = try Row.fetchOne(db, sql: "SELECT * FROM smartLimit")!
        return SmartLimit(calls: row["calls"], cost: row["cost"])
    }

    private static func usage(_ db: Database, day: String, filter: String, _ arguments: StatementArguments = []) throws -> (Int, Int) {
        let row = try Row.fetchOne(
            db, sql: "SELECT COUNT(*) AS calls, COALESCE(SUM(cost), 0) AS cost FROM smartCall WHERE day = ? AND \(filter)",
            arguments: [day] + arguments)!
        return (row["calls"], row["cost"])
    }

    private static func requireListBudget(_ db: Database, _ service: SmartService, _ list: ShoppingList, _ limit: SmartLimit, _ now: Date) throws {
        guard list.isShared || list.scope == .shared else { return }
        let (calls, cost) = try usage(db, day: day(now), filter: "listID = ?", [list.id])
        guard calls < limit.perSharedList.calls, cost + service.reserve <= limit.perSharedList.cost else { throw SmartStop.listLimit }
    }

    static func requireBudget(_ db: Database, _ service: SmartService, listID: String, at now: Date) throws {
        let limit = try limit(db)
        let (calls, cost) = try usage(db, day: day(now), filter: "listID IS NOT NULL")
        guard calls < limit.calls, cost + service.reserve <= limit.cost else { throw SmartStop.dailyLimit }
        guard let list = try ShoppingList.fetchOne(db, key: listID) else { throw StoreError.notFound }
        try requireListBudget(db, service, list, limit, now)
    }

    /// Vor jedem Aufruf, in einer Transaktion mit der Prüfung: Nach einem Absturz bleibt der teuerste Fall gebucht
    /// und der Versuch gezählt. Ohne `job` (Vergleich, nur auf Knopfdruck) gilt kein Limit.
    func book(_ service: SmartService, for job: SmartJob?, at now: Date) throws -> Int64 {
        try db.write { db in
            if let job {
                try Self.requireBudget(db, service, listID: job.listID, at: now)
                try db.execute(sql: """
                    INSERT INTO smartJob (listID, id, attempts) VALUES (?, ?, 1)
                    ON CONFLICT DO UPDATE SET attempts = attempts + 1
                    """, arguments: [job.listID, job.id])
                let attempts = try Int.fetchOne(
                    db, sql: "SELECT attempts FROM smartJob WHERE listID = ? AND id = ?", arguments: [job.listID, job.id]) ?? 1
                // 5, 20, 80 Minuten.
                let delay = 300 * pow(4, Double(min(attempts, 5) - 1))
                try db.execute(
                    sql: "UPDATE smartJob SET notBefore = ? WHERE listID = ? AND id = ?",
                    arguments: [now.addingTimeInterval(delay), job.listID, job.id])
            }
            try db.execute(sql: "DELETE FROM smartCall WHERE day < ?", arguments: [Self.day(now.addingTimeInterval(-30 * 86_400))])
            try db.execute(
                sql: "INSERT INTO smartCall (day, service, listID, cost) VALUES (?, ?, ?, ?)",
                arguments: [Self.day(now), service.rawValue, job?.listID, service.reserve])
            return db.lastInsertedRowID
        }
    }

    /// Ersetzt den gebuchten Höchstpreis durch den echten.
    func settle(_ booking: Int64, _ service: SmartService, cost: Int) throws {
        try db.write { db in
            try db.execute(sql: "UPDATE smartCall SET cost = ? WHERE id = ?", arguments: [cost, booking])
            try Self.resume(db, service)
        }
    }

    /// Neuer oder geprüfter Schlüssel: Auch aufgegebene Artikel bekommen neue Versuche.
    func resume(_ service: SmartService) throws {
        try db.write { db in
            try Self.resume(db, service)
            try db.execute(sql: "DELETE FROM smartJob WHERE wish IS NULL")
            try db.execute(sql: "UPDATE smartJob SET attempts = 0, notBefore = NULL")
        }
    }

    private static func resume(_ db: Database, _ service: SmartService) throws {
        try db.execute(
            sql: "UPDATE smartService SET pause = NULL, pausedUntil = NULL, failures = 0 WHERE service = ? AND (failures > 0 OR pause IS NOT NULL)",
            arguments: [service.rawValue])
    }

    /// Bei `.interrupted` und `.unreadable` bleibt alles gebucht: Der Anbieter hat vielleicht abgerechnet.
    func recordFailure(_ failure: SmartFailure, _ booking: Int64, _ service: SmartService, for job: SmartJob?, at now: Date) throws {
        try db.write { db in
            var countsAttempt = false
            switch failure {
            case .interrupted, .unreadable: return
            case .offline:
                try db.execute(sql: "DELETE FROM smartCall WHERE id = ?", arguments: [booking])
            case .http(let status, let retryAfter, let isSpendCap):
                // Der Aufruf zählt weiter, damit eine Ablehnungsschleife am Limit endet.
                try db.execute(sql: "UPDATE smartCall SET cost = 0 WHERE id = ?", arguments: [booking])
                try Self.pause(db, service, status, retryAfter, isSpendCap, now)
                // Daran kann der Artikel schuld sein: Der Versuch zählt, sonst blockierte er die Warteschlange für immer.
                countsAttempt = [400, 413, 422].contains(status)
            }
            if let job, !countsAttempt {
                try db.execute(
                    sql: "UPDATE smartJob SET attempts = MAX(attempts - 1, 0), notBefore = NULL WHERE listID = ? AND id = ?",
                    arguments: [job.listID, job.id])
            }
        }
    }

    private static func pause(
        _ db: Database, _ service: SmartService, _ status: Int, _ retryAfter: TimeInterval?, _ isSpendCap: Bool, _ now: Date
    ) throws {
        let failures = try Int.fetchOne(db, sql: "SELECT failures FROM smartService WHERE service = ?", arguments: [service.rawValue]) ?? 0
        let backoff = min(60 * pow(2, Double(min(failures, 20))), 6 * 3_600)
        let (pause, seconds): (SmartPause, TimeInterval) = switch status {
        case 401, 403: (.keyRejected, 100 * 365 * 86_400)
        case 402: (.spendCap, 86_400)
        case 429 where isSpendCap: (.spendCap, 86_400)
        // Der Anbieter nennt die Mindestzeit. Ein unsinniger Wert darf den Dienst nicht für immer stilllegen.
        case 429, 529: (.rateLimited, max(backoff, min(retryAfter.flatMap { $0.isFinite ? $0 : nil } ?? 0, 86_400)))
        // Auch 400: So meldet Claude ein selbst gesetztes Ausgabenlimit oder einen Schlüssel ohne Arbeitsbereich.
        default: (.unavailable, max(backoff, 300))
        }
        try db.execute(
            sql: "UPDATE smartService SET pause = ?, pausedUntil = ?, failures = failures + 1 WHERE service = ?",
            arguments: [pause.rawValue, now.addingTimeInterval(seconds), service.rawValue])
    }

    // MARK: - Aufträge

    func finish(_ job: SmartJob) throws {
        try db.write { try $0.execute(sql: "DELETE FROM smartJob WHERE listID = ? AND id = ?", arguments: [job.listID, job.id]) }
    }

    func setWish(_ wish: SmartWish, article: String, listID: String) throws {
        try db.write { db in
            try db.execute(
                sql: "INSERT OR REPLACE INTO smartJob (listID, id, wish) VALUES (?, ?, ?)",
                arguments: [listID, EnrichmentKind.image.recordName(for: article), wish.rawValue])
        }
    }

    static func jobStates(_ db: Database, listID: String) throws -> [String: SmartJobState] {
        try Row.fetchAll(db, sql: "SELECT * FROM smartJob WHERE listID = ?", arguments: [listID]).reduce(into: [:]) {
            $0[$1["id"]] = SmartJobState(
                attempts: $1["attempts"], notBefore: $1["notBefore"], wish: ($1["wish"] as String?).flatMap(SmartWish.init))
        }
    }
}
