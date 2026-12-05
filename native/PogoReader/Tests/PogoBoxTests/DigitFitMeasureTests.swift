import Foundation
import XCTest
@testable import PogoBox
import PogoReader

/// How often rule C (`oneSwappedDigit`) would "fit" a wrong CP when the real fault is a bar misread by one notch. Every row the JavaScript solved exactly in the repo's replay fixtures is a correct Pokemon
/// (CP, HP, bars all agree at a level). Each of its three bars is moved by 1 (up and down, 0 to 15) to give the row a solver would bend; where the moved bars still fit the CP exactly the row is not bent and is
/// not counted. For the others, the CP's one-digit swaps are tried as `oneSwappedDigit` tries them (HP and the moved bars, exactly one candidate at exactly one level): a unique fit is a wrong CP put in place of a
/// right one. The reading-support rule is not modelled (it only removes candidates), so the figure is the worst case of a single read.
final class DigitFitMeasureTests: XCTestCase {
    private let gm = try! GameMaster.bundled()

    private func fixtureLogs() throws -> [URL] {
        let root = try XCTUnwrap(Bundle.module.resourceURL).appendingPathComponent("Fixtures")
        let all = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        return all.filter { $0.lastPathComponent.hasSuffix(".replay.jsonl") }.sorted { $0.path < $1.path }
    }

    func testHowOftenOneSwappedDigitFitsAWrongCpWhenABarIsMisread() throws {
        // by size of the bar error: rows tried, rows rule C would look at (no bars within a notch explain the CP), unique one-digit fits with any digit and with the confusion pairs only
        var rowsSeen = Set<String>(), correct = 0
        var tally = [Int: (tried: Int, eligible: Int, any: Int, pairs: Int)]()
        // and the other way: the digit pairs of a real misread (true digit 6 read as 5, ...) with the bars read right: how often the unique fit gives the true CP back
        var misreads = 0, recovered = 0, recoveredEligible = 0
        for url in try fixtureLogs() {
            let loaded = try ReplayReadings.load(url: url)
            for row in try sharedEngine.finish(readings: loaded.readings).rows where row.solveStatus == "exact" {
                guard let hp = row.hp, let ivs = row.ivs, let stats = gm.byId[row.speciesId]?.baseStats, row.cp >= 100 else { continue }
                guard rowsSeen.insert("\(row.speciesId) \(row.cp) \(hp) \(ivs.atk)/\(ivs.def)/\(ivs.hp)").inserted else { continue }
                correct += 1
                let top = cpAt(stats, IVs(atk: 15, def: 15, hp: 15), 51)
                func unique(_ cp: Int, _ bars: IVs, pairsOnly: Bool) -> Int? {
                    var fits = Set<Int>(), many = false
                    for c in Refine.swappedDigitCandidates(cp, pairsOnly: pairsOnly) where c <= top {
                        let l = Refine.exactLevels(stats, cp: c, hp: hp, ivs: bars)
                        if !l.isEmpty { fits.insert(c); if l.count > 1 { many = true } }
                    }
                    return fits.count == 1 && !many ? fits.first : nil
                }
                for bar in 0..<3 { for delta in [-2, -1, 1, 2] {
                    var v = [ivs.atk, ivs.def, ivs.hp]
                    v[bar] += delta
                    guard (0...15).contains(v[bar]) else { continue }
                    let moved = IVs(atk: v[0], def: v[1], hp: v[2])
                    guard Refine.exactLevels(stats, cp: row.cp, hp: hp, ivs: moved).isEmpty else { continue }
                    var t = tally[abs(delta)] ?? (0, 0, 0, 0)
                    t.tried += 1
                    if !Refine.plainFitsNearby([row.speciesId], cp: row.cp, hp: hp, ivs: moved, gameMaster: gm) {
                        t.eligible += 1
                        if unique(row.cp, moved, pairsOnly: false) != nil { t.any += 1 }
                        if unique(row.cp, moved, pairsOnly: true) != nil { t.pairs += 1 }
                    }
                    tally[abs(delta)] = t
                } }
                // a misread: one digit of the true CP replaced by the digit the screen showed for it, bars read right
                let digits = String(row.cp).compactMap { $0.wholeNumberValue }
                for k in digits.indices { for pair in Refine.cpDigitConfusions where pair[0] == digits[k] {
                    var d = digits; d[k] = pair[1]
                    guard !(k == 0 && pair[1] == 0) else { continue }
                    let read = d.reduce(0) { $0 * 10 + $1 }
                    guard Refine.exactLevels(stats, cp: read, hp: hp, ivs: ivs).isEmpty else { continue }
                    misreads += 1
                    if Refine.plainFitsNearby([row.speciesId], cp: read, hp: hp, ivs: ivs, gameMaster: gm) { continue }
                    recoveredEligible += 1
                    if unique(read, ivs, pairsOnly: true) == row.cp { recovered += 1 }
                } }
            }
        }
        for (size, t) in tally.sorted(by: { $0.key < $1.key }) {
            print("DIGITFIT bar off by \(size): \(t.tried) cases, C looks at \(t.eligible), unique fit any digit \(t.any), confusion pairs only \(t.pairs)")
        }
        print("DIGITFIT \(correct) correct rows; \(misreads) pair misreads with the bars right, C looks at \(recoveredEligible), gives the true CP back in \(recovered)")
        XCTAssertGreaterThan(tally[1]?.tried ?? 0, 500)
        XCTAssertEqual(tally[1]?.eligible, 0, "a bar one notch off always has a tier-1 explanation, so rule C never looks at it")
        XCTAssertLessThanOrEqual(Double(tally[2]?.pairs ?? 0), Double(tally[2]?.tried ?? 1) * 0.02)
    }
}
