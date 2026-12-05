import Foundation
import XCTest
@testable import PogoBox
import PogoReader

final class FragmentTests: XCTestCase {
    /// The known 51 of the tap runs: the phone's list, where the first Staraptor is read as the Mega it is ("Mega Staraptor 3970"; run1
    /// read the same Pokemon as "Staraptor 2819", one place later).
    static let tapTruth: [String] = {
        var l = DeviceRunTests.phone.filter { $0 != "Staraptor 2819" }
        l.insert("Mega Staraptor 3970", at: 1)
        return l
    }()

    // MARK: hand-built rows

    private func frame(_ t: Double, cp: Int?, hp: String? = "100/100", ivs: String? = "1/2/3", conf: Double = 0.9) -> FrameLabel {
        FrameLabel(frame: "f\(Int(t * 100))", time: t, cp: cp, cpText: cp.map(String.init), name: "Mon", hp: hp, ivs: ivs, ivConfidence: conf, sharpness: 1, clip: nil)
    }

    private func row(_ i: Int, _ name: String, cp: Int, hp: Int? = 100, bars: IVs? = IVs(atk: 1, def: 2, hp: 3), times: [Double], conf: Double = 0.9, solved: Bool = true) -> ScanRow {
        ScanRow(index: i, name: name, display: name, form: "", speciesId: name.lowercased(), dex: 1, cp: cp, hp: hp, ivs: bars, ivsRead: bars, ivsGuess: nil, level: solved ? 20 : nil, levelMax: solved ? 20 : nil, dust: solved ? 0 : nil,
                solveStatus: solved ? "exact" : "none", flags: solved ? [] : ["no-level-fits"], frames: times.map { frame($0, cp: cp, hp: hp.map { "\($0)/\($0)" }, ivs: bars.map { "\($0.atk)/\($0.def)/\($0.hp)" }, conf: conf) })
    }

    /// 1.2 s beat, one row per period, four readings each; `rows[at]` is replaced by the given rows.
    private func beat(_ n: Int = 14, replacing at: Int = 6, with replacement: [ScanRow]) -> ScanResult {
        var rows = [ScanRow]()
        for k in 0..<n {
            if k == at { rows += replacement; continue }
            let t0 = 100 + Double(k) * 1.2
            rows.append(row(0, "Mon\(k)", cp: 500 + k, times: [t0 + 0.1, t0 + 0.4, t0 + 0.7, t0 + 1.0]))
        }
        for i in rows.indices { rows[i].index = i + 1 }
        return ScanResult(rows: rows, review: [], unmatched: [])
    }

    func testAFragmentNextToTheSameSpeciesIsAbsorbed() {
        let t0 = 100 + 6 * 1.2
        // the first frame of Moltres read a different CP; the rest of the stay is the real row
        let frag = row(0, "Moltres", cp: 1910, bars: IVs(atk: 13, def: 10, hp: 10), times: [t0 + 0.1], solved: false)
        let real = row(0, "Moltres", cp: 1918, bars: IVs(atk: 13, def: 10, hp: 10), times: [t0 + 0.4, t0 + 0.7, t0 + 1.0])
        let s = beat(replacing: 6, with: [frag, real])
        XCTAssertEqual(s.rows.count, 15)
        let r = Refine.absorbFragments(s)
        XCTAssertEqual(r.scan.rows.count, 14)
        let kept = r.scan.rows[6]
        XCTAssertEqual(kept.cp, 1918)
        XCTAssertEqual(kept.ivs, IVs(atk: 13, def: 10, hp: 10), "the fragment does not change the neighbour's values")
        XCTAssertEqual(kept.flags, ["absorbed-other-cp:1910"], "another CP folded in beside a regular beat: a check")
        XCTAssertEqual(r.marks.count, 1)
        XCTAssertEqual(r.scan.review.map(\.index), [7])
        XCTAssertEqual(r.scan.rows.map(\.index), Array(1...14))
    }

    func testBarsWithinOneUnitWhenUnsettledAreAbsorbedAndSettledOnesAreNot() {
        let t0 = 100 + 6 * 1.2
        let real = row(0, "Moltres", cp: 1918, bars: IVs(atk: 13, def: 10, hp: 10), times: [t0 + 0.4, t0 + 0.7, t0 + 1.0])
        let unsettled = row(0, "Moltres", cp: 1910, bars: IVs(atk: 12, def: 10, hp: 10), times: [t0 + 0.1], conf: 0.4, solved: false)
        XCTAssertEqual(Refine.absorbFragments(beat(replacing: 6, with: [unsettled, real])).scan.rows.count, 14)
        let settled = row(0, "Moltres", cp: 1910, bars: IVs(atk: 12, def: 10, hp: 10), times: [t0 + 0.1], conf: 0.9)
        XCTAssertEqual(Refine.absorbFragments(beat(replacing: 6, with: [settled, real])).scan.rows.count, 15, "settled and different bars: not the same Pokemon")
        let far = row(0, "Moltres", cp: 1910, bars: IVs(atk: 9, def: 10, hp: 10), times: [t0 + 0.1], conf: 0.4)
        XCTAssertEqual(Refine.absorbFragments(beat(replacing: 6, with: [far, real])).scan.rows.count, 15, "three units off is not one unit")
        let unread = row(0, "Moltres", cp: 1910, bars: nil, times: [t0 + 0.1], solved: false)
        XCTAssertEqual(Refine.absorbFragments(beat(replacing: 6, with: [unread, real])).scan.rows.count, 14, "unread bars")
    }

    func testAnotherPokemonIsNeverAbsorbed() {
        let t0 = 100 + 6 * 1.2
        let real = row(0, "Moltres", cp: 1918, hp: 129, bars: IVs(atk: 13, def: 10, hp: 10), times: [t0 + 0.4, t0 + 0.7, t0 + 1.0])
        // settled different bars AND a different HP
        let other = row(0, "Moltres", cp: 1901, hp: 131, bars: IVs(atk: 5, def: 6, hp: 7), times: [t0 + 0.1])
        XCTAssertEqual(Refine.absorbFragments(beat(replacing: 6, with: [other, real])).scan.rows.count, 15)
        // a different species
        let species = row(0, "Zapdos", cp: 1901, hp: 129, bars: IVs(atk: 13, def: 10, hp: 10), times: [t0 + 0.1])
        XCTAssertEqual(Refine.absorbFragments(beat(replacing: 6, with: [species, real])).scan.rows.count, 15)
        // same bars, different HP, bars read (but not settled) equal: HP alone is not equal, so not absorbed
        let hp = row(0, "Moltres", cp: 1901, hp: 131, bars: IVs(atk: 13, def: 10, hp: 10), times: [t0 + 0.1])
        XCTAssertEqual(Refine.absorbFragments(beat(replacing: 6, with: [hp, real])).scan.rows.count, 15)
    }

    func testTwoPokemonOfTheSameSpeciesOnTheBeatAreNotFragments() {
        // two Moltres, each backed by one reading, one period apart: a paging boundary lies between them
        let t0 = 100 + 6 * 1.2
        let a = row(0, "Moltres", cp: 1918, bars: IVs(atk: 13, def: 10, hp: 10), times: [t0 + 0.5])
        let b = row(0, "Moltres", cp: 1918, bars: IVs(atk: 13, def: 10, hp: 10), times: [t0 + 1.7])
        var s = beat(replacing: 6, with: [a, b])
        // make room: the beat around them is steady, the two stays are one period each
        s.rows = Array(s.rows.prefix(7)) + s.rows.suffix(from: 7).map { var r = $0; r.frames = r.frames.map { var f = $0; f.time! += 1.2; return f }; return r }
        XCTAssertEqual(Refine.absorbFragments(s).scan.rows.count, s.rows.count)
    }

    func testWithNoBeatItFallsBackToConsecutiveReadings() {
        let real = row(1, "Moltres", cp: 1918, bars: IVs(atk: 13, def: 10, hp: 10), times: [10.4, 10.6, 10.8])
        let frag = row(2, "Moltres", cp: 1910, bars: IVs(atk: 13, def: 10, hp: 10), times: [10.2], solved: false)
        let near = ScanResult(rows: [frag, real], review: [], unmatched: [])
        XCTAssertEqual(Refine.absorbFragments(near).scan.rows.count, 1)
        let late = row(2, "Moltres", cp: 1910, bars: IVs(atk: 13, def: 10, hp: 10), times: [9.5])
        XCTAssertEqual(Refine.absorbFragments(ScanResult(rows: [late, real], review: [], unmatched: [])).scan.rows.count, 2, "0.9 s apart")
    }

    // MARK: fourth review round: H1, H2

    /// Staraptor 1946 (one reading, HP 140, bars one unit off, a level fits) 0.2 s after Staraptor 1951: it is not folded in. It stays its own row and
    /// asks for a look, so no real Pokémon is lost without a trace.
    func testAFragmentWithItsOwnSolvedCPIsNotAbsorbedAndAsksForALook() {
        let t0 = 100 + 6 * 1.2
        let real = row(0, "Staraptor", cp: 1951, hp: 140, bars: IVs(atk: 11, def: 11, hp: 13), times: [t0 + 0.4, t0 + 0.7, t0 + 1.0])
        let frag = row(0, "Staraptor", cp: 1946, hp: 140, bars: IVs(atk: 11, def: 11, hp: 12), times: [t0 + 0.2], conf: 0.4)   // solved: a level fits
        let r = Refine.absorbFragments(beat(replacing: 6, with: [frag, real]))
        XCTAssertEqual(r.scan.rows.count, 15, "both stay")
        XCTAssertEqual(r.scan.rows[6].cp, 1946)
        XCTAssertEqual(r.scan.rows[6].flags, ["read-once-beside:1951"])
        XCTAssertEqual(FlagInfo.severity(of: "read-once-beside:1951", solveStatus: "exact"), .check)
        XCTAssertTrue(FlagInfo.explain("read-once-beside:1951").contains("1951"))
        XCTAssertTrue(r.scan.review.contains { $0.cp == 1946 }, "it reaches the review list")
        XCTAssertTrue(r.marks.isEmpty)
    }

    func testAPartReadOrSameCPIsANoteAndAnyOtherCPFoldedInIsAlwaysACheck() {
        let t0 = 100 + 6 * 1.2
        let real = row(0, "Moltres", cp: 1982, bars: IVs(atk: 13, def: 10, hp: 10), times: [t0 + 0.4, t0 + 0.7, t0 + 1.0])
        // a part read of the kept CP (182 in 1982): a note
        let part = row(0, "Moltres", cp: 182, bars: IVs(atk: 13, def: 10, hp: 10), times: [t0 + 0.1], solved: false)
        XCTAssertEqual(Refine.absorbFragments(beat(replacing: 6, with: [part, real])).scan.rows[6].flags, ["absorbed-fragment:182"])
        // another number (1910 beside 1918), on a regular beat, with no beat (irregular) and no tick: a check every time
        let other = row(0, "Moltres", cp: 1910, bars: IVs(atk: 13, def: 10, hp: 10), times: [t0 + 0.1], solved: false)
        let real2 = row(0, "Moltres", cp: 1918, bars: IVs(atk: 13, def: 10, hp: 10), times: [t0 + 0.4, t0 + 0.7, t0 + 1.0])
        XCTAssertEqual(Refine.absorbFragments(beat(replacing: 6, with: [other, real2])).scan.rows[6].flags, ["absorbed-other-cp:1910"])
        let near = ScanResult(rows: [row(1, "Moltres", cp: 1910, bars: IVs(atk: 13, def: 10, hp: 10), times: [10.2], solved: false), row(2, "Moltres", cp: 1918, bars: IVs(atk: 13, def: 10, hp: 10), times: [10.4, 10.6, 10.8])], review: [], unmatched: [])
        XCTAssertEqual(Refine.absorbFragments(near).scan.rows[0].flags, ["absorbed-other-cp:1910"], "no tick, no beat: still a check")
        XCTAssertEqual(FlagInfo.severity(of: "absorbed-other-cp:1910", solveStatus: "exact"), .check)
        XCTAssertTrue(FlagInfo.explain("absorbed-other-cp:1910").contains("CP 1910 was folded into this one"))
        // the same CP stays a note
        let same = ScanResult(rows: [row(1, "Moltres", cp: 1982, bars: IVs(atk: 13, def: 10, hp: 10), times: [10.2], solved: false), row(2, "Moltres", cp: 1982, bars: IVs(atk: 13, def: 10, hp: 10), times: [10.4, 10.6, 10.8])], review: [], unmatched: [])
        XCTAssertEqual(Refine.absorbFragments(same).scan.rows[0].flags, ["absorbed-fragment:1982"])
    }

    /// K2: only a fragment whose CP is a run of the KEPT row's CP is a part read (a note). A once-read 1982 beside a better-read 182 is another number: a check.
    func testPartReadsAreOneDirectionOnly() {
        let t0 = 100 + 6 * 1.2
        let kept182 = row(0, "Moltres", cp: 182, bars: IVs(atk: 13, def: 10, hp: 10), times: [t0 + 0.4, t0 + 0.7, t0 + 1.0])
        let once1982 = row(0, "Moltres", cp: 1982, bars: IVs(atk: 13, def: 10, hp: 10), times: [t0 + 0.1], solved: false)
        XCTAssertEqual(Refine.absorbFragments(beat(replacing: 6, with: [once1982, kept182])).scan.rows[6].flags, ["absorbed-other-cp:1982"], "the reverse of a part read is another CP")
        let kept1982 = row(0, "Moltres", cp: 1982, bars: IVs(atk: 13, def: 10, hp: 10), times: [t0 + 0.4, t0 + 0.7, t0 + 1.0])
        let part182 = row(0, "Moltres", cp: 182, bars: IVs(atk: 13, def: 10, hp: 10), times: [t0 + 0.1], solved: false)
        XCTAssertEqual(Refine.absorbFragments(beat(replacing: 6, with: [part182, kept1982])).scan.rows[6].flags, ["absorbed-fragment:182"], "a run of the kept CP's digits is a part read")
    }

    /// K3: a once-read, SOLVED fragment with the same CP folded in with no regular beat could be a real identical twin: a check. On a regular command beat
    /// (or when unsolved) it stays the note.
    func testASolvedSameCPFragmentOnAnIrregularBeatAsksForALook() {
        let bars = IVs(atk: 13, def: 10, hp: 10)
        let real = row(2, "Moltres", cp: 1918, bars: bars, times: [10.4, 10.6, 10.8])
        let once = row(1, "Moltres", cp: 1918, bars: bars, times: [10.2])
        let irregular = Refine.absorbFragments(ScanResult(rows: [once, real], review: [], unmatched: []))
        XCTAssertEqual(irregular.scan.rows.count, 1)
        XCTAssertEqual(irregular.scan.rows[0].flags, ["absorbed-same-cp:1918"])
        XCTAssertEqual(FlagInfo.severity(of: "absorbed-same-cp:1918", solveStatus: "exact"), .check)
        XCTAssertTrue(FlagInfo.explain("absorbed-same-cp:1918").contains("If you have two, one was missed"))
        // a regular beat: the note
        let t0 = 100 + 6 * 1.2
        let onceBeat = row(0, "Moltres", cp: 1918, bars: bars, times: [t0 + 0.1])
        let realBeat = row(0, "Moltres", cp: 1918, bars: bars, times: [t0 + 0.4, t0 + 0.7, t0 + 1.0])
        XCTAssertEqual(Refine.absorbFragments(beat(replacing: 6, with: [onceBeat, realBeat])).scan.rows[6].flags, ["absorbed-fragment:1918"])
    }

    /// J1: Staraptor 1951, a one-reading fragment 1946, then the real Staraptor 1946: the fragment belongs to the one AHEAD (same CP), so it is absorbed
    /// into it, not flagged as a duplicate beside 1951.
    func testAFragmentBelongsToTheSameCPNeighbourAheadNotTheDifferentOneBehind() {
        let t0 = 100 + 6 * 1.2
        let a = row(0, "Staraptor", cp: 1951, hp: 140, bars: IVs(atk: 11, def: 11, hp: 13), times: [t0 + 0.1, t0 + 0.4, t0 + 0.7, t0 + 1.0])
        let b = row(0, "Staraptor", cp: 1946, hp: 140, bars: IVs(atk: 11, def: 10, hp: 12), times: [t0 + 1.6, t0 + 1.9, t0 + 2.2])
        for (fbars, conf) in [(IVs(atk: 11, def: 11, hp: 13), 0.4), (IVs(atk: 11, def: 11, hp: 12), 0.4)] {
            let f = row(0, "Staraptor", cp: 1946, hp: 140, bars: fbars, times: [t0 + 1.3], conf: conf)
            var s = beat(15, replacing: 6, with: [a, f, b])
            s.rows.remove(at: 9); for i in s.rows.indices { s.rows[i].index = i + 1 }
            let r = Refine.absorbFragments(s)
            let st = r.scan.rows.filter { $0.name == "Staraptor" }
            XCTAssertEqual(st.map { $0.cp }, [1951, 1946], "two Pokémon, not three rows")
            XCTAssertFalse(st.contains { $0.flags.contains { $0.hasPrefix("read-once-beside") } })
            XCTAssertEqual(st[1].frames.count, 4, "the fragment's reading joined the real 1946")
            XCTAssertEqual(st[1].flags, ["absorbed-fragment:1946"])
        }
    }

    /// A good row (2 readings, exact) beside a 1-reading unsolved fragment: the good row is kept, with the fragment's readings joined to it.
    func testTheRowThatSolvedExactlyIsKeptAndTheFragmentsReadingsJoinIt() {
        let t0 = 100 + 6 * 1.2
        let good = row(0, "Moltres", cp: 1982, bars: IVs(atk: 13, def: 10, hp: 10), times: [t0 + 0.1, t0 + 0.3])
        let frag = row(0, "Moltres", cp: 198, bars: IVs(atk: 13, def: 10, hp: 10), times: [t0 + 0.5], solved: false)
        for order in [[good, frag], [frag, good]] {
            var s = beat(replacing: 6, with: order)
            if order[0].cp == 198 { s.rows[6].frames = [frame(t0 + 0.1, cp: 198, hp: "100/100", ivs: "13/10/10")]; s.rows[7].frames = good.frames.map { var f = $0; f.time! += 0.3; return f } }
            let r = Refine.absorbFragments(s)
            XCTAssertEqual(r.scan.rows.count, 14)
            XCTAssertEqual(r.scan.rows[6].cp, 1982, "the exact row is kept, not the unsolved fragment")
            XCTAssertEqual(r.scan.rows[6].solveStatus, "exact")
            XCTAssertEqual(r.scan.rows[6].frames.count, 3, "the fragment's reading joins the row")
        }
    }

    /// A re-solve after an absorption keeps the flag: a row replaced by a freshly solved one carries what the earlier steps flagged on it.
    func testCarriedFlagsSurviveAResolve() {
        var r = row(1, "Moltres", cp: 1982, bars: IVs(atk: 13, def: 10, hp: 10), times: [1, 2])
        r.flags = ["absorbed-other-cp:182", "ivs-disagree", "read-once-beside:1951", "cp-outlier-dropped:1910", "single-read"]
        XCTAssertEqual(Refine.carriedFlags(r), ["absorbed-other-cp:182", "read-once-beside:1951", "cp-outlier-dropped:1910"])
    }

    /// The rows' values on the two 300-Pokémon runs are what they were before the fourth round (counts 311 and 310) except the one part-read row of each that round 24 absorbs (Heatmor 64 in run8, Charizard 632 in run9: counts 310 and 309); only flags may differ.
    func testRun8AndRun9RowValuesAreUnchangedByTheFragmentAndBarsFixes() throws {
        for (log, expected, rows) in [("device-run8-tap-300.replay.jsonl", "rows-before-fourth-round-run8.txt", 310), ("device-run9-tap-300b.replay.jsonl", "rows-before-fourth-round-run9.txt", 309)] {
            let r = try refine(log, paging: PagingHint(pagedByCommand: true))
            let got = r.scan.rows.map { "\($0.display)|\($0.cp)|\($0.hp.map(String.init) ?? "-")|\($0.ivs.map { "\($0.atk)/\($0.def)/\($0.hp)" } ?? "-")|\($0.level.map { String($0) } ?? "-")" }
            let want = try String(contentsOf: Fixture.url(expected), encoding: .utf8).split(separator: "\n").map(String.init)
            XCTAssertEqual(got.count, rows, log)
            XCTAssertEqual(got, want, log)
        }
    }

    // MARK: the device logs

    private func refine(_ fixture: String, paging: PagingHint? = PagingHint(pagedByCommand: true)) throws -> Refine.Refined {
        let l = try ReplayReadings.load(url: Fixture.url(fixture))
        let base = try sharedEngine.finish(readings: l.readings)
        return try Refine.apply(to: base, readings: l.readings, ticks: l.ticks, engine: sharedEngine, paging: paging)
    }

    /// Tap 1.2 s, the Moltres whose first frame read CP1910 (the wing over the last digit; the true CP is 1918).
    func testTheMoltresPhantomIsGone() throws {
        let r = try refine("device-run7-tap-1.2-phantom.replay.jsonl", paging: PagingHint(pagedByCommand: true, expectedPeriod: 1.2))
        XCTAssertEqual(r.scan.rows.map { "\($0.display) \($0.cp)" }, Self.tapTruth)
        XCTAssertFalse(r.scan.rows.contains { $0.display == "Moltres" && $0.cp == 1910 })
        let m = try XCTUnwrap(r.scan.rows.first { $0.display == "Moltres" && $0.cp == 1918 })
        XCTAssertEqual(m.hp, 129)
        XCTAssertEqual(m.ivs, IVs(atk: 13, def: 10, hp: 10))
        XCTAssertTrue(m.flags.contains("cp-outlier-dropped:1910"))
        XCTAssertTrue(r.scan.review.contains { $0.cp == 1918 }, "the change shows in review")
        XCTAssertEqual(r.changes.filter { $0.kind == .cpOutlierDropped }.count, 1)
        let pair = r.scan.rows.filter { $0.display == "Staraptor" && $0.cp == 1986 && $0.hp == 139 }
        XCTAssertEqual(pair.count, 2)
        XCTAssertTrue(pair[1].flags.contains("split-by-timing"))
        XCTAssertTrue(r.scan.unmatched.isEmpty)
    }

    func testTheCleanTapRunStaysFiftyOne() throws {
        let r = try refine("device-run5-tap-1.2.replay.jsonl", paging: PagingHint(pagedByCommand: true, expectedPeriod: 1.2))
        XCTAssertEqual(r.scan.rows.map { "\($0.display) \($0.cp)" }, Self.tapTruth)
        XCTAssertFalse(r.changes.contains { $0.kind == .fragmentAbsorbed || $0.kind == .cpOutlierDropped })
    }

    /// Tap 1.0 s (one reading per Pokemon). What it gives today, pinned so a change is seen: the phantom Scyther 2017 and the
    /// duplicate Charizard 2017 are no longer rows (each came from ONE frame, a hidden CP computed from mid-animation bars, and
    /// stays visible in `unmatched`), but two things are still wrong:
    /// - the Moltres whose CP read only "19" (a PREFIX of the CP; the recovery in the JavaScript only knows tails) was listed as "Moltres 19": the true CP is 1960, now found from the "60" on the
    ///   frame beside it, the HP and the bars (`recoverLeadingDigit`, two leading digits);
    /// - the second Staraptor 1986 (HP 139, the identical pair) is missing: the beat at 1.0 s is not regular enough (regularity 0.20)
    ///   for the timing split.
    func testTheOneSecondTapRunPinned() throws {
        let r = try refine("device-run6-tap-1.0.replay.jsonl")
        let got = r.scan.rows.map { "\($0.display) \($0.cp)" }
        XCTAssertEqual(got.count, 50)
        XCTAssertFalse(got.contains("Scyther 2017"))
        XCTAssertEqual(got.filter { $0 == "Charizard 2017" }.count, 1)
        XCTAssertEqual(Set(Self.tapTruth).subtracting(got), [], "the Moltres whose CP read only \"19\" is 1960: the HP, the bars and \"60\" on the frame beside it (DuoCpMisreadTests, rule D)")
        XCTAssertEqual(Self.tapTruth.filter { $0 == "Staraptor 1986" }.count - got.filter { $0 == "Staraptor 1986" }.count, 1, "one of the identical pair is missing")
        XCTAssertFalse(got.contains("Moltres 19"))
        XCTAssertEqual(r.scan.unmatched.map { "\($0.name ?? "?") \($0.cpOptions ?? [])" }.sorted(), ["Charizard [2017]", "Scyther [2017]"])
    }

    // MARK: real clips (opt-in)

    func testRealClipsRowCountsWithFragmentAbsorption() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["POGO_PARITY"] == "1", "set POGO_PARITY=1 to run the real-data checks")
        let dir = ProcessInfo.processInfo.environment["POGO_FRAMES_OUT"] ?? "/Users/greg-mb/Developer/personal/pogo-frames/_out"
        // darentas-01 is 448 since bf12a12 (3 Oct), and 448 is ONE SHORT of the box: Darentas has two Fidough 768 / 89 (15/4/10 and 15/11/12; run23's
        // full scan and the owner in the game, round 31a), read 3 and 4 times here. With no paging hint a bars split needs a known period, so the two
        // stay one row flagged ivs-disagree (bf12a12's accepted limit for hand-paged clips). The 1 Oct Poke Genie export lists only one, but it holds
        // 1,340 of about 1,750 Pokémon. 449 (8aa01fd) was right; this count guards the current rule, not the truth.
        for (name, rows) in [("marathon-phone", 47), ("v3", 109), ("darentas-01", 448), ("darentas-02", 771), ("darentas-03", 144), ("marathon-ipad-mini", 46)] as [(String, Int)] {
            let url = URL(fileURLWithPath: "\(dir)/\(name).swift.readings.json")
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let l = try ReplayReadings.load(url: url)
            let base = try sharedEngine.finish(readings: l.readings)
            let r = try Refine.apply(to: base, readings: l.readings, ticks: l.ticks, engine: sharedEngine)
            print("FRAGMENT \(name): base \(base.rows.count) refined \(r.scan.rows.count) absorbed \(r.changes.filter { $0.kind == .fragmentAbsorbed }.count) outliers \(r.changes.filter { $0.kind == .cpOutlierDropped }.count)")
            XCTAssertEqual(r.scan.rows.count, rows, name)
        }
    }
}
