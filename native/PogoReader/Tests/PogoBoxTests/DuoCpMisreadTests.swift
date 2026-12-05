import Foundation
import XCTest
@testable import PogoBox
import PogoReader

/// CP text misread (leading digits lost, one digit swapped) while the HP and the bars were read correctly. Fixtures/duo-cp-misreads are three live scans of one box on the Duo (readings and ticks only,
/// the replay log shape) and the 28 Pokemon they hold, checked by eye (`duo-truth.json`). Rules A to D: `RefineDigits.swift` and `recoverLeadingDigit`.
final class DuoCpMisreadTests: XCTestCase {
    private let hint = PagingHint(pagedByCommand: true, expectedPeriod: 1.6, joinExtraSeconds: VoiceCommandFile.joinExtraSeconds)
    private let gm = try! GameMaster.bundled()
    private let logs = ["duo-scan-a", "duo-scan-b", "duo-scan-c"]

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

    func testEveryRowOfThe28IsTheTruthInAllThreeScans() throws {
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
        XCTAssertEqual(seen, 4, "rayquaza, zapdos and dragonite in scan c, dragonite in scan b")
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
        let readings: [FrameReading] = [bent, fits[0], fits[1]].enumerated().map { i, cp in
            var r = FrameReading(frame: "t\(i)", time: Double(i) * 0.4)
            r.cp = cp; r.cpText = "CP\(cp)"; r.cpReads = [cp]
            r.name = "Dragonite"; r.nameText = "Dragonite"; r.nameConfidence = 1; r.nameWeak = false; r.nameAttached = false; r.speciesIds = [id]
            r.hp = HP(current: hp, max: hp); r.hpText = "\(hp) / \(hp) HP"; r.ivs = f.ivs; r.ivConfidence = 0.9
            return r
        }
        let base = try sharedEngine.finish(readings: readings)
        let out = try Refine.apply(to: base, readings: readings, ticks: [], engine: sharedEngine, paging: nil)
        XCTAssertEqual(out.scan.rows.count, 1)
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

    /// A swipe tick inside the row's readings: the readings on its two sides may be two cards, so A, B and C leave the row.
    func testATickInsideTheRowsReadingsStopsTheRules() throws {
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
        if o.flags.contains(where: { $0.hasPrefix("cp-inferred") }) { XCTAssertTrue(o.needsCheck) }
    }

    // MARK: the pieces

    func testTheSwappedDigitCandidatesAndTheirSupport() {
        XCTAssertTrue(Refine.swappedDigitCandidates(3543, pairsOnly: true).contains(3513), "4 read for a true 1")
        XCTAssertTrue(Refine.swappedDigitCandidates(2650, pairsOnly: true).contains(2659), "0 read for a true 9")
        XCTAssertFalse(Refine.swappedDigitCandidates(3543, pairsOnly: true).contains(3563), "5 for 6 would be (6, 4): not a pair seen")
        XCTAssertTrue(Refine.swappedDigitCandidates(3543, pairsOnly: false).contains(3563))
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
