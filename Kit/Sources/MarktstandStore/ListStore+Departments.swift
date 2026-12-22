import Foundation
import GRDB
import MarktstandCore

public enum DepartmentError: Error {
    /// Zu lang, zu kurz oder mit unerlaubten Zeichen.
    case invalidName
    case nameTaken
}

/// Eigene Abteilungen einer Liste. Sie liegen als `dep-`-Records neben Bildern und Zuordnungen, siehe docs/sync.md.
/// Artikel werden dabei nie angefasst: Umbenannt, zusammengelegt und gelöscht wird nur der Eintrag, auf den sie zeigen.
extension ListStore {
    public func departments(in listID: String) throws -> ListDepartments { try db.read { try Self.departments($0, listID: listID) } }

    static func departments(_ db: Database, listID: String) throws -> ListDepartments { ListDepartments(try definitions(db, listID)) }

    private static func definitions(_ db: Database, _ listID: String) throws -> [String: DepartmentDefinition] {
        try Row.fetchAll(
            db, sql: "SELECT id, result FROM enrichment WHERE listID = ? AND id LIKE 'dep-%' AND status = 'done'", arguments: [listID]
        ).reduce(into: [:]) { $0[$1["id"]] = definition($1["result"]) }
    }

    /// Kommt auch von anderen Geräten. `nil` für alles Unlesbare.
    static func definition(_ text: String?) -> DepartmentDefinition? {
        text.flatMap { try? JSONDecoder().decode(DepartmentDefinition.self, from: Data($0.utf8)) }
    }

    /// Liefert die Abteilung dieses Namens und legt sie an, wenn es sie noch nicht gibt.
    /// `nil`: unerlaubter Name, Obergrenze erreicht oder vom Nutzer gelöscht.
    public func addDepartment(named text: String, color: Department? = nil, after: Department = .pet, to listID: String) throws -> Department? {
        try db.write { db in
            try Self.requireWritable(db, listID)
            let definitions = try Self.definitions(db, listID)
            let departments = ListDepartments(definitions)
            guard let name = departmentName(text) else { return nil }
            if let existing = departments.named(name) { return existing }
            // Dieselbe Kennung auf jedem Gerät: Legen zwei zugleich an, treffen sie sich im selben Record.
            let id = EnrichmentKind.department.recordName(for: departmentKey(for: name))
            // Umbenannt, zusammengelegt oder gelöscht: Der Nutzer hat über diesen Namen schon entschieden.
            if definitions[id] != nil { return departments.resolve(Department(rawValue: id)) }
            guard departments.own.count < ListDepartments.maxOwn else { return nil }
            let after = after.isOwn || after == .other ? .pet : after
            let rank = definitions.values.map(\.rank).max().map { min($0, ItemState.maxRound) + 1 } ?? 1
            try Self.save(
                DepartmentDefinition(name: name, color: departments.color(preferring: color, after: after), after: after, rank: rank), id, listID, db)
            return try Self.departments(db, listID: listID).resolve(Department(rawValue: id))
        }
    }

    public func renameDepartment(_ department: Department, to text: String, in listID: String) throws {
        guard let name = departmentName(text) else { throw DepartmentError.invalidName }
        try change(department, in: listID) { id, definition, departments in
            if let other = departments.named(name), other.rawValue != department.rawValue { throw DepartmentError.nameTaken }
            if id == department.rawValue {
                definition.name = name
            } else {
                (definition.isRemoved, definition.into) = (true, department.rawValue)
            }
        }
    }

    /// - Parameter target: Abteilung, in die alles wandert. `nil` löscht: Dann gelten wieder Katalog und Regeln, sonst „Sonstiges“.
    public func removeDepartment(_ department: Department, into target: Department?, in listID: String) throws {
        guard target?.rawValue != department.rawValue else { return }
        try change(department, in: listID) { _, definition, _ in (definition.isRemoved, definition.into) = (true, target?.rawValue) }
    }

    /// Betrifft auch gleichnamige, die ein anderes Gerät gleichzeitig angelegt hat. Sonst kämen sie danach zum Vorschein.
    private func change(
        _ department: Department, in listID: String, _ body: (String, inout DepartmentDefinition, ListDepartments) throws -> Void
    ) throws {
        try db.write { db in
            try Self.requireWritable(db, listID)
            let definitions = try Self.definitions(db, listID)
            let departments = ListDepartments(definitions)
            let affected = definitions.filter {
                $0.value.isRemoved != true && departments.resolve(Department(rawValue: $0.key))?.rawValue == department.rawValue
            }
            guard department.isOwn, !affected.isEmpty else { throw StoreError.notFound }
            for (id, var definition) in affected {
                try body(id, &definition, departments)
                try Self.save(definition, id, listID, db)
            }
        }
    }

    private static func save(_ definition: DepartmentDefinition, _ id: String, _ listID: String, _ db: Database) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        var row = try Enrichment.fetchOne(db, key: ["listID": listID, "id": id])
            ?? Enrichment(listID: listID, id: id, state: EnrichmentState(status: .done, claimToken: UUID().uuidString, generation: 0))
        row.state.status = .done
        row.state.result = String(decoding: try encoder.encode(definition), as: UTF8.self)
        row.state.generation = min(row.state.generation + 1, ItemState.maxRound)
        row.needsUpload = true
        try row.save(db)
    }
}
