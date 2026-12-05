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
        var ungated = [Int: (any: Int, pairs: Int)]()   // the same without the tier-1 gate, for the figures the README gives
        // and the other way: the digit pairs of a real misread (true digit 6 read as 5, ...) with the bars read right: how often the unique fit gives the true CP back
        var misreads = 0, recovered = 0, recoveredEligible = 0, recoveredWrong = 0, recoveredNothing = 0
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
                    var u = ungated[abs(delta)] ?? (0, 0)
                    if unique(row.cp, moved, pairsOnly: false) != nil { u.any += 1 }
                    if unique(row.cp, moved, pairsOnly: true) != nil { u.pairs += 1 }
                    ungated[abs(delta)] = u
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
                    if let u = unique(read, ivs, pairsOnly: true) { if u == row.cp { recovered += 1 } else { recoveredWrong += 1 } } else { recoveredNothing += 1 }
                } }
            }
        }
        for (size, t) in tally.sorted(by: { $0.key < $1.key }) {
            print("DIGITFIT bar off by \(size): \(t.tried) cases, C looks at \(t.eligible), unique fit any digit \(t.any), confusion pairs only \(t.pairs)")
        }
        for (size, u) in ungated.sorted(by: { $0.key < $1.key }) { print("DIGITFIT without the tier-1 gate, bar off by \(size): any digit \(u.any), pairs \(u.pairs)") }
        print("DIGITFIT \(correct) correct rows; \(misreads) pair misreads with the bars right, C looks at \(recoveredEligible), gives the true CP back in \(recovered), a different CP in \(recoveredWrong), none in \(recoveredNothing)")
        XCTAssertGreaterThan(tally[1]?.tried ?? 0, 500)
        XCTAssertEqual(tally[1]?.eligible, 0, "a bar one notch off always has a tier-1 explanation, so rule C never looks at it")
        // a bar two notches off, the rows C looks at: the pairs give a wrong CP in under 1.5% of them (15 of 1233 measured with nine pairs; 9 with six), any digit in 16%
        XCTAssertLessThanOrEqual(Double(tally[2]?.pairs ?? 0), Double(tally[2]?.eligible ?? 1) * 0.015)
        XCTAssertGreaterThan(Double(tally[2]?.any ?? 0), Double(tally[2]?.eligible ?? 1) * 0.10, "any digit is not tight enough: the reason C takes the pairs only")
        // with the six pairs every misread C looked at gave the true CP back (564 of 564); with the nine, 852 of 853 do and none gives a different CP: the one other has no unique fit, so C leaves it for the check
        XCTAssertEqual(recoveredWrong, 0, "no pair misread C looks at gives a different CP")
        XCTAssertGreaterThanOrEqual(recovered, recoveredEligible - 1, "all but at most one pair misread C looks at give the true CP back")
        XCTAssertGreaterThan(ungated[1]?.any ?? 0, (ungated[1]?.pairs ?? 0) * 5)
    }

    /// Rules A and B in the scenario that fools a vote-less rule: the true CP read twice, one frame misread (each place in turn, the digit one up), one bar a notch off. The JavaScript keeps the true CP
    /// (read twice, within a notch of the bars); A and B must not move it. Counted over every such case: rows whose CP ends up other than the true one, and rows that got a `cp-inferred` flag.
    func testRulesAAndBNeverMoveACpReadTwiceWhenOneBarIsANotchOff() throws {
        var cases = 0, wrongCp = 0, inferred = 0, seen = Set<String>()
        for url in try fixtureLogs() {
            let loaded = try ReplayReadings.load(url: url)
            for row in try sharedEngine.finish(readings: loaded.readings).rows where row.solveStatus == "exact" {
                guard let hp = row.hp, let ivs = row.ivs, let stats = gm.byId[row.speciesId]?.baseStats, row.cp >= 1000, row.cp < 10000 else { continue }
                guard seen.insert("\(row.speciesId) \(row.cp) \(hp) \(ivs.atk)/\(ivs.def)/\(ivs.hp)").inserted, seen.count % 2 == 0 else { continue }
                for bar in 0..<3 {
                    var v = [ivs.atk, ivs.def, ivs.hp]
                    v[bar] += v[bar] < 15 ? 1 : -1
                    let moved = IVs(atk: v[0], def: v[1], hp: v[2])
                    guard Refine.exactLevels(stats, cp: row.cp, hp: hp, ivs: moved).isEmpty else { continue }
                    let digits = String(row.cp).compactMap { $0.wholeNumberValue }
                    for k in digits.indices {
                        var d = digits; d[k] = (d[k] + 1) % 10
                        guard !(k == 0 && d[k] == 0) else { continue }
                        let misread = d.reduce(0) { $0 * 10 + $1 }
                        let readings: [FrameReading] = [row.cp, row.cp, misread].enumerated().map { i, cp in
                            var f = FrameReading(frame: "q\(i)", time: Double(i) * 0.4)
                            f.cp = cp; f.cpText = "CP\(cp)"; f.cpReads = [cp]
                            f.name = row.display; f.nameText = row.display; f.nameConfidence = 1; f.nameWeak = false; f.nameAttached = false; f.speciesIds = [row.speciesId]
                            f.hp = HP(current: hp, max: hp); f.hpText = "\(hp) / \(hp) HP"; f.ivs = moved; f.ivConfidence = 0.9
                            return f
                        }
                        let base = try sharedEngine.finish(readings: readings)
                        let out = try Refine.apply(to: base, readings: readings, ticks: [], engine: sharedEngine, paging: nil)
                        cases += 1
                        if out.scan.rows.count != 1 || out.scan.rows[0].cp != row.cp { wrongCp += 1 }
                        if out.scan.rows.contains(where: { $0.flags.contains { $0.hasPrefix("cp-inferred") } }) { inferred += 1 }
                    }
                }
            }
        }
        print("DIGITFIT A and B, true CP read twice, one frame misread, one bar a notch off: \(cases) cases, wrong CP \(wrongCp), changed (cp-inferred) \(inferred)")
        XCTAssertGreaterThan(cases, 300)
        XCTAssertEqual(wrongCp, 0); XCTAssertEqual(inferred, 0)
    }

    /// Rule C's start from the row's full-length read, measured at its worst: a `no-level-fits` row whose own CP is a short read ("16") that wins the vote, beside ONE full-length read that is RIGHT. Whatever C changes is wrong.
    /// Every correct exact row of the fixtures with a CP of three or four digits is built as readings [true CP, short, short] (the short read twice, so it wins the vote), the short read being the last two digits with
    /// one of them misread, and one bar moved two notches (up and down) so that the true CP fits no level. Three shapes: the misread digit by a listed pair (true digit read as the pair says), by any other digit,
    /// and, with the bars right and the short read the true tail, the HP read one off (the true CP then fits no level either). End to end through `Refine.apply`; "looked at" is a row the solver gave up on
    /// (`no-level-fits`) with the short read as its CP, "wrong" a CP C put in from the full-length read other than the true one.
    func testHowOftenTheFullLengthReadPathFitsAWrongCp() throws {
        struct Tally { var cases = 0, looked = 0, wrong = 0 }
        var tallies = [String: Tally](), seen = Set<String>()
        func readings(_ row: ScanRow, hp: Int, bars: IVs, reads: [Int]) -> [FrameReading] {
            reads.enumerated().map { i, cp in
                var f = FrameReading(frame: "q\(i)", time: Double(i) * 0.4)
                f.cp = cp; f.cpText = cp >= 100 ? "CP\(cp)" : "\(cp)"; f.cpReads = [cp]
                f.name = row.display; f.nameText = row.display; f.nameConfidence = 1; f.nameWeak = false; f.nameAttached = false; f.speciesIds = [row.speciesId]
                f.hp = HP(current: hp, max: hp); f.hpText = "\(hp) / \(hp) HP"; f.ivs = bars; f.ivConfidence = 0.9
                return f
            }
        }
        func run(_ shape: String, _ row: ScanRow, hp: Int, bars: IVs, reads: [Int]) throws {
            let rs = readings(row, hp: hp, bars: bars, reads: reads)
            let base = try sharedEngine.finish(readings: rs)
            let out = try Refine.apply(to: base, readings: rs, ticks: [], engine: sharedEngine, paging: nil)
            var t = tallies[shape] ?? Tally()
            t.cases += 1
            if base.rows.count == 1, base.rows[0].flags.contains("no-level-fits"), base.rows[0].cp == reads[1] { t.looked += 1 }
            // rule C's own change (its text says "one digit different"): a three-digit full read is D's (`recoverLeadingDigit` writes the same flag), and not counted here
            if out.changes.contains(where: { $0.detail.contains("with one digit different") }), out.scan.rows.contains(where: { $0.flags.contains("cp-recovered:\($0.cp)-from-\(reads[0])") && $0.cp != reads[0] }) { t.wrong += 1 }
            tallies[shape] = t
        }
        var n = 0
        for url in try fixtureLogs() {
            let loaded = try ReplayReadings.load(url: url)
            for row in try sharedEngine.finish(readings: loaded.readings).rows where row.solveStatus == "exact" {
                guard let hp = row.hp, let ivs = row.ivs, let stats = gm.byId[row.speciesId]?.baseStats, row.cp >= 100, row.cp < 10000 else { continue }
                guard seen.insert("\(row.speciesId) \(row.cp) \(hp) \(ivs.atk)/\(ivs.def)/\(ivs.hp)").inserted else { continue }
                n += 1
                let size = row.cp >= 1000 ? "4-digit" : "3-digit"
                let digits = String(row.cp).compactMap { $0.wholeNumberValue }
                let tail = Array(digits.suffix(2))
                // the short reads: one tail digit misread, by a listed pair and by any digit (no leading 0: that is a one-digit read)
                var byPair = [Int](), byAny = [Int]()
                for k in 0..<2 { for r in 0...9 where r != tail[k] {
                    var d = tail; d[k] = r
                    guard d[0] != 0 else { continue }
                    let v = d[0] * 10 + d[1]
                    byAny.append(v)
                    if Refine.cpDigitConfusions.contains([tail[k], r]) { byPair.append(v) }
                } }
                for bar in 0..<3 { for delta in [-2, 2] {
                    var v = [ivs.atk, ivs.def, ivs.hp]
                    v[bar] += delta
                    guard (0...15).contains(v[bar]) else { continue }
                    let moved = IVs(atk: v[0], def: v[1], hp: v[2])
                    guard Refine.exactLevels(stats, cp: row.cp, hp: hp, ivs: moved).isEmpty else { continue }
                    for short in byPair { try run("bars two off, listed pair, \(size)", row, hp: hp, bars: moved, reads: [row.cp, short, short]) }
                    if n % 4 == 0 { for short in byAny { try run("bars two off, any digit, \(size)", row, hp: hp, bars: moved, reads: [row.cp, short, short]) } }
                } }
                for dh in [-1, 1] where hp + dh > 0 {
                    guard Refine.exactLevels(stats, cp: row.cp, hp: hp + dh, ivs: ivs).isEmpty else { continue }
                    try run("HP one off, short read the true tail, \(size)", row, hp: hp + dh, bars: ivs, reads: [row.cp, row.cp % 100, row.cp % 100])
                }
            }
        }
        for (shape, t) in tallies.sorted(by: { $0.key < $1.key }) {
            print("DIGITFIT full-length-read path, \(shape): \(t.cases) cases, \(t.looked) looked at, wrong CP from the full-length read \(t.wrong)")
        }
        XCTAssertGreaterThan(tallies["bars two off, listed pair, 4-digit"]?.looked ?? 0, 400)
        // three-digit rows are not taken by this start: nothing real asks for them. Measured with the restriction lifted (rule C alone) they were wrong in 4 of 640 with the pairs (0.63%), 10 of 2048 with any digit and
        // 1 of 200 with the HP one off, so this assertion is not structurally zero: it fails when the restriction is lifted.
        for (shape, t) in tallies where shape.hasSuffix("3-digit") { XCTAssertEqual(t.wrong, 0, shape) }
        // four-digit rows, bounds just above what was measured (pairs 3 of 1195, any digit 2 of 3139, HP 1 of 281)
        XCTAssertLessThanOrEqual(tallies["bars two off, listed pair, 4-digit"]?.wrong ?? 99, 4)
        XCTAssertLessThanOrEqual(tallies["bars two off, any digit, 4-digit"]?.wrong ?? 99, 3)
        XCTAssertLessThanOrEqual(tallies["HP one off, short read the true tail, 4-digit"]?.wrong ?? 99, 2)
        // control: the full-length read misread by a listed pair, the short read the true tail and the bars right (what the rule is for)
        var control = 0, recovered = 0, wrongControl = 0
        for url in try fixtureLogs() {
            let loaded = try ReplayReadings.load(url: url)
            for row in try sharedEngine.finish(readings: loaded.readings).rows where row.solveStatus == "exact" {
                guard let hp = row.hp, let ivs = row.ivs, let stats = gm.byId[row.speciesId]?.baseStats, row.cp >= 1000, row.cp < 10000 else { continue }
                let digits = String(row.cp).compactMap { $0.wholeNumberValue }
                for k in 0..<2 { for pair in Refine.cpDigitConfusions where pair[0] == digits[k] {
                    var d = digits; d[k] = pair[1]
                    let misread = d.reduce(0) { $0 * 10 + $1 }
                    guard Refine.exactLevels(stats, cp: misread, hp: hp, ivs: ivs).isEmpty else { continue }
                    let rs = readings(row, hp: hp, bars: ivs, reads: [misread, row.cp % 100])
                    let out = try Refine.apply(to: try sharedEngine.finish(readings: rs), readings: rs, ticks: [], engine: sharedEngine, paging: nil)
                    control += 1
                    if out.scan.rows.contains(where: { $0.cp == row.cp && $0.flags.contains("cp-recovered:\(row.cp)-from-\(misread)") }) { recovered += 1 }
                    else if out.scan.rows.contains(where: { $0.flags.contains { $0.hasPrefix("cp-recovered:") && $0.hasSuffix("-from-\(misread)") } }) { wrongControl += 1 }
                } }
            }
        }
        print("DIGITFIT full-length-read path control (a listed pair misread in the first two digits of the full read, short read the true tail, bars right): \(control) cases, true CP back in \(recovered), a different CP in \(wrongControl)")
        XCTAssertGreaterThan(recovered, 300); XCTAssertEqual(wrongControl, 0)
    }
}
