import XCTest
import SwiftUI
@testable import PogoAssist

/// The Duo's control rail shows the controls of the screen the person is looking at: of the screens that have published, the one that appeared last.
@MainActor final class RailEntriesTests: XCTestCase {
    private func entry(_ sequence: Int, _ name: String) -> RailEntry { RailEntry(sequence: sequence, view: AnyView(Text(name))) }
    private func sequences(_ entries: [RailEntry]) -> [Int] { entries.map(\.sequence) }

    func testNothingPublishedGivesAnEmptyRail() {
        XCTAssertTrue(RailEntries.visible([]).isEmpty)
    }

    func testTheScreenThatAppearedLastWins() {
        // A pushed screen over its parent: both are alive and both publish, in either tree order.
        XCTAssertEqual(sequences(RailEntries.visible([entry(3, "parent"), entry(7, "pushed")])), [7])
        XCTAssertEqual(sequences(RailEntries.visible([entry(7, "pushed"), entry(3, "parent")])), [7])
    }

    func testOlderScreensGoWhateverTheirNumber() {
        // Each screen publishes one entry holding all its buttons, so exactly the newest screen's entry is left.
        XCTAssertEqual(sequences(RailEntries.visible([entry(2, "root"), entry(9, "page"), entry(5, "list")])), [9])
    }

    func testSequencesOnlyGoUp() {
        let a = RailEntries.nextSequence(), b = RailEntries.nextSequence()
        XCTAssertLessThan(a, b)
    }

    func testClearanceFollowsTheRail() {
        XCTAssertEqual(Rail.clearance(active: false), FloatingTabBar.clearance)
        XCTAssertEqual(Rail.clearance(active: true), 0)
    }

    // MARK: where the page controls start

    func testFoldedFloorWhenTallerThanWide() {
        XCTAssertEqual(Rail.controlsTop(width: 466, height: 678, statusBarMaxY: nil), 212)
    }

    func testOpenWideFloorWhenWiderThanTall() {
        XCTAssertEqual(Rail.controlsTop(width: 951, height: 669, statusBarMaxY: nil), 124)
    }

    func testAReportedFrameBelowTheFloorChangesNothing() {
        XCTAssertEqual(Rail.controlsTop(width: 466, height: 678, statusBarMaxY: 150), 212)
        XCTAssertEqual(Rail.controlsTop(width: 466, height: 678, statusBarMaxY: 204), 212)   // 204 + 8 is the floor exactly
        XCTAssertEqual(Rail.controlsTop(width: 951, height: 669, statusBarMaxY: 0), 124)
    }

    func testAReportedFrameAboveTheFloorMovesTheControlsDown() {
        XCTAssertEqual(Rail.controlsTop(width: 466, height: 678, statusBarMaxY: 230), 238)
        XCTAssertEqual(Rail.controlsTop(width: 951, height: 669, statusBarMaxY: 140), 148)
    }

    func testAFrameThatIsAStripRatherThanTheIconsIsIgnored() {
        XCTAssertEqual(Rail.controlsTop(width: 466, height: 678, statusBarMaxY: 678), 212)
    }

    func testFourPageButtonsFitFolded() {
        let top = Rail.controlsTop(width: 466, height: 678, statusBarMaxY: nil)
        XCTAssertGreaterThanOrEqual(Rail.pageButtonsThatFit(height: 678, top: top, bottomInset: 0), 4)
        XCTAssertGreaterThanOrEqual(Rail.pageButtonsThatFit(height: 678, top: top, bottomInset: 34), 4)
        XCTAssertEqual(Rail.pageButtonsThatFit(height: 678, top: 600, bottomInset: 0), 0)
    }

    // MARK: the navigation in the rail

    func testNavigationShowsOnEveryScreenButAScanBeingReadOrReviewed() {
        XCTAssertTrue(Rail.showsNavigation(scanOpen: false, live: false, reviewing: false))
        XCTAssertTrue(Rail.showsNavigation(scanOpen: false, live: true, reviewing: false))    // a pushed Pokémon page while a scan runs
        XCTAssertTrue(Rail.showsNavigation(scanOpen: true, live: false, reviewing: false))
        XCTAssertFalse(Rail.showsNavigation(scanOpen: true, live: true, reviewing: false))
        XCTAssertFalse(Rail.showsNavigation(scanOpen: true, live: false, reviewing: true))
    }

    func testScanIsInertOnTheScanScreenAndWithABoxProblem() {
        XCTAssertFalse(Rail.scanDisabled(boxProblem: false, scanOpen: false))
        XCTAssertTrue(Rail.scanDisabled(boxProblem: true, scanOpen: false))
        XCTAssertTrue(Rail.scanDisabled(boxProblem: false, scanOpen: true))
    }

    func testTheTabBarIsCappedAtALargePhone() {
        XCTAssertEqual(FloatingTabBar.maxWidth, 430)
    }
}
