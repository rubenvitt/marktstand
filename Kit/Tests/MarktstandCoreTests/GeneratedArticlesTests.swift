import Testing

@testable import MarktstandCore

struct GeneratedArticlesTests {
    @Test func modelsOnlyFillGaps() throws {
        var library = ArticleLibrary(catalog: try Catalog.bundled().items)
        let before = library.version
        library.generated = GeneratedArticles(department: { _ in .pet }, svg: { _ in "<svg/>" })
        #expect(library.version != before)
        #expect(library.department(for: "Milch") == .chilled)
        #expect(library.artwork(for: "Milch") == .catalog("milch"))
        #expect(library.department(for: "Xyzzyq") == .pet)
        #expect(library.artwork(for: "Xyzzyq") == .drawn("<svg/>"))
        let corrected = library.updated(knownNames: [], corrections: [articleKey(for: "Xyzzyq"): .household], usage: [:])
        #expect(corrected.department(for: "Xyzzyq") == .household)
    }
}
