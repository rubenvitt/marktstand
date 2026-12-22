import XCTest

/// Bildschirmfotos fürs Design-System. Läuft nur mit `TEST_RUNNER_SHOTS=<Vorsatz>`.
@MainActor
final class WideScreenshots: XCTestCase {
    private let app = XCUIApplication()

    private func shoot(_ name: String, _ arguments: [String], landscape: Bool = true, then action: () -> Void = {}) {
        if let only = ProcessInfo.processInfo.environment["ONLY"], !only.split(separator: ",").contains(Substring(name)) { return }
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        app.launchArguments = ["-testStore", "shots", "-resetStore", "YES", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"] + arguments
        app.launch()
        XCTAssertTrue(app.textFields["Was fehlt?"].waitForExistence(timeout: 15))
        action()
        sleep(2)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        app.terminate()
    }

    private func tap(_ name: String, _ identifier: String = "item") {
        app.buttons.matching(identifier: identifier).matching(NSPredicate(format: "label == %@", name)).firstMatch.tap()
    }

    func testScreenshots() throws {
        guard ProcessInfo.processInfo.environment["SHOTS"] != nil else { throw XCTSkip("Nur auf Wunsch") }
        let isDark = ProcessInfo.processInfo.environment["SHOTS"] == "dunkel"
        shoot("liste-dicht-quer", ["-sample", "dicht"])
        if !isDark {
            shoot("liste-gross-quer", ["-sample", "gross"])
            shoot("liste-dicht-hoch", ["-sample", "dicht"], landscape: false)
            shoot("leer", ["-sample", "leer"])
        }
        shoot("inspector", ["-sample", "dicht", "-samplePrices", "YES"]) { tap("Milch") }
        shoot("seitenleiste", ["-sample", "listen"]) { showSidebar() }
        shoot("eingabe", ["-sample", "dicht"]) {
            app.textFields["Was fehlt?"].tap()
            app.textFields["Was fehlt?"].typeText("eie")
        }
        shoot("zuletzt-gekauft", ["-sample", "gross"]) { app.buttons["Zuletzt gekauft"].tap() }
        for landscape in isDark ? [true] : [true, false] {
            shoot("einkaufen-\(landscape ? "quer" : "hoch")", ["-sample", "dicht"], landscape: landscape) {
                app.buttons["Einkaufen"].tap()
                for name in ["Tomaten", "Bananen", "Äpfel", "Möhren", "Gurke", "Butter"] { tap(name, "shopping-item") }
                sleep(2)
            }
        }
    }

    func testLargeType() throws {
        guard ProcessInfo.processInfo.environment["SHOTS"] != nil else { throw XCTSkip("Nur auf Wunsch") }
        let large = ["-sample", "dicht", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        shoot("schrift-liste", large)
        shoot("schrift-hoch", large, landscape: false)
        shoot("schrift-eingabe", large) {
            app.textFields["Was fehlt?"].tap()
            app.textFields["Was fehlt?"].typeText("eie")
        }
        shoot("schrift-inspector", large) { tap("Tomaten") }
        shoot("schrift-einkaufen", large) { app.buttons["Einkaufen"].tap() }
    }

    func testWindowSizes() throws {
        guard ProcessInfo.processInfo.environment["SHOTS"] != nil else { throw XCTSkip("Nur auf Wunsch") }
        for (name, width) in [("fenster-halb", 0.85), ("fenster-schmal", 0.3)] {
            if let only = ProcessInfo.processInfo.environment["ONLY"], !only.contains(name) { continue }
            shoot(name, ["-sample", "dicht"]) { resize(from: screenSize.width - 8, to: screenSize.width * width) }
            // Das System merkt sich die Größe.
            app.launch()
            let edge = app.buttons["Einkaufen"]
            XCTAssertTrue(edge.waitForExistence(timeout: 15))
            resize(from: name == "fenster-schmal" ? edge.frame.maxX + 8 : screenSize.width * (0.5 + (width - 0.5)) - 8, to: screenSize.width - 4)
        }
    }

    private func showSidebar() {
        if !app.buttons["sidebar-list"].firstMatch.exists, !app.otherElements["sidebar-list"].firstMatch.exists {
            app.navigationBars.buttons.firstMatch.tap()
        }
    }
}
