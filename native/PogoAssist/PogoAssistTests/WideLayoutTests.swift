import XCTest
import SwiftUI
@testable import PogoAssist

final class WideLayoutTests: XCTestCase {
    /// The Scan screen's mark button: with the options open it shrinks so the card and its "Done" fit; closed, it keeps its sizes. It is never left out.
    func testTheScanMarkShrinksForTheOpenOptions() {
        // Options closed: 200 to 240 pt whatever is free, as before.
        XCTAssertEqual(ScanView.markSize(free: 40, editing: false), 200)
        XCTAssertEqual(ScanView.markSize(free: 220, editing: false), 220)
        XCTAssertEqual(ScanView.markSize(free: 500, editing: false), 240)
        // Options open: it takes what is free, down to 96 pt.
        XCTAssertEqual(ScanView.markSize(free: 500, editing: true), 240)
        XCTAssertEqual(ScanView.markSize(free: 150, editing: true), 150)
        XCTAssertEqual(ScanView.markSize(free: 96, editing: true), 96)
        XCTAssertEqual(ScanView.markSize(free: 45, editing: true), 96)
        XCTAssertEqual(ScanView.markSize(free: -300, editing: true), 96)
    }

    /// The rule for showing the end of the options card (the rule only: the screen itself is checked by eye and by the UI tests).
    func testTheRuleForShowingTheEndOfTheOptionsCard() {
        func ends(_ free: CGFloat, _ editing: Bool, _ panel: CGFloat, notice: Bool = false) -> Bool {
            ScanView.showsCardEnd(free: free, editing: editing, panel: panel, height: 678, notice: notice)
        }
        XCTAssertTrue(ends(45, true, 423))
        XCTAssertFalse(ends(45, false, 423))            // options closed
        XCTAssertFalse(ends(96, true, 423))             // it fits at the smallest button
        XCTAssertTrue(ends(95.5, true, 423))
        XCTAssertFalse(ends(-400, true, 900))           // the card is taller than the screen: it opens at its top
        XCTAssertTrue(ends(0, true, 650))               // 650 + 28 = 678: the card just fits
        XCTAssertFalse(ends(0, true, 651))
        XCTAssertFalse(ends(45, true, 0))               // not measured yet
        XCTAssertFalse(ends(45, true, 423, notice: true))   // a waiting scan stays the first thing on the screen
    }

    /// One rule decides the scroll when the options open or close, the heights arrive or a notice arrives, so two scrolls never compete.
    func testTheScanScreensScrollRule() {
        typealias G = ScanView.ScrollGoal
        func goal(_ editingChanged: Bool, _ cardEnd: Bool, pending: Bool = true, notice: Bool = false) -> G? {
            ScanView.scrollGoal(editingChanged: editingChanged, cardEnd: cardEnd, pending: pending, noticeArrived: notice)
        }
        XCTAssertEqual(goal(true, true), .cardEnd)              // the options open and the old heights already say "end": the end, not the top
        XCTAssertEqual(goal(false, true), .cardEnd)             // the heights arrive a pass after the options opened, or the card grew (another kind chosen)
        XCTAssertEqual(goal(true, false), .top)                 // the options open and fit
        XCTAssertEqual(goal(true, false, pending: false), .top) // the options close
        XCTAssertNil(goal(false, false))                        // nothing that matters changed, or the end stopped being needed: nothing moves
        XCTAssertNil(goal(false, true, pending: false))         // the keyboard has been up: a card that grows while typing does not move
        XCTAssertNil(goal(false, false, pending: false))
        XCTAssertEqual(goal(false, false, notice: true), .top)  // a waiting scan arrives: it is brought into view
    }

    func testThresholdSeparatesTheTargetWindows() {
        XCTAssertFalse(WideLayout.isWide(382))   // Duo folded
        XCTAssertFalse(WideLayout.isWide(440))   // iPhone 17
        XCTAssertFalse(WideLayout.isWide(669))   // Duo open, turned tall
        XCTAssertFalse(WideLayout.isWide(799.5))
        XCTAssertTrue(WideLayout.isWide(800))
        XCTAssertTrue(WideLayout.isWide(834))    // iPad 11-inch portrait
        XCTAssertTrue(WideLayout.isWide(867))    // Duo open, wide
    }

    func testColumnCapIsWideOnlyWhenWide() {
        XCTAssertEqual(WideLayout.column(wide: false), 640)
        XCTAssertEqual(WideLayout.column(wide: true), 1040)
        XCTAssertGreaterThan(WideLayout.columnMax, WideLayout.minWidth)
    }

    func testAccessibilitySizesNeverLayOutWide() {
        XCTAssertTrue(WideLayout.lays(wide: true, typeSize: .large))
        XCTAssertTrue(WideLayout.lays(wide: true, typeSize: .xxxLarge))
        XCTAssertFalse(WideLayout.lays(wide: true, typeSize: .accessibility1))
        XCTAssertFalse(WideLayout.lays(wide: true, typeSize: .accessibility5))
        XCTAssertFalse(WideLayout.lays(wide: false, typeSize: .large))
        // so the column stays 640 at those sizes however wide the window is
        XCTAssertEqual(WideLayout.column(wide: WideLayout.lays(wide: true, typeSize: .accessibility1)), 640)
    }

    func testHubTilesPerRow() {
        XCTAssertEqual(WideLayout.hubTilesPerRow(wide: false, typeSize: .large), 2)
        XCTAssertEqual(WideLayout.hubTilesPerRow(wide: true, typeSize: .large), 3)
        XCTAssertEqual(WideLayout.hubTilesPerRow(wide: true, typeSize: .xxxLarge), 3)
        XCTAssertEqual(WideLayout.hubTilesPerRow(wide: true, typeSize: .accessibility1), 1)
        XCTAssertEqual(WideLayout.hubTilesPerRow(wide: false, typeSize: .accessibility1), 1)
        XCTAssertEqual(WideLayout.hubTilesPerRow(wide: false, typeSize: .xxxLarge), 2)
    }

    func testSlotsPerRow() {
        XCTAssertEqual(WideLayout.slotsPerRow(wide: false, typeSize: .large, count: 6), 3)
        XCTAssertEqual(WideLayout.slotsPerRow(wide: true, typeSize: .large, count: 6), 6)
        XCTAssertEqual(WideLayout.slotsPerRow(wide: true, typeSize: .accessibility3, count: 6), 1)
        XCTAssertEqual(WideLayout.slotsPerRow(wide: false, typeSize: .accessibility3, count: 6), 1)
        // a squad of three (Max, Rocket, PvP) keeps three to a row, so its cards fill the row and no column is left blank
        XCTAssertEqual(WideLayout.slotsPerRow(wide: true, typeSize: .large, count: 3), 3)
        XCTAssertEqual(WideLayout.slotsPerRow(wide: false, typeSize: .large, count: 3), 3)
        XCTAssertEqual(WideLayout.slotsPerRow(wide: true, typeSize: .large, count: 4), 6)
        XCTAssertEqual(WideLayout.slotsPerRow(wide: true, typeSize: .accessibility3, count: 3), 1)
    }

    func testCollectionColumns() {
        XCTAssertEqual(WideLayout.collectionColumns(wide: false, typeSize: .large), 1)
        XCTAssertEqual(WideLayout.collectionColumns(wide: true, typeSize: .large), 2)
        XCTAssertEqual(WideLayout.collectionColumns(wide: true, typeSize: .accessibility2), 1)
        XCTAssertEqual(WideLayout.collectionColumns(wide: false, typeSize: .accessibility2), 1)
    }

    func testRowsKeepOrderAndAllowAShortLastRow() {
        XCTAssertEqual(WideLayout.rows([1, 2, 3, 4, 5], per: 2), [[1, 2], [3, 4], [5]])
        XCTAssertEqual(WideLayout.rows([1, 2, 3, 4, 5, 6], per: 3), [[1, 2, 3], [4, 5, 6]])
        XCTAssertEqual(WideLayout.rows([Int](), per: 2), [])
        XCTAssertEqual(WideLayout.rows([1, 2], per: 0), [[1, 2]])
    }
}
