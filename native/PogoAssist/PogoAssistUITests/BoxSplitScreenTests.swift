import XCTest

/// My Pokémon on a wide screen: the list on the left, the Pokémon page (or the opened species' best copies) on the right. They run where the app's window is 800 pt or more
/// across at the default text size (an iPad Pro or Air, either way up; the Duo opened wide) and skip elsewhere (a phone, an iPad mini held upright, a Split View half), as the
/// phone's layout is what the other suites already cover. On a wide window the split must be showing: a missing placeholder there fails the test, it does not skip it.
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
        try XCTSkipUnless(app.windows.firstMatch.frame.width >= 800, "the window is not wide enough for the split")
        XCTAssertTrue(any(app, "box-split-placeholder").waitForExistence(timeout: 5), "the window is wide but My Pokémon is not showing the split")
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

    func testSeeAllPutsTheKeyboardAway() throws {
        let app = try launch()
        open(app, "Moltres")
        app.textFields["box-search"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "the search has the keyboard")
        app.buttons["see-all"].tap()
        XCTAssertTrue(app.buttons["box-split-copies-back"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "opening the copies puts the keyboard away")
    }

    func testTheRightPaneLosesASpeciesTheSearchHides() throws {
        let app = try launch()
        open(app, "Moltres")
        XCTAssertTrue(any(app, "species-best").exists)
        let search = app.textFields["box-search"]
        search.tap()
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 7) + "Applin\n")
        XCTAssertTrue(speciesRow(app, "Applin").waitForExistence(timeout: 20))
        XCTAssertTrue(any(app, "box-split-placeholder").waitForExistence(timeout: 10), "Moltres is no longer in the list, so the pane has nothing open")
        XCTAssertFalse(any(app, "box-split-species").exists)
    }

    func testDeletingAPickedCopyFromThePageDropsItFromSelect() throws {
        let app = try launch()
        open(app, "Moltres")
        app.buttons["see-all"].tap()
        let rows = app.buttons.matching(identifier: "pokemon-row")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10))
        rows.element(boundBy: 0).tap()
        XCTAssertTrue(any(app, "details-card").waitForExistence(timeout: 10))
        app.buttons["Select"].tap()
        rows.element(boundBy: 0).tap()   // picks the chosen copy
        XCTAssertTrue(app.staticTexts["1 selected"].waitForExistence(timeout: 5))
        let delete = app.buttons["Delete from box"]
        var n = 0
        while !delete.isHittable, n < 6 { any(app, "details-card").swipeUp(); n += 1 }
        delete.tap()
        let confirm = app.buttons.matching(identifier: "Delete from box").allElementsBoundByIndex.last ?? delete
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(any(app, "details-card").waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["0 selected"].waitForExistence(timeout: 5), "the deleted copy is no longer picked")
        XCTAssertEqual(app.buttons.matching(identifier: "pokemon-row").count, 5)
    }

    func testAChosenCopyShowsItsPageAndItsRowIsSelectedUntilClosed() throws {
        let app = try launch()
        open(app, "Moltres")
        let rows = ivRows(app)
        XCTAssertGreaterThanOrEqual(rows.count, 2)
        let first = rows.element(boundBy: 0), second = rows.element(boundBy: 1)
        func cp(_ row: XCUIElement) -> String { row.label.range(of: "CP [0-9]+", options: .regularExpression).map { String(row.label[$0]) } ?? "" }
        let firstCP = cp(first), secondCP = cp(second)
        XCTAssertNotEqual(firstCP, secondCP, "the two copies differ in CP, so the page can be told apart")
        first.tap()
        let card = any(app, "details-card")
        XCTAssertTrue(card.waitForExistence(timeout: 10), "the copy's page is on the right")
        XCTAssertTrue(app.staticTexts[firstCP].exists, "the page shows the first copy: \(firstCP)")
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

        // Another copy swaps the page and the selection, and the page starts afresh: Summary, with the advanced details closed.
        app.buttons["page-tab-pvp"].tap()
        XCTAssertTrue(app.buttons["page-tab-pvp"].isSelected)
        app.buttons["mark-advanced"].tap()
        XCTAssertEqual(app.buttons["mark-advanced"].value as? String, "Expanded")
        second.tap()
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        XCTAssertTrue(second.isSelected && !first.isSelected, "the selection moved to the second copy")
        XCTAssertTrue(app.staticTexts[secondCP].waitForExistence(timeout: 10), "the page shows the second copy: \(secondCP)")
        XCTAssertFalse(app.staticTexts[firstCP].exists, "and no longer the first")
        XCTAssertTrue(app.buttons["page-tab-summary"].isSelected && !app.buttons["page-tab-pvp"].isSelected, "the tab restarted on Summary")
        XCTAssertEqual(app.buttons["mark-advanced"].value as? String, "Collapsed", "the advanced details restarted closed")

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
        let speciesCard = app.buttons.matching(identifier: "species-row").firstMatch.frame   // the list's card, before the copies cover it
        app.buttons["see-all"].tap()
        let back = app.buttons["box-split-copies-back"]
        XCTAssertTrue(back.waitForExistence(timeout: 10), "the copies list has Back at the top of the left pane")
        let rows = app.buttons.matching(identifier: "pokemon-row")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(rows.count, 6)
        XCTAssertFalse(app.buttons["see-all"].exists)
        XCTAssertLessThan(rows.firstMatch.frame.maxX, any(app, "species-best").frame.minX + 1, "the copies are on the left, the best copies on the right")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "species-best").count, 1, "the best section is on the right only")

        // The copies card sits in from the pane's edges as the species list's does (the same insets), so the list it covers and this one line up.
        XCTAssertEqual(rows.firstMatch.frame.minX, speciesCard.minX, accuracy: 1)
        XCTAssertEqual(rows.firstMatch.frame.maxX, speciesCard.maxX, accuracy: 1)
        XCTAssertEqual(any(app, "species-order").frame.midY, any(app, "species-scoring").frame.midY, accuracy: 8, "the sort label and the ranking switch share a line, as on the list it covers")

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

    // MARK: screens pushed while narrow move into the split

    /// An iPad mini held upright is narrow (744 pt) and turned on its side wide (1133 pt): the one honest way a simulator has to widen the window (the phone is portrait only). Skips where the
    /// window is already wide (an iPad Pro or Air) or does not become wide when turned (a phone).
    private func launchNarrow() throws -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        let csv = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("fixtures/greg-2026-10-22.box.csv").path
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-reset", "-appearance", "light", "-uitest-today", "2026-10-25", "-uitest-seed-box", csv, "-uitest-az-always"]
        app.launch()
        XCTAssertTrue(app.buttons.matching(identifier: "species-row").firstMatch.waitForExistence(timeout: 90), "the big box shows its species")
        try XCTSkipIf(app.windows.firstMatch.frame.width >= 800, "the window starts wide: there is nothing to widen")
        return app
    }

    private func turnWide(_ app: XCUIApplication) throws {
        XCUIDevice.shared.orientation = .landscapeLeft
        try XCTSkipUnless(waitUntil(10) { app.windows.firstMatch.frame.width >= 800 }, "turned on its side the window is not wide")
    }

    private func waitUntil(_ seconds: TimeInterval, _ check: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { if check() { return true }; usleep(200_000) }
        return check()
    }

    func testACopiesListAndACopyPushedWhileNarrowMoveIntoTheSplitWhenTheWindowTurnsWide() throws {
        let app = try launchNarrow()
        open(app, "Moltres", waitsForBest: false)
        app.buttons["see-all"].tap()
        let rows = app.buttons.matching(identifier: "pokemon-row")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10))
        // The second copy, so that a move which lands on the list's first copy fails.
        rows.element(boundBy: 1).tap()
        XCTAssertTrue(any(app, "details-card").waitForExistence(timeout: 10), "the copy's page is pushed")
        XCTAssertTrue(app.buttons["Back"].exists)
        let pushedCard = cardWords(app)
        XCTAssertFalse(pushedCard.isEmpty)
        try turnWide(app)
        XCTAssertTrue(app.buttons["box-split-close"].waitForExistence(timeout: 10), "the copy is the split's chosen page")
        XCTAssertEqual(cardWords(app), pushedCard, "the page in the pane is the copy that was pushed")
        XCTAssertTrue(app.buttons["box-split-copies-back"].exists, "its copies list covers the left pane")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == 'Back'")).count, 1, "nothing is left pushed over the split: the only Back is the copies list's own")
        XCTAssertTrue(any(app, "details-card").exists)
        // Back to tall: the folded list shows with nothing pushed.
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.textFields["box-search"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Back"].exists)
        XCTAssertFalse(any(app, "details-card").exists)
    }

    func testACopiesListPushedWhileNarrowMovesIntoTheSplitWhenTheWindowTurnsWide() throws {
        let app = try launchNarrow()
        open(app, "Moltres", waitsForBest: false)
        app.buttons["see-all"].tap()
        XCTAssertTrue(app.buttons.matching(identifier: "pokemon-row").firstMatch.waitForExistence(timeout: 10))
        try turnWide(app)
        XCTAssertTrue(app.buttons["box-split-copies-back"].waitForExistence(timeout: 10), "the copies list covers the left pane")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == 'Back'")).count, 1, "nothing is left pushed over the split: the only Back is the copies list's own")
        XCTAssertFalse(app.buttons["box-split-close"].exists, "the right pane shows no page")
        XCTAssertFalse(any(app, "details-card").exists)
    }

    /// The details card's words (name, CP, level, the three IVs): enough to tell one copy from another.
    private func cardWords(_ app: XCUIApplication) -> [String] {
        any(app, "details-card").staticTexts.allElementsBoundByIndex.map(\.label)
    }
}
