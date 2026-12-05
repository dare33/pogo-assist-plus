import Foundation
import XCTest
@testable import PogoBox
import PogoReader

/// CP text misread (leading digits lost, one digit swapped) while the HP and the bars were read correctly. Fixtures/duo-cp-misreads are five live scans of one box on the Duo (readings and ticks only,
/// the replay log shape; d and e are two more scans of the same box, 5 Dec) and the 28 Pokemon they hold, checked by eye (`duo-truth.json`). Rules A to D: `RefineDigits.swift` and `recoverLeadingDigit`.
final class DuoCpMisreadTests: XCTestCase {
    private let hint = PagingHint(pagedByCommand: true, expectedPeriod: 1.6, joinExtraSeconds: VoiceCommandFile.joinExtraSeconds)
    private let gm = try! GameMaster.bundled()
    private let logs = ["duo-scan-a", "duo-scan-b", "duo-scan-c", "duo-scan-d", "duo-scan-e"]

    private func process(_ name: String) throws -> Refine.Refined {
        let loaded = try ReplayReadings.load(url: Fixture.url("duo-cp-misreads/\(name).replay.jsonl"))
        let base = try sharedEngine.finish(readings: loaded.readings)
        return try Refine.apply(to: base, readings: loaded.readings, ticks: loaded.ticks, engine: sharedEngine, paging: hint)
    }

    private struct Truth: Decodable { var name: String; var cp: Int; var hp: Int; var ivs: IVs }
    private func truth() throws -> [Truth] {
        struct File: Decodable { var rows: [Truth] }
        return try JSONDecoder().decode(File.self, from: Data(contentsOf: Fixture.url("duo-cp-misreads/duo-truth.json"))).rows
    }
    /// Mega Staraptor 4382 and Staraptor 3111 are the same Pokemon (the card shows the Mega form in two of the scans and not in the third); the other rules do not touch it.
    private func key(_ name: String, _ cp: Int, _ hp: Int?, _ ivs: IVs?) -> String {
        if name == "Staraptor" && cp == 3111 { return key("Mega Staraptor", 4382, hp, ivs) }
        return "\(name) \(cp) \(hp.map(String.init) ?? "?") \(ivs.map { "\($0.atk)/\($0.def)/\($0.hp)" } ?? "?")"
    }

    private func row(_ r: Refine.Refined, _ name: String, hp: Int, bars: IVs) throws -> ScanRow {
        try XCTUnwrap(r.scan.rows.first { $0.display == name && $0.hp == hp && ($0.ivsRead == bars) })
    }

    // MARK: the four real rows

    /// Dragonite, readings CP 2659 then 2650, HP 146, bars 15/12/10: 2650 needs the bars changed, 2659 fits them (rule A). The JavaScript tries equally ranked reads latest first and keeps the
    /// first that fits within a notch (`resolveRow`, tier <= 1), so the bent 2650 won.
    func testAReadThatFitsBeatsOneThatNeedsTheBarsChanged() throws {
        let r = try process("duo-scan-c")
        let d = try row(r, "Dragonite", hp: 146, bars: IVs(atk: 15, def: 12, hp: 10))
        XCTAssertEqual(d.cp, 2659); XCTAssertEqual(d.solveStatus, "exact"); XCTAssertEqual(d.ivs, IVs(atk: 15, def: 12, hp: 10))
        XCTAssertTrue(d.flags.contains("cp-chosen-2659-over-2650"), "\(d.flags)")
        XCTAssertFalse(d.flags.contains { $0.hasPrefix("ivs-corrected") })
        XCTAssertEqual(r.changes.filter { $0.kind == .cpChosenByFit }.count, 1)
    }

    /// Rayquaza read 4252, 262 and 1262 (HP 190, bars 13/12/14): no read fits, the digits they offer make 4262 (rule B).
    func testTheDigitsTheReadingsOfferMakeTheCpThatFits() throws {
        let r = try process("duo-scan-c")
        let q = try row(r, "Rayquaza", hp: 190, bars: IVs(atk: 13, def: 12, hp: 14))
        XCTAssertEqual(q.cp, 4262); XCTAssertEqual(q.solveStatus, "exact"); XCTAssertEqual(q.ivs, IVs(atk: 13, def: 12, hp: 14))
        XCTAssertTrue(q.flags.contains("cp-recovered:4262-from-4252"), "\(q.flags)")
        XCTAssertFalse(q.flags.contains { $0.hasPrefix("ivs-corrected") || $0.hasPrefix("cp-chosen") })
    }

    /// Zapdos read once as 3543 (HP 175, bars 14/15/15): the bars fit 3543 only as 27 other sets, and fit 3513 as read (rule C).
    func testOneSwappedDigitFitsTheBarsAsRead() throws {
        let r = try process("duo-scan-c")
        let z = try row(r, "Zapdos", hp: 175, bars: IVs(atk: 14, def: 15, hp: 15))
        XCTAssertEqual(z.cp, 3513); XCTAssertEqual(z.solveStatus, "exact"); XCTAssertEqual(z.ivs, IVs(atk: 14, def: 15, hp: 15))
        XCTAssertTrue(z.flags.contains("cp-recovered:3513-from-3543"), "\(z.flags)")
        XCTAssertFalse(z.flags.contains { $0.hasPrefix("ambiguous-ivs") })
    }

    /// Dragonite read once as "55" (HP 147, bars 13/14/12) with "CP8/65" on the frame beside it: two digits lost in front of 65 (rule D).
    func testTwoLeadingDigitsLostOnAShortRead() throws {
        let r = try process("duo-scan-b")
        let d = try row(r, "Dragonite", hp: 147, bars: IVs(atk: 13, def: 14, hp: 12))
        XCTAssertEqual(d.cp, 2665); XCTAssertEqual(d.solveStatus, "exact")
        XCTAssertTrue(d.flags.contains("cp-recovered:2665-from-65"), "\(d.flags)")
        XCTAssertFalse(d.flags.contains("no-level-fits"))
        // without the readings beside it the lone "55" has no 65 to go on, and the row is left as it was
        var loaded = try ReplayReadings.load(url: Fixture.url("duo-cp-misreads/duo-scan-b.replay.jsonl"))
        loaded.readings.removeAll { $0.cp == nil && $0.cpText.contains("65") && $0.hp?.max == 147 }
        let base = try sharedEngine.finish(readings: loaded.readings)
        let alone = try Refine.apply(to: base, readings: loaded.readings, ticks: loaded.ticks, engine: sharedEngine, paging: hint)
        let left = try XCTUnwrap(alone.scan.rows.first { $0.display == "Dragonite" && $0.hp == 147 && $0.ivsRead == IVs(atk: 13, def: 14, hp: 12) })
        XCTAssertEqual(left.cp, 55); XCTAssertTrue(left.flags.contains("no-level-fits"), "\(left.flags)")
    }

    // MARK: all 28 rows

    func testEveryRowOfThe28IsTheTruthInAllFiveScans() throws {
        let want = try truth().map { key($0.name, $0.cp, $0.hp, $0.ivs) }.sorted()
        XCTAssertEqual(want.count, 28)
        for name in logs {
            let rows = try process(name).scan.rows
            XCTAssertEqual(rows.map { key($0.display, $0.cp, $0.hp, $0.ivs) }.sorted(), want, name)
        }
    }

    /// A row changed by A, B, C or D's new paths is a CHECK ("To check"), never a note: `cp-chosen` and `cp-recovered` are only notes on an exact row, so the rules add `cp-inferred`.
    func testEveryChangedRowIsACheckWithTextThatSaysItWasWorkedOut() throws {
        var seen = 0
        for name in logs {
            let out = try process(name)
            for c in out.changes where c.kind == .cpRecovered || c.kind == .cpChosenByFit {
                let row = try XCTUnwrap(out.scan.rows.first { $0.index == c.rowIndex }, name)
                seen += 1
                XCTAssertEqual(row.solveStatus, "exact", "\(name) row \(row.index)")
                XCTAssertTrue(row.needsCheck, "\(name) row \(row.index): \(row.flags)")
                let inferred = try XCTUnwrap(row.checkFlags.first { $0.hasPrefix("cp-inferred:") }, "\(name) row \(row.index): \(row.flags)")
                let text = FlagInfo.explain(inferred)
                XCTAssertTrue(text.contains("worked out") && text.contains("not read") && text.contains("Check it in the game"), text)
                XCTAssertEqual(FlagInfo.field(of: inferred), .cp)
                XCTAssertTrue(out.scan.review.contains { $0.index == row.index && $0.flags.contains(inferred) })
            }
        }
        XCTAssertEqual(seen, 8, "rayquaza, zapdos and dragonite in scan c, dragonite in scan b; rayquaza and a dragonite in scan d, two dragonites in scan e")
    }

    /// A row the JavaScript solved exactly is never given another CP by these rules.
    func testARowThatFitsAsReadIsNeverTouched() throws {
        for name in logs {
            let loaded = try ReplayReadings.load(url: Fixture.url("duo-cp-misreads/\(name).replay.jsonl"))
            let base = try sharedEngine.finish(readings: loaded.readings)
            let out = try process(name)
            for b in base.rows where b.solveStatus == "exact" {
                let first = b.frames.first?.frame
                let same = out.scan.rows.first { $0.frames.first?.frame == first }
                XCTAssertEqual(same?.cp, b.cp, "\(name): \(b.display) \(b.cp)")
                XCTAssertFalse(same?.flags.contains { $0.hasPrefix("cp-recovered:") && !b.flags.contains($0) } ?? false, "\(name): \(b.display) \(b.cp)")
            }
        }
    }

    // MARK: the two scans of 5 Dec: four rows the first rules missed

    private func refineEdited(_ name: String, _ edit: (inout [FrameReading]) -> Void) throws -> (base: ScanResult, out: Refine.Refined) {
        var loaded = try ReplayReadings.load(url: Fixture.url("duo-cp-misreads/\(name).replay.jsonl"))
        edit(&loaded.readings)
        let base = try sharedEngine.finish(readings: loaded.readings)
        return (base, try Refine.apply(to: base, readings: loaded.readings, ticks: loaded.ticks, engine: sharedEngine, paging: hint))
    }

    /// The digit 6 read as 8 (Rayquaza "CP4 282", scan d), and as 1 or 4 on the one full-length read of a row whose other read is a short tail ("CP2165" beside "55", "CP2179" beside "79", "CP2459" beside "59"):
    /// the three new confusion pairs, and rule C's start from the full-length read.
    func testTheFourRowsOfTheScansOf5DecAreWorkedOut() throws {
        let cases: [(String, String, Int, IVs, Int, String, Int)] = [
            ("duo-scan-d", "Rayquaza", 190, IVs(atk: 13, def: 12, hp: 14), 4262, "cp-recovered:4262-from-4282", 4282),
            ("duo-scan-d", "Dragonite", 147, IVs(atk: 13, def: 14, hp: 12), 2665, "cp-recovered:2665-from-2165", 55),
            ("duo-scan-e", "Dragonite", 149, IVs(atk: 12, def: 15, hp: 15), 2679, "cp-recovered:2679-from-2179", 79),
            ("duo-scan-e", "Dragonite", 146, IVs(atk: 15, def: 12, hp: 10), 2659, "cp-recovered:2659-from-2459", 59),
        ]
        for (log, name, hp, bars, cp, flag, before) in cases {
            let r = try process(log)
            let row = try row(r, name, hp: hp, bars: bars)
            XCTAssertEqual(row.cp, cp, "\(log) \(name) \(hp)"); XCTAssertEqual(row.solveStatus, "exact")
            XCTAssertTrue(row.flags.contains(flag), "\(log) \(name): \(row.flags)")
            XCTAssertTrue(row.needsCheck, "\(log) \(name): \(row.flags)")
            XCTAssertNotNil(row.checkFlags.first { $0.hasPrefix("cp-inferred:\(cp)-from-") }, "\(log) \(name): \(row.flags)")
            XCTAssertFalse(row.flags.contains("no-level-fits") || row.flags.contains { $0.hasPrefix("ambiguous-ivs") })
            // and what the solver alone had: a wrong CP (Rayquaza 4282, the three Dragonites a two-digit tail)
            let loaded = try ReplayReadings.load(url: Fixture.url("duo-cp-misreads/\(log).replay.jsonl"))
            let base = try sharedEngine.finish(readings: loaded.readings)
            XCTAssertTrue(base.rows.contains { $0.display == name && $0.hp == hp && $0.cp == before }, "\(log) \(name)")
        }
    }

    /// Two DIFFERENT full-length reads ("CP2165" and "CP2465", the row's own CP the tail "55"): which one the swap starts from is not ours to choose, so C's full-length path does nothing.
    func testTwoDistinctFullLengthReadsChangeNothing() throws {
        let (base, out) = try refineEdited("duo-scan-d") { rs in
            let i = rs.firstIndex { $0.hp?.max == 147 && $0.cpText == "CP2165" }!
            var more = rs[i]; more.frame = "extra1"; more.time = rs[i].time! + 0.05; more.cp = 2465; more.cpText = "CP2465"; more.cpReads = [2465]
            rs.insert(more, at: i + 1)
        }
        let b = try XCTUnwrap(base.rows.first { $0.display == "Dragonite" && $0.hp == 147 })
        XCTAssertTrue(b.flags.contains("no-level-fits"), "\(b.flags)")
        XCTAssertLessThan(b.cp, 100)
        let o = try XCTUnwrap(out.scan.rows.first { $0.display == "Dragonite" && $0.hp == 147 })
        XCTAssertEqual(o.cp, b.cp); XCTAssertTrue(o.flags.contains("no-level-fits"), "\(o.flags)")
        XCTAssertFalse(o.flags.contains { $0.hasPrefix("cp-recovered") || $0.hasPrefix("cp-inferred") }, "\(o.flags)")
    }

    /// The digit the swap would change is shown by two readings: the row keeps its four-digit "CP2165" (beside "55"), and the unparsed reading beside it, whose text is "CP2^165" (digits 165, no CP number), shows the same 1
    /// at the hundreds place. Not a misread, so the support gate of C's full-length start refuses 2665 and the row stays `55 no-level-fits`. The real scan, whose unparsed text is "CP2^65", is worked out (`testTheFourRowsOfTheScansOf5DecAreWorkedOut`).
    func testAFullLengthReadsSwappedDigitSeenTwiceChangesNothing() throws {
        let (base, out) = try refineEdited("duo-scan-d") { rs in
            let i = rs.firstIndex { $0.hp?.max == 147 && $0.cpText.hasPrefix("CP2^") }!
            XCTAssertNil(rs[i].cp)
            rs[i].cpText = "CP2^165"
        }
        let b = try XCTUnwrap(base.rows.first { $0.display == "Dragonite" && $0.hp == 147 })
        XCTAssertEqual(b.cp, 55); XCTAssertTrue(b.flags.contains("no-level-fits"), "\(b.flags)")
        let o = try XCTUnwrap(out.scan.rows.first { $0.display == "Dragonite" && $0.hp == 147 })
        XCTAssertEqual(o.cp, 55); XCTAssertTrue(o.flags.contains("no-level-fits"), "\(o.flags)")
        XCTAssertFalse(o.flags.contains { $0.hasPrefix("cp-recovered") || $0.hasPrefix("cp-inferred") }, "\(o.flags)")
    }

    /// A Mega row is never changed by these rules: the Mega Staraptor of scan d with its CP read as "CP4882" (a true 3 read as 8) and a short "82" is left as the solver had it.
    func testAMegaRowIsUntouchedByTheFullLengthPath() throws {
        let (base, out) = try refineEdited("duo-scan-d") { rs in
            var first = true
            for i in rs.indices where rs[i].cp == 4382 && rs[i].name == "Mega Staraptor" {
                if first { rs[i].cp = 4882; rs[i].cpText = "CP4882"; rs[i].cpReads = [4882]; first = false }
                else { rs[i].cp = 82; rs[i].cpText = "CP82"; rs[i].cpReads = [82] }
            }
        }
        let b = try XCTUnwrap(base.rows.first { $0.display == "Mega Staraptor" })
        XCTAssertEqual(b.speciesId, "staraptor_mega")
        let o = try XCTUnwrap(out.scan.rows.first { $0.display == "Mega Staraptor" })
        XCTAssertEqual(o.cp, b.cp); XCTAssertEqual(o.solveStatus, b.solveStatus)
        XCTAssertFalse(o.flags.contains { $0.hasPrefix("cp-recovered") || $0.hasPrefix("cp-inferred") }, "\(o.flags)")
    }

    /// Bulbasaur (bars 0/5/0, HP 106) read 4003 and then 97 (true 997): the swap 4003 -> 1003 fits, but "97" is not the tail of 1003, so the full-length read is not what the short one belongs to. Unchanged
    /// (on the commit before this fold it came out 1003).
    func testAFullLengthReadWhoseSwapDoesNotEndInTheShortReadChangesNothing() throws {
        let (base, out) = try refineEdited("synthetic-short-read-disagrees-with-tail") { _ in }
        let o = try XCTUnwrap(out.scan.rows.first), b = try XCTUnwrap(base.rows.first)
        XCTAssertEqual(b.cp, 97); XCTAssertTrue(b.flags.contains("no-level-fits"))
        XCTAssertEqual(o.cp, 97); XCTAssertTrue(o.flags.contains("no-level-fits"), "\(o.flags)")
        XCTAssertFalse(o.flags.contains { $0.hasPrefix("cp-recovered") || $0.hasPrefix("cp-inferred") }, "\(o.flags)")
    }

    /// A three-digit full read beside a two-digit short read is not C's full-length start. Quaxwell, HP 95, bars 12/15/10 (a bar two notches off, as the measurement does it), true CP 742, read "CP742" then "12" twice: with the
    /// restriction lifted (`length >= 3`) the start swaps 742 to 762 and the row comes out wrong; with it the row stays `12 no-level-fits`. Measured with the restriction lifted, C alone (the first case found by
    /// `DigitFitMeasureTests`); that test's three-digit `wrong == 0` assertion is not structurally zero, it fails (4, 10 and 1) when the restriction is lifted.
    func testAThreeDigitFullReadIsLeftAloneByTheFullLengthStart() throws {
        let readings: [FrameReading] = [(742, "CP742"), (12, "12"), (12, "12")].enumerated().map { i, r in
            var f = FrameReading(frame: "q\(i)", time: Double(i) * 0.4)
            f.cp = r.0; f.cpText = r.1; f.cpReads = [r.0]
            f.name = "Quaxwell"; f.nameText = "Quaxwell"; f.nameConfidence = 1; f.nameWeak = false; f.nameAttached = false; f.speciesIds = ["quaxwell"]
            f.hp = HP(current: 95, max: 95); f.hpText = "95 / 95 HP"; f.ivs = IVs(atk: 12, def: 15, hp: 10); f.ivConfidence = 0.9
            return f
        }
        let base = try sharedEngine.finish(readings: readings)
        let b = try XCTUnwrap(base.rows.first)
        XCTAssertEqual(base.rows.count, 1); XCTAssertEqual(b.cp, 12); XCTAssertTrue(b.flags.contains("no-level-fits"), "\(b.flags)")
        let out = try Refine.apply(to: base, readings: readings, ticks: [], engine: sharedEngine, paging: nil)
        let o = try XCTUnwrap(out.scan.rows.first)
        XCTAssertEqual(o.cp, 12); XCTAssertTrue(o.flags.contains("no-level-fits"), "\(o.flags)")
        XCTAssertFalse(o.flags.contains { $0.hasPrefix("cp-recovered") || $0.hasPrefix("cp-inferred") }, "\(o.flags)")
    }

    /// The full-length start also recovers Moltres "66" beside "4966" (HP 131, bars 15/14/13) in `device-run3-2026-10-02`: 1966, the CP the other device runs read for it (`RoundThirtyTwoPatchTests`, `DeviceRunTests`).
    func testMoltresSixtySixBesideFortyNineSixtySixIs1966() throws {
        let loaded = try ReplayReadings.load(url: Fixture.url("device-run3-2026-10-02.replay.jsonl"))
        let base = try sharedEngine.finish(readings: loaded.readings)
        let out = try Refine.apply(to: base, readings: loaded.readings, ticks: loaded.ticks, engine: sharedEngine, paging: hint)
        let m = try XCTUnwrap(out.scan.rows.first { $0.display == "Moltres" && $0.hp == 131 })
        XCTAssertEqual(m.cp, 1966); XCTAssertTrue(m.flags.contains("cp-recovered:1966-from-4966"), "\(m.flags)")
        XCTAssertTrue(m.needsCheck)
    }

    /// The short read must agree with the tail of the answer, place by place: equal, or a listed misread with the answer's digit the true one.
    func testTheShortReadMustAgreeWithTheTailOfTheAnswer() {
        XCTAssertTrue(Refine.shortReadAgrees(55, with: 2665), "tens: 6 read as 5")
        XCTAssertTrue(Refine.shortReadAgrees(79, with: 2679)); XCTAssertTrue(Refine.shortReadAgrees(59, with: 2659))
        XCTAssertFalse(Refine.shortReadAgrees(97, with: 1003)); XCTAssertFalse(Refine.shortReadAgrees(991, with: 1002))
        XCTAssertFalse(Refine.shortReadAgrees(56, with: 2665), "5 read for 6 is listed, but 6 read for 5 is not")
        XCTAssertFalse(Refine.shortReadAgrees(12345, with: 2665))
    }

    /// Sandshrew (bars 0/0/15, HP 116) read 4002 and then 991: the row's own CP gives 994 and the full-length read 1002. The tail check refuses 1002 ("991" is not its tail), so the row-CP start's 994 stands, as on main
    /// (main gives 994 too). This shows the tail check, not two disagreeing starts: that is `testTwoStartsThatAnswerWithDifferentCpsChangeNothing`.
    func testTheTailCheckRefusesTheFullLengthAnswerAndTheRowCpStartStands() throws {
        XCTAssertFalse(Refine.shortReadAgrees(991, with: 1002))
        let (_, out) = try refineEdited("synthetic-two-starts-differ") { _ in }
        let o = try XCTUnwrap(out.scan.rows.first)
        XCTAssertEqual(o.cp, 994); XCTAssertTrue(o.flags.contains("cp-recovered:994-from-991"), "\(o.flags)")
        XCTAssertNil(Refine.agreedCp([994, 1002])); XCTAssertEqual(Refine.agreedCp([994, 994]), 994)
        XCTAssertEqual(Refine.agreedCp([1002]), 1002); XCTAssertNil(Refine.agreedCp([]))
    }

    /// Two starts that both answer, with different CPs. A screen name with several species ids reaches it (Aegislash, ids blade and shield, HP 95, bars 0/0/11): "CP1109" then "CP480". The row-CP start answers 680,
    /// the full-length start 1139 (its tail 139 agrees with 480: 3 read as 8, 9 as 0, 1 as 4). The answers differ, so the row stays 480.
    func testTwoStartsThatAnswerWithDifferentCpsChangeNothing() throws {
        let (base, out) = try refineEdited("synthetic-two-starts-two-answers") { _ in }
        let b = try XCTUnwrap(base.rows.first), o = try XCTUnwrap(out.scan.rows.first)
        XCTAssertEqual(b.cp, 480); XCTAssertTrue(b.flags.contains("no-level-fits"), "\(b.flags)")
        XCTAssertEqual(o.cp, 480); XCTAssertTrue(o.flags.contains("no-level-fits"), "\(o.flags)")
        XCTAssertFalse(o.flags.contains { $0.hasPrefix("cp-recovered") || $0.hasPrefix("cp-inferred") }, "\(o.flags)")
    }

    /// Rule C with a swipe tick inside the row's readings, called directly on the solver's row of the Dragonite "55" beside "CP2165" (two readings, so a tick can lie inside): the full-length path leaves it. Without the tick it takes 2665.
    func testATickInsideTheRowsReadingsStopsTheFullLengthPath() throws {
        let loaded = try ReplayReadings.load(url: Fixture.url("duo-cp-misreads/duo-scan-d.replay.jsonl"))
        let base = try sharedEngine.finish(readings: loaded.readings)
        let at = try XCTUnwrap(base.rows.firstIndex { $0.display == "Dragonite" && $0.hp == 147 })
        let times = base.rows[at].frames.compactMap(\.time).sorted()
        XCTAssertGreaterThanOrEqual(times.count, 2)
        let free = Refine.oneSwappedDigit(base, readings: loaded.readings, ticks: [], engine: sharedEngine, gameMaster: gm).scan.rows[at]
        XCTAssertEqual(free.cp, 2665); XCTAssertTrue(free.flags.contains("cp-recovered:2665-from-2165"), "\(free.flags)")
        let tick = (times[0] + times[times.count - 1]) / 2
        let held = Refine.oneSwappedDigit(base, readings: loaded.readings, ticks: [tick], engine: sharedEngine, gameMaster: gm).scan.rows[at]
        XCTAssertEqual(held.cp, base.rows[at].cp); XCTAssertTrue(held.flags.contains("no-level-fits"))
    }

    // MARK: guards

    /// The same Zapdos with its bars read at low confidence: they are not settled, so nothing is decided from them.
    func testUnsettledBarsChangeNothing() throws {
        var loaded = try ReplayReadings.load(url: Fixture.url("duo-cp-misreads/duo-scan-c.replay.jsonl"))
        for i in loaded.readings.indices where loaded.readings[i].name == "Zapdos" { loaded.readings[i].ivConfidence = 0.5 }
        let base = try sharedEngine.finish(readings: loaded.readings)
        let out = try Refine.apply(to: base, readings: loaded.readings, ticks: loaded.ticks, engine: sharedEngine, paging: hint)
        let z = try XCTUnwrap(out.scan.rows.first { $0.display == "Zapdos" })
        XCTAssertEqual(z.cp, 3543); XCTAssertFalse(z.flags.contains { $0.hasPrefix("cp-recovered") }, "\(z.flags)")
    }

    /// Bars that disagree between frames, or a name read without confidence, are not settled either.
    func testDisagreeingBarsOrAWeakNameChangeNothing() throws {
        var a = try ReplayReadings.load(url: Fixture.url("duo-cp-misreads/duo-scan-c.replay.jsonl"))
        var seen = 0
        for i in a.readings.indices where a.readings[i].name == "Dragonite" && a.readings[i].cp == 2650 { a.readings[i].nameWeak = true; seen += 1 }
        XCTAssertEqual(seen, 1)
        let base = try sharedEngine.finish(readings: a.readings)
        let out = try Refine.apply(to: base, readings: a.readings, ticks: a.ticks, engine: sharedEngine, paging: hint)
        // the row with its name read weakly is flagged and left alone: 2650 stays, flagged
        let d = out.scan.rows.filter { $0.display == "Dragonite" && $0.hp == 146 && $0.ivsRead == IVs(atk: 15, def: 12, hp: 10) }
        XCTAssertTrue(d.allSatisfy { !$0.flags.contains("cp-chosen-2659-over-2650") }, "\(d.map(\.flags))")
    }

    /// Two reads of the row both fit the HP and the bars (two levels give the same HP): the choice is not ours.
    func testTwoReadsThatBothFitChangeNothing() throws {
        let id = "dragonite", stats = gm.byId[id]!.baseStats!
        var found: (ivs: IVs, l1: Double, l2: Double)?
        search: for a in 0...15 { for d in 0...15 { for h in 0...15 {
            let v = IVs(atk: a, def: d, hp: h)
            for l in stride(from: 20.0, through: 30.0, by: 0.5) where hpAt(stats, v, l) == hpAt(stats, v, l + 0.5) && cpAt(stats, v, l) != cpAt(stats, v, l + 0.5) {
                found = (v, l, l + 0.5); break search
            }
        } } }
        let f = try XCTUnwrap(found)
        let hp = hpAt(stats, f.ivs, f.l1)
        let fits = [cpAt(stats, f.ivs, f.l1), cpAt(stats, f.ivs, f.l2)]
        // a third read that fits only with one bar changed
        let bentBars = IVs(atk: min(15, f.ivs.atk + 1), def: f.ivs.def, hp: f.ivs.hp)
        let bent = cpAt(stats, bentBars, f.l1)
        XCTAssertEqual(Refine.exactLevels(stats, cp: fits[0], hp: hp, ivs: f.ivs).count, 1)
        // the bent read comes LAST: the JavaScript tries equally ranked reads latest first and keeps the first that fits within a notch, so the row is the bent one and the two exact fits are other reads
        let readings: [FrameReading] = [fits[0], fits[1], bent].enumerated().map { i, cp in
            var r = FrameReading(frame: "t\(i)", time: Double(i) * 0.4)
            r.cp = cp; r.cpText = "CP\(cp)"; r.cpReads = [cp]
            r.name = "Dragonite"; r.nameText = "Dragonite"; r.nameConfidence = 1; r.nameWeak = false; r.nameAttached = false; r.speciesIds = [id]
            r.hp = HP(current: hp, max: hp); r.hpText = "\(hp) / \(hp) HP"; r.ivs = f.ivs; r.ivConfidence = 0.9
            return r
        }
        let base = try sharedEngine.finish(readings: readings)
        // the precondition: a row the rules really look at, bent by the solver, with two other reads that both fit the HP and the bars as read
        let b = try XCTUnwrap(base.rows.first)
        XCTAssertEqual(base.rows.count, 1); XCTAssertEqual(b.solveStatus, "corrected", "\(b.flags)")
        XCTAssertTrue(b.flags.contains { $0.hasPrefix("ivs-corrected-from-") }, "\(b.flags)")
        XCTAssertEqual(b.cp, bent)
        for cp in fits { XCTAssertFalse(Refine.exactFit(cp, hp: hp, ivs: f.ivs, ids: [id], gameMaster: gm).ids.isEmpty) }
        let out = try Refine.apply(to: base, readings: readings, ticks: [], engine: sharedEngine, paging: nil)
        XCTAssertEqual(out.scan.rows.count, 1)
        XCTAssertEqual(out.scan.rows[0].cp, bent, "two fitting reads: the choice is not ours")
        // none of rules A to C turned two fitting reads into one choice: the changes list holds no CP step
        XCTAssertTrue(out.changes.filter { $0.kind == .cpChosenByFit || $0.kind == .cpRecovered }.isEmpty, "\(out.changes)")
    }

    // MARK: the gates (synthetic readings, invented for the review)

    private func synthetic(_ name: String, ticks edit: ([Double]) -> [Double] = { $0 }) throws -> (base: ScanResult, out: Refine.Refined) {
        let loaded = try ReplayReadings.load(url: Fixture.url("duo-cp-misreads/\(name).replay.jsonl"))
        let base = try sharedEngine.finish(readings: loaded.readings)
        return (base, try Refine.apply(to: base, readings: loaded.readings, ticks: edit(loaded.ticks), engine: sharedEngine, paging: hint))
    }

    private func middleRow(_ s: ScanResult) throws -> ScanRow { try XCTUnwrap(s.rows.first { $0.display != "Gengar" }) }

    /// 3639 read twice, 3630 once, one bar a notch off: a misread bar, not a misread CP. The JavaScript's row stays as it is.
    func testAFitThatWasReadLessOftenThanTheRowsCpChangesNothing() throws {
        let (base, out) = try synthetic("synthetic-vote-2-to-1")
        let b = try middleRow(base), o = try middleRow(out.scan)
        XCTAssertEqual(b.cp, 3639); XCTAssertTrue(b.flags.contains { $0.hasPrefix("ivs-corrected-from") })
        XCTAssertEqual(o.cp, 3639); XCTAssertEqual(o.flags, b.flags)
        XCTAssertTrue(out.changes.filter { $0.kind == .cpChosenByFit || $0.kind == .cpRecovered }.isEmpty)
    }

    /// The same, for the digits the reads offer: the tens digit 3 is read twice (3639) against 3 once (3630), so a digit read twice is not a misread (rule B refuses).
    func testADigitTwoReadingsAgreeOnIsNotChangedByTheConsensus() throws {
        let (base, out) = try synthetic("synthetic-digits-read-twice")
        let b = try middleRow(base), o = try middleRow(out.scan)
        XCTAssertEqual(o.cp, b.cp); XCTAssertEqual(o.flags, b.flags); XCTAssertEqual(o.solveStatus, b.solveStatus)
    }

    /// A swipe tick inside the row's readings: the readings on its two sides may be two cards, so A, B and C leave the row. The one-frame Zapdos (rule C) has no inside and is skipped here; C is covered by
    /// `testATickInsideTheRowsReadingsStopsTheFullLengthPath` (its two-reading row) instead.
    func testATickInsideTheRowsReadingsStopsTheRulesForTheRowsWithTwoReadings() throws {
        let loaded = try ReplayReadings.load(url: Fixture.url("duo-cp-misreads/duo-scan-c.replay.jsonl"))
        let base = try sharedEngine.finish(readings: loaded.readings)
        for (name, hp, bars, cp) in [("Rayquaza", 190, IVs(atk: 13, def: 12, hp: 14), 4252), ("Zapdos", 175, IVs(atk: 14, def: 15, hp: 15), 3543), ("Dragonite", 146, IVs(atk: 15, def: 12, hp: 10), 2650)] {
            let b = try XCTUnwrap(base.rows.first { $0.display == name && $0.hp == hp && $0.ivsRead == bars })
            let times = b.frames.compactMap(\.time).sorted()
            // a single-frame row has no inside: put the tick on its edge the grouper's way (t0 < tick <= t1 needs two readings), so give it a second span by taking the first and last frame
            guard times.count >= 2 else { continue }
            let mid = (times[0] + times[times.count - 1]) / 2
            let out = try Refine.apply(to: base, readings: loaded.readings, ticks: loaded.ticks + [mid], engine: sharedEngine, paging: hint)
            let o = try XCTUnwrap(out.scan.rows.first { $0.display == name && $0.hp == hp && $0.ivsRead == bars && $0.frames.contains { $0.time == times[0] } }, name)
            XCTAssertEqual(o.cp, cp, "\(name) with a tick inside its readings")
            XCTAssertFalse(o.flags.contains { $0.hasPrefix("cp-inferred") }, "\(name)")
        }
    }

    /// D's stray reads need a swipe tick between them and the next card. A hand-paged scan has none: the lone "51" stays, and the next card's "CP8/78" is not borrowed.
    func testStrayReadsAreNotUsedWithoutATickAtTheCardBoundary() throws {
        let (base, out) = try synthetic("synthetic-stray-hand-paged")
        let b = try XCTUnwrap(base.rows.first { $0.display == "Dragonite" }), o = try XCTUnwrap(out.scan.rows.first { $0.display == "Dragonite" })
        XCTAssertEqual(o.cp, b.cp); XCTAssertEqual(o.flags, b.flags)
        // the real scan's 2665 comes from a stray read, and goes with the ticks
        var loaded = try ReplayReadings.load(url: Fixture.url("duo-cp-misreads/duo-scan-b.replay.jsonl"))
        loaded.ticks = []
        let noTicks = try sharedEngine.finish(readings: loaded.readings)
        let r = try Refine.apply(to: noTicks, readings: loaded.readings, ticks: [], engine: sharedEngine, paging: hint)
        XCTAssertFalse(r.scan.rows.contains { $0.display == "Dragonite" && $0.cp == 2665 && $0.hp == 147 })
    }

    /// The next card's readings (a tick between them and the row) are never this card's.
    func testTheNextCardsReadingsAreNotBorrowed() throws {
        let (base, out) = try synthetic("synthetic-stray-next-card")
        let o = try XCTUnwrap(out.scan.rows.first { $0.display == "Dragonite" })
        XCTAssertEqual(o.cp, try XCTUnwrap(base.rows.first { $0.display == "Dragonite" }).cp)
        XCTAssertTrue(o.flags.contains("no-level-fits"), "\(o.flags)")
    }

    /// Documented limit: with the HP misread by one digit rule C can fit a different CP. The row is a check, not a note.
    func testAMisreadHpCanMakeRuleCFitAWrongCpButTheRowIsACheck() throws {
        let (_, out) = try synthetic("synthetic-misread-hp")
        let o = try middleRow(out.scan)
        XCTAssertTrue(o.flags.contains { $0.hasPrefix("cp-inferred") }, "\(o.flags)")
        XCTAssertTrue(o.needsCheck)
    }

    // MARK: the pieces

    func testTheSwappedDigitCandidatesAndTheirSupport() {
        XCTAssertTrue(Refine.swappedDigitCandidates(3543, pairsOnly: true).contains(3513), "4 read for a true 1")
        XCTAssertTrue(Refine.swappedDigitCandidates(2650, pairsOnly: true).contains(2659), "0 read for a true 9")
        XCTAssertTrue(Refine.swappedDigitCandidates(3543, pairsOnly: true).contains(3563), "4 read for a true 6 is a pair since the scans of 5 Dec")
        XCTAssertFalse(Refine.swappedDigitCandidates(3543, pairsOnly: true).contains(3573), "4 read for a true 7: not a pair seen")
        XCTAssertTrue(Refine.swappedDigitCandidates(3543, pairsOnly: false).contains(3573))
        XCTAssertTrue(Refine.swappedDigitCandidates(3543, pairsOnly: false).allSatisfy { String($0).count == 4 })
        XCTAssertTrue(Refine.swappedDigitCandidates(1000, pairsOnly: false).allSatisfy { $0 >= 1000 }, "a leading digit is never 0")
        XCTAssertEqual(Refine.digitSupport(2017, changing: 2047, in: [["2017"], ["017"]]), 2)
        XCTAssertEqual(Refine.digitSupport(3543, changing: 3513, in: [["3543"]]), 1)
        XCTAssertEqual(Refine.digitSupport(3543, changing: 3513, in: [["3"]]), 0, "a short read that does not reach the place says nothing about it")
    }

    // Confirmation-round fixes: the support gate counts tail reads and candidates of another length, and Mega rows are left alone.
    func testATailReadSupportsTheDigitItShows() {
        XCTAssertEqual(Refine.digitSupport(3639, changing: 3630, in: [["3630"], ["3639"], ["639"]]), 2)
        XCTAssertEqual(Refine.digitSupport(3639, changing: 3630, in: [["3630"], ["3639"]]), 1)
    }

    func testSupportIsCountedAcrossLengths() {
        XCTAssertEqual(Refine.digitSupport(996, changing: 1000, in: [["996"], ["996"], ["1000"]]), 2)
        XCTAssertEqual(Refine.digitSupport(1000, changing: 996, in: [["1000"], ["1000"], ["996"]]), 2)
    }

    func testMegaAndPrimalFormsAreRecognised() {
        for id in ["staraptor_mega", "charizard_mega_x", "mewtwo_mega_y", "kyogre_primal"] { XCTAssertTrue(Refine.isMegaForm(id), id) }
        for id in ["staraptor", "meganium", "yanmega"] { XCTAssertFalse(Refine.isMegaForm(id), id) }
    }
}
