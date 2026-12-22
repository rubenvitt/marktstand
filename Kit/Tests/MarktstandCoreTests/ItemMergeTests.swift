import Foundation
import MarktstandCore
import Testing

private let milk = ItemState(name: "Milch", quantity: Quantity(1, "l"))

private func edited(_ item: ItemState = milk, _ change: (inout ItemState) -> Void) -> ItemState {
    var copy = item
    change(&copy)
    return copy
}

/// Führt beide Reihenfolgen des Hochladens aus.
private func bothWays(_ a: ItemState, _ b: ItemState, _ check: (ItemState, [MergeNotice]) -> Void) {
    for (local, server) in [(a, b), (b, a)] {
        let result = mergeItem(base: milk, local: local, server: server)
        check(result.item, result.notices)
    }
}

struct ItemMergeTests {
    @Test func changeOnOneSideWinsWithoutNotice() {
        let changed = edited { $0.name = "Hafermilch"; $0.quantity = nil; $0.note = "bio"; $0.category = .chilled; $0.check() }
        bothWays(changed, milk) { item, notices in
            #expect(item == changed)
            #expect(notices.isEmpty)
        }
        bothWays(changed, changed) { item, notices in
            #expect(item == changed)
            #expect(notices.isEmpty)
        }
    }

    @Test func sameUnitTakesLargerAmount() {
        bothWays(edited { $0.quantity = Quantity(2, "l") }, edited { $0.quantity = Quantity(3, "l") }) { item, notices in
            #expect(item.quantity == Quantity(3, "l"))
            #expect(notices == [.quantity(other: Quantity(2, "l"))])
        }
    }

    @Test func differentUnitsTakeServerPair() {
        for other in [Quantity(500, "ml"), nil] {
            let result = mergeItem(
                base: milk, local: edited { $0.quantity = Quantity(2, "l") }, server: edited { $0.quantity = other })
            #expect(result.item.quantity == other)
            #expect(result.notices == [.quantity(other: Quantity(2, "l"))])
        }
    }

    @Test func removedAmountLosesAgainstCount() {
        bothWays(edited { $0.quantity = nil }, edited { $0.quantity = Quantity(3) }) { item, notices in
            #expect(item.quantity == Quantity(3))
            #expect(notices == [.quantity(other: nil)])
        }
    }

    @Test func bothNotesSurvive() {
        let a = edited { $0.note = "laktosefrei" }, b = edited { $0.note = "3,5 %" }
        #expect(mergeItem(base: milk, local: a, server: b).item.note == "3,5 % / laktosefrei")
        // Ein zweiter Durchlauf hängt nichts doppelt an.
        let again = mergeItem(base: milk, local: a, server: edited { $0.note = "3,5 % / laktosefrei" })
        #expect(again.item.note == "3,5 % / laktosefrei")
    }

    @Test func serverNameAndCategoryWinWithNotice() {
        let result = mergeItem(
            base: milk,
            local: edited { $0.name = "Hafermilch"; $0.category = .drinks },
            server: edited { $0.name = "Vollmilch"; $0.category = .chilled })
        #expect(result.item.name == "Vollmilch")
        #expect(result.item.category == .chilled)
        #expect(result.notices == [.name(other: "Hafermilch"), .category(other: .drinks)])
    }

    @Test func bothCheck() {
        bothWays(edited { $0.check() }, edited { $0.check() }) { item, _ in
            #expect(item.isVisible && !item.isOpen)
        }
    }

    @Test func contentChangeBeatsDeletion() {
        let changes: [(inout ItemState) -> Void] = [
            { $0.quantity = Quantity(3, "l") }, { $0.note = "bio" }, { $0.name = "Hafermilch" },
        ]
        for change in changes {
            let changed = edited(milk, change)
            bothWays(edited { $0.delete() }, changed) { item, notices in
                #expect(item == edited(changed) { $0.round = 2; $0.deletedRound = 1 })
                #expect(notices == [.keptDespiteDeletion])
            }
        }
    }

    @Test func deletionBeatsCheckAndCategory() {
        for other in [edited { $0.check() }, edited { $0.category = .drinks }] {
            bothWays(edited { $0.delete() }, other) { item, notices in
                #expect(!item.isVisible)
                #expect(notices.isEmpty)
            }
        }
    }

    @Test func deletionByBothStaysDeleted() {
        bothWays(edited { $0.delete() }, edited { $0.note = "bio"; $0.delete() }) { item, _ in #expect(!item.isVisible) }
    }

    @Test func lateCheckDoesNotCloseNewRound() {
        bothWays(edited { $0.check() }, edited { $0.check(); $0.reopen() }) { item, _ in
            #expect(item.isOpen)
            #expect(item.round == 2)
        }
    }

    @Test func checkedItemNamesConcurrentQuantity() {
        bothWays(edited { $0.check() }, edited { $0.quantity = Quantity(3, "l") }) { item, notices in
            #expect(item.isVisible && !item.isOpen)
            #expect(item.quantity == Quantity(3, "l"))
            #expect(notices == [.checkedDespiteNewQuantity(Quantity(3, "l"))])
        }
        // Wer die neue Menge kannte und abhakt, braucht keinen Hinweis.
        let changed = edited { $0.quantity = Quantity(3, "l") }
        #expect(mergeItem(base: milk, local: milk, server: edited(changed) { $0.check() }).notices.isEmpty)
        #expect(mergeItem(base: changed, local: edited(changed) { $0.check() }, server: changed).notices.isEmpty)
    }

    /// Beide neuen Runden heißen 2, trotzdem darf der fremde Haken den eigenen Wunsch nicht schließen.
    @Test func independentReopenSurvivesForeignCheck() {
        let base = edited { $0.check() }
        let reopened = edited(base) { $0.reopen() }
        for closed in [edited(reopened) { $0.check() }, edited(reopened) { $0.delete() }] {
            for (local, server) in [(reopened, closed), (closed, reopened)] {
                let item = mergeItem(base: base, local: local, server: server).item
                #expect(item.isOpen && item.round == 3)
            }
        }
        let closed = edited(reopened) { $0.check() }
        #expect(!mergeItem(base: base, local: closed, server: closed).item.isOpen)
    }
}

private let impossibleCounters: [(Int, Int, Int)] = [
    (.max, 0, 0), (.max, .max, .max), (.min, .min, .min), (.min, 0, 0), (1_000_000_001, 0, 0),
    (-1, -1, -1), (3, 4, 0), (3, 0, 4), (3, .min, 0), (3, 0, .max), (1, -1, 0),
]

private func withCounters(_ counters: (Int, Int, Int), _ item: ItemState = milk) -> ItemState {
    edited(item) { ($0.round, $0.checkedRound, $0.deletedRound) = counters }
}

/// Der Server ist nicht vertrauenswürdig: Teilnehmende könnten beliebige Werte speichern.
struct UntrustedServerTests {
    @Test(arguments: impossibleCounters)
    func impossibleCountersAreIgnored(round: Int, checked: Int, deleted: Int) {
        let server = withCounters((round, checked, deleted)) // Inhalt gültig
        let local = edited { $0.round = 4; $0.checkedRound = 3 }
        let result = mergeItem(base: milk, local: local, server: server).item
        #expect(result == local)
        #expect(result != server, "Die Korrektur muss neu gesendet werden")

        // Auch eine verdorbene Basis schadet dem nächsten Merge nicht.
        #expect(mergeItem(base: server, local: local, server: milk).item == local)

        let first = server.sanitized(fallback: nil)
        #expect(first == milk)
        #expect(first.isOpen)
    }

    @Test func editWithImpossibleCountersStillBeatsDeletion() {
        let server = edited { $0.note = "bio"; $0.round = .max }
        let result = mergeItem(base: milk, local: edited { $0.delete() }, server: server)
        #expect(result.item.isOpen && result.item.note == "bio")
        #expect(result.notices == [.keptDespiteDeletion])
    }

    /// Obergrenze: Die Runde bleibt stehen, der Artikel bleibt geschlossen, nichts stürzt ab.
    @Test func roundStopsAtLimit() {
        let limit = ItemState.maxRound
        var item = withCounters((limit - 1, limit - 1, 0))
        let reopened = item.reopen()
        #expect(reopened)
        #expect(item.isOpen && item.round == limit)
        let stillOpen = item.reopen()
        #expect(stillOpen)
        item.check()
        let reopenedAtLimit = item.reopen()
        #expect(!reopenedAtLimit)
        #expect(!item.isOpen && item.round == limit)
        for round in [Int.max, Int.min] {
            var broken = withCounters((round, round, round))
            broken.reopen()
        }

        let atLimit = withCounters((limit, 0, 0))
        let result = mergeItem(base: atLimit, local: edited(atLimit) { $0.note = "bio" }, server: edited(atLimit) { $0.delete() })
        #expect(result.item.round == limit && !result.item.isVisible)
        #expect(result.notices.isEmpty)
    }

    @Test(arguments: [Decimal.nan, -1, 1_000_001, .greatestFiniteMagnitude])
    func impossibleAmountIsIgnored(amount: Decimal) {
        let server = edited { $0.quantity = Quantity(amount, "l") }
        let local = edited { $0.quantity = Quantity(2, "l") }
        #expect(mergeItem(base: milk, local: local, server: server).item == local)
        #expect(mergeItem(base: milk, local: milk, server: server).item == milk)
        #expect(server.sanitized(fallback: nil).quantity == nil)
    }

    @Test func mergedNoteStaysBounded() {
        // Jede fremde Änderung ist kurz, erst das Zusammenführen lässt die Notiz wachsen.
        var (base, local) = (milk, edited { $0.note = "lokal" })
        for n in 0..<2_000 {
            let server = edited { $0.note = "fremd \(n)" }
            local = mergeItem(base: base, local: local, server: server).item
            base = server
        }
        #expect(local.note.utf8.count <= 2_000)
        let huge = edited { $0.note = String(repeating: "a / ", count: 250_000) }
        let result = mergeItem(base: milk, local: edited { $0.note = "bio" }, server: huge)
        #expect(result.item.note == huge.note)
        #expect(result.notices == [.note(other: "bio")])
    }
}

// MARK: - Zufallstest

private struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

private struct Server {
    var item = milk
    var tag = 0
    var knownWishes: Set<Int> = [0]
}

private struct Device {
    var base = milk
    var local = milk
    var tag = 0
    /// Welche „bitte kaufen“ dieses Gerät gesehen hat, das erste steckt im Ausgangsstand.
    var knownWishes: Set<Int> = [0]
    /// Traf ein eigener Wunsch auf einen noch offenen Artikel, ist es derselbe Einkauf: Milch steht einmal da.
    var absorbedWishes: Set<Int> = []

    mutating func fetch(_ server: Server) {
        if tag != server.tag, local.isOpen, server.item.isOpen {
            absorbedWishes.formUnion(knownWishes.subtracting(server.knownWishes))
        }
        knownWishes.formUnion(server.knownWishes)
        guard tag != server.tag else { return }
        local = mergeItem(base: base, local: local, server: server.item).item
        base = server.item
        tag = server.tag
    }

    mutating func push(_ server: inout Server) {
        fetch(server) // wie serverRecordChanged: erst zusammenführen, dann auf der neuen Marke speichern
        guard local != base else { return }
        server.item = local
        server.knownWishes = knownWishes
        server.tag += 1
        base = local
        tag = server.tag
    }
}

@Test(arguments: [false, true])
func randomRunsConvergeAndLoseNothing(manipulated: Bool) {
    var random = SplitMix(state: 1)
    for run in 0..<50_000 {
        var server = Server()
        var devices = Array(repeating: Device(), count: 3)
        var wishes: Set<Int> = [0], closedWishes: Set<Int> = []
        var closedRounds: Set<Int> = [] // Protokoll echter Handlungen, unabhängig von den Zählern im Merge
        for _ in 0..<Int.random(in: 1...16, using: &random) {
            let i = Int.random(in: 0..<3, using: &random)
            switch Int.random(in: 0..<(manipulated ? 10 : 9), using: &random) {
            case 0 where devices[i].local.isOpen:
                devices[i].local.check()
                closedWishes.formUnion(devices[i].knownWishes)
                closedRounds.insert(devices[i].local.round)
            case 1 where devices[i].local.isVisible:
                devices[i].local.delete()
                closedWishes.formUnion(devices[i].knownWishes)
                closedRounds.insert(devices[i].local.round)
            case 2 where !devices[i].local.isOpen:
                devices[i].local.reopen()
                devices[i].knownWishes.insert(wishes.count)
                wishes.insert(wishes.count)
            case 3: devices[i].local.quantity = [nil, Quantity(2, "l"), Quantity(3, "l"), Quantity(500, "ml")].randomElement(using: &random)!
            case 4: devices[i].local.note = ["", "a", "b", "c"].randomElement(using: &random)!
            case 5: devices[i].local.name = ["Milch", "Hafermilch", "Vollmilch"].randomElement(using: &random)!
            case 6: devices[i].local.category = [nil, .chilled, .drinks].randomElement(using: &random)!
            case 7: devices[i].push(&server)
            case 8: devices[i].fetch(server)
            case 9:
                server.item = withCounters(impossibleCounters.randomElement(using: &random)!, server.item)
                server.item.quantity = [Quantity(.nan, "l"), Quantity(-5), nil].randomElement(using: &random)!
                server.tag += 1
            default: break
            }
        }
        for _ in 0..<3 { for i in devices.indices { devices[i].push(&server) } }

        let final = server.item
        #expect(devices.allSatisfy { $0.local == final && $0.base == final }, "Lauf \(run) läuft nicht zusammen")
        #expect(final.sanitized(fallback: nil) == final, "Lauf \(run): unmögliche Werte überleben")
        // Strenger als die Rundennummer: Nur wer einen Wunsch kannte, konnte ihn erledigen.
        if !manipulated {
            let settled = devices.reduce(closedWishes) { $0.union($1.absorbedWishes) }
            #expect(final.isOpen || wishes.isSubset(of: settled), "Lauf \(run): ungesehener Wunsch verschwunden")
        }
        #expect(final.isOpen || closedRounds.contains(final.round), "Lauf \(run): Artikel verschwunden")
    }
}
