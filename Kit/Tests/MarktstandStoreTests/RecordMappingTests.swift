import CloudKit
import Foundation
import MarktstandCore
import Testing
@testable import MarktstandStore

/// Echte `CKRecord`, aber ohne Container und Netz.
struct RecordMappingTests {
    private let zone = CKRecordZone.ID(zoneName: "list-1")

    private func broken(_ type: String, _ name: String, _ fill: (CKRecord) -> Void) -> CloudRecord {
        let record = CKRecord(recordType: type, recordID: CKRecord.ID(recordName: name, zoneID: zone))
        fill(record)
        return CloudRecord(record)
    }

    @Test func roundTripKeepsAllFields() {
        let item = ItemState(
            name: "Käse", quantity: Quantity(Decimal(string: "0.07")!, "kg"), note: "jung", category: .chilled,
            round: 3, checkedRound: 2, deletedRound: 1)
        let id = RecordID(zone: ZoneID(zone), name: "x")
        let sent = CloudRecord(id: id, content: .item(item)).ck
        #expect(sent.encryptedValues["name"] as? String == "Käse")
        #expect(Set(sent.encryptedValues.allKeys()) == ["name", "note"])
        let read = CloudRecord(sent)
        #expect(read.content == .item(item))
        // Auch über gespeicherte Systemfelder.
        #expect(CloudRecord(id: id, content: read.content, systemFields: read.systemFields).ck.recordID == sent.recordID)

        for content in [
            CloudRecord.Content.list(ListState(name: "Einkauf", color: "rot")),
            .enrichment(EnrichmentState(status: .done, claimToken: "t", result: "<svg/>", generation: 2)),
        ] {
            let id = RecordID(zone: ZoneID(zone), name: "img-1")
            #expect(CloudRecord(CloudRecord(id: id, content: content).ck).content == content)
        }
    }

    /// Schickt einen kaputten Record durch den Empfang eines Geräts, dessen Milch schon abgeglichen ist.
    private func deliver(_ make: (Item, ShoppingList) -> CloudRecord) async throws -> Device {
        let device = try await Device(FakeCloud(), user: "anna")
        try device.store.createList(name: "Einkauf")
        try device.add("Milch", Quantity(2, "l"))
        await device.sync.syncNow()
        var record = make(try device.item("Milch"), try device.list)
        record.id.zone = try device.list.zone
        record.modifiedAt = .distantFuture
        await device.transport.emit(.recordsFetched(modified: [record], deleted: []), .private)
        return device
    }

    @Test func brokenItemKeepsLocalValues() async throws {
        // Fehlt die Menge ganz, ist das eine erlaubte Änderung. Eine unlesbare lässt den alten Wert stehen.
        let two = Quantity(2, "l")
        let cases: [(quantity: Quantity?, fill: (CKRecord) -> Void)] = [
            (nil, { _ in }),
            (two, { $0["round"] = "drei"; $0["qty"] = 5.5; $0["category"] = 7; $0.encryptedValues["name"] = 1 }),
            (two, { $0["round"] = Int64.max; $0["checkedRound"] = Int64.max; $0["deletedRound"] = Int64.max; $0["qty"] = "1e400" }),
            (two, { $0["round"] = 1; $0["checkedRound"] = -4; $0["deletedRound"] = 99; $0["qty"] = "NaN"; $0["category"] = "Mondstaub" }),
        ]
        for (quantity, fill) in cases {
            let device = try await deliver { item, _ in broken("Item", item.id, fill) }
            let item = try #require(try device.items.first)
            #expect(item.state.name == "Milch" && item.state.isOpen)
            #expect(item.state.quantity == quantity)

            // Unbekannter Artikel: sichtbar statt verschwunden.
            let other = try await deliver { _, _ in broken("Item", "neu", fill) }
            #expect(try other.items.count == 2)
            try other.store.reopen(itemID: "neu", in: other.list.id)
        }
    }

    @Test func overlongTextIsShortenedAndRepaired() async throws {
        // Ein einziges sichtbares Zeichen, aber 200 KB groß.
        let accents = "e" + String(repeating: "\u{301}", count: 100_000)
        let short = accents.limited(toBytes: 400)
        #expect(short.utf8.count == 399 && short.limited(toBytes: 400) == short)
        #expect("Äpfel".limited(toBytes: 1).isEmpty)
        #expect(CloudRecord(broken("Enrichment", "img-1") { $0["claimToken"] = accents; $0["status"] = "claimed" }.ck).content
            == .enrichment(EnrichmentState(status: .claimed, claimToken: accents.limited(toBytes: Limits.token), generation: 0)))

        let long = String(repeating: "x", count: 100_000)
        let device = try await deliver { item, _ in
            broken("Item", item.id) {
                $0.encryptedValues["name"] = long; $0.encryptedValues["note"] = long
                $0["round"] = 1; $0["checkedRound"] = 0; $0["deletedRound"] = 0
            }
        }
        let item = try #require(try device.items.first)
        #expect(item.state.name.utf8.count == Limits.name && item.state.note.utf8.count <= Limits.note)
        #expect(item.isUnsent)
    }

    @Test func brokenListKeepsName() async throws {
        for fill in [{ _ in }, { $0.encryptedValues["name"] = 3; $0["color"] = 3 }] as [(CKRecord) -> Void] {
            let device = try await deliver { _, _ in broken("List", "list", fill) }
            #expect(try device.list.state.name == "Einkauf")
            #expect(try device.items.count == 1)
        }
        let long = try await deliver { _, _ in
            broken("List", "list") { $0.encryptedValues["name"] = String(repeating: "x", count: 100_000) }
        }
        #expect(try long.list.state.name.utf8.count == Limits.name)
        // Fremder Typ unter bekanntem Namen.
        let foreign = try await deliver { item, _ in broken("Unsinn", item.id) { _ in } }
        #expect(try foreign.items.count == 1)
    }

    @Test func brokenClaimCanBeTakenOver() async throws {
        let fills: [(CKRecord) -> Void] = [
            { _ in },
            { $0["status"] = "claimed" },
            { $0["status"] = "done"; $0.encryptedValues["svg"] = String(repeating: "x", count: 100_000) },
            { $0["status"] = 4; $0["claimToken"] = 4; $0["generation"] = Int64.max },
        ]
        for fill in fills {
            let cloud = FakeCloud()
            let device = try await Device(cloud, user: "anna")
            try device.store.createList(name: "Einkauf")
            await device.sync.syncNow()
            let first = try await device.sync.enrich(.image, article: "Milch", listID: device.list.id) { "<svg/>" }
            #expect(first == .done("<svg/>"))
            let zone = try device.list.zone
            let name = try #require(try await cloud.records(in: zone, for: "anna").first { $0.id.isEnrichment }).id.name
            var record = broken("Enrichment", name, fill)
            record.id.zone = zone
            _ = try await cloud.save(record, by: "anna", force: true)

            let second = try await Device(cloud, user: "anna")
            #expect(try await second.sync.enrich(.image, article: "Milch", listID: second.list.id) { "<svg>neu</svg>" } == .done("<svg>neu</svg>"))
        }
    }
}
