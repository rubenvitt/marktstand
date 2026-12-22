import Foundation
import MarktstandCore
import SwiftUI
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

    /// Getönte Widgets zeichnen durchscheinend: Kein Punkt darf doppelt belegt sein und keiner fehlen.
    @Test func visibleLayersTileTheImage() throws {
        for name in ["tomaten", "bananen", "milch", "frischhaltedosen"] {
            let artwork = try #require(Artwork.seed(name))
            let visible = artwork.visibleLayers
            for x in stride(from: 0.37, to: 96, by: 1.5) {
                for y in stride(from: 0.41, to: 96, by: 1.5) {
                    let point = CGPoint(x: x, y: y)
                    func top(_ dx: Double, _ dy: Double) -> Int? {
                        artwork.layers.lastIndex { $0.path.contains(CGPoint(x: x + dx, y: y + dy)) }
                    }
                    // Genau auf einer Kante rundet `contains` mal so, mal so.
                    guard [(-1, 0), (1, 0), (0, -1), (0, 1)].allSatisfy({ top($0, $1) == top(0, 0) }) else { continue }
                    let hits = visible.filter { $0.path.contains(point) }
                    #expect(hits.map(\.color) == [top(0, 0).map { artwork.layers[$0].color }].compactMap(\.self), "\(name) \(point)")
                }
            }
        }
    }

    /// Von Claude gezeichnete Bilder dürfen das Widget auch an der Obergrenze des Parsers (8 KB) nicht aufhalten.
    @Test func visibleLayersStayFastAtTheLimit() throws {
        var generator = SystemRandomNumberGenerator()
        let shapes = (0..<12).map { _ in
            let points = (0..<100).map { _ in "\(Int.random(in: 0...96, using: &generator)) \(Int.random(in: 0...96, using: &generator))" }
            return ##"<path fill="#E8432E" d="M\##(points.joined(separator: "L"))Z"/>"##
        }
        let icon = try VectorIcon(svg: ##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 96 96">\##(shapes.joined())</svg>"##)
        let artwork = Artwork(icon)
        let duration = ContinuousClock().measure {
            // `subtracting` rechnet womöglich erst bei Benutzung.
            _ = artwork.visibleLayers.map { $0.path.cgPath.boundingBoxOfPath }
        }
        print("Obergrenze: \(duration)")
        #expect(duration < .seconds(1))
    }
}
