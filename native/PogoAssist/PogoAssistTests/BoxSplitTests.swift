import XCTest
import SwiftUI
import PogoBox
@testable import PogoAssist

final class BoxSplitTests: XCTestCase {
    func testTheListPaneIs380OnTheDuoAndGrowsToACap() {
        XCTAssertEqual(BoxSplit.listWidth(container: 867), 380)   // the opened Duo held wide
        XCTAssertEqual(BoxSplit.listWidth(container: 800), 380)
        XCTAssertEqual(BoxSplit.listWidth(container: 834), 380)   // iPad 11-inch portrait
        XCTAssertEqual(BoxSplit.listWidth(container: 960), 384)
        XCTAssertEqual(BoxSplit.listWidth(container: 1040), 416)  // the widest the tabs get (`WideLayout.columnMax`)
        XCTAssertEqual(BoxSplit.listWidth(container: 1366), 420)  // a 13-inch iPad in landscape, if the column were lifted: capped
        XCTAssertLessThanOrEqual(BoxSplit.listWidth(container: 5000), BoxSplit.listMax)
    }

    func testThePagePaneKeepsRoomForSixTabsOnTheDuo() {
        // The page pane is the rest of the width less the trailing margin: about 470 pt on the Duo, where the six tabs need about 450.
        let pane = 867 - BoxSplit.listWidth(container: 867) - BoxSplit.trailingMargin
        XCTAssertGreaterThanOrEqual(pane, 470)
    }

    func testTheSplitAppliesOnlyWhereTheTabsLayOutWide() {
        // `BoxView` splits on `\.wideLayout`, which the root sets from `WideLayout.lays`.
        XCTAssertTrue(WideLayout.lays(wide: WideLayout.isWide(867), typeSize: .large))
        XCTAssertFalse(WideLayout.lays(wide: WideLayout.isWide(669), typeSize: .large))   // the Duo open, turned tall
        XCTAssertFalse(WideLayout.lays(wide: WideLayout.isWide(382), typeSize: .large))   // folded
        XCTAssertFalse(WideLayout.lays(wide: WideLayout.isWide(867), typeSize: .accessibility1))
    }

    private let exists: (String) -> Bool = { ["a", "b"].contains($0) }

    func testChoosingAndClosing() {
        var s = BoxSplitState()
        s.choose(CopyRoute(id: "a", league: "gl"))
        XCTAssertEqual(s.chosenId, "a")
        s.choose(CopyRoute(id: "b", league: nil))
        XCTAssertEqual(s.chosenId, "b", "another copy swaps the page")
        s.close()
        XCTAssertNil(s.chosen)
    }

    func testClosingTheCopiesListKeepsTheChoice() {
        var s = BoxSplitState()
        let route = SpeciesRoute(title: "Moltres", query: .none, chip: .all)
        s.openCopies(route)
        s.choose(CopyRoute(id: "a", league: nil))
        s.closeCopies()
        XCTAssertNil(s.copies)
        XCTAssertEqual(s.chosenId, "a")
    }

    func testAChoiceGoesWhenItsPokemonIsGone() {
        var s = BoxSplitState()
        s.choose(CopyRoute(id: "a", league: nil))
        s.reconcile(exists: exists)
        XCTAssertEqual(s.chosenId, "a", "a copy that is still in the box stays")
        s.reconcile(exists: { _ in false })
        XCTAssertNil(s.chosen, "deleted, or not in the box after a scan or an import")
    }

    func testReconcileKeepsAChoiceAndACopiesListWhoseCopyIsStillInTheBox() {
        // The state has no notion of the layout: a fold reaches it only as a reconcile, which drops nothing while the copy is in the box. That the view keeps the list's
        // place and hides the split while narrow is in `BoxView` and is not pinned by a test (no test can change the window's width).
        var s = BoxSplitState()
        let route = SpeciesRoute(title: "Moltres", query: .none, chip: .all)
        s.openCopies(route)
        s.choose(CopyRoute(id: "a", league: "gl"))
        let before = s
        s.reconcile(exists: exists)
        XCTAssertEqual(s, before)
        XCTAssertEqual(s.copies, route)
        XCTAssertEqual(s.chosenId, "a")
    }

    func testADeletedCopyIsDroppedButTheCopiesListStays() {
        // The copies list closes itself when it has no copies left (`SpeciesListView`), also when it is put back empty after a fold; the state does not decide that.
        var s = BoxSplitState()
        s.openCopies(SpeciesRoute(title: "Moltres", query: .none, chip: .all))
        s.choose(CopyRoute(id: "a", league: nil))
        s.reconcile(exists: { _ in false })
        XCTAssertNil(s.chosen)
        XCTAssertNotNil(s.copies)
    }

    private let moltres = SpeciesRoute(title: "Moltres", query: .none, chip: .all)

    func testScreensPushedWhileNarrowMoveIntoTheSplit() {
        var s = BoxSplitState()
        s.adopt([.copies(moltres), .copy(CopyRoute(id: "a", league: "gl"))])
        XCTAssertEqual(s.copies, moltres)
        XCTAssertEqual(s.chosen, CopyRoute(id: "a", league: "gl"), "the page, with its league")
        s.adopt([.copy(CopyRoute(id: "b", league: nil))])
        XCTAssertNil(s.copies, "what was kept from before gives way to what was pushed")
        XCTAssertEqual(s.chosenId, "b")
        s.adopt([.copies(moltres)])
        XCTAssertNil(s.chosen)
        XCTAssertEqual(s.copies, moltres)
    }

    func testAPushedCopyDeletedBeforeTheWindowTurnedWideIsDropped() {
        var s = BoxSplitState()
        s.adopt([.copies(moltres), .copy(CopyRoute(id: "a", league: nil))])
        s.reconcile(exists: { _ in false })
        XCTAssertNil(s.chosen)
        XCTAssertEqual(s.copies, moltres)
    }

    func testAPushedPageMovesWithTheLeagueItShowsNow() {
        let list = PushedRoute.copies(moltres)
        var p = PushedStack()
        p.appeared(list); p.appeared(.copy(CopyRoute(id: "a", league: "gl")))
        XCTAssertEqual(p.adopted, [list, .copy(CopyRoute(id: "a", league: "gl"))], "untouched, the league it was opened with")
        p.showing(id: "a", league: "ul")
        XCTAssertEqual(p.adopted, [list, .copy(CopyRoute(id: "a", league: "ul"))])
        p.showing(id: "a", league: nil)   // off the PvP tab
        XCTAssertEqual(p.adopted, [list, .copy(CopyRoute(id: "a", league: nil))])
        XCTAssertEqual(p.routes.count, 2, "what the page shows does not change the stack's depth")
        p.popped(toDepth: 1)
        p.appeared(.copy(CopyRoute(id: "a", league: nil)))   // pushed afresh: it starts from its own route
        XCTAssertEqual(p.adopted, [list, .copy(CopyRoute(id: "a", league: nil))])
        p.showing(id: "a", league: "ml")
        p.popped(toDepth: 0)
        p.appeared(.copy(CopyRoute(id: "a", league: nil)))
        XCTAssertEqual(p.adopted, [.copy(CopyRoute(id: "a", league: nil))], "nothing is remembered once the stack is empty")
    }

    func testSomethingOpenOnAPushedScreenIsRememberedUntilItCloses() {
        var p = PushedStack()
        p.appeared(.copies(moltres))
        p.setBusy("copies", true); p.setBusy("page", true)
        p.setBusy("copies", false)
        XCTAssertEqual(p.busy, ["page"])
        p.setBusy("page", false)
        XCTAssertTrue(p.busy.isEmpty)
        p.setBusy("page", true)
        p.popped(toDepth: 0)
        XCTAssertTrue(p.busy.isEmpty, "a screen that is gone holds nothing")
    }

    func testThePushedStackFollowsAppearingAndPopping() {
        let list = PushedRoute.copies(moltres), page = PushedRoute.copy(CopyRoute(id: "a", league: nil))
        var p = PushedStack()
        p.appeared(list); p.appeared(page)
        XCTAssertEqual(p.routes, [list, page])
        p.appeared(list)   // the page was popped and the list is on show again
        XCTAssertEqual(p.routes, [list])
        p.appeared(page)
        p.popped(toDepth: 1)
        XCTAssertEqual(p.routes, [list])
        p.popped(toDepth: 0)
        XCTAssertEqual(p.routes, [])
        p.popped(toDepth: 0)
        XCTAssertEqual(p.routes, [])
    }

    func testAnotherAccountStartsEmpty() {
        var s = BoxSplitState()
        s.openCopies(SpeciesRoute(title: "Moltres", query: .none, chip: .all))
        s.choose(CopyRoute(id: "a", league: nil))
        s.accountChanged()
        XCTAssertEqual(s, BoxSplitState())
    }

    func testARowFadesOnlyWhileThereIsMoreToScroll() {
        XCTAssertFalse(SideScroll.hasMore(contentMaxX: 300, width: 332))
        XCTAssertFalse(SideScroll.hasMore(contentMaxX: 332, width: 332))
        XCTAssertFalse(SideScroll.hasMore(contentMaxX: 332.5, width: 332), "a rounding sliver is not more")
        XCTAssertTrue(SideScroll.hasMore(contentMaxX: 560, width: 332))
        XCTAssertTrue(SideScroll.hasMore(contentMaxX: 400, width: 332), "still more when scrolled part way")
    }

    func testALateDeleteLeavesACopyChosenAfterwards() {
        // Copy a is deleted while b is already the chosen one: the box change (`reconcile`) leaves b alone. This pins that rule; that the page itself no longer calls Close on a
        // delete is in `PokemonDetailView`'s confirmation closure and is not pinned by a test.
        var s = BoxSplitState()
        s.choose(CopyRoute(id: "b", league: nil))
        s.reconcile(exists: { $0 != "a" })
        XCTAssertEqual(s.chosenId, "b")
        s.reconcile(exists: { $0 != "b" })
        XCTAssertNil(s.chosen)
    }

    func testAPickedCopyThatIsGoneIsNoLongerPicked() {
        XCTAssertEqual(SpeciesListView.surviving(["a", "b"], members: ["b", "c"]), ["b"])
        XCTAssertEqual(SpeciesListView.surviving(["a"], members: ["b"]), [])
        XCTAssertEqual(SpeciesListView.surviving([], members: ["b"]), [])
    }

    func testThePaneNamesOnlyASpeciesThatIsInTheList() {
        let route = SpeciesRoute(title: "Moltres", query: .none, chip: .all)
        XCTAssertEqual(BoxSplit.paneSpecies(copies: route, opened: nil, shown: []), "Moltres", "the copies list is showing it")
        XCTAssertEqual(BoxSplit.paneSpecies(copies: nil, opened: "Applin", shown: ["Applin", "Abra"]), "Applin")
        XCTAssertNil(BoxSplit.paneSpecies(copies: nil, opened: "Applin", shown: ["Abra"]), "a search or chip hides it, or its last copy is gone")
        XCTAssertNil(BoxSplit.paneSpecies(copies: nil, opened: "Applin", shown: []), "the list is not built yet")
        XCTAssertNil(BoxSplit.paneSpecies(copies: nil, opened: nil, shown: ["Abra"]))
    }

    func testARowFadesAtItsStartOnlyOnceScrolledPastIt() {
        XCTAssertFalse(SideScroll.hasMoreBefore(contentMinX: 0))
        XCTAssertFalse(SideScroll.hasMoreBefore(contentMinX: -0.5))
        XCTAssertTrue(SideScroll.hasMoreBefore(contentMinX: -40))
    }
}
