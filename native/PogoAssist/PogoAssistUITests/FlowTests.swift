import XCTest

/// Drives the app in the simulator through the flow that needs no broadcast: first launch, sample scan, review, save, box,
/// detail, Next. Screenshots go to the folder in POGO_SCREENS (default: the temporary directory). Not part of `swift test`.
final class FlowTests: XCTestCase {
    private func shot(_ name: String) {
        let dir = ProcessInfo.processInfo.environment["POGO_SCREENS"] ?? NSTemporaryDirectory()
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
    }

    /// Box rows are buttons now, not list cells: open a species (the third, or the last there is) and then its first Pokémon.
    private func openPokemon(_ app: XCUIApplication, species: Int = 2) {
        let rows = app.buttons.matching(identifier: "species-row")
        XCTAssertTrue(rows.element(boundBy: 0).waitForExistence(timeout: 10), "the box shows no species")
        app.openSpeciesList(rows.element(boundBy: min(species, rows.count - 1)))
        let first = app.buttons.matching(identifier: "pokemon-row").firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5), "the species list shows no Pokémon")
        first.tap()
    }

    /// The tab bar's scan button replaced the old "Scan Pokémon" button on the Box screen.
    func testWholeFlow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-reset"]
        app.launch()
        let field = app.textFields["Trainer name"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap(); field.typeText("Greg main")
        app.buttons["Create account"].tap()
        XCTAssertTrue(app.buttons["Scan"].waitForExistence(timeout: 5))
        shot("02-box-empty")

        app.buttons["More"].tap()
        let diagnostics = app.buttons["Diagnostics"]
        XCTAssertTrue(diagnostics.waitForExistence(timeout: 5))
        diagnostics.tap()
        let load = app.buttons["Load sample scan"]
        if !load.waitForExistence(timeout: 8), diagnostics.exists { diagnostics.tap() }   // the menu can swallow the first tap
        XCTAssertTrue(load.waitForExistence(timeout: 10))
        shot("03-diagnostics")
        load.tap()
        app.openReviewFromDone()
        let save = app.buttons["Save to box"]
        XCTAssertTrue(save.waitForExistence(timeout: 60), "review did not appear")
        sleep(1)
        shot("04-review-top")
        app.swipeUp(); app.swipeUp()
        shot("05-review-flags")
        save.tap()
        XCTAssertTrue(app.buttons["Scan"].waitForExistence(timeout: 15))
        sleep(1)
        shot("06-box")

        // Read the saved scan again from Settings > History and scans > Scans: the review opens against the box before it; Discard changes nothing.
        app.buttons["More"].tap()
        let settings = app.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        if !app.navigationBars["Settings"].waitForExistence(timeout: 6), settings.exists { settings.tap() }   // the menu can swallow the first tap
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8), "Settings did not open")
        let historyRow = app.buttons["settings-history-row"]
        for _ in 0..<6 where !(historyRow.exists && historyRow.isHittable) { app.swipeUp() }
        XCTAssertTrue(historyRow.waitForExistence(timeout: 5))
        historyRow.tap()
        let scansTab = app.buttons["history-tab-scans"]
        XCTAssertTrue(scansTab.waitForExistence(timeout: 5))
        scansTab.tap()
        let actions = app.buttons["Scan actions"]
        XCTAssertTrue(actions.waitForExistence(timeout: 5))
        shot("15-settings-scans")
        actions.tap()
        let again = app.buttons["Read again with the latest rules"]
        XCTAssertTrue(again.waitForExistence(timeout: 5))
        again.tap()
        let discard = app.buttons["Discard"]
        if !discard.waitForExistence(timeout: 20), again.exists { again.tap() }   // the menu can swallow a tap
        if !discard.waitForExistence(timeout: 60) { shot("15-debug-reread") }
        XCTAssertTrue(discard.exists, "the re-read review did not appear")
        sleep(1)
        shot("15b-reread-review")
        discard.tap()
        app.buttons["Discard scan"].tap()
        XCTAssertTrue(app.buttons["Scan"].waitForExistence(timeout: 10))
        let toCheck = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'To check'")).firstMatch
        if toCheck.exists { toCheck.tap(); shot("07-box-to-check"); app.buttons["All"].tap() }

        openPokemon(app)
        sleep(2)
        shot("08-detail")
        app.swipeUp()
        shot("09-detail-advice")
        app.buttons["Back"].tap()
        app.buttons["Back"].tap()
        app.buttons["Pogo Hub"].tap()
        sleep(3)
        shot("10-next")
        app.swipeUp(); app.swipeUp()
        shot("11-next-gaps")

        // Round 2: a part-read CP is asked about, and "Fix a value".
        app.buttons["My Pokémon"].tap()
        app.buttons["More"].tap()
        let diagnostics2 = app.buttons["Diagnostics"]
        XCTAssertTrue(diagnostics2.waitForExistence(timeout: 5))
        diagnostics2.tap()
        let partial = app.buttons["Load partial-read sample"]
        if !partial.waitForExistence(timeout: 8), diagnostics2.exists { diagnostics2.tap() }
        XCTAssertTrue(partial.waitForExistence(timeout: 10))
        partial.tap()
        app.openReviewFromDone()
        let leave = app.buttons["Don't include"]
        XCTAssertTrue(leave.waitForExistence(timeout: 60), "the unsure section did not appear")
        sleep(1)
        shot("12-review-unsure")
        let screenHeight = app.windows.firstMatch.frame.height
        for _ in 0..<6 where !(leave.isHittable && leave.frame.maxY < screenHeight - 170) { app.swipeUp() }   // clear of the Save bar at the bottom
        leave.tap()
        sleep(1)
        XCTAssertTrue(app.buttons["Save to box"].isEnabled, "the answer was not taken")
        shot("12b-review-unsure-answered")
        app.buttons["Save to box"].tap()
        XCTAssertTrue(app.buttons["Scan"].waitForExistence(timeout: 15))
        openPokemon(app)
        let fix = app.buttons["Fix a value"]
        for _ in 0..<5 where !(fix.exists && fix.isHittable) { app.swipeUp() }   // the detail is longer now: scroll to the button
        XCTAssertTrue(fix.waitForExistence(timeout: 5))
        fix.tap()
        sleep(1)
        shot("13-fix-a-value")
    }

    /// The Scan screen with a storage count typed: the command to say and the one-time set file.
    func testScanCommandScreen() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-reset"]
        app.launch()
        let field = app.textFields["Trainer name"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap(); field.typeText("Greg main")
        app.buttons["Create account"].tap()
        XCTAssertTrue(app.buttons["Scan"].waitForExistence(timeout: 5))
        app.buttons["Scan"].tap()
        XCTAssertTrue(app.navigationBars["Scan Pokémon"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Pogo Hub"].exists, "the scan screen hides the floating tab bar")
        // The first scan opens in Edit: type the count, then Done brings the steps back.
        let count = app.textFields["Count"]
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        count.tap(); count.typeText("1400")
        app.hideKeyboard()   // dismiss the number pad
        app.buttons["Done"].tap()
        let name = ProcessInfo.processInfo.environment["POGO_SCAN_SHOT"] ?? "14-scan-command"
        XCTAssertTrue(app.staticTexts["Choose your scan options above."].waitForExistence(timeout: 5))
        shot(name + "-top")
        // The commands are made in step 2 of "Get ready to scan"; what to say and how to stop are on "More about scanning". Both pages scroll.
        func reveal(_ e: XCUIElement) {
            var n = 0
            while !e.waitForExistence(timeout: 1.5), n < 8 { app.swipeUp(); n += 1 }
            n = 0
            while !e.exists, n < 16 { app.swipeDown(); n += 1; _ = e.waitForExistence(timeout: 1.0) }
        }
        app.buttons["setup-banner"].tap()
        XCTAssertTrue(app.staticTexts["Get ready to scan"].waitForExistence(timeout: 5))
        app.buttons["setup-step-4"].tap()
        XCTAssertTrue(app.navigationBars["Step 4 of 6"].waitForExistence(timeout: 5))
        let attention = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Attention Aware'")).firstMatch
        reveal(attention)
        XCTAssertTrue(attention.exists, "step 4 names Attention Aware")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["setup-step-6"].tap()
        let sharing = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Screen Sharing'")).firstMatch
        XCTAssertTrue(sharing.waitForExistence(timeout: 5), "step 6 names the Screen Sharing notification setting")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let more = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'More about scanning'")).firstMatch
        app.swipeUp(); app.swipeUp()   // the last row sits under the Continue button until the page is scrolled
        more.tap()
        // the command to say, as it is spoken: digits without a thousands separator
        reveal(app.staticTexts["Say: Pogo scan 1500"])
        XCTAssertTrue(app.staticTexts["Say: Pogo scan 1500"].waitForExistence(timeout: 5), "1,400 Pokémon is covered by the 1,500 command")
        reveal(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Go to sleep'")).firstMatch)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Go to sleep'")).firstMatch.waitForExistence(timeout: 5), "the warning says how to stop a command")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'cannot be stopped'")).firstMatch.exists)
        shot(name)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        // Step 2 makes the one-time set file and hands it to the share sheet.
        app.buttons["setup-step-2"].tap()
        let get = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Get the'")).firstMatch
        XCTAssertTrue(get.waitForExistence(timeout: 5))
        get.tap()
        sleep(3)
        shot(name + "-share")
    }

    /// "Make scans better" opens from the scan result and cancels. The test build can never send: its transport refuses.
    func testMakeScansBetterSheetOpensAndCancels() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-reset", "-uitest-reports-enabled"]
        app.launch()
        let field = app.textFields["Trainer name"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap(); field.typeText("Greg main")
        app.buttons["Create account"].tap()
        XCTAssertTrue(app.buttons["Scan"].waitForExistence(timeout: 5))
        app.buttons["More"].tap()
        let diagnostics = app.buttons["Diagnostics"]
        XCTAssertTrue(diagnostics.waitForExistence(timeout: 5))
        diagnostics.tap()
        let load = app.buttons["Load sample scan"]
        if !load.waitForExistence(timeout: 8), diagnostics.exists { diagnostics.tap() }
        XCTAssertTrue(load.waitForExistence(timeout: 10))
        load.tap()
        app.openReviewFromDone()
        // The button is in "Scan details" at the foot of the result (UI v1).
        let details = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Scan details'")).firstMatch
        XCTAssertTrue(app.buttons["Save to box"].waitForExistence(timeout: 60), "the scan result did not appear")
        for _ in 0..<8 where !(details.exists && details.isHittable) { app.swipeUp() }
        details.tap()
        let better = app.buttons["Make scans better"]
        for _ in 0..<4 where !(better.exists && better.isHittable) { app.swipeUp() }
        XCTAssertTrue(better.waitForExistence(timeout: 10), "the button did not appear on the scan result")
        shot("16a-review-with-button")
        better.tap()
        XCTAssertTrue(app.staticTexts["Nothing is sent unless you tap Send."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'no device identifier'")).firstMatch.exists)
        shot("16-make-scans-better")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Save to box"].waitForExistence(timeout: 5), "back on the scan result")
    }

    /// Settings > History and scans: the row, the two tabs, the month picker. A fresh install can only make entries dated today, so one month exists
    /// (plus All); the filtering across several months is covered by the unit tests of the month grouping (MonthGroupsTests).
    func testHistoryAndScansScreen() throws {
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-uitest-reset", "-appearance", appearance, "-accent", "berry"]
            app.launch()
            let field = app.textFields["Trainer name"]
            XCTAssertTrue(field.waitForExistence(timeout: 10))
            field.tap(); field.typeText("Greg main")
            app.buttons["Create account"].tap()
            XCTAssertTrue(app.buttons["Scan"].waitForExistence(timeout: 5))
            app.buttons["More"].tap()
            let diagnostics = app.buttons["Diagnostics"]
            XCTAssertTrue(diagnostics.waitForExistence(timeout: 5))
            diagnostics.tap()
            let load = app.buttons["Load sample scan"]
            if !load.waitForExistence(timeout: 8), diagnostics.exists { diagnostics.tap() }
            XCTAssertTrue(load.waitForExistence(timeout: 10))
            load.tap()
            app.openReviewFromDone()
            let save = app.buttons["Save to box"]
            XCTAssertTrue(save.waitForExistence(timeout: 60), "review did not appear")
            save.tap()
            XCTAssertTrue(app.buttons["Scan"].waitForExistence(timeout: 15))
            app.buttons["More"].tap()
            let settings = app.buttons["Settings"]
            XCTAssertTrue(settings.waitForExistence(timeout: 5))
            settings.tap()
            if !app.navigationBars["Settings"].waitForExistence(timeout: 6), settings.exists { settings.tap() }
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8), "Settings did not open")
            XCTAssertFalse(app.staticTexts["Every scan and every correction is kept as a version. Swipe a version to restore it; the current box stays in the history."].exists, "no inline History section any more")
            let row = app.buttons["settings-history-row"]
            for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp() }
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            row.tap()
            XCTAssertTrue(app.navigationBars["History and scans"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.descendants(matching: .any)["history-tabs"].exists)
            // History tab: a version, narrowed to the latest month by default.
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Version '")).firstMatch.waitForExistence(timeout: 8))
            let month = app.buttons["history-month"]
            XCTAssertTrue(month.waitForExistence(timeout: 5))
            XCTAssertFalse(month.label.contains("All"), "the latest month is the default: \(month.label)")
            month.tap()
            // By identifier: the back button also carries the word "All".
            let all = app.buttons["history-month-all"]
            XCTAssertTrue(all.waitForExistence(timeout: 5))
            shot("history-\(appearance)-month-menu")
            all.tap()
            // The first tap on the menu item can do nothing in whichever appearance runs first (simulator, iOS 27.2, 6 Dec 2026: the menu stays open with the month still ticked; cause not
            // found). Tap again if the choice did not change: on the item if the menu is still open, else through the menu again.
            let allChosen = NSPredicate(format: "label CONTAINS 'All'")
            if XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: allChosen, object: month)], timeout: 3) != .completed {
                if !all.exists { month.tap(); XCTAssertTrue(all.waitForExistence(timeout: 5)) }
                all.tap()
            }
            expectation(for: allChosen, evaluatedWith: month)
            waitForExpectations(timeout: 5)
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Version '")).firstMatch.exists)
            // Scans tab: its own month choice and the saved scan.
            app.buttons["history-tab-scans"].tap()
            XCTAssertTrue(app.buttons["Scan actions"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Version '")).firstMatch.exists)
            XCTAssertFalse(app.buttons["history-month"].label.contains("All"), "each tab starts on its latest month")
            XCTAssertTrue(app.staticTexts["Share a scan's replay log and result to send them for diagnosis."].exists)
            shot("history-\(appearance)-scans")
            app.terminate()
        }
    }

    /// The UI v1 component gallery (DEBUG builds, `-ui-gallery`): light, dark, a non-default accent and a large
    /// text size, scrolled top to bottom, so the components can be looked at. Screenshots go to POGO_SCREENS.
    func testGalleryScreens() throws {
        let runs: [(String, [String])] = [
            ("light", ["-appearance", "light"]),
            ("dark", ["-appearance", "dark"]),
            ("berry", ["-appearance", "light", "-accent", "berry"]),
            ("large-text", ["-appearance", "light", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]),
        ]
        for (name, args) in runs {
            let app = XCUIApplication()
            app.launchArguments = ["-ui-gallery"] + args
            app.launch()
            let scroll = app.scrollViews["gallery-scroll"]
            XCTAssertTrue(scroll.waitForExistence(timeout: 10), "the gallery did not open")
            XCTAssertTrue(app.buttons["Scan"].exists && app.buttons["My Pokémon"].exists && app.buttons["Pogo Hub"].exists, "the tab bar's buttons are labelled My Pokémon, Scan, Pogo Hub")
            let pages = name == "light" || name == "large-text" ? 14 : 9
            for i in 0..<pages {
                shot("gallery-\(name)-\(String(format: "%02d", i))")
                scroll.swipeUp(velocity: .slow)
            }
            app.terminate()
        }
    }
}
