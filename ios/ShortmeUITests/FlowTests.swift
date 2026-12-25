import XCTest

/// Ganzer Weg durch die App mit echtem Video. `SHORTME_DEMO`/`SHORTME_WORDS` setzt scripts/test.sh.
final class FlowTests: XCTestCase {
    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name; a.lifetime = .keepAlways
        add(a)
    }

    /// Anteil heller Bildpunkte in der Bildschirmmitte; 0 = schwarze Vorschau.
    private func litPixels() -> Double {
        let n = 40, i = XCUIScreen.main.screenshot().image.cgImage!
        let mid = i.cropping(to: CGRect(x: i.width / 4, y: i.height / 4, width: i.width / 2, height: i.height / 3))!
        var px = [UInt8](repeating: 0, count: n * n)
        px.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!.draw(mid, in: CGRect(x: 0, y: 0, width: n, height: n)) }
        return Double(px.filter { $0 > 40 }.count) / Double(n * n)
    }

    @MainActor
    func testImportEditExport() throws {
        executionTimeAllowance = 600 // auf den Test-Macs rund 3 Minuten, Standard sind 2
        continueAfterFailure = false
        let env = ProcessInfo.processInfo.environment
        guard let demo = env["SHORTME_DEMO"] else { throw XCTSkip("kein Demo-Video") }
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(\(env["SHORTME_LANG"] ?? "de"))", "-AppleLocale", env["SHORTME_LANG"] == "en" ? "en_US" : "de_DE"]
        app.launchEnvironment = ["SHORTME_IMPORT": demo, "SHORTME_WORDS": env["SHORTME_WORDS"] ?? "", "SHORTME_TITLE": "Podcast Folge 12"]
        app.launch()

        let go = app.buttons["continue"]
        XCTAssertTrue(go.waitForExistence(timeout: 60))
        sleep(4) // Transkript und Vorschläge des Testimports
        shot("01-start")
        go.tap()
        XCTAssertTrue(app.buttons["project-menu"].waitForExistence(timeout: 10)); sleep(2)
        shot("02-projekt")
        let card = app.buttons["clip-card"].firstMatch
        if env["SHORTME_WORDS"].map({ !$0.isEmpty }) == true { XCTAssertTrue(card.waitForExistence(timeout: 60), "Clipvorschlag da") }
        if card.exists {
            app.buttons["review"].tap(); sleep(8); shot("03-review")
            XCTAssertGreaterThan(litPixels(), 0.1, "Review zeigt ein Bild")
            app.buttons["approve"].tap()
            XCTAssertTrue(app.buttons["review-done"].waitForExistence(timeout: 10)); shot("04-review-fertig")
            app.buttons["review-done"].tap(); sleep(1); shot("05-freigegeben")
            card.tap()
        } else { app.buttons["manual-clip"].tap() }

        let time = app.staticTexts["time"], duration = app.staticTexts["duration"]
        XCTAssertTrue(duration.waitForExistence(timeout: 20))
        sleep(6)
        app.buttons["play"].tap(); sleep(6); app.buttons["play"].tap()
        XCTAssertNotEqual(time.label, "00:00", "Wiedergabe läuft")
        shot("06-editor")

        let before = duration.label
        app.buttons["tool-cut"].tap()
        app.buttons["split"].tap()
        let second = app.descendants(matching: .any)["segment-1"].firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        second.tap(); sleep(1); shot("07-schnitt")
        app.buttons["delete"].tap()
        XCTAssertNotEqual(duration.label, before)
        app.buttons["undo"].tap()
        XCTAssertEqual(duration.label, before)

        app.buttons["tool-text"].tap(); sleep(1); shot("08-text")
        app.buttons["tool-style"].tap()
        app.buttons["preset-social"].tap(); sleep(1); shot("09-stil")
        app.buttons["tool-frame"].tap(); sleep(1); shot("10-format")
        app.buttons["aspect-1:1"].tap(); sleep(2); shot("11-quadrat")
        app.buttons["undo"].tap()
        // Für den Export kürzen: zweites Stück löschen
        app.buttons["tool-cut"].tap()
        second.tap()
        app.buttons["delete"].tap()
        XCTAssertNotEqual(duration.label, before, "zweites Stück gelöscht")
        app.buttons["audio"].tap(); sleep(1); shot("12-ton")
        app.swipeDown(velocity: .fast); sleep(1)

        app.buttons["export"].tap()
        XCTAssertTrue(app.buttons["start-export"].waitForExistence(timeout: 5)); shot("13-export")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH '1080×1920'")).firstMatch.exists, "Rückgängig stellt 9:16 wieder her")
        app.buttons["start-export"].tap()
        let share = app.descendants(matching: .any)["share"].firstMatch, began = Date.now
        while !share.waitForExistence(timeout: 15), Date.now.timeIntervalSince(began) < 300 {
            print("EXPORT \(Int(Date.now.timeIntervalSince(began))) s:", app.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " | "))
        }
        print("EXPORT fertig nach \(Int(Date.now.timeIntervalSince(began))) s: \(share.exists)")
        XCTAssertTrue(share.exists, "Export fertig")
        shot("14-export-fertig")

        // Neustart: Projekt ist noch da
        app.terminate()
        app.launchEnvironment = [:]
        app.launch()
        XCTAssertTrue(app.buttons["continue"].waitForExistence(timeout: 20))
    }

    /// Übrige Reiter, auf Englisch, dazu die ehrliche Antwort auf einen YouTube-Link.
    @MainActor
    func testTabsInEnglish() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let link = app.textFields["link"]
        XCTAssertTrue(link.waitForExistence(timeout: 30))
        link.tap(); link.typeText("https://youtu.be/abc\n"); sleep(1); shot("20-link")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'YouTube'")).firstMatch.exists)
        app.tabBars.buttons["Projects"].tap(); sleep(1); shot("21-projekte")
        app.tabBars.buttons["Templates"].tap(); sleep(1)
        app.buttons["template-kinetic"].tap(); shot("22-vorlagen")
        app.tabBars.buttons["More"].tap(); sleep(2); shot("23-mehr")
    }
}
