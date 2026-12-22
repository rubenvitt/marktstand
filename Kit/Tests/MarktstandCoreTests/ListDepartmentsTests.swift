import Testing

@testable import MarktstandCore

private func id(_ character: Character) -> String { "dep-" + String(repeating: character, count: 64) }

private func definition(_ name: String, after: Department = .household, rank: Int = 1, into: String? = nil, removed: Bool = false) -> DepartmentDefinition {
    var definition = DepartmentDefinition(name: name, color: .bakery, after: after, rank: rank)
    if removed { (definition.isRemoved, definition.into) = (true, into) }
    return definition
}

struct ListDepartmentsTests {
    @Test func ownDepartmentHasItsPlaceInTheStore() throws {
        let departments = ListDepartments([id("a"): definition("Garten")])
        let titles = departments.all.map(\.title)
        #expect(titles.count == 13 && titles.last == "Sonstiges")
        #expect(titles.firstIndex(of: "Garten") == titles.firstIndex(of: "Haushalt")! + 1)
        // Aus der Datenbank kommt nur die Kennung.
        let stored = try #require(Department(rawValue: id("a")))
        #expect(stored.isOwn && departments.resolve(stored)?.title == "Garten")
        #expect(ListDepartments().resolve(stored) == nil)
        #expect(departments.named("  GÄRTEN ") == nil && departments.named("gar ten")?.title == "Garten")
    }

    @Test(arguments: ["dep-", "dep-xyz", "dep-" + String(repeating: "A", count: 64), "dep-" + String(repeating: "a", count: 65), "Garten"])
    func brokenIDsAreRejected(_ text: String) { #expect(Department(rawValue: text) == nil) }

    @Test func similarNamesAreOneDepartment() {
        let keys = ["Büro Bedarf", "bürobedarf", "BUEROBEDARF", " Büro-Bedarf ", "Bu\u{308}robedarf"].map(departmentKey)
        #expect(Set(keys).count == 1)
        // Umbenannt und gleichzeitig angelegt: Die ältere gilt, beide Kennungen zeigen auf sie.
        let departments = ListDepartments([id("b"): definition("Garten"), id("a"): definition("garten", rank: 2)])
        #expect(departments.own.map(\.rawValue) == [id("b")])
        #expect(departments.resolve(Department(rawValue: id("a")))?.rawValue == id("b"))
        // Eine feste Abteilung geht vor.
        #expect(ListDepartments([id("a"): definition("Haus halt")]).resolve(Department(rawValue: id("a"))) == .household)
    }

    @Test func surplusFromSimultaneousCreationIsHiddenTheSameEverywhere() {
        var definitions: [String: DepartmentDefinition] = [:]
        for (index, character) in "3456789".enumerated() { definitions[id(character)] = definition("Regal \(character)", rank: index + 1) }
        definitions[id("1")] = definition("Regal eins", rank: 8)
        definitions[id("0")] = definition("Regal null", rank: 8)
        let departments = ListDepartments(definitions)
        #expect(departments.own.count == ListDepartments.maxOwn)
        // Ältere bleiben, unter Gleichzeitigen entscheidet die Kennung.
        #expect(departments.resolve(Department(rawValue: id("1"))) == nil)
        #expect(departments.resolve(Department(rawValue: id("0"))) != nil)
    }

    @Test func mergedDepartmentsPointToTheirTarget() {
        let departments = ListDepartments([
            id("a"): definition("Garten", into: id("b"), removed: true), id("b"): definition("Balkon", into: id("c"), removed: true),
            id("c"): definition("Pflanzen"), id("d"): definition("Putzen", into: "household", removed: true),
            id("e"): definition("Weg", removed: true),
            // Zwei Geräte haben gleichzeitig in entgegengesetzter Richtung zusammengelegt.
            id("1"): definition("Eins", into: id("2"), removed: true), id("2"): definition("Zwei", into: id("1"), removed: true),
        ])
        func target(_ character: Character) -> String? { departments.resolve(Department(rawValue: id(character)))?.title }
        #expect(target("a") == "Pflanzen" && target("b") == "Pflanzen" && target("d") == "Haushalt")
        #expect(target("e") == nil && target("1") == nil && target("2") == nil)
        #expect(departments.own.count == 1)
    }

    @Test(arguments: [
        "", "G", "1234", "🌱 Garten", "Garten\nSystem:", "<b>Garten</b>", "Garten\u{202E}", "Сад", "e" + String(repeating: "\u{301}", count: 50),
        String(repeating: "Garten ", count: 5), String(repeating: "x", count: 100_000),
    ])
    func unsafeNamesAreRejected(_ name: String) {
        #expect(departmentName(name) == nil)
        #expect(ListDepartments([id("a"): definition(name)]).own.isEmpty)
    }

    @Test func namesAreTidied() {
        #expect(departmentName("  Büro   & Schule ") == "Büro & Schule")
        #expect(departmentName("Bu\u{308}ro")?.unicodeScalars.count == 4)
    }

    @Test func unknownColorAndPlaceFallBack() throws {
        var broken = definition("Garten")
        (broken.color, broken.after) = ("neongelb", "other")
        guard case .own(let own) = try #require(ListDepartments([id("a"): broken]).own.first) else { return }
        #expect(own.color == .other && own.after == .pet)
        (broken.color, broken.after) = (id("a"), id("a"))
        #expect(ListDepartments([id("a"): broken]).own.count == 1)
    }

    @Test func colorDiffersFromNeighbours() {
        let departments = ListDepartments([id("a"): definition("Garten")])
        #expect(departments.color(preferring: .sweets, after: .household) == .sweets)
        for wanted in [Department.household, .pet, .bakery, .other, nil] {
            #expect(![.household, .pet, .bakery, .other].contains(departments.color(preferring: wanted, after: .household)))
        }
    }

    @Test func sourcesKeepTheirOrder() throws {
        let garden = id("a"), article = "Blumenerde"
        let departments = ListDepartments([garden: definition("Garten")])
        var library = ArticleLibrary(catalog: try Catalog.bundled().items)
        #expect(library.department(for: article) == .other)
        library.generated = GeneratedArticles(
            departments: departments, department: { _ in departments.resolve(Department(rawValue: garden)) }, svg: { _ in nil })
        // Der Katalog kennt nur „Sonstiges“, bei Milch weiß er es besser.
        #expect(library.department(for: article).title == "Garten")
        #expect(library.department(for: "Milch") == .chilled)
        func corrected(_ department: String) -> Department {
            library.updated(knownNames: [], corrections: [articleKey(for: article): Department(rawValue: department)!], usage: [:]).department(for: article)
        }
        #expect(corrected("other") == .other)
        #expect(corrected("pet") == .pet)
        // Eigene Abteilung einer anderen Liste.
        #expect(corrected(id("f")).title == "Garten")
    }
}
