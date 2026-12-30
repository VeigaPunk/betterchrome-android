import XCTest

/// Uses the app as a person would, on pages that the test's own server hands out.
final class BetterChromeUITests: XCTestCase {
    private let app = XCUIApplication()
    private let site = "localhost:8765"

    override func setUp() {
        continueAfterFailure = false
        addTeardownBlock { @MainActor [self] in if testRun?.hasSucceeded == false { shot("FAIL-" + name.filter(\.isLetter)) } }
    }

    private func launch(fresh: Bool = true) {
        app.launchArguments = fresh ? ["-fresh"] : []
        app.launch()
    }

    private func some(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text)).firstMatch
    }

    @discardableResult
    private func see(_ text: String, _ timeout: TimeInterval = 40, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let e = some(text)
        XCTAssertTrue(e.waitForExistence(timeout: timeout), "no \"\(text)\" on screen", file: file, line: line)
        return e
    }

    private func button(_ label: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let b = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 30), "no button \"\(label)\"", file: file, line: line)
        return b
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 1.2)
        guard let folder = ProcessInfo.processInfo.environment["SHOTS_DIR"] else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
    }

    private func type(_ text: String) {
        let field = app.textFields["address"]
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        if app.buttons["Clear"].waitForExistence(timeout: 2) { app.buttons["Clear"].tap() }
        field.tap()
        // The keyboard's lesson lies over the keys the first time.
        let lesson = app.buttons["Continue"]
        if app.keyboards.firstMatch.waitForExistence(timeout: 5), lesson.exists { lesson.tap() }
        field.typeText(text)
    }

    private func go(_ address: String) {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Address' OR label == 'Search or address'")).firstMatch.tap()
        type(address + "\n")
    }

    private func menu(_ item: String) {
        button("Menu").tap()
        button(item).tap()
    }

    /// The list blocks from the first page on, says what it stopped, and can be let off for a site.
    func test1Shield() {
        launch()
        see("Trackers are blocked from the first page you open.")
        shot("01-home")
        let start = Date()
        go(site)
        see("Hello from the fixture", 120)
        print("first page, with the list compiled: \(Date().timeIntervalSince(start)) s")
        see("refused")
        button("Shield, 2 blocked").tap()
        see("2 requests blocked, 2 hosts")
        see("www.google-analytics.com")
        shot("02-shield")
        app.switches.firstMatch.tap()
        button("Close").tap()
        button("Shield is off for this site")
        see("loaded", 60)
        shot("03-shield-off")
    }

    func test2TabsAndBurners() {
        launch()
        go(site)
        // The page counts visits in its own storage, which outlives a test.
        let visit = see("number ", 120).label
        let before = Int(visit.split(separator: " ").last ?? "") ?? 0
        button("Reload").tap()
        see("number \(before + 1)")
        // Click identifiers go, everything else stays.
        app.links["The article"].tap()
        see("Opened as ?page=2")
        button("Menu").tap()
        shot("10-menu")
        button("Bookmark").tap()
        menu("New burner tab")
        type(site + "\n")
        see("number 1")
        shot("11-burner")
        app.links["New window"].tap()
        see("Opened as nothing")
        button("3 tabs").tap()
        shot("12-tabs")
        button("burner, Fixture").tap()
        see("number 1")
        app.terminate()
        launch(fresh: false)
        see("Opened as ?page=2")
        button("1 tab")
        menu("Bookmarks")
        see("article.html?page=2")
        button("Close").tap()
        menu("History")
        shot("13-history")
    }

    func test3Tools() {
        launch()
        go(site + "/article.html")
        see("Morning at the harbour", 120)
        menu("Reader")
        XCTAssertTrue(app.webViews["reader"].waitForExistence(timeout: 20))
        shot("20-reader")
        button("Close").tap()
        menu("Inspect a font")
        let text = app.descendants(matching: .any)["textpicker"]
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        text.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.27)).tap()
        shot("20-tapped")
        see("Contrast")
        see("AA")
        shot("21-font")
        button("Close").tap()
        go(site)
        see("Hello from the fixture")
        menu("Pick a color")
        let loupe = app.descendants(matching: .any)["loupe"]
        XCTAssertTrue(loupe.waitForExistence(timeout: 10))
        let block = app.webViews["page"].staticTexts.matching(NSPredicate(format: "label CONTAINS 'New window'")).firstMatch
        let from = block.exists ? block.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 0, dy: 90)) : loupe.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.tap()
        see("#")
        shot("22-color")
    }

    func test4Failures() {
        launch()
        shot("30-ready")
        go("http://localhost:8766/")
        see("Page not loaded", 120)
        shot("31-failed")
        menu("Settings")
        shot("32-settings")
        button("Licenses").tap()
        shot("33-licenses")
        button("Close").tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Address' OR label == 'Search or address'")).firstMatch.tap()
        type("bread")
        button("Search with Wikipedia")
        shot("34-typing")
    }
}
