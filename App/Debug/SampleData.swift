#if DEBUG
import Foundation
import MarktstandCore
import MarktstandStore

/// Eigene Datenbank und erfundene Einkäufe für UI-Tests und Bildschirmfotos.
/// `-testStore <Name>` öffnet sie, `-resetStore YES` leert sie vorher, `-sample gross|dicht|leer|doppelt|listen|abteilungen` füllt sie, `-samplePrices YES` ergänzt Preise.
/// Der Name `widget` nimmt die echte Datenbank der App Group, nur sie sehen auch die Widgets. Also nur im Simulator.
enum SampleData {
    static func openTestStore() throws -> ListStore? {
        let defaults = UserDefaults.standard
        guard let name = defaults.string(forKey: "testStore") else { return nil }
        var directory = URL.applicationSupportDirectory.appending(path: "Test-\(name)")
        #if os(iOS) && targetEnvironment(simulator)
        if name == "widget", let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) {
            directory = shared.appending(path: "Database")
        }
        #endif
        if defaults.bool(forKey: "resetStore") {
            try? FileManager.default.removeItem(at: directory)
            defaults.removeObject(forKey: ListStore.showsPricesKey)
        }
        let store = try ListStore(directory: directory)
        if let sample = defaults.string(forKey: "sample") { try fill(store, sample) }
        if defaults.bool(forKey: "samplePrices") { try fillPrices(store) }
        return store
    }

    private static let large = "500 g Tomaten, 6 Stück Bananen, Vollkornbrot (geschnitten), 2 l Milch, 10 Eier, 1 Tube Zahnpasta"
    private static let dense = large + """
        , 1 kg Äpfel, 1 kg Möhren, 1 Gurke, 8 Brötchen, 4 Hähnchenkeulen, 200 g Salami, 250 g Butter, 400 g Gouda, 4 Becher Joghurt, \
        500 g Spaghetti, 2 Flaschen Passierte Tomaten, 1 Tube Tomatenmark, 1 kg Basmatireis, 500 g Kaffee, 750 ml Olivenöl, \
        6 Flaschen Mineralwasser, 1 l Orangensaft, 8 Rollen Toilettenpapier, 1 Shampoo
        """

    /// Erfunden. Tomaten sind alt, Zahnpasta passt nicht zur Einheit, manches fehlt.
    private static func fillPrices(_ store: ListStore) throws {
        let samples: [(String, Int, Decimal, String?, days: Double)] = [
            ("Tomaten", 199, 500, "g", 95), ("Bananen", 30, 1, "Stück", 3), ("Vollkornbrot", 249, 1, "Stück", 3),
            ("Milch", 119, 1, "l", 3), ("Eier", 229, 10, "Stück", 3), ("Zahnpasta", 145, 75, "ml", 3),
            ("Äpfel", 279, 1, "kg", 3), ("Möhren", 129, 1, "kg", 3), ("Brötchen", 29, 1, "Stück", 3),
            ("Salami", 279, 100, "g", 3), ("Hähnchenkeulen", 549, 4, "Stück", 70), ("Butter", 199, 250, "g", 3),
            ("Gouda", 349, 400, "g", 3), ("Spaghetti", 99, 500, "g", 3), ("Kaffee", 699, 500, "g", 3),
        ]
        for (name, cents, amount, unit, days) in samples {
            let price = Price(cents: cents, pack: Quantity(amount, unit), date: .now.addingTimeInterval(-days * 86_400))
            try store.setPrice(price, for: name)
        }
    }

    private static func fill(_ store: ListStore, _ sample: String) throws {
        let library = ArticleLibrary(catalog: try Catalog.bundled().items)
        let list = try store.createList(name: "Wocheneinkauf").id
        func add(_ text: String) throws { try store.add(library.requests(for: text), to: list) }
        // Frühere Einkäufe füllen „Zuletzt gekauft“.
        let bought = try store.createList(name: "Früher").id
        for request in library.requests(for: dense) {
            let id = try store.add([request], to: bought)[0]
            try store.setChecked(itemID: id, round: 1, in: bought)
        }
        try store.leaveList(bought)
        switch sample {
        case "gross": try add(large)
        case "dicht": try add(dense)
        case "doppelt":
            try add(large)
            try store.addItem("Milch", quantity: Quantity(1, "l"), note: "laktosefrei", to: list)
        case "listen":
            try add(large)
            try store.add(library.requests(for: "Blumenerde, 2 Glühbirnen"), to: store.createList(name: "Baumarkt").id)
        case "abteilungen":
            try add("500 g Tomaten, 2 l Milch, 10 Eier, Blumenerde, Tulpen, Druckerpapier, Zahnpasta")
            for (name, color, after, articles) in [
                ("Garten", .drinks, .household, ["Blumenerde", "Tulpen"]), ("Schreibwaren", .pantry, .pet, ["Druckerpapier"]),
            ] as [(String, Department, Department, [String])] {
                guard let department = try store.addDepartment(named: name, color: color, after: after, to: list) else { continue }
                for item in try store.currentItems(in: list) where articles.contains(item.state.name) {
                    var state = item.state
                    state.category = department
                    try store.update(item, to: state)
                }
            }
        default: break
        }
    }
}
#endif
