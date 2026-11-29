import XCTest
@testable import PogoBox

/// Review fold 2, finding 1: every tap command the app made is checked against the current screen, whatever pace is selected.
final class TapCommandCheckTests: XCTestCase {
    func testATapCommandMadeOnAnotherScreenIsFlagged() {
        let made: [(pace: VoiceCommandFile.Pace, screen: String?)] = [(.tapNormal, "440x956 iPhone"), (.tapFast, "440x956 iPhone")]
        XCTAssertEqual(TapCommandCheck.onOtherScreens(made: made, current: "402x874 iPhone"), [.tapNormal, .tapFast])
        XCTAssertEqual(TapCommandCheck.onOtherScreens(made: made, current: "440x956 iPhone"), [])
    }

    func testARecordWithNoScreenIsFlaggedAndSwipeCommandsAreNot() {
        let made: [(pace: VoiceCommandFile.Pace, screen: String?)] = [(.tapFast, nil), (.swipeFast, "320x568 iPhone"), (.swipeNormal, nil)]
        XCTAssertEqual(TapCommandCheck.onOtherScreens(made: made, current: "440x956 iPhone"), [.tapFast])
    }

    func testRecordsUnderAnotherAccountAreChecked() {
        let accounts: [String: [(pace: VoiceCommandFile.Pace, screen: String?)]] = [
            "Main": [(.tapNormal, "440x956 iPhone")],
            "Alt": [(.tapFast, "402x874 iPhone"), (.tapNormal, "440x956 iPhone")],
        ]
        XCTAssertEqual(TapCommandCheck.onOtherScreens(accounts: accounts, current: "440x956 iPhone"), [.tapFast], "the selected account is safe, the other account's fast scan is not")
        XCTAssertEqual(TapCommandCheck.onOtherScreens(accounts: accounts, current: "402x874 iPhone"), [.tapNormal], "the 440 command is unsafe here whichever account made it")
        XCTAssertEqual(TapCommandCheck.onOtherScreens(accounts: ["Main": [(.tapNormal, "440x956 iPhone")]], current: "440x956 iPhone"), [])
    }

    func testTheWarningNamesEveryCommandAndSaysWhatToDo() throws {
        let both = try XCTUnwrap(TapCommandCheck.warning(for: [.tapNormal, .tapFast]))
        XCTAssertTrue(both.contains("\"Pogo scan\"") && both.contains("\"Pogo fast scan\""))
        XCTAssertTrue(both.contains("Do not say them on this screen"))
        XCTAssertTrue(both.contains("Settings > Accessibility > Voice Control > Commands"))
        let one = try XCTUnwrap(TapCommandCheck.warning(for: [.tapFast]))
        XCTAssertTrue(one.contains("\"Pogo fast scan\"") && !one.contains("\"Pogo scan\"") && one.contains("Do not say it"))
        XCTAssertNil(TapCommandCheck.warning(for: []))
    }

    func testATapSetMadeForAnotherScreenIsFlaggedOnAnyAccountAndNamedInTheWarning() throws {
        let records: [(kind: VoiceCommandFile.SetKind, screen: String?)] = [(.tap, "440x956 iPhone"), (.tap, "402x874 iPhone")]
        XCTAssertTrue(TapCommandCheck.setOnOtherScreens(records: records, current: "440x956 iPhone"), "another account's set made for another screen")
        XCTAssertFalse(TapCommandCheck.setOnOtherScreens(records: [(.tap, "440x956 iPhone")], current: "440x956 iPhone"))
        XCTAssertFalse(TapCommandCheck.setOnOtherScreens(records: [(.swipe, "393x852 iPhone")], current: "440x956 iPhone"), "a swipe set presses nothing")
        XCTAssertTrue(TapCommandCheck.setOnOtherScreens(records: [(.tap, nil)], current: "440x956 iPhone"), "no screen recorded counts as unsafe")
        let w = try XCTUnwrap(TapCommandCheck.warning(for: [], set: true))
        XCTAssertTrue(w.contains("\"Pogo scan 25\" to \"Pogo scan 5000\"") && w.contains("Do not say them") && w.contains("Settings > Accessibility > Voice Control > Commands"))
        XCTAssertNil(TapCommandCheck.warning(for: [], set: false))
    }

    // MARK: what "I've deleted it" clears

    func testOnlyTapRecordsForAnotherScreenAreCleared() {
        let voice: [String: [(pace: VoiceCommandFile.Pace, screen: String?)]] = [
            "Alpha": [(.tapNormal, "440x956 iPhone"), (.tapFast, "402x874 iPhone"), (.swipeFast, "402x874 iPhone"), (.swipeNormal, nil)],
            "Beta": [(.tapNormal, nil), (.tapFast, "669x951 iPhone"), (.swipeFast, "320x568 iPhone")],
        ]
        let sets: [String: [(kind: VoiceCommandFile.SetKind, screen: String?)]] = [
            "Alpha": [(.tap, "440x956 iPhone")], "Beta": [(.tap, nil)], "Gamma": [(.swipe, "402x874 iPhone")], "Delta": [(.tap, "669x951 iPhone")],
        ]
        let r = TapCommandCheck.recordsToClear(voice: voice, sets: sets, current: "669x951 iPhone")
        XCTAssertEqual(r.voice.map { "\($0.account).\($0.pace.rawValue)" }, ["Alpha.tapNormal", "Alpha.tapFast", "Beta.tapNormal"], "tap on another screen and a tap with no screen; the swipe records and Beta's tap fast for this screen stay")
        XCTAssertEqual(r.sets, ["Alpha", "Beta"], "a tap set for another or no screen; the swipe set and the set for this screen stay")
        let none = TapCommandCheck.recordsToClear(voice: voice, sets: sets, current: "440x956 iPhone")
        XCTAssertFalse(none.voice.contains { $0.account == "Alpha" && $0.pace == .tapNormal }, "a tap record for this screen is kept")
        XCTAssertFalse(none.sets.contains("Alpha"))
        let empty = TapCommandCheck.recordsToClear(voice: ["Alpha": [(.tapNormal, "440x956 iPhone"), (.swipeFast, nil)]], sets: ["Alpha": [(.tap, "440x956 iPhone")]], current: "440x956 iPhone")
        XCTAssertTrue(empty.voice.isEmpty && empty.sets.isEmpty, "nothing flagged, nothing to clear: the action has no warning to sit under")
    }

    func testClearingListsExactlyWhatTheWarningFlags() {
        let voice: [String: [(pace: VoiceCommandFile.Pace, screen: String?)]] = ["Alpha": [(.tapNormal, "440x956 iPhone"), (.swipeFast, "402x874 iPhone")], "Beta": [(.tapFast, "669x951 iPhone")]]
        let sets: [String: [(kind: VoiceCommandFile.SetKind, screen: String?)]] = ["Alpha": [(.tap, "440x956 iPhone")], "Beta": [(.swipe, "1x1 iPhone")]]
        let current = "669x951 iPhone"
        let flagged = TapCommandCheck.onOtherScreens(accounts: voice, current: current)
        let cleared = TapCommandCheck.recordsToClear(voice: voice, sets: sets, current: current)
        XCTAssertEqual(Set(cleared.voice.map { $0.pace }), Set(flagged))
        XCTAssertEqual(cleared.sets.isEmpty, !TapCommandCheck.setOnOtherScreens(records: sets.values.flatMap { $0 }, current: current))
    }

    func testFlaggedScreensAreDistinctAndKeepAMissingOne() {
        let voice: [String: [(pace: VoiceCommandFile.Pace, screen: String?)]] = ["A": [(.tapNormal, "440x956 iPhone")], "B": [(.tapFast, "440x956 iPhone"), (.swipeFast, "1x1 iPhone")]]
        let sets: [String: [(kind: VoiceCommandFile.SetKind, screen: String?)]] = ["A": [(.tap, "440x956 iPhone")]]
        XCTAssertEqual(TapCommandCheck.flaggedScreens(voice: voice, sets: sets, current: "669x951 iPhone"), ["440x956 iPhone"])
        let mixed = TapCommandCheck.flaggedScreens(voice: voice, sets: ["A": [(.tap, nil)]], current: "669x951 iPhone")
        XCTAssertEqual(mixed.count, 2)
        XCTAssertTrue(mixed.contains { $0 == nil } && mixed.contains { $0 == "440x956 iPhone" })
        XCTAssertTrue(TapCommandCheck.flaggedScreens(voice: voice, sets: sets, current: "440x956 iPhone").isEmpty)
    }

    // MARK: the warning's words

    func testTheWarningNamesTheScreenItWasMadeForAndThisOne() throws {
        let w = try XCTUnwrap(TapCommandCheck.warning(for: [.tapNormal], screens: ["440x956 iPhone"], current: "669x951 iPhone", tapAvailable: false))
        XCTAssertEqual(w, "This command was made for a 440 x 956 iPhone screen, and this screen is 669 x 951: \"Pogo scan\". Do not say it on this screen: the taps are placed for the other screen and can press a button in the game. Delete it in Settings > Accessibility > Voice Control > Commands. This screen uses the swipe commands (the \"Pogo scan\" set) instead.")
        let pad = try XCTUnwrap(TapCommandCheck.warning(for: [.tapFast], screens: ["1032x1376 iPad"], current: "440x956 iPhone"))
        XCTAssertTrue(pad.contains("made for a 1032 x 1376 iPad screen, and this screen is 440 x 956:"))
    }

    func testMixedOrMissingScreensAreNotGuessed() throws {
        for screens in [["440x956 iPhone", "402x874 iPhone"] as [String?], [nil], ["440x956 iPhone", nil], ["garbled"], []] {
            let w = try XCTUnwrap(TapCommandCheck.warning(for: [.tapNormal, .tapFast], screens: screens, current: "669x951 iPhone"))
            XCTAssertTrue(w.hasPrefix("These commands were made for another screen: \"Pogo scan\" and \"Pogo fast scan\"."), "\(screens)")
            XCTAssertFalse(w.contains("this screen is"))
        }
    }

    func testTheClosingSentenceFollowsWhetherTapCommandsCanBeMadeHere() throws {
        let tap = try XCTUnwrap(TapCommandCheck.warning(for: [.tapFast], screens: ["402x874 iPhone"], current: "440x956 iPhone", tapAvailable: true))
        XCTAssertTrue(tap.hasSuffix("Voice Control > Commands, then make the command again here."))
        XCTAssertFalse(tap.contains("swipe commands"))
        let swipe = try XCTUnwrap(TapCommandCheck.warning(for: [.tapFast], screens: ["402x874 iPhone"], current: "466x678 iPhone", tapAvailable: false))
        XCTAssertTrue(swipe.hasSuffix("Voice Control > Commands. This screen uses the swipe commands (the \"Pogo scan\" set) instead."))
        XCTAssertFalse(swipe.contains("make the command again"))
        for w in [tap, swipe] { XCTAssertTrue(w.contains("Do not say it on this screen: the taps are placed for the other screen and can press a button in the game.")) }
        XCTAssertEqual(TapCommandCheck.warning(for: [.tapFast]), TapCommandCheck.warning(for: [.tapFast], screens: [], current: nil, tapAvailable: true), "the defaults keep the old behaviour")
    }

    func testTheActionLabelAndConfirmationFollowTheWarning() throws {
        XCTAssertEqual(TapCommandCheck.deletedLabel(paces: [.tapFast], set: false), "I've deleted it")
        XCTAssertEqual(TapCommandCheck.deletedLabel(paces: [.tapFast, .tapNormal], set: false), "I've deleted them")
        XCTAssertEqual(TapCommandCheck.deletedLabel(paces: [], set: true), "I've deleted them", "the set is several commands")
        let one = try XCTUnwrap(TapCommandCheck.deletedConfirmation(for: [.tapFast]))
        XCTAssertEqual(one, "\"Pogo fast scan\". Pogo Assist cannot see Voice Control, so it is taking your word. Confirm only if it no longer appears in Settings > Accessibility > Voice Control > Commands.")
        let many = try XCTUnwrap(TapCommandCheck.deletedConfirmation(for: [.tapNormal], set: true))
        XCTAssertTrue(many.hasPrefix("\"Pogo scan\" and the \"Pogo scan\" set (\"Pogo scan 25\" to \"Pogo scan 5000\")."))
        XCTAssertTrue(many.contains("they no longer appear"))
        XCTAssertNil(TapCommandCheck.deletedConfirmation(for: []))
    }
}
