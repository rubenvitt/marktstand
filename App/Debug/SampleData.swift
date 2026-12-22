#if DEBUG
import Foundation
import MarktstandCore
import MarktstandStore

/// Eigene Datenbank und erfundene Einkäufe für UI-Tests und Bildschirmfotos.
/// `-testStore <Name>` öffnet sie, `-resetStore YES` leert sie vorher, `-sample gross|dicht|leer|doppelt` füllt sie.
/// Der Name `widget` nimmt die echte Datenbank der App Group, nur sie sehen auch die Widgets. Also nur im Simulator.
enum SampleData {
    static func openTestStore() throws -> ListStore? {
        let defaults = UserDefaults.standard
        guard let name = defaults.string(forKey: "testStore") else { return nil }
        var directory = URL.applicationSupportDirectory.appending(path: "Test-\(name)")
        #if targetEnvironment(simulator)
        if name == "widget", let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) {
            directory = shared.appending(path: "Database")
        }
        #endif
        if defaults.bool(forKey: "resetStore") { try? FileManager.default.removeItem(at: directory) }
        let store = try ListStore(directory: directory)
        if let sample = defaults.string(forKey: "sample") { try fill(store, sample) }
        return store
    }

    private static let large = "500 g Tomaten, 6 Stück Bananen, Vollkornbrot (geschnitten), 2 l Milch, 10 Eier, 1 Tube Zahnpasta"
    private static let dense = large + """
        , 1 kg Äpfel, 1 kg Möhren, 1 Gurke, 8 Brötchen, 4 Hähnchenkeulen, 200 g Salami, 250 g Butter, 400 g Gouda, 4 Becher Joghurt, \
        500 g Spaghetti, 2 Flaschen Passierte Tomaten, 1 Tube Tomatenmark, 1 kg Basmatireis, 500 g Kaffee, 750 ml Olivenöl, \
        6 Flaschen Mineralwasser, 1 l Orangensaft, 8 Rollen Toilettenpapier, 1 Shampoo
        """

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
        default: break
        }
    }
}
#endif
