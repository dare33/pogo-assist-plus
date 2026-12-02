import XCTest

/// My Pokémon on a wide screen: the list on the left, the Pokémon page (or the opened species' best copies) on the right. Runs on an iPad, whose window is 800 pt or more
/// across in both orientations; where the tab is not laid out wide the tests skip, as the phone's layout is what the other suites already cover.
///
/// Accessibility identifiers of the split (stable): `box-split-placeholder` (the quiet line before anything is open), `box-split-species` (the opened species' name over its
/// best copies), `box-split-close` and `box-split-edit` (the page's round buttons on its name line; the search one is `search-chip`, as on the pushed page),
/// `box-split-copies-back` (Back at the top of the left pane while "See all N copies" has replaced the list).
final class BoxSplitScreenTests: XCTestCase {
    private func any(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    /// The big box, seeded from the fixture, with the list's letters kept drawn. Skips when the tab is not laid out wide.
    private func launch() throws -> XCUIApplication {
        let csv = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("fixtures/greg-2026-10-22.box.csv").path
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-reset", "-appearance", "light", "-uitest-today", "2026-10-25", "-uitest-seed-box", csv, "-uitest-az-always"]
        app.launch()
        XCTAssertTrue(app.buttons.matching(identifier: "species-row").firstMatch.waitForExistence(timeout: 90), "the big box shows its species")
        try XCTSkipUnless(any(app, "box-split-placeholder").waitForExistence(timeout: 5), "the tab is not laid out wide on this device")
        return app
    }

    private func speciesRow(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == 'species-row' AND label BEGINSWITH %@", "\(name),")).firstMatch
    }

    /// Searches for the species and opens it in place; waits for the best copies, which come once the box's advice is worked out.
    private func open(_ app: XCUIApplication, _ name: String, waitsForBest: Bool = true) {
        let search = app.textFields["box-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap(); search.typeText(name + "\n")
        let row = speciesRow(app, name)
        XCTAssertTrue(row.waitForExistence(timeout: 20), "\(name) is in the box")
        row.tap()
        XCTAssertTrue(app.buttons["see-all"].waitForExistence(timeout: 10), "\(name) opened in place")
        if waitsForBest { XCTAssertTrue(any(app, "species-best").waitForExistence(timeout: 180), "the advice did not arrive: no best copies") }
    }

    private func ivRows(_ app: XCUIApplication) -> XCUIElementQuery { app.buttons.matching(identifier: "top-ivs-row") }

    func testThePlaceholderShowsBeforeAnythingIsOpen() throws {
        let app = try launch()
        let placeholder = any(app, "box-split-placeholder")
        XCTAssertEqual(placeholder.label, "Open a Pokémon on the left")
        XCTAssertFalse(any(app, "details-card").exists)
        // The list is on the left, the placeholder on the right of it.
        XCTAssertLessThan(app.textFields["box-search"].frame.maxX, placeholder.frame.minX + 1)
    }

    func testOpeningASpeciesShowsItsBestOnTheRightAndNotOnTheLeft() throws {
        let app = try launch()
        open(app, "Moltres")
        XCTAssertFalse(any(app, "box-split-placeholder").exists, "the placeholder gives way to the best copies")
        XCTAssertEqual(app.staticTexts["box-split-species"].label, "Moltres")
        XCTAssertTrue(app.staticTexts["YOUR BEST"].exists)
        let section = any(app, "species-best")
        XCTAssertGreaterThan(section.frame.minX, app.textFields["box-search"].frame.maxX, "the section is on the right of the list")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "species-best").count, 1, "it is not also on the list")
        // Closing the species on the left brings the placeholder back.
        speciesRow(app, "Moltres").tap()
        XCTAssertTrue(any(app, "box-split-placeholder").waitForExistence(timeout: 5))
    }

    func testAnOpenSpeciesWithNoBestCopiesAsksForACopy() throws {
        let app = try launch()
        open(app, "Applin", waitsForBest: false)   // the sample box's Applin has no Top or Good copy for any use
        XCTAssertEqual(app.staticTexts["box-split-species"].label, "Applin")
        XCTAssertEqual(any(app, "box-split-choose-copy").label, "Choose a copy on the left")
        XCTAssertFalse(any(app, "box-split-placeholder").exists, "a species is open, so it is not the nothing-open state")
        XCTAssertFalse(any(app, "species-best").exists)
        speciesRow(app, "Applin").tap()
        XCTAssertTrue(any(app, "box-split-placeholder").waitForExistence(timeout: 5), "with the species closed the placeholder is back")
        XCTAssertFalse(any(app, "box-split-choose-copy").exists)
    }

    func testAChosenCopyShowsItsPageAndItsRowIsSelectedUntilClosed() throws {
        let app = try launch()
        open(app, "Moltres")
        let rows = ivRows(app)
        XCTAssertGreaterThanOrEqual(rows.count, 2)
        let first = rows.element(boundBy: 0), second = rows.element(boundBy: 1)
        first.tap()
        let card = any(app, "details-card")
        XCTAssertTrue(card.waitForExistence(timeout: 10), "the copy's page is on the right")
        XCTAssertTrue(first.isSelected, "the chosen copy's row is selected")
        XCTAssertFalse(second.isSelected)
        XCTAssertGreaterThan(card.frame.minX, app.textFields["box-search"].frame.maxX, "the page is on the right of the list")
        XCTAssertFalse(app.buttons["Back"].exists, "the page's own Back is not drawn: the list's controls stay")
        XCTAssertTrue(app.buttons["Export"].exists && app.buttons["More"].firstMatch.exists, "the list's share and more buttons are still there")

        // The tab strip shows every tab inside the page's card.
        for tab in ["summary", "pvp", "raids", "gym", "rocket", "max"] {
            let pill = app.buttons["page-tab-\(tab)"]
            XCTAssertTrue(pill.exists && pill.isHittable, "tab \(tab) is shown")
            XCTAssertLessThanOrEqual(pill.frame.maxX, card.frame.maxX + 1, "tab \(tab) is not cut at the pane's edge")
        }

        // Search, edit and close are on the card.
        XCTAssertTrue(app.buttons["search-chip"].exists)
        XCTAssertTrue(app.buttons["box-split-edit"].exists)

        // Another copy swaps the page and the selection.
        second.tap()
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        XCTAssertTrue(second.isSelected && !first.isSelected, "the selection moved to the second copy")
        XCTAssertTrue(card.exists)

        // Close returns to the best copies.
        app.buttons["box-split-close"].tap()
        XCTAssertTrue(any(app, "species-best").waitForExistence(timeout: 5), "closing brings the best copies back")
        XCTAssertFalse(card.exists)
        XCTAssertFalse(second.isSelected)
    }

    func testABestCardChoosesItsCopy() throws {
        let app = try launch()
        open(app, "Moltres")
        let card = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'species-best-'")).firstMatch
        XCTAssertTrue(card.exists)
        card.tap()
        XCTAssertTrue(any(app, "details-card").waitForExistence(timeout: 10), "a card shows its copy's page instead of pushing it")
        XCTAssertTrue(app.buttons["box-split-close"].exists)
    }

    func testSeeAllOpensOnTheLeftAndAChoiceThereWorks() throws {
        let app = try launch()
        open(app, "Moltres")
        app.buttons["see-all"].tap()
        let back = app.buttons["box-split-copies-back"]
        XCTAssertTrue(back.waitForExistence(timeout: 10), "the copies list has Back at the top of the left pane")
        let rows = app.buttons.matching(identifier: "pokemon-row")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(rows.count, 6)
        XCTAssertFalse(app.buttons["see-all"].exists)
        XCTAssertLessThan(rows.firstMatch.frame.maxX, any(app, "species-best").frame.minX + 1, "the copies are on the left, the best copies on the right")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "species-best").count, 1, "the best section is on the right only")

        // The copies card sits in from the pane's edges as the species list's does (24 pt each side), so the list it covers and this one line up.
        let pane = any(app, "species-best").frame.minX
        XCTAssertEqual(rows.firstMatch.frame.minX, 24, accuracy: 1)
        XCTAssertEqual(rows.firstMatch.frame.maxX, pane - 24, accuracy: 1)

        let row = rows.element(boundBy: 2)
        row.tap()
        XCTAssertTrue(any(app, "details-card").waitForExistence(timeout: 10))
        XCTAssertTrue(row.isSelected, "the chosen copy's row is selected in the copies list")

        // Back returns to the species list with Moltres still open.
        back.tap()
        XCTAssertTrue(app.buttons["see-all"].waitForExistence(timeout: 10), "the species is still open on the list")
        XCTAssertFalse(back.exists)
        XCTAssertTrue(app.buttons["Export"].exists && app.buttons["More"].firstMatch.exists, "the list's share and more buttons are back with the list")
        XCTAssertTrue(any(app, "details-card").exists, "the choice is kept")
    }

    func testDeletingTheChosenCopyClearsTheChoice() throws {
        let app = try launch()
        open(app, "Moltres")
        ivRows(app).element(boundBy: 0).tap()
        XCTAssertTrue(any(app, "details-card").waitForExistence(timeout: 10))
        let delete = app.buttons["Delete from box"]
        var n = 0
        while !delete.isHittable, n < 6 { any(app, "details-card").swipeUp(); n += 1 }
        XCTAssertTrue(delete.isHittable)
        delete.tap()
        // The confirmation's button has the same name as the page's.
        let confirm = app.buttons.matching(identifier: "Delete from box").allElementsBoundByIndex.last ?? delete
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(any(app, "details-card").waitForNonExistence(timeout: 10), "the deleted copy's page goes")
        XCTAssertTrue(app.buttons["see-all"].waitForExistence(timeout: 10), "its species is still open")
        XCTAssertEqual(app.buttons["see-all"].label, "See all 5 Moltres")
    }

    func testTheLetterIndexStaysWithTheList() throws {
        let app = try launch()
        let jump = any(app, "az-jump")
        XCTAssertTrue(jump.waitForExistence(timeout: 10))
        let list = app.textFields["box-search"].frame
        XCTAssertLessThan(jump.frame.maxX, list.maxX + 40, "the letters sit at the list's edge, not the screen's")
        XCTAssertLessThan(jump.frame.midX, app.frame.midX)
    }
}
