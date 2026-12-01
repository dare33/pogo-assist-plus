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

    /// When the open options do not fit even at the smallest button, the screen shows the end of the card, but only a card that fits on the screen.
    func testTheScanScreenShowsTheEndOfACardThatDoesNotFit() {
        // The folded iPhone Duo: 678 pt, a 423 pt card, about 45 pt free.
        XCTAssertTrue(ScanView.showsCardEnd(free: 45, editing: true, panel: 423, height: 678))
        XCTAssertFalse(ScanView.showsCardEnd(free: 45, editing: false, panel: 423, height: 678))   // options closed
        XCTAssertFalse(ScanView.showsCardEnd(free: 96, editing: true, panel: 423, height: 678))    // it fits
        XCTAssertFalse(ScanView.showsCardEnd(free: -400, editing: true, panel: 900, height: 678))  // the card is taller than the screen: its top is shown
        XCTAssertTrue(ScanView.showsCardEnd(free: 0, editing: true, panel: 650, height: 678))      // 650 + 28 = 678: just fits
        XCTAssertFalse(ScanView.showsCardEnd(free: 0, editing: true, panel: 651, height: 678))
        XCTAssertFalse(ScanView.showsCardEnd(free: 45, editing: true, panel: 0, height: 678))      // not measured yet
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
