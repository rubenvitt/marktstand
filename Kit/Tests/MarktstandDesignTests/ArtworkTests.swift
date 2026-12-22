import Foundation
import MarktstandCore
import Testing

@testable import MarktstandDesign

struct ArtworkTests {
    @Test func everyCatalogItemHasItsOwnValidImage() throws {
        let file = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../Sources/MarktstandCore/Resources/catalog.json")
        let catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: file))
        let start = ContinuousClock.now
        let missing = catalog.items.map(\.id).filter { Artwork.seed($0) == nil }
        print("\(catalog.items.count) Bilder in \(ContinuousClock.now - start)")
        #expect(missing.isEmpty)
        #expect(Artwork.seed("gibt-es-nicht") == nil)
    }
}
