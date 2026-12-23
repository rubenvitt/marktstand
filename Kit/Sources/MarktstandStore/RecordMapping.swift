import CloudKit
import Foundation
import MarktstandCore

// Übersetzung zwischen CloudKit und den Werten des Coordinators.
//
// Beim Lesen gilt jedes Feld als manipulierbar: Teilnehmende können mit einem eigenen Client alles hineinschreiben.

extension ZoneID {
    init(_ id: CKRecordZone.ID) { self.init(name: id.zoneName, owner: id.ownerName) }
    var ck: CKRecordZone.ID { CKRecordZone.ID(zoneName: name, ownerName: owner) }
}

extension RecordID {
    init(_ id: CKRecord.ID) { self.init(zone: ZoneID(id.zoneID), name: id.recordName) }
    var ck: CKRecord.ID { CKRecord.ID(recordName: name, zoneID: zone.ck) }
}

private enum RecordType {
    static let list = "List", item = "Item", enrichment = "Enrichment"
}

extension CloudRecord {
    /// Ersatz für unlesbare Zähler und Mengen, den `ItemState.sanitized` als unmöglich verwirft.
    private static let impossible = -1

    init(_ record: CKRecord) {
        let content: Content
        // Texte liegen verschlüsselt, siehe docs/sync.md.
        let secret = record.encryptedValues
        switch record.recordType {
        case RecordType.list:
            content = .list((secret["name"] as? String).map { ListState(name: $0, color: record["color"] as? String) })

        case RecordType.item:
            var unreadable: Set<UnreadableField> = []
            func number(_ key: String) -> Int { record[key] as? Int ?? Self.impossible }
            if secret["name"] as? String == nil { unreadable.insert(.name) }
            if secret["note"] as? String == nil { unreadable.insert(.note) }
            var category = (record["category"] as? String).flatMap(Department.init(rawValue:))
            // Nur neben „Sonstiges“: Hat eine ältere Version inzwischen anders einsortiert, gilt das.
            if category == .other, let own = (record["ownCategory"] as? String).flatMap(Department.init(rawValue:)), own.isOwn { category = own }
            if record["category"] != nil, category == nil { unreadable.insert(.category) }
            let quantity: Quantity? = record["qty"] == nil
                ? nil
                : Quantity(stored: record["qty"] as? String, unit: record["unit"] as? String) ?? Quantity(Decimal(Self.impossible))
            content = .item(
                ItemState(
                    name: secret["name"] as? String ?? "", quantity: quantity, note: secret["note"] as? String ?? "",
                    category: category, round: number("round"), checkedRound: number("checkedRound"), deletedRound: number("deletedRound")),
                unreadable: unreadable)

        case RecordType.enrichment:
            let result = EnrichmentKind.isCategory(record.recordID.recordName)
                ? record["category"] as? String : secret["svg"] as? String
            var status = (record["status"] as? String).flatMap(EnrichmentState.Status.init(rawValue:)) ?? .failed
            let token = record["claimToken"] as? String
            // Kaputte Claims gelten als gescheitert, sonst blockierten sie den Artikel für immer.
            if status == .claimed, token == nil { status = .failed }
            if status == .done, (result?.utf8.count).map({ $0 > Limits.result }) ?? true { status = .failed }
            let generation = record["generation"] as? Int ?? 0
            content = .enrichment(EnrichmentState(
                status: status, claimToken: (token ?? "").limited(toBytes: Limits.token), result: status == .done ? result : nil,
                generation: (0...ItemState.maxRound).contains(generation) ? generation : 0))

        case CKRecord.SystemType.share:
            // Fehlt die eigene Angabe, entscheidet der Server beim Senden.
            content = .share(canWrite: (record as? CKShare)?.currentUserParticipant?.permission != .readOnly)

        default:
            content = .unknown
        }
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: archiver)
        self.init(
            id: RecordID(record.recordID), content: content, systemFields: archiver.encodedData,
            changeTag: record.recordChangeTag, modifiedAt: record.modificationDate)
    }

    /// Setzt auf den Systemfeldern auf, damit unbekannte Felder neuerer Versionen erhalten bleiben.
    var ck: CKRecord {
        var record: CKRecord?
        if let systemFields, let unarchiver = try? NSKeyedUnarchiver(forReadingFrom: systemFields) {
            unarchiver.requiresSecureCoding = true
            record = CKRecord(coder: unarchiver)
            unarchiver.finishDecoding()
        }
        func make(_ type: String) -> CKRecord { record ?? CKRecord(recordType: type, recordID: id.ck) }

        switch content {
        case .list(let state):
            let record = make(RecordType.list)
            record.encryptedValues["name"] = state?.name
            record["color"] = state?.color
            return record
        case .item(let state, _):
            let record = make(RecordType.item)
            record.encryptedValues["name"] = state.name
            record.encryptedValues["note"] = state.note
            record["qty"] = state.quantity?.storedAmount
            record["unit"] = state.quantity?.unit
            // shortcut: Eine neue feste Abteilung aus einer neueren Version geht beim Ändern hier verloren, vor der ersten lösen.
            // Eigene stehen deshalb in einem Feld, das ältere Versionen nicht kennen und nicht anfassen.
            let own = state.category.flatMap { $0.isOwn ? $0.rawValue : nil }
            record["category"] = (own == nil ? state.category : .other)?.rawValue
            // Neben jeder anderen Abteilung ist das Feld bedeutungslos und bleibt unberührt.
            if own != nil || state.category == .other { record["ownCategory"] = own }
            record["round"] = state.round
            record["checkedRound"] = state.checkedRound
            record["deletedRound"] = state.deletedRound
            return record
        case .enrichment(let state):
            let record = make(RecordType.enrichment)
            record["status"] = state.status.rawValue
            record["claimToken"] = state.claimToken
            record["generation"] = state.generation
            if EnrichmentKind.isCategory(id.name) {
                record["category"] = state.result
            } else {
                record.encryptedValues["svg"] = state.result
            }
            return record
        case .share, .unknown:
            preconditionFailure("Freigaben und fremde Records schreibt der Abgleich nie")
        }
    }
}

extension CloudError {
    init(_ error: CKError) {
        switch error.code {
        case .serverRecordChanged:
            self = error.serverRecord.map { .conflict(server: CloudRecord($0)) } ?? .other(code: error.errorCode)
        case .zoneNotFound: self = .zoneNotFound
        case .userDeletedZone: self = .zonePurged
        case .unknownItem: self = .unknownItem
        case .permissionFailure: self = .permission
        case .changeTokenExpired: self = .tokenExpired
        case .partialFailure:
            // Ein einzelner Teilfehler sagt mehr als „teilweise fehlgeschlagen“.
            let parts = error.partialErrorsByItemID?.values.compactMap { $0 as? CKError } ?? []
            self = parts.first { $0.code != .batchRequestFailed && $0.code != .partialFailure }.map(CloudError.init) ?? .other(code: error.errorCode)
        default: self = .other(code: error.errorCode)
        }
    }
}

extension CloudEvent {
    /// `nil` für Ereignisse, auf die nichts folgt.
    init?(_ event: CKSyncEngine.Event) {
        func records(_ errors: [CKRecord.ID: CKError]) -> [RecordID: CloudError] {
            Dictionary(errors.map { (RecordID($0), CloudError($1)) }) { first, _ in first }
        }
        switch event {
        case .stateUpdate(let event):
            guard let data = try? JSONEncoder().encode(event.stateSerialization) else { return nil }
            self = .stateUpdate(data)
        case .accountChange(let event):
            switch event.changeType {
            case .signIn(let user), .switchAccounts(_, let user): self = .accountChange(currentUser: user.recordName)
            case .signOut: self = .accountChange(currentUser: nil)
            @unknown default: return nil
            }
        case .fetchedDatabaseChanges(let event):
            var deleted: [ZoneID: ZoneDeletionReason] = [:]
            for deletion in event.deletions {
                deleted[ZoneID(deletion.zoneID)] = switch deletion.reason {
                case .purged: .purged
                case .encryptedDataReset: .encryptedDataReset
                case .deleted: .deleted
                // Unbekannter Grund: lieber stehen lassen als löschen.
                @unknown default: .deleted
                }
            }
            self = .zonesFetched(modified: event.modifications.map { ZoneID($0.zoneID) }, deleted: deleted)
        case .fetchedRecordZoneChanges(let event):
            self = .recordsFetched(
                modified: event.modifications.map { CloudRecord($0.record) }, deleted: event.deletions.map { RecordID($0.recordID) })
        case .didFetchRecordZoneChanges(let event):
            guard let error = event.error else { return nil }
            self = .zoneFetchFailed(ZoneID(event.zoneID), CloudError(error))
        case .sentDatabaseChanges(let event):
            self = .zonesSent(
                saved: event.savedZones.map { ZoneID($0.zoneID) },
                failedSaves: Dictionary(event.failedZoneSaves.map { (ZoneID($0.zone.zoneID), CloudError($0.error)) }) { first, _ in first },
                deleted: event.deletedZoneIDs.map(ZoneID.init),
                failedDeletes: Dictionary(event.failedZoneDeletes.map { (ZoneID($0), CloudError($1)) }) { first, _ in first })
        case .sentRecordZoneChanges(let event):
            self = .recordsSent(
                saved: event.savedRecords.map(CloudRecord.init),
                failedSaves: records(Dictionary(event.failedRecordSaves.map { ($0.record.recordID, $0.error) }) { first, _ in first }),
                deleted: event.deletedRecordIDs.map(RecordID.init), failedDeletes: records(event.failedRecordDeletes))
        case .willFetchChanges, .willFetchRecordZoneChanges, .didFetchChanges, .willSendChanges, .didSendChanges:
            return nil
        @unknown default:
            return nil
        }
    }
}
