import XCTest

/// Breites Layout auf dem iPad: Marktstand, Inspector, Fenstergrößen, Tastatur und Ziehen.
@MainActor
final class WideTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Nur auf dem iPad")
        continueAfterFailure = false
    }

    private func launch(_ sample: String?, landscape: Bool = true, look: String? = nil) {
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        app.launchArguments = ["-testStore", "wide", "-resetStore", "YES", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        if let sample { app.launchArguments += ["-sample", sample] }
        if let look { app.launchArguments += ["-look", look] }
        app.launch()
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        // Das System merkt sich die Fenstergröße eines abgebrochenen Laufs.
        if app.buttons["Einkaufen"].exists, field.frame.width < 180 {
            resize(from: app.buttons["Einkaufen"].frame.maxX + 8, to: screenSize.width - 4)
        }
    }

    private var field: XCUIElement { app.textFields["Was brauchen wir?"] }

    private func item(_ name: String, in identifier: String = "item") -> XCUIElement {
        app.buttons.matching(identifier: identifier).matching(NSPredicate(format: "label == %@", name)).firstMatch
    }

    private func wait(_ format: String, _ value: Any, for element: XCUIElement, timeout: TimeInterval = 5) {
        let matches = expectation(for: NSPredicate(format: format, argumentArray: [value]), evaluatedWith: element)
        wait(for: [matches], timeout: timeout)
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testAddCheckAndUndo() {
        launch(nil)
        field.tap()
        // Auf einem frisch angelegten Simulator geht der allererste Tipp verloren, auch bei ruhigem Bildschirm.
        if !app.buttons["Schließen"].waitForExistence(timeout: 3) { field.tap() }
        field.typeText("mil")
        wait("label == %@", "Milch", for: app.buttons["suggestion-first"])
        app.buttons["suggestion-first"].tap()
        XCTAssertTrue(item("Milch").waitForExistence(timeout: 5))
        // Das Feld bleibt offen, die Eingabetaste übernimmt mehrere auf einmal.
        field.typeText("500 g Spaghetti, 6 Bananen\n")
        XCTAssertTrue(item("Bananen").waitForExistence(timeout: 5))
        app.buttons["Schließen"].tap()

        item("Milch").tap()
        app.buttons["Von der Liste nehmen"].firstMatch.tap()
        XCTAssertTrue(item("Milch").waitForNonExistence(timeout: 5))
        app.buttons["Rückgängig"].tap()
        XCTAssertTrue(item("Milch").waitForExistence(timeout: 5))
    }

    func testInspectorSavesWhileOpen() {
        launch("gross")
        item("Milch").tap()
        XCTAssertTrue(app.textFields["edit-amount"].waitForExistence(timeout: 5))
        XCTAssertTrue(field.isHittable, "Der Inspector verdeckt die Eingabe")
        app.buttons["Mehr"].tap()
        app.buttons["Mehr"].tap()
        // Schritt bei Litern: ein halber
        wait("value == %@", "3 l", for: item("Milch"))

        // Anderer Artikel: Der Inspector bleibt und wechselt.
        item("Eier").tap()
        wait("value == %@", "Eier", for: app.descendants(matching: .any)["edit-name"])
        app.buttons["Fertig"].tap()
        XCTAssertTrue(app.textFields["edit-amount"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(item("Milch").value as? String, "3 l")
    }

    /// Eine offene Eingabe darf einen eben gelöschten Artikel nicht zurückholen.
    func testDeletingTheInspectedItemSticks() {
        launch("gross")
        item("Milch").tap()
        XCTAssertTrue(app.textFields["edit-amount"].waitForExistence(timeout: 5))
        app.descendants(matching: .any)["edit-name"].firstMatch.tap()
        app.descendants(matching: .any)["edit-name"].firstMatch.typeText("shake")
        item("Milch").press(forDuration: 1)
        app.buttons["Löschen"].firstMatch.tap()
        XCTAssertTrue(app.textFields["edit-amount"].waitForNonExistence(timeout: 5))
        sleep(2)
        XCTAssertFalse(item("Milch").exists)
        XCTAssertFalse(item("Milchshake").exists)
    }

    func testMovingToAnotherDepartmentCanBeUndone() {
        launch("gross")
        item("Milch").press(forDuration: 1)
        app.buttons["Abteilung"].firstMatch.tap()
        app.buttons["Getränke"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Getränke"].waitForExistence(timeout: 5))
        app.buttons["Rückgängig"].tap()
        field.tap()
        field.typeText("mil")
        wait("value CONTAINS %@", "Kühlregal", for: app.buttons["suggestion-first"])
    }

    func testDraggingToAnotherStandCorrectsTheDepartment() {
        launch("gross")
        let target = app.staticTexts["Drogerie"].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        item("Bananen").press(forDuration: 1, thenDragTo: target, withVelocity: .slow, thenHoldForDuration: 0.6)
        attachScreenshot("nach-dem-ziehen")
        field.tap()
        field.typeText("ban")
        wait("value CONTAINS %@", "Drogerie", for: app.buttons["suggestion-first"])
    }

    func testKeyboardShortcuts() {
        launch("gross")
        // Die erste Taste nach dem Start kommt im Simulator oft nicht an.
        for _ in 0..<3 where !app.buttons["Schließen"].exists {
            app.typeKey("n", modifierFlags: .command)
            _ = app.buttons["Schließen"].waitForExistence(timeout: 2)
        }
        app.typeText("Butter\n")
        XCTAssertTrue(item("Butter").waitForExistence(timeout: 5))
        app.typeKey(".", modifierFlags: .command)
        XCTAssertTrue(app.buttons["Einkaufen"].waitForExistence(timeout: 5), "⌘. schließt die Eingabe nicht")

        app.typeKey(.downArrow, modifierFlags: [.command, .option])
        XCTAssertTrue(app.textFields["edit-amount"].waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(item("Tomaten").frame.minX, 0, "Der Inspector schiebt den Marktstand aus dem Fenster")
        app.typeKey("k", modifierFlags: .command)
        XCTAssertTrue(item("Tomaten").waitForNonExistence(timeout: 5), "⌘K hakt nicht ab")
        app.buttons["Fertig"].tap()
        app.typeKey("f", modifierFlags: .command)
        XCTAssertTrue(app.buttons["Schließen"].waitForExistence(timeout: 5), "⌘F öffnet die Eingabe nicht")
        app.typeKey(".", modifierFlags: .command)
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(item("Tomaten").waitForExistence(timeout: 5), "⌘Z holt nichts zurück")

        app.typeKey(.upArrow, modifierFlags: [.command, .option])
        XCTAssertTrue(app.textFields["edit-amount"].waitForExistence(timeout: 5))
        app.typeKey("k", modifierFlags: [.command, .shift])
        XCTAssertTrue(item("Zahnpasta").waitForNonExistence(timeout: 5), "⇧⌘K löscht nicht")

        app.typeKey("e", modifierFlags: [.command, .shift])
        XCTAssertTrue(app.buttons["Einkauf beenden"].waitForExistence(timeout: 5))
        app.typeKey("e", modifierFlags: [.command, .shift])
        XCTAssertTrue(field.waitForExistence(timeout: 5))
    }

    func testPlainLook() {
        launch("dicht", look: "plain")
        XCTAssertTrue(item("Tomaten").waitForExistence(timeout: 10))
        attachScreenshot("schlicht-ipad")
        app.buttons["Einkaufen"].tap()
        item("Tomaten", in: "shopping-item").tap()
        XCTAssertTrue(app.staticTexts["1 von 25"].waitForExistence(timeout: 5))
        attachScreenshot("schlicht-ipad-einkaufen")
    }

    /// Das zweite Fenster zeigt eine andere Liste, das erste behält seine.
    func testSecondWindowShowsAnotherList() {
        launch("listen")
        let other = app.descendants(matching: .any).matching(identifier: "sidebar-list")
            .matching(NSPredicate(format: "label == %@", "Baumarkt")).firstMatch
        XCTAssertTrue(other.waitForExistence(timeout: 5))
        other.press(forDuration: 1)
        app.buttons["In neuem Fenster öffnen"].firstMatch.tap()
        sleep(3)
        attachScreenshot("zweites-fenster")
        XCTAssertGreaterThan(app.windows.count, 1)
        XCTAssertTrue(app.staticTexts["Baumarkt"].firstMatch.exists)
        // ⌘1 gilt nur für das vordere Fenster.
        app.typeKey("1", modifierFlags: .command)
        XCTAssertTrue(item("Tomaten").waitForExistence(timeout: 5), "⌘1 wechselt die Liste im falschen Fenster")
        app.typeKey("2", modifierFlags: .command)
        XCTAssertTrue(item("Glühbirnen").waitForExistence(timeout: 5))
        // Das System stellt Fenster wieder her. Im Hintergrund hielte dieses jeden folgenden Test minutenlang auf.
        app.typeKey("w", modifierFlags: .command)
        sleep(2)
        attachScreenshot("geschlossen")
        XCTAssertEqual(app.staticTexts["Tomaten"].exists || item("Tomaten").exists, true, "Das erste Fenster hat seine Liste verloren")
    }

    func testShoppingInBothOrientations() {
        launch("dicht")
        app.buttons["Einkaufen"].tap()
        let milk = item("Milch", in: "shopping-item")
        XCTAssertTrue(milk.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["0 von 25"].exists)
        sleep(1)
        let place = milk.frame
        XCTAssertEqual(place.size.height, item("Eier", in: "shopping-item").frame.height, accuracy: 1)
        item("Butter", in: "shopping-item").tap()
        XCTAssertTrue(app.staticTexts["1 von 25"].waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertEqual(milk.frame.minY, place.minY, accuracy: 3, "Artikel wandern beim Abhaken")
        milk.tap()

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.staticTexts["2 von 25"].waitForExistence(timeout: 5))
        item("Eier", in: "shopping-item").tap()
        XCTAssertTrue(app.staticTexts["3 von 25"].waitForExistence(timeout: 5))
        app.buttons["Einkauf beenden"].firstMatch.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertFalse(item("Butter").exists)
    }

    /// Bis zur iPhone-Ansicht und zurück, ohne die Eingabe zu verlieren. Zieht am Griff in der Fensterecke.
    func testResizingKeepsTheEntry() throws {
        launch("dicht")
        field.tap()
        field.typeText("tom")
        XCTAssertTrue(app.buttons["suggestion-first"].waitForExistence(timeout: 5))
        // Die Tastatur läge über dem Griff.
        app.keyboards.buttons.element(boundBy: app.keyboards.buttons.count - 1).tap()
        sleep(1)
        attachScreenshot("vorher")
        resize(from: screenSize.width - 8, to: 420)
        attachScreenshot("schmal")
        try XCTSkipIf(field.frame.width > 400, "Der Simulator verkleinert das Fenster nicht")
        XCTAssertEqual(field.value as? String, "tom")
        XCTAssertTrue(app.buttons["suggestion-first"].exists)
        let close = app.buttons["Schließen"].firstMatch.frame
        resize(from: close.maxX + 8, to: screenSize.width - 4)
        attachScreenshot("wieder-breit")
        XCTAssertEqual(field.value as? String, "tom")
    }
}

extension XCTestCase {
    @MainActor var screenSize: CGSize { XCUIScreen.main.screenshot().image.size }

    /// Zieht am Griff in der unteren Ecke des Fensters.
    @MainActor func resize(from start: CGFloat, to end: CGFloat) {
        let screen = XCUIApplication(bundleIdentifier: "com.apple.springboard").coordinate(withNormalizedOffset: .zero)
        let y = screenSize.height - (start > screenSize.width - 40 ? 8 : 26)
        screen.withOffset(CGVector(dx: start, dy: y))
            .press(forDuration: 0.3, thenDragTo: screen.withOffset(CGVector(dx: end, dy: screenSize.height - 4)), withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(2)
    }
}
