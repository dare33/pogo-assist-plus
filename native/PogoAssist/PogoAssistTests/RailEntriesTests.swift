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

    func testAReportedFrameThatWouldBreakTheFitIsRejected() {
        // Folded, bottom inset 20: the lowest top that still leaves four buttons and the navigation is 212 + 28 = 240 (a spare of 28 pt at the floor).
        XCTAssertEqual(Rail.controlsTop(width: 466, height: 678, statusBarMaxY: 232, bottomInset: 20), 240)
        XCTAssertEqual(Rail.controlsTop(width: 466, height: 678, statusBarMaxY: 233, bottomInset: 20), 212)
        XCTAssertEqual(Rail.controlsTop(width: 466, height: 678, statusBarMaxY: 678, bottomInset: 20), 212)   // a strip, not the icons
        // A larger home indicator inset leaves less: 34 pt takes the spare down to 14.
        XCTAssertEqual(Rail.controlsTop(width: 466, height: 678, statusBarMaxY: 218, bottomInset: 34), 226)
        XCTAssertEqual(Rail.controlsTop(width: 466, height: 678, statusBarMaxY: 219, bottomInset: 34), 212)
    }

    func testFourPageButtonsFitFolded() {
        // The honest column: 212 top, 4 x 44 + 3 x 8 = 200 of buttons, 2 x 8 around the flexible gap, 202 of navigation, then the bottom (at least 20).
        XCTAssertEqual(Rail.navigationHeight, 202)
        let top = Rail.controlsTop(width: 466, height: 678, statusBarMaxY: nil)
        for inset: CGFloat in [0, 20, 34] {
            XCTAssertGreaterThanOrEqual(Rail.pageButtonsThatFit(height: 678, top: top, bottomInset: inset), 4, "bottom inset \(inset)")
        }
        XCTAssertEqual(Rail.pageButtonsThatFit(height: 678, top: 600, bottomInset: 0), 0)
    }

    func testTheTabLabelAllowanceCoversTheLabelAtTheLargestRailSize() throws {
        // 10 pt Figtree relative to body at xxxLarge, the size the rail clamps to.
        guard let base = UIFont(name: Font.faceName(.bold), size: 10) else { throw XCTSkip("Figtree is not registered in this host") }
        let traits = UITraitCollection(preferredContentSizeCategory: .extraExtraExtraLarge)
        let size = UIFontMetrics(forTextStyle: .body).scaledValue(for: base.pointSize, compatibleWith: traits)
        let line = UIFont(name: Font.faceName(.bold), size: size)!.lineHeight
        XCTAssertLessThanOrEqual(line, Rail.tabLabelHeight)
    }

    // MARK: what hides the floating bar

    func testOnlyTheShownTabHidesTheBar() {
        XCTAssertTrue(HidesTabBarKey.contribution(true, tabShown: true))
        XCTAssertFalse(HidesTabBarKey.contribution(true, tabShown: false))   // a pushed screen left open on the tab that is not shown
        XCTAssertFalse(HidesTabBarKey.contribution(false, tabShown: true))
    }

    // MARK: the Scan circle

    func testScanIsInertOnTheScanScreenAndWithABoxProblem() {
        XCTAssertFalse(Rail.scanDisabled(boxProblem: false, scanOpen: false))
        XCTAssertTrue(Rail.scanDisabled(boxProblem: true, scanOpen: false))
        XCTAssertTrue(Rail.scanDisabled(boxProblem: false, scanOpen: true))
    }

    func testTheTabBarIsCappedAtTheWidestPhone() {
        XCTAssertEqual(FloatingTabBar.maxWidth, 440)
    }
}
