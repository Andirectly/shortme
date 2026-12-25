import XCTest

/// Ganzer Weg durch die App mit echtem Video. `SHORTME_DEMO`/`SHORTME_WORDS` setzt scripts/test.sh.
final class FlowTests: XCTestCase {
    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name; a.lifetime = .keepAlways
        add(a)
    }

    @MainActor
    func testImportEditExport() throws {
        continueAfterFailure = false
        let env = ProcessInfo.processInfo.environment
        guard let demo = env["SHORTME_DEMO"] else { throw XCTSkip("kein Demo-Video") }
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(\(env["SHORTME_LANG"] ?? "de"))", "-AppleLocale", env["SHORTME_LANG"] == "en" ? "en_US" : "de_DE"]
        app.launchEnvironment = ["SHORTME_IMPORT": demo, "SHORTME_WORDS": env["SHORTME_WORDS"] ?? "", "SHORTME_TITLE": "Podcast Folge 12"]
        app.launch()

        let card = app.buttons["project-card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 60))
        sleep(4) // Transkript und Vorschläge des Testimports
        shot("01-projekte")
        card.tap()
        let row = app.buttons["clip-row"].firstMatch
        if !row.waitForExistence(timeout: 10) { app.buttons["manual-clip"].tap() } else { shot("02-projekt"); row.tap() }

        let time = app.staticTexts["time"], duration = app.staticTexts["duration"]
        XCTAssertTrue(duration.waitForExistence(timeout: 20))
        sleep(12) // Gesichtssuche
        shot("03-editor-schnitt")
        app.buttons["play"].tap()
        sleep(3)
        app.buttons["play"].tap()
        XCTAssertNotEqual(time.label, "0:00,0", "Wiedergabe läuft")

        let before = duration.label
        app.buttons["split"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["segment-1"].waitForExistence(timeout: 5))
        app.descendants(matching: .any)["segment-1"].firstMatch.tap()
        shot("04-geteilt")
        app.buttons["delete"].tap()
        XCTAssertNotEqual(duration.label, before)
        app.buttons["undo"].tap()
        XCTAssertEqual(duration.label, before)

        app.buttons["tool-text"].tap(); sleep(1); shot("05-text")
        app.buttons["tool-style"].tap()
        app.buttons["preset-social"].tap(); sleep(1); shot("06-stil")
        app.buttons["tool-frame"].tap(); sleep(1); shot("07-bild")
        app.buttons["aspect-1:1"].tap(); sleep(2); shot("08-quadrat")
        app.buttons["undo"].tap()
        app.buttons["tool-audio"].tap(); sleep(1); shot("09-ton")

        // Für den Export kürzen: zweites Stück löschen
        app.buttons["tool-cut"].tap()
        app.descendants(matching: .any)["segment-1"].firstMatch.tap()
        app.buttons["delete"].tap()
        app.buttons["export"].tap()
        XCTAssertTrue(app.buttons["start-export"].waitForExistence(timeout: 5)); shot("10-export")
        app.buttons["start-export"].tap()
        sleep(3); shot("11-export-laeuft")
        XCTAssertTrue(app.descendants(matching: .any)["share"].waitForExistence(timeout: 240), "Export fertig")
        shot("12-export-fertig")

        // Neustart: Bearbeitung ist noch da
        app.terminate()
        app.launchEnvironment = [:]
        app.launch()
        XCTAssertTrue(app.buttons["project-card"].firstMatch.waitForExistence(timeout: 20))
    }

    @MainActor
    func testDarkEnglish() throws {
        XCUIDevice.shared.appearance = .dark
        defer { XCUIDevice.shared.appearance = .light }
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment = ["SHORTME_IMPORT": ProcessInfo.processInfo.environment["SHORTME_DEMO"] ?? "", "SHORTME_WORDS": ProcessInfo.processInfo.environment["SHORTME_WORDS"] ?? "", "SHORTME_TITLE": "Podcast"]
        app.launch()
        XCTAssertTrue(app.buttons["project-card"].firstMatch.waitForExistence(timeout: 60)); sleep(4)
        shot("20-dunkel-projekte")
        app.buttons["Settings"].tap(); sleep(2); shot("21-dunkel-einstellungen")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["project-card"].firstMatch.tap(); sleep(1); shot("22-dunkel-projekt")
        app.buttons["manual-clip"].tap(); sleep(6)
        app.buttons["tool-style"].tap(); sleep(1); shot("23-dunkel-stil")
    }
}
