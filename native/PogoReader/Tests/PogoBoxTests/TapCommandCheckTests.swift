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
        XCTAssertTrue(both.contains("\"Pogo scan\" and \"Pogo fast scan\"") && both.contains("Do not say them on this screen"))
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
        XCTAssertTrue(w.contains("\"Pogo scan 25\" to \"Pogo scan 5000\"") && w.contains("Do not say them"))
        XCTAssertNil(TapCommandCheck.warning(for: [], set: false))
    }

    // MARK: what "I've deleted it" clears

    private let older = Date(timeIntervalSince1970: 1_000_000), newer = Date(timeIntervalSince1970: 2_000_000)

    func testOnlyTapRecordsForAnotherScreenAreCleared() {
        let voice: [String: [(pace: VoiceCommandFile.Pace, screen: String?)]] = [
            "Alpha": [(.tapNormal, "440x956 iPhone"), (.tapFast, "402x874 iPhone"), (.swipeFast, "402x874 iPhone"), (.swipeNormal, nil)],
            "Beta": [(.tapNormal, nil), (.tapFast, "669x951 iPhone"), (.swipeFast, "320x568 iPhone")],
        ]
        let sets: [String: [(kind: VoiceCommandFile.SetKind, screen: String?, date: Date)]] = [
            "Alpha": [(.tap, "440x956 iPhone", older)], "Beta": [(.tap, nil, older)], "Gamma": [(.swipe, "402x874 iPhone", newer)], "Delta": [(.tap, "669x951 iPhone", newer)],
        ]
        let r = TapCommandCheck.recordsToClear(voice: voice, sets: sets, current: "669x951 iPhone")
        XCTAssertEqual(r.voice.map { "\($0.account).\($0.pace.rawValue)" }, ["Alpha.tapNormal", "Alpha.tapFast", "Beta.tapNormal"], "tap on another screen and a tap with no screen; the swipe records and Beta's tap fast for this screen stay")
        XCTAssertEqual(r.sets, ["Alpha", "Beta"], "a tap set for another or no screen; the swipe set and the set for this screen stay")
        let none = TapCommandCheck.recordsToClear(voice: voice, sets: sets, current: "440x956 iPhone")
        XCTAssertFalse(none.voice.contains { $0.account == "Alpha" && $0.pace == .tapNormal }, "a tap record for this screen is kept")
        XCTAssertFalse(none.sets.contains("Alpha"))
        let empty = TapCommandCheck.recordsToClear(voice: ["Alpha": [(.tapNormal, "440x956 iPhone"), (.swipeFast, nil)]], sets: ["Alpha": [(.tap, "440x956 iPhone", older)]], current: "440x956 iPhone")
        XCTAssertTrue(empty.voice.isEmpty && empty.sets.isEmpty, "nothing flagged, nothing to clear: the action has no warning to sit under")
    }

    func testClearingListsExactlyWhatTheWarningFlags() {
        let voice: [String: [(pace: VoiceCommandFile.Pace, screen: String?)]] = ["Alpha": [(.tapNormal, "440x956 iPhone"), (.swipeFast, "402x874 iPhone")], "Beta": [(.tapFast, "669x951 iPhone"), (.tapNormal, nil)]]
        let sets: [String: [(kind: VoiceCommandFile.SetKind, screen: String?, date: Date)]] = ["Alpha": [(.tap, "440x956 iPhone", older)], "Beta": [(.swipe, "1x1 iPhone", newer)]]
        let current = "669x951 iPhone"
        let cleared = TapCommandCheck.recordsToClear(voice: voice, sets: sets, current: current)
        let flaggedByAccount = voice.flatMap { account, records in records.filter { $0.pace.isTap && $0.screen != current }.map { "\(account).\($0.pace.rawValue)" } }
        XCTAssertEqual(Set(cleared.voice.map { "\($0.account).\($0.pace.rawValue)" }), Set(flaggedByAccount))
        XCTAssertEqual(Set(flaggedByAccount), ["Alpha.tapNormal", "Beta.tapNormal"])
        XCTAssertEqual(cleared.sets, ["Alpha"], "Beta's swipe set is this phone's, so Alpha's old tap set can go")
    }

    func testAnOldTapSetIsOnlyClearedAgainstANewerSetMadeOnThisPhone() {
        typealias Sets = [String: [(kind: VoiceCommandFile.SetKind, screen: String?, date: Date)]]
        let flagged: Sets = ["A": [(.tap, "440x956 iPhone", older)], "B": [(.tap, nil, older)]]
        let here = "669x951 iPhone"
        func cleared(_ sets: Sets, _ current: String = here) -> [String] { TapCommandCheck.recordsToClear(voice: [:], sets: sets, current: current).sets }
        XCTAssertTrue(cleared(flagged).isEmpty, "only old tap sets: nothing says this phone's set was ever made")
        XCTAssertTrue(TapCommandCheck.setOnOtherScreens(records: flagged.values.flatMap { $0 }.map { (kind: $0.kind, screen: $0.screen) }, current: here), "and it is still flagged")
        var newerSwipe = flagged; newerSwipe["C"] = [(.swipe, here, newer)]
        XCTAssertEqual(cleared(newerSwipe), ["A", "B"])
        var olderSwipe = flagged; olderSwipe["C"] = [(.swipe, here, older.addingTimeInterval(-1))]
        XCTAssertTrue(cleared(olderSwipe).isEmpty, "a swipe record older than the flagged set may have been carried over by a restore")
        var sameDate = flagged; sameDate["C"] = [(.swipe, here, older)]
        XCTAssertTrue(cleared(sameDate).isEmpty, "equal dates prove nothing")
        var newerThanOne = flagged; newerThanOne["B"] = [(.tap, nil, newer)]; newerThanOne["C"] = [(.swipe, here, older.addingTimeInterval(1))]
        XCTAssertTrue(cleared(newerThanOne).isEmpty, "it must be newer than the NEWEST flagged set")
        var withTap = flagged; withTap["C"] = [(.tap, "440x956 iPhone", newer)]
        XCTAssertEqual(cleared(withTap, "440x956 iPhone"), ["B"], "a newer tap set made for this screen is this phone's set")
        XCTAssertTrue(cleared(["A": [(.tap, "440x956 iPhone", older)], "B": [(.tap, "402x874 iPhone", newer)]]).isEmpty)
        XCTAssertTrue(TapCommandCheck.recordsToClear(voice: ["A": [(.tapFast, "440x956 iPhone")]], sets: olderSwipe, current: here).voice.count == 1, "singles do not wait for a newer set")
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

    func testLabelsAreParsedStrictly() {
        XCTAssertEqual(TapCommandCheck.parts(of: "440x956 iPhone")?.size, "440 x 956")
        XCTAssertEqual(TapCommandCheck.parts(of: "1032x1376 iPad")?.kind, "iPad")
        for bad in ["440xx956 iPhone", "x440x956 iPhone", "440\u{0301}x956 iPhone", "4️⃣40x956 iPhone", "440x956x iPhone", "440x iPhone", "x956 iPhone", "440x956  iPhone", " 440x956 iPhone", "440x956 iPhone ", "440x956", "440x956 Watch", "４４０x956 iPhone", "44a0x956 iPhone", "-440x956 iPhone", "٤٤٠x956 iPhone", ""] {
            XCTAssertNil(TapCommandCheck.parts(of: bad), "\"\(bad)\"")
        }
    }

    // MARK: the warning's words

    private let safety = "the taps are placed for the other screen and can press a button in the game."
    private let setPhrases = "the old tap set (\"Pogo scan 25\" to \"Pogo scan 5000\")"

    func testOneSingleCommandOnOneKnownScreen() throws {
        let w = try XCTUnwrap(TapCommandCheck.warning(for: [.tapNormal], screens: ["440x956 iPhone"], current: "669x951 iPhone"))
        XCTAssertEqual(w, "This command was made for another screen, 440 x 956: \"Pogo scan\". This screen is 669 x 951. Do not say it on this screen: \(safety) Delete \"Pogo scan\" and its gesture \"Amber lantern\" in Settings > Accessibility > Voice Control > Commands. Leave \"Pogo scan 25\" and the other numbered commands. The commands for this phone come from Get ready to scan, step 2.")
    }

    func testTwoSingleCommands() throws {
        let w = try XCTUnwrap(TapCommandCheck.warning(for: [.tapNormal, .tapFast], screens: ["440x956 iPhone"], current: "669x951 iPhone"))
        XCTAssertEqual(w, "These commands were made for another screen, 440 x 956: \"Pogo scan\" and \"Pogo fast scan\". This screen is 669 x 951. Do not say them on this screen: \(safety) Delete \"Pogo scan\" and \"Pogo fast scan\" and their gestures \"Amber lantern\" and \"Silver compass\" in Settings > Accessibility > Voice Control > Commands. Leave \"Pogo scan 25\" and the other numbered commands. The commands for this phone come from Get ready to scan, step 2.")
    }

    func testTheSetAloneIsReplacedNotDeleted() throws {
        let w = try XCTUnwrap(TapCommandCheck.warning(for: [], set: true, screens: ["440x956 iPhone"], current: "669x951 iPhone"))
        XCTAssertEqual(w, "These commands were made for another screen, 440 x 956: \(setPhrases). This screen is 669 x 951. Do not say them on this screen: \(safety) Get the commands on this phone (Get ready to scan, step 2) and import them: they replace the old set.")
        XCTAssertFalse(w.contains("Delete"), "the set's phrases may be the valid set once this phone's is imported")
    }

    func testASingleAndTheSetGetBothRemediesSinglesFirst() throws {
        let w = try XCTUnwrap(TapCommandCheck.warning(for: [.tapFast], set: true, screens: ["440x956 iPhone"], current: "669x951 iPhone"))
        XCTAssertEqual(w, "These commands were made for another screen, 440 x 956: \"Pogo fast scan\" and \(setPhrases). This screen is 669 x 951. Do not say them on this screen: \(safety) Delete \"Pogo fast scan\" and its gesture \"Silver compass\" in Settings > Accessibility > Voice Control > Commands. Leave \"Pogo scan 25\" and the other numbered commands. Get the commands on this phone (Get ready to scan, step 2) and import them: they replace the old set.")
        XCTAssertFalse(w.contains("Delete \"Pogo scan 25"), "never the set's phrases")
    }

    func testMixedMissingUnparsableAndSameSizeScreensAreNotGuessed() throws {
        let cases: [(screens: [String?], current: String)] = [(["440x956 iPhone", "402x874 iPhone"], "669x951 iPhone"), ([nil], "669x951 iPhone"), (["440x956 iPhone", nil], "669x951 iPhone"),
                                                              (["garbled"], "669x951 iPhone"), ([], "669x951 iPhone"), (["440x956 iPad"], "440x956 iPhone"), (["440x956 iPhone"], "garbled")]
        for c in cases {
            let w = try XCTUnwrap(TapCommandCheck.warning(for: [.tapNormal, .tapFast], screens: c.screens, current: c.current))
            XCTAssertTrue(w.hasPrefix("These commands were made for another screen: \"Pogo scan\" and \"Pogo fast scan\". Do not say them on this screen: "), "\(c)")
            XCTAssertFalse(w.contains("This screen is"), "\(c)")
        }
    }

    func testTheOldClosingSentencesAreGone() throws {
        for w in [TapCommandCheck.warning(for: [.tapFast], screens: ["402x874 iPhone"], current: "440x956 iPhone"), TapCommandCheck.warning(for: [], set: true)] {
            XCTAssertFalse(try XCTUnwrap(w).contains("make the command again"))
            XCTAssertFalse(try XCTUnwrap(w).contains("swipe commands"))
        }
    }

    func testTheActionAndConfirmationFollowWhatIsCleared() throws {
        XCTAssertEqual(TapCommandCheck.doneLabel, "I've done that")
        XCTAssertEqual(TapCommandCheck.confirmTitle, "Have you done this?")
        XCTAssertEqual(TapCommandCheck.confirmButton, "Yes, done")
        XCTAssertEqual(TapCommandCheck.deletedConfirmation(for: [.tapNormal]), "Pogo Assist cannot see Voice Control, so it is taking your word. Confirm only if \"Pogo scan\" and \"Amber lantern\" no longer appear in Settings > Accessibility > Voice Control > Commands.")
        XCTAssertEqual(TapCommandCheck.deletedConfirmation(for: [.tapNormal, .tapFast]), "Pogo Assist cannot see Voice Control, so it is taking your word. Confirm only if \"Pogo scan\", \"Pogo fast scan\", \"Amber lantern\" and \"Silver compass\" no longer appear in Settings > Accessibility > Voice Control > Commands.")
        XCTAssertEqual(TapCommandCheck.deletedConfirmation(for: [], set: true), "Pogo Assist cannot see Voice Control, so it is taking your word. Confirm only if you have imported the commands made on this phone since the old ones.")
        XCTAssertEqual(TapCommandCheck.deletedConfirmation(for: [.tapNormal], set: true), "Pogo Assist cannot see Voice Control, so it is taking your word. Confirm only if \"Pogo scan\" and \"Amber lantern\" no longer appear in Settings > Accessibility > Voice Control > Commands, and you have imported the commands made on this phone since the old ones.")
        XCTAssertNil(TapCommandCheck.deletedConfirmation(for: []))
    }
}
