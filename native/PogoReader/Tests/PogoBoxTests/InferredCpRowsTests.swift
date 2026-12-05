import Foundation
import XCTest
@testable import PogoBox
import PogoReader

/// The rows Save asks about before saving: a CP worked out from the HP and the bars (`cp-inferred`), still to check and still going into the box (`BoxMerge.inferredCpRowsToSave`).
final class InferredCpRowsTests: XCTestCase {
    private let gm = try! GameMaster.bundled()
    private func date(_ day: Int) -> Date { Date(timeIntervalSince1970: 1_790_000_000 + Double(day) * 86_400) }
    private func row(_ id: String, cp: Int, hp: Int? = 150, flags: [String] = []) -> ScanRow {
        let nf = GameMaster.nameAndForm(gm.byId[id]?.name ?? id)
        let ivs = IVs(atk: 13, def: 12, hp: 15)
        return ScanRow(index: 1, name: nf.name, display: nf.name, form: nf.form, speciesId: id, dex: gm.byId[id]?.dex, cp: cp, hp: hp, ivs: ivs, ivsRead: ivs, ivsGuess: nil,
                       level: 20, levelMax: 20, dust: 1000, solveStatus: "exact", flags: flags, frames: [])
    }
    private func entry(_ r: ScanRow, _ id: String) -> BoxEntry { BoxEntry(id: id, row: r, firstSeen: date(0), lastSeen: date(0)) }
    private func plan(_ s: [ScanRow], _ v: [BoxEntry] = []) -> BoxMerge.Plan { BoxMerge.plan(scanned: s, into: v, kind: .partial, scanDate: date(5), gameMaster: gm) }

    func testOnlyRowsWithTheInferredFlagCount() {
        let p = plan([row("dragonite", cp: 2665, flags: ["cp-inferred:2665-from-265"]), row("rayquaza", cp: 4262, flags: ["cp-computed:4262"]),
                      row("garchomp", cp: 3000, flags: ["cp-recovered:3000"]), row("pidgey", cp: 100), row("snorlax", cp: 2410, flags: ["cp-inferred:2410-from-241", "hp-unread"])])
        XCTAssertEqual(BoxMerge.inferredCpRowsToSave(p, resolutions: [:]), [0, 4])
    }

    func testTheFlagIsAlwaysACheckNeverANote() {
        let r = row("dragonite", cp: 2665, flags: ["cp-inferred:2665-from-265"])
        XCTAssertEqual(r.checkFlags, ["cp-inferred:2665-from-265"])
        XCTAssertTrue(r.needsCheck)
        XCTAssertTrue(row("rayquaza", cp: 4262, flags: ["cp-recovered:4262"]).checkFlags.isEmpty, "cp-recovered alone is a note on an exact row")
    }

    func testARowAnsweredDontIncludeIsNotCountedAndAnotherAnswerKeepsIt() {
        let saved = [entry(row("dragonite", cp: 2500), "d1"), entry(row("garchomp", cp: 2900), "g1")]
        let p = plan([row("dragonite", cp: 2665, flags: ["cp-inferred:2665-from-265"]), row("garchomp", cp: 3000, flags: ["cp-inferred:3000-from-300"])], saved)
        XCTAssertEqual(p.unsure.map(\.scanned).sorted(), [0, 1], "both are asked about (powered up or not), so each can be answered")
        XCTAssertEqual(BoxMerge.inferredCpRowsToSave(p, resolutions: [:]), [0, 1], "unanswered rows count: Save is blocked first, then asks")
        XCTAssertEqual(BoxMerge.inferredCpRowsToSave(p, resolutions: [0: .leaveOut]), [1])
        XCTAssertEqual(BoxMerge.inferredCpRowsToSave(p, resolutions: [0: .existing("d1"), 1: .new]), [0, 1])
        XCTAssertEqual(BoxMerge.inferredCpRowsToSave(p, resolutions: [0: .leaveOut, 1: .leaveOut]), [])
    }

    func testNoRowsWithTheFlagGivesNothing() {
        XCTAssertEqual(BoxMerge.inferredCpRowsToSave(plan([row("pidgey", cp: 100), row("eevee", cp: 200, flags: ["hp-unread"])]), resolutions: [:]), [])
    }
}
