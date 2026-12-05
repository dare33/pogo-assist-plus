import Foundation
import XCTest
@testable import PogoBox
import PogoReader

/// The rows Save asks about before saving: a CP worked out from the HP and the bars (`cp-inferred`), still to check and still going into the box (`BoxMerge.inferredCpRowsToSave`).
final class InferredCpRowsTests: XCTestCase {
    private let gm = try! GameMaster.bundled()
    private func date(_ day: Int) -> Date { Date(timeIntervalSince1970: 1_790_000_000 + Double(day) * 86_400) }
    private func row(_ id: String, cp: Int, hp: Int? = 150, ivs: IVs? = IVs(atk: 13, def: 12, hp: 15), flags: [String] = []) -> ScanRow {
        let nf = GameMaster.nameAndForm(gm.byId[id]?.name ?? id)
        return ScanRow(index: 1, name: nf.name, display: nf.name, form: nf.form, speciesId: id, dex: gm.byId[id]?.dex, cp: cp, hp: hp, ivs: ivs, ivsRead: ivs, ivsGuess: nil,
                       level: 20, levelMax: 20, dust: 1000, solveStatus: "exact", flags: flags, frames: [])
    }
    private func entry(_ r: ScanRow, _ id: String) -> BoxEntry { BoxEntry(id: id, row: r, firstSeen: date(0), lastSeen: date(0)) }
    private func plan(_ s: [ScanRow], _ v: [BoxEntry] = []) -> BoxMerge.Plan { BoxMerge.plan(scanned: s, into: v, kind: .partial, scanDate: date(5), gameMaster: gm) }
    private func named(_ p: BoxMerge.Plan, _ r: [Int: BoxMerge.Resolution] = [:], _ v: [BoxEntry] = []) -> [Int] { BoxMerge.inferredCpRowsToSave(p, resolutions: r, saved: v, gameMaster: gm) }
    private func inferred(_ cp: Int) -> [String] { ["cp-inferred:\(cp)-from-\(cp / 10)"] }

    /// The rows named are exactly the saved entries that carry a `cp-inferred` flag from this scan after `BoxMerge.apply` (matched by CP, which each test keeps distinct).
    private func assertAgreesWithApply(_ p: BoxMerge.Plan, _ r: [Int: BoxMerge.Resolution], _ v: [BoxEntry], file: StaticString = #filePath, line: UInt = #line) throws {
        var n = 0
        let out = try BoxMerge.apply(p, resolutions: r, to: v, makeID: { n += 1; return "n\(n)" })
        let flagged = out.filter { $0.row.flags.contains { $0.hasPrefix("cp-inferred") } }.map(\.row.cp).sorted()
        XCTAssertEqual(named(p, r, v).map { p.scanned[$0].cp }.sorted(), flagged, "the ask names what apply writes", file: file, line: line)
    }

    func testOnlyRowsWithTheInferredFlagCount() throws {
        let p = plan([row("dragonite", cp: 2665, flags: inferred(2665)), row("rayquaza", cp: 4262, flags: ["cp-computed:4262"]),
                      row("garchomp", cp: 3000, flags: ["cp-recovered:3000"]), row("pidgey", cp: 100), row("snorlax", cp: 2410, flags: inferred(2410) + ["hp-unread"])])
        XCTAssertEqual(named(p), [0, 4], "new rows are written with their flags")
        try assertAgreesWithApply(p, [:], [])
    }

    func testTheFlagIsAlwaysACheckNeverANote() {
        let r = row("dragonite", cp: 2665, flags: inferred(2665))
        XCTAssertEqual(r.checkFlags, inferred(2665))
        XCTAssertTrue(r.needsCheck)
        XCTAssertTrue(row("rayquaza", cp: 4262, flags: ["cp-recovered:4262"]).checkFlags.isEmpty, "cp-recovered alone is a note on an exact row")
    }

    func testARowPairedAsSameIsNotNamed() throws {
        let saved = [entry(row("dragonite", cp: 2665), "d1")]
        let p = plan([row("dragonite", cp: 2665, flags: inferred(2665))], saved)
        XCTAssertEqual(p.same.map(\.scanned), [0], "an identical row is Same: only last seen is written")
        XCTAssertEqual(named(p, [:], saved), [])
        try assertAgreesWithApply(p, [:], saved)
    }

    func testAnExistingAnswerThatWritesValuesIsNamedAndOneThatOnlyMarksSeenIsNot() throws {
        // powered up: "it is this one" writes the row's CP and flag
        let saved = [entry(row("dragonite", cp: 2500), "d1")]
        let p = plan([row("dragonite", cp: 2665, flags: inferred(2665))], saved)
        XCTAssertEqual(p.unsure.map(\.kind), [.poweredUp])
        XCTAssertEqual(named(p, [0: .existing("d1")], saved), [0])
        XCTAssertEqual(named(p, [0: .new], saved), [0], "added as new: written too")
        XCTAssertEqual(named(p, [0: .leaveOut], saved), [])
        XCTAssertEqual(named(p, [:], saved), [], "open question: Save is blocked, nothing is asked about")
        try assertAgreesWithApply(p, [0: .existing("d1")], saved)
        try assertAgreesWithApply(p, [0: .new], saved)
        try assertAgreesWithApply(p, [0: .leaveOut], saved)
        // a part read of a saved CP is untrusted: answered "the saved one" it only marks seen, nothing of the row is written
        let big = [entry(row("staraptor", cp: 1951, hp: 142), "s1")]
        let q = plan([row("staraptor", cp: 951, hp: 142, ivs: IVs(atk: 1, def: 1, hp: 1), flags: ["no-level-fits"] + inferred(951))], big)
        XCTAssertEqual(q.unsure.map(\.kind), [.partialRead])
        XCTAssertEqual(named(q, [0: .existing("s1")], big), [])
        XCTAssertEqual(named(q, [0: .new], big), [0])
        try assertAgreesWithApply(q, [0: .existing("s1")], big)
        try assertAgreesWithApply(q, [0: .new], big)
    }

    func testSameCpAndHpWithOtherIvsKeepsTheSavedEntryAndIsNotNamed() throws {
        // the saved IVs are an exact read, so "it is this one" keeps them and only flags the entry for the IVs: the row's flag is not written
        let saved = [entry(row("tympole", cp: 623, hp: 108, ivs: IVs(atk: 6, def: 11, hp: 14)), "t1")]
        let p = plan([row("tympole", cp: 623, hp: 108, ivs: IVs(atk: 5, def: 10, hp: 13), flags: inferred(623))], saved)
        XCTAssertFalse(p.unsure.isEmpty)
        let r: [Int: BoxMerge.Resolution] = [0: .existing("t1")]
        XCTAssertEqual(BoxMerge.effect(p, p.unsure[0], candidate: saved[0], gameMaster: gm), .keepsIVsAndFlags)
        XCTAssertEqual(named(p, r, saved), [])
        try assertAgreesWithApply(p, r, saved)
    }

    func testAMegaRowAddedAsNewIsNotNamedBecauseApplyDropsItsFlags() throws {
        let p = plan([row("blaziken_mega", cp: 3970, hp: 167, flags: inferred(3970)), row("dragonite", cp: 2665, flags: inferred(2665))])
        XCTAssertNotNil(p.megaBases[0])
        XCTAssertEqual(named(p), [1])
        try assertAgreesWithApply(p, [:], [])
    }

    func testNoRowsWithTheFlagGivesNothing() {
        XCTAssertEqual(named(plan([row("pidgey", cp: 100), row("eevee", cp: 200, flags: ["hp-unread"])])), [])
    }

    func testMixedScanNamesExactlyWhatApplyWrites() throws {
        let saved = [entry(row("dragonite", cp: 2665), "d1"), entry(row("garchomp", cp: 2900), "g1")]
        let p = plan([row("dragonite", cp: 2665, flags: inferred(2665)), row("garchomp", cp: 3001, flags: inferred(3001)), row("snorlax", cp: 2410, flags: inferred(2410)),
                      row("rayquaza", cp: 4262, flags: ["cp-computed:4262"])], saved)
        let r: [Int: BoxMerge.Resolution] = Dictionary(uniqueKeysWithValues: p.unsure.map { ($0.scanned, BoxMerge.Resolution.existing($0.candidates[0])) })
        try assertAgreesWithApply(p, r, saved)
        XCTAssertTrue(named(p, r, saved).contains(2) && !named(p, r, saved).contains(0))
    }

    func testRowWriteGivesEachKindOfRowItsOutcome() {
        let saved = [entry(row("dragonite", cp: 2665), "d1"), entry(row("garchomp", cp: 2900), "g1")]
        let p = plan([row("dragonite", cp: 2665), row("garchomp", cp: 3001), row("snorlax", cp: 2410)], saved)
        let byId = Dictionary(uniqueKeysWithValues: saved.map { ($0.id, $0) })
        XCTAssertEqual(BoxMerge.rowWrite(p, resolutions: [:], row: 0, saved: byId, gameMaster: gm), .marksSeenOnly)
        XCTAssertEqual(BoxMerge.rowWrite(p, resolutions: [:], row: 2, saved: byId, gameMaster: gm), .addsEntry)
        XCTAssertEqual(BoxMerge.rowWrite(p, resolutions: [:], row: 1, saved: byId, gameMaster: gm), .open)
        XCTAssertEqual(BoxMerge.rowWrite(p, resolutions: [1: .existing("g1")], row: 1, saved: byId, gameMaster: gm), .updatesEntry("g1"))
        XCTAssertEqual(BoxMerge.rowWrite(p, resolutions: [:], row: 9, saved: byId, gameMaster: gm), .unplanned)
    }
}
