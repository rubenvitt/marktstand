import Foundation
import Testing
@testable import MarktstandStore

private actor FakeModel {
    private(set) var calls = 0
    func draw() -> String { calls += 1; return "<svg/>" }
}

struct ClaimTests {
    private func claim(_ device: Device, _ model: FakeModel) async throws -> EnrichmentOutcome {
        try await device.sync.enrich(.image, article: "Milch", listID: device.list.id) { await model.draw() }
    }

    @Test func simultaneousClaimsPayOnce() async throws {
        let pair = try await Pair()
        let model = FakeModel()
        // B sieht noch keinen Claim, A ist beim Speichern schneller.
        let (a, first) = (pair.a, model)
        await pair.b.transport.set(\.duringSend) {
            _ = try await a.sync.enrich(.image, article: "Milch", listID: a.list.id) { await first.draw() }
        }
        #expect(try await claim(pair.b, model) == .done("<svg/>"))
        #expect(await model.calls == 1)
    }

    @Test func otherClaimIsTakenOverAfterTenMinutes() async throws {
        let pair = try await Pair()
        let model = FakeModel()
        await pair.a.transport.set(\.losesResponses, true)
        await #expect(throws: CloudError.self) { try await claim(pair.a, model) }
        #expect(await model.calls == 0)

        #expect(try await claim(pair.b, model) == .waiting)
        pair.b.clock.advance(599)
        #expect(try await claim(pair.b, model) == .waiting)
        pair.b.clock.advance(1)
        #expect(try await claim(pair.b, model) == .done("<svg/>"))
        // A übernimmt das fertige Ergebnis.
        await pair.a.transport.set(\.losesResponses, false)
        #expect(try await claim(pair.a, model) == .done("<svg/>"))
        #expect(await model.calls == 1)
    }

    @Test func ownClaimIsRecognizedAfterLostResponse() async throws {
        let pair = try await Pair()
        let model = FakeModel()
        await pair.a.transport.set(\.losesResponses, true)
        await #expect(throws: CloudError.self) { try await claim(pair.a, model) }
        await pair.a.transport.set(\.losesResponses, false)
        #expect(try await claim(pair.a, model) == .done("<svg/>"))
        #expect(await model.calls == 1)
    }

    @Test func resultSurvivesFailedUpload() async throws {
        let pair = try await Pair()
        let model = FakeModel()
        let a = pair.a
        let outcome = try await a.sync.enrich(.image, article: "Milch", listID: a.list.id) {
            await a.transport.set(\.isOffline, true)
            return await model.draw()
        }
        #expect(outcome == .done("<svg/>"))
        #expect(try await claim(a, model) == .done("<svg/>"))
        await a.transport.set(\.isOffline, false)
        await pair.settle()
        #expect(try await claim(pair.b, model) == .done("<svg/>"))
        #expect(await model.calls == 1)
    }

    @Test func offlineNeverCallsModel() async throws {
        let pair = try await Pair()
        let model = FakeModel()
        await pair.a.transport.set(\.isOffline, true)
        await #expect(throws: CloudError.self) { try await claim(pair.a, model) }
        #expect(await model.calls == 0)
    }
}
