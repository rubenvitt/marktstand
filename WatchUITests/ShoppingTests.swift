import XCTest

/// Einkaufen auf der Uhr. Läuft auf einer eigenen Datenbank, nie auf der des Nutzers.
@MainActor
final class ShoppingTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws { continueAfterFailure = false }

    private func launch(reset: Bool = true, _ arguments: String...) {
        app.launchArguments = ["-testStore", "uitest", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"] + arguments
        if reset { app.launchArguments += ["-resetStore", "YES"] }
        app.launch()
    }

    private var current: XCUIElement { app.buttons["current"].firstMatch }

    private func waitForCurrent(_ name: String) {
        wait(for: [expectation(for: NSPredicate(format: "label == %@", name), evaluatedWith: current)], timeout: 15)
    }

    private func waitForProgress(_ text: String) {
        XCTAssertTrue(app.staticTexts[text].waitForExistence(timeout: 10), "\(text) fehlt")
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testCheckUndoAndRestart() {
        launch("-sample", "gross")
        waitForCurrent("Tomaten")
        waitForProgress("0 von 6")
        current.tap()
        waitForProgress("1 von 6")
        attachScreenshot("abgehakt")
        app.buttons["undo"].firstMatch.tap()
        waitForProgress("0 von 6")
        waitForCurrent("Tomaten")

        // Der nächste Artikel rückt an dieselbe Stelle: Man hakt mit dem Daumen am selben Fleck weiter ab.
        for name in ["Tomaten", "Bananen", "Vollkornbrot"] {
            waitForCurrent(name)
            XCTAssertTrue(current.isHittable)
            current.tap()
        }
        waitForCurrent("Milch")
        waitForProgress("3 von 6")
        sleep(1)
        XCTAssertTrue(current.isHittable)
        attachScreenshot("naechster")

        app.terminate()
        launch(reset: false)
        waitForProgress("3 von 6")
        waitForCurrent("Milch")
        for _ in 0..<4 where !app.buttons["in-cart"].firstMatch.isHittable { app.swipeUp() }
        attachScreenshot("im-korb")
        app.buttons["in-cart"].firstMatch.tap()
        waitForProgress("2 von 6")
    }

    /// Digital Crown und größte Schrift der Uhr: Reihen bleiben ganze Ziele und Namen vollständig.
    func testCrownScrollsAtAnyTextSize() {
        for (name, size) in [("normal", "UICTContentSizeCategoryL"), ("gross", "UICTContentSizeCategoryAccessibilityL")] {
            launch("-sample", "dicht", "-UIPreferredContentSizeCategoryName", size)
            waitForCurrent("Tomaten")
            let row = app.buttons.matching(NSPredicate(format: "identifier == 'item' AND label == 'Vollkornbrot'")).firstMatch
            for _ in 0..<12 where !row.isHittable { XCUIDevice.shared.rotateDigitalCrown(delta: 0.4) }
            XCTAssertTrue(row.isHittable)
            XCTAssertGreaterThanOrEqual(row.frame.height, 60)
            attachScreenshot("reihen-\(name)")
            row.tap()
            waitForProgress("1 von 25")
            // Weiter geht es in derselben Abteilung.
            waitForCurrent("Brötchen")
            sleep(1)
            XCTAssertTrue(current.isHittable)
            attachScreenshot("weiter-\(name)")
        }
    }

    func testFinishing() {
        launch("-sample", "gross")
        for name in ["Tomaten", "Bananen", "Vollkornbrot", "Milch", "Eier", "Zahnpasta"] {
            waitForCurrent(name)
            current.tap()
        }
        XCTAssertTrue(app.staticTexts["Alles im Korb"].waitForExistence(timeout: 5))
        waitForProgress("6 von 6")
        sleep(1)
        attachScreenshot("fertig")
    }

    /// Tastatur statt Diktat, die Zerlegung ist dieselbe.
    func testAddByTyping() {
        launch("-sample", "gross")
        waitForProgress("0 von 6")
        app.buttons["Hinzufügen"].firstMatch.tap()
        sleep(3)
        attachScreenshot("eingabe")
        app.typeText("Käse, 2 Gurken")
        // „Fertig“ gehört zur Eingabe des Systems, nicht zur App.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.84, dy: 0.1)).tap()
        waitForProgress("0 von 8")
        attachScreenshot("hinzugefuegt")
    }

    func testSwitchList() {
        launch("-sample", "listen")
        waitForCurrent("Tomaten")
        attachScreenshot("zwei-listen")
        app.buttons["lists"].firstMatch.tap()
        let other = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Baumarkt'")).firstMatch
        XCTAssertTrue(other.waitForExistence(timeout: 5))
        sleep(1)
        attachScreenshot("listen")
        other.tap()
        waitForProgress("0 von 2")
    }

    func testOwnDepartmentHasItsBand() {
        launch("-sample", "abteilungen")
        waitForCurrent("Tomaten")
        let row = app.buttons.matching(NSPredicate(format: "identifier == 'item' AND label BEGINSWITH 'Tulpen'")).firstMatch
        for _ in 0..<16 where !row.isHittable { XCUIDevice.shared.rotateDigitalCrown(delta: 0.4) }
        XCTAssertTrue(row.isHittable)
        XCTAssertTrue(app.staticTexts["Garten"].exists)
        attachScreenshot("eigene-abteilung")
    }

    /// Solange iCloud nicht geantwortet hat, lässt sich keine Liste anlegen.
    func testFirstLaunchWaitsForCloud() {
        launch("-waiting", "YES")
        XCTAssertTrue(app.staticTexts["Deine Listen kommen aus iCloud."].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["Liste anlegen"].exists)
        attachScreenshot("warten")

        launch()
        XCTAssertTrue(app.buttons["Liste anlegen"].waitForExistence(timeout: 15))
        attachScreenshot("anbieten")
        app.buttons["Liste anlegen"].tap()
        waitForProgress("0 von 0")
        attachScreenshot("leer")
    }
}
