import XCTest

/// My Pokémon on a wide screen lays the list and the Pokémon page side by side (`BoxSplit`): a copy is chosen, not pushed, and "See all" covers the list in place. These let a
/// test that opens a copy and leaves it again run the same way on a phone, where Back pops the pushed screens, and on a wide iPad, where Close and the copies list's Back do.
extension XCUIApplication {
    /// The split is showing: one of its right-pane states is on screen (nothing open, a species open, or a copy chosen). Ask when My Pokémon is the screen showing.
    var splitActive: Bool {
        ["box-split-placeholder", "box-split-species", "box-split-close"].contains { descendants(matching: .any)[$0].exists }
    }

    /// Leaves an opened copy's page: Back on a phone, Close in the split (the list, or the species' copies, stays as it was).
    func leavePage() {
        if splitActive { buttons["box-split-close"].tap() } else { buttons["Back"].tap() }
    }

    /// Leaves a species' copies list for My Pokémon's list: Back on a phone, the copies list's own Back in the split.
    func leaveCopies() {
        if splitActive { buttons["box-split-copies-back"].tap() } else { buttons["Back"].tap() }
    }

    /// The horizontal middle of My Pokémon's list: the screen's on a phone, the list pane's in the split. A species row is the measure: its card has equal margins either side
    /// (the search field's text box has not, with its icon and clear button).
    /// Where a drag on the list starts, as a fraction of the screen's width: the middle on a phone (as it always was), the list pane's middle in the split.
    var listDX: CGFloat { splitActive ? listCentreX / frame.width : 0.5 }

    var listCentreX: CGFloat { buttons.matching(identifier: "species-row").firstMatch.frame.midX }
}
