import XCTest

/// Abnahmeablauf der ersten Version. Läuft auf einer eigenen Datenbank, nie auf der des Nutzers.
@MainActor
final class AcceptanceTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "Das iPad prüft WideTests")
        continueAfterFailure = false
    }

    private func launch(reset: Bool, sample: String? = nil, look: String? = nil) {
        app.launchArguments = ["-testStore", "uitest", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        if reset { app.launchArguments += ["-resetStore", "YES"] }
        if let sample { app.launchArguments += ["-sample", sample] }
        if let look { app.launchArguments += ["-look", look] }
        app.launch()
    }

    private var field: XCUIElement { app.textFields["Was brauchen wir?"] }

    private func items(_ identifier: String) -> XCUIElementQuery { app.buttons.matching(identifier: identifier) }

    private func item(_ name: String, in identifier: String = "item") -> XCUIElement {
        items(identifier).matching(NSPredicate(format: "label == %@", name)).firstMatch
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func waitForCount(_ count: Int, _ identifier: String) {
        let reached = expectation(for: NSPredicate(format: "count == %d", count), evaluatedWith: items(identifier))
        wait(for: [reached], timeout: 5)
    }

    /// Höchstens drei Buchstaben und ein Tipp. Das Feld bleibt offen.
    private func addByTap(_ letters: String, expecting name: String) {
        XCTAssertLessThanOrEqual(letters.count, 3)
        field.typeText(letters)
        let first = app.buttons["suggestion-first"]
        let isExpected = expectation(for: NSPredicate(format: "label == %@", name), evaluatedWith: first)
        wait(for: [isExpected], timeout: 5)
        first.tap()
        XCTAssertTrue(item(name).waitForExistence(timeout: 5), "\(name) fehlt")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "Tastatur geschlossen")
    }

    func testTenItemsSurviveRestart() {
        launch(reset: true)
        XCTAssertTrue(app.buttons["Einkauf"].waitForExistence(timeout: 10), "Beim ersten Start fehlt die Liste")
        field.tap()
        addByTap("tom", expecting: "Tomaten")
        addByTap("mil", expecting: "Milch")
        addByTap("ban", expecting: "Bananen")
        attachScreenshot("nach-drei-artikeln")

        // Eingabetaste übernimmt alles auf einmal und erhöht, was schon draufsteht.
        field.typeText("2 l Milch, 10 Eier, Butter, Gouda, 500 g Spaghetti, Kaffee\n")
        XCTAssertTrue(item("Kaffee").waitForExistence(timeout: 5))
        XCTAssertEqual(item("Milch").value as? String, "3 l")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "Tastatur geschlossen")

        // Unbekanntes geht immer.
        field.typeText("Zauberknete")
        XCTAssertTrue(app.buttons["suggestion-first"].waitForExistence(timeout: 5))
        attachScreenshot("unbekannt")
        app.buttons["suggestion-first"].tap()
        XCTAssertTrue(item("Zauberknete").waitForExistence(timeout: 5))
        field.typeText("Shampoo\n")
        XCTAssertTrue(item("Shampoo").waitForExistence(timeout: 5))
        waitForCount(10, "item")
        app.buttons["Schließen"].tap()

        app.buttons["Einkaufen"].tap()
        XCTAssertTrue(app.staticTexts["0 von 10"].waitForExistence(timeout: 5))
        XCTAssertEqual(item("Milch", in: "shopping-item").frame.height, item("Eier", in: "shopping-item").frame.height, accuracy: 1)
        for name in ["Milch", "Eier", "Butter"] { item(name, in: "shopping-item").tap() }
        XCTAssertTrue(app.staticTexts["3 von 10"].waitForExistence(timeout: 5))

        // Mitten im Einkauf beenden: Der Korb bleibt voll.
        app.terminate()
        launch(reset: false)
        XCTAssertTrue(app.staticTexts["3 von 10"].waitForExistence(timeout: 10))
        attachScreenshot("einkauf-nach-neustart")
        app.buttons["Einkauf beenden"].firstMatch.tap()
        XCTAssertTrue(item("Zauberknete").waitForExistence(timeout: 5))
        waitForCount(7, "item")
        XCTAssertFalse(item("Milch").exists)

        // Gekauftes ist mit einem Tipp wieder drauf.
        app.buttons["Zuletzt gekauft"].tap()
        item("Milch", in: "recent").tap()
        app.buttons["Schließen"].tap()
        XCTAssertTrue(item("Milch").waitForExistence(timeout: 5))
        waitForCount(8, "item")
    }

    func testTypoBecomesTheKnownArticle() {
        launch(reset: true)
        XCTAssertTrue(app.buttons["Einkauf"].waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Milch\n")
        XCTAssertTrue(item("Milch").waitForExistence(timeout: 5))
        field.typeText("Mlich\n")
        waitForValue("2 l", of: item("Milch"))
        waitForCount(1, "item")

        // Wer es wirklich so meint, bekommt es wie getippt.
        field.typeText("Tomatne")
        let own = app.buttons["suggestion-own"]
        XCTAssertTrue(own.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["suggestion-first"].label, "Tomaten")
        attachScreenshot("vertippt")
        own.tap()
        XCTAssertTrue(item("Tomatne").waitForExistence(timeout: 5))
        waitForCount(2, "item")
    }

    func testDeleteCanBeUndone() {
        launch(reset: true, sample: "gross")
        XCTAssertTrue(item("Milch").waitForExistence(timeout: 10))
        item("Milch").press(forDuration: 1)
        app.buttons["Löschen"].firstMatch.tap()
        waitForCount(5, "item")
        app.buttons["Rückgängig"].tap()
        waitForCount(6, "item")
    }

    private func text(containing part: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    private func waitForValue(_ value: String, of element: XCUIElement) {
        wait(for: [expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: element)], timeout: 5)
    }

    /// Zwischen Zahl und „€“ steht ein geschütztes Leerzeichen.
    func testPriceIsRememberedAndCanBeHidden() {
        launch(reset: true, sample: "gross")
        XCTAssertTrue(item("Milch").waitForExistence(timeout: 10))
        XCTAssertFalse(text(containing: "€").exists)

        // 2 l bei 1,19 € je Liter.
        item("Milch").tap()
        XCTAssertTrue(app.textFields["edit-price"].waitForExistence(timeout: 5))
        app.textFields["edit-price"].tap()
        app.textFields["edit-price"].typeText("1,19")
        XCTAssertTrue(text(containing: "2 Packungen, ca.\u{A0}2,38\u{A0}€").waitForExistence(timeout: 5))
        attachScreenshot("preis-eintragen")
        app.buttons["Fertig"].tap()
        waitForValue("2 l, etwa\u{A0}2,38\u{A0}€", of: item("Milch"))

        // 500 g Tomaten in Packungen zu 200 g sind drei.
        item("Tomaten").tap()
        XCTAssertTrue(app.textFields["edit-price"].waitForExistence(timeout: 5))
        app.textFields["edit-price"].tap()
        app.textFields["edit-price"].typeText("1")
        // Die vorgeschlagene Packung ist ausgewählt und wird ersetzt.
        app.textFields["edit-pack"].tap()
        app.textFields["edit-pack"].typeText("200")
        attachScreenshot("packung")
        app.buttons["Fertig"].tap()
        waitForValue("500 g, etwa\u{A0}3,00\u{A0}€", of: item("Tomaten"))
        XCTAssertTrue(text(containing: "etwa\u{A0}5,38\u{A0}€ für\u{A0}2\u{A0}von\u{A0}6").exists)

        app.terminate()
        launch(reset: false)
        XCTAssertTrue(text(containing: "etwa\u{A0}5,38\u{A0}€ für\u{A0}2\u{A0}von\u{A0}6").waitForExistence(timeout: 10))
        app.buttons["Einkaufen"].tap()
        XCTAssertTrue(text(containing: "noch etwa\u{A0}5,38\u{A0}€ für\u{A0}2\u{A0}von\u{A0}6").waitForExistence(timeout: 5))
        item("Milch", in: "shopping-item").tap()
        XCTAssertTrue(text(containing: "noch etwa\u{A0}3,00\u{A0}€ für\u{A0}1\u{A0}von\u{A0}5").waitForExistence(timeout: 5))
        item("Milch", in: "shopping-item").tap()
        app.buttons["Einkauf beenden"].firstMatch.tap()

        setPricesShown(false)
        XCTAssertTrue(item("Milch").waitForExistence(timeout: 5))
        waitForValue("2 l", of: item("Milch"))
        XCTAssertFalse(text(containing: "€").exists)
        item("Milch").tap()
        XCTAssertTrue(app.textFields["edit-amount"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields["edit-price"].exists)
        app.buttons["Fertig"].tap()

        // Die Daten bleiben, bis jemand sie löscht.
        setPricesShown(true)
        waitForValue("2 l, etwa\u{A0}2,38\u{A0}€", of: item("Milch"))
        openSettings()
        app.buttons["Alle Preise löschen"].tap()
        app.buttons["Löschen"].firstMatch.tap()
        closeSettings()
        waitForValue("2 l", of: item("Milch"))
    }

    private func openSettings() {
        app.buttons["Wocheneinkauf"].firstMatch.tap()
        app.buttons["Einstellungen"].tap()
        XCTAssertTrue(app.switches["Preise anzeigen"].waitForExistence(timeout: 5))
    }

    private func closeSettings() {
        let settings = app.navigationBars["Einstellungen"]
        settings.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        XCTAssertTrue(settings.waitForNonExistence(timeout: 5))
        app.buttons["Schließen"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Listen"].waitForNonExistence(timeout: 5))
    }

    private func setPricesShown(_ shown: Bool) {
        openSettings()
        let toggle = app.switches["Preise anzeigen"]
        toggle.switches.firstMatch.tap()
        waitForValue(shown ? "1" : "0", of: toggle)
        attachScreenshot("einstellungen-preise-\(shown ? "an" : "aus")")
        closeSettings()
    }

    func testCorrectedDepartmentIsRemembered() {
        launch(reset: true)
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Zauberknete\n")
        app.buttons["Schließen"].tap()
        item("Zauberknete").tap()
        app.buttons["edit-department"].tap()
        app.buttons["Süßes & Snacks"].tap()
        attachScreenshot("bearbeiten")
        app.buttons["Fertig"].tap()
        XCTAssertTrue(app.staticTexts["Süßes & Snacks"].waitForExistence(timeout: 5))
        item("Zauberknete").press(forDuration: 1)
        app.buttons["Löschen"].firstMatch.tap()
        waitForCount(0, "item")
        field.tap()
        field.typeText("zau")
        let first = app.buttons["suggestion-first"]
        let isCorrected = expectation(
            for: NSPredicate(format: "label == 'Zauberknete' AND value CONTAINS 'Süßes & Snacks'"), evaluatedWith: first)
        wait(for: [isCorrected], timeout: 5)
    }

    private func openDepartments() {
        app.buttons["Wocheneinkauf"].firstMatch.tap()
        XCTAssertTrue(app.buttons["„Wocheneinkauf“ verwalten"].waitForExistence(timeout: 10))
        app.buttons["„Wocheneinkauf“ verwalten"].tap()
        app.buttons["Abteilungen"].tap()
        XCTAssertTrue(app.staticTexts["Abteilungen"].waitForExistence(timeout: 5))
    }

    private func manage(_ department: String, _ action: String) {
        app.buttons["„\(department)“ verwalten"].tap()
        app.buttons[action].firstMatch.tap()
    }

    /// Umbenennen, zusammenlegen, löschen: Kein Artikel verschwindet.
    func testOwnDepartmentsCanBeManaged() {
        launch(reset: true, sample: "abteilungen")
        XCTAssertTrue(app.staticTexts["Garten"].waitForExistence(timeout: 10))
        waitForCount(7, "item")
        // Beim ersten Start läuft noch die Animation von iOS, sie schluckt den Tipp.
        sleep(2)
        // Bei großer Schrift steht sie weiter unten.
        let swipes = (0..<8).prefix { _ in
            if item("Blumenerde").isHittable { return false }
            app.swipeUp(velocity: .slow)
            return true
        }.count
        attachScreenshot("eigene-abteilung")
        for _ in 0..<swipes { app.swipeDown() }
        openDepartments()
        attachScreenshot("abteilungen-verwalten")

        manage("Garten", "Umbenennen")
        let name = app.alerts.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.typeText(" & Balkon")
        app.alerts.buttons["Sichern"].tap()
        XCTAssertTrue(app.staticTexts["Garten & Balkon"].waitForExistence(timeout: 5))

        manage("Schreibwaren", "Zusammenlegen mit")
        app.buttons["Haushalt"].firstMatch.tap()
        app.buttons["Zusammenlegen"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Schreibwaren"].waitForNonExistence(timeout: 5))
        for _ in 0..<2 { app.buttons["Schließen"].firstMatch.tap() }
        XCTAssertTrue(app.staticTexts["Haushalt"].waitForExistence(timeout: 5))
        waitForCount(7, "item")

        openDepartments()
        manage("Garten & Balkon", "Löschen")
        app.buttons["Löschen"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Garten & Balkon"].waitForNonExistence(timeout: 5))
        for _ in 0..<2 { app.buttons["Schließen"].firstMatch.tap() }
        XCTAssertTrue(app.staticTexts["Sonstiges"].waitForExistence(timeout: 5))
        waitForCount(7, "item")
    }

    /// Eigene und von Claude gewählte Abteilungen kommen getrennt von den Artikeln an. Eine Änderung nur am Artikel
    /// (auch der Abgleich bei der Rückkehr) darf nicht mit dem Stand vom Start neu sortieren.
    func testDepartmentsSurviveAnItemChange() {
        launch(reset: true, sample: "abteilungen")
        XCTAssertTrue(app.staticTexts["Garten"].waitForExistence(timeout: 10))
        sleep(2)
        item("Milch").press(forDuration: 1)
        app.buttons["Löschen"].firstMatch.tap()
        waitForCount(6, "item")
        sleep(1)
        XCTAssertTrue(app.staticTexts["Garten"].exists, "Eigene Abteilung verschwunden")
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        XCTAssertTrue(app.staticTexts["Garten"].waitForExistence(timeout: 5))
    }

    /// Die angetippte Reihe bleibt nach dem Zuklappen darüber an ihrer Stelle.
    func testTappedRowKeepsItsPlace() {
        launch(reset: true, sample: "dicht")
        XCTAssertTrue(app.buttons["Einkaufen"].waitForExistence(timeout: 10))
        app.buttons["Einkaufen"].tap()
        XCTAssertTrue(app.staticTexts["0 von 25"].waitForExistence(timeout: 5))
        app.swipeUp(velocity: .slow)
        sleep(1)
        let before = item("Butter", in: "shopping-item").frame.minY
        item("Butter", in: "shopping-item").tap()
        sleep(2)
        attachScreenshot("anker")
        XCTAssertEqual(item("Butter", in: "shopping-item").frame.minY, before, accuracy: 3)

        // Klappt eine Abteilung zu, steht ihr Streifen dort, wo der Finger war.
        for name in ["Hähnchenkeulen", "Salami"] where item(name, in: "shopping-item").isHittable {
            item(name, in: "shopping-item").tap()
        }
        sleep(2)
        XCTAssertTrue(app.buttons["Fleisch & Fisch, fertig"].exists)
        attachScreenshot("zugeklappt")
    }

    /// Beim ersten Start wählt man „Schlicht“, danach läuft ein ganzer Einkauf darin.
    func testPlainLookFromTheFirstLaunch() {
        launch(reset: true, sample: "dicht", look: "ask")
        XCTAssertTrue(app.buttons["look-plain"].waitForExistence(timeout: 10), "Die Frage nach der Ansicht fehlt")
        attachScreenshot("schlicht-frage")
        app.buttons["look-plain"].tap()
        XCTAssertTrue(app.buttons["look-plain"].isSelected)
        app.buttons["Los geht’s"].tap()
        XCTAssertTrue(app.buttons["Einkaufen"].waitForExistence(timeout: 5))
        sleep(1)
        attachScreenshot("schlicht-liste")
        // Eine Zeile je Artikel: gleiche Höhe, untereinander.
        let (first, second) = (item("Tomaten").frame, item("Bananen").frame)
        XCTAssertEqual(first.minX, second.minX, accuracy: 1)
        XCTAssertEqual(first.height, second.height, accuracy: 1)

        field.tap()
        field.typeText("mil")
        XCTAssertTrue(app.buttons["suggestion-first"].waitForExistence(timeout: 5))
        attachScreenshot("schlicht-eingabe")
        app.buttons["suggestion-first"].tap()
        app.buttons["Schließen"].tap()

        app.buttons["Einkaufen"].tap()
        XCTAssertTrue(app.staticTexts["0 von 25"].waitForExistence(timeout: 5))
        for name in ["Tomaten", "Äpfel"] { item(name, in: "shopping-item").tap() }
        XCTAssertTrue(app.staticTexts["2 von 25"].waitForExistence(timeout: 5))
        sleep(2)
        attachScreenshot("schlicht-einkaufen")
        app.buttons["Einkauf beenden"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Zuletzt gekauft"].waitForExistence(timeout: 5))
        app.buttons["Zuletzt gekauft"].tap()
        sleep(1)
        attachScreenshot("schlicht-zuletzt")
        app.buttons["Schließen"].tap()
        item("Bananen").tap()
        sleep(1)
        attachScreenshot("schlicht-bearbeiten")
        app.swipeDown(velocity: .fast)

        // In den Einstellungen geht es zurück zu „Bunt“.
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Wocheneinkauf'")).firstMatch.tap()
        app.buttons["Einstellungen"].firstMatch.tap()
        XCTAssertTrue(app.buttons["look-colorful"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["look-plain"].isSelected)
        sleep(1)
        attachScreenshot("schlicht-einstellungen")
        app.buttons["look-colorful"].tap()
        XCTAssertTrue(app.buttons["look-colorful"].isSelected)
    }

    func testTypingPerformance() {
        launch(reset: true, sample: "dicht")
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        let metrics = ["Tippen", "Suche"].map {
            XCTOSSignpostMetric(subsystem: "dev.rubeen.marktstand", category: "Eingabe", name: $0)
        }
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: metrics, options: options) {
            field.typeText("vollkornbrot")
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12))
        }
    }
}
