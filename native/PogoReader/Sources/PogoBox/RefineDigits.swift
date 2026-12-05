import Foundation
import PogoReader

extension Refine {
    // The CP text is often misread (a leading digit lost, one digit swapped) while the HP and the bars are read correctly. Three steps put the CP that fits the HP and the bars
    // exactly as read ahead of one that needs the bars changed or thrown away: `preferFittingRead` (A), `digitConsensus` (B) and `oneSwappedDigit` (C). They run on the finished rows,
    // after `recoverLeadingDigit`, and only on a row the solver bent (`ivs-corrected-from`, `ambiguous-ivs`; C also `no-level-fits`) with settled bars, an HP and a confident name.
    // The shared test, as in `recoverLeadingDigit`: of everything tried, EXACTLY ONE CP gives the row's HP and exactly its bars, at exactly one level (A takes the first fitting
    // read and tolerates several levels, since it adds no candidate of its own). Every changed row gets the flag `cp-inferred:<cp>-from-<old>` (a check: "To check", never a note) next to the flag the JavaScript uses for the same kind of change (`cp-chosen`, `cp-recovered`, which on an exact row are only notes).
    // A row with a swipe tick inside its readings (`t0 < tick <= t1`) is skipped by A, B and C: the readings on both sides of a tick may be two cards.

    /// The digit pairs a CP misread was seen to make in the real scans: (true digit, digit read). 6 read as 5, 1 as 4, 9 as 0, 4 as 1, 3 as 0, 3 as 8, and (the two Duo scans of 5 Dec) 6 as 1, 6 as 4, 6 as 8.
    static let cpDigitConfusions: Set<[Int]> = [[6, 5], [1, 4], [9, 0], [4, 1], [3, 0], [3, 8], [6, 1], [6, 4], [6, 8]]

    /// A row the solver bent or gave up on whose bars were read in earnest. `statuses` says which solver outcomes qualify.
    private static func bentInputs(_ row: ScanRow, allowNoFit: Bool) -> (hp: Int, read: IVs)? {
        let bent = row.solveStatus == "corrected" && row.flags.contains { $0.hasPrefix("ivs-corrected-from-") }
            || row.solveStatus == "ambiguous" && row.flags.contains { $0.hasPrefix("ambiguous-ivs") }
        let noFit = allowNoFit && row.solveStatus == "none" && row.flags.contains("no-level-fits")
        guard bent || noFit, let hp = row.hp, let read = row.ivsRead, row.cp > 0 else { return nil }
        guard !row.flags.contains("bars-unsettled"), !row.flags.contains("ivs-disagree"), !row.flags.contains("name-low-confidence") else { return nil }
        // A Mega's CP is stored on its base Pokemon's saved entry without the row's flags, so a worked-out CP would lose its check there: Mega rows are left as the solver had them.
        guard !isMegaForm(row.speciesId) else { return nil }
        return (hp, read)
    }

    /// The CP reads of a row's own readings (the voted CP and every partial read), at least two digits.
    private static func rowReads(_ row: ScanRow, readings: [FrameReading], labelIndex: [String: Int]) -> [Int] {
        var reads = [Int]()
        for f in row.frames {
            guard let l = f.frame.flatMap({ labelIndex[$0] }) else { continue }
            for c in readings[l].cpReads ?? readings[l].cp.map({ [$0] }) ?? [] where c >= 10 && !reads.contains(c) { reads.append(c) }
        }
        if row.cp >= 10, !reads.contains(row.cp) { reads.append(row.cp) }
        return reads
    }

    /// The species ids (of the screen's own name) that give this CP and HP with exactly these bars, and the levels it happens at. Empty when the CP is above what the species can reach.
    static func exactFit(_ cp: Int, hp: Int, ivs: IVs, ids: [String], gameMaster gm: GameMaster) -> (ids: [String], levels: Set<Double>) {
        var found = [String](), levels = Set<Double>()
        for id in ids {
            guard let stats = gm.byId[id]?.baseStats, cp <= cpAt(stats, IVs(atk: 15, def: 15, hp: 15), 51) else { continue }
            let l = exactLevels(stats, cp: cp, hp: hp, ivs: ivs)
            if !l.isEmpty { found.append(id); levels.formUnion(l) }
        }
        return (found, levels)
    }

    /// Of these candidate CPs, the one that fits when exactly one does at exactly one level.
    private static func uniqueFit(_ candidates: Set<Int>, hp: Int, ivs: IVs, ids: [String], gameMaster gm: GameMaster) -> (cp: Int, ids: [String], level: Double)? {
        var fits = [(cp: Int, ids: [String], level: Double)]()
        for cp in candidates.sorted() {
            let f = exactFit(cp, hp: hp, ivs: ivs, ids: ids, gameMaster: gm)
            if !f.ids.isEmpty { fits.append((cp, f.ids, f.levels.min()!)); if f.levels.count > 1 { return nil } }
        }
        return fits.count == 1 ? fits[0] : nil
    }

    /// A Mega or Primal form's species id (`staraptor_mega`, `charizard_mega_x`, `kyogre_primal`).
    static func isMegaForm(_ id: String) -> Bool { ["_mega_x", "_mega_y", "_mega", "_primal"].contains { id.hasSuffix($0) } }

    /// A swipe tick lies inside the row's readings (`t0 < tick <= t1`, the convention of the grouper): the readings on its two sides may be two cards.
    private static func tickInside(_ row: ScanRow, _ ticks: [Double]) -> Bool {
        let times = row.frames.compactMap(\.time)
        guard let a = times.min(), let b = times.max() else { return false }
        return ticks.contains { $0 > a && $0 <= b }
    }

    /// What each reading of the row's frames shows as a CP, as text (one array per reading).
    private static func frameReadTexts(_ row: ScanRow, readings: [FrameReading], labelIndex: [String: Int]) -> [[String]] {
        row.frames.compactMap { f in
            guard let l = f.frame.flatMap({ labelIndex[$0] }) else { return nil }
            return (readings[l].cpReads ?? readings[l].cp.map { [$0] } ?? []).map(String.init)
        }
    }

    private static func labelIndex(_ readings: [FrameReading]) -> [String: Int] {
        var out = [String: Int]()
        for (i, r) in readings.enumerated() { if let f = r.frame, out[f] == nil { out[f] = i } }
        return out
    }

    /// The row as the solver would have it with this CP and its bars exactly as read; nil when the solver does not take it exact. The CP flags the earlier steps left are replaced by `flag`, and `cp-inferred` (a check) is added.
    private static func taking(_ cp: Int, ids: [String], into row: ScanRow, read: IVs, flag: String, from old: Int? = nil, engine: CoreEngine) -> ScanRow? {
        guard let solved = solvedRow(row, speciesIds: ids, cp: cp, ivs: read, engine: engine) else { return nil }
        var fixed = adopting(solved, into: row, ivsRead: read)
        fixed.flags.removeAll { $0.hasPrefix("cp-chosen-") || $0.hasPrefix("cp-recovered:") }
        fixed.flags.append(flag)
        fixed.flags.append("cp-inferred:\(cp)-from-\(old ?? row.cp)")
        return fixed
    }

    private static func finishedScan(_ scan: ScanResult, rows: [ScanRow]) -> ScanResult {
        ScanResult(rows: rows, review: rows.filter { !$0.flags.isEmpty }.map(reviewEntry), unmatched: scan.unmatched)
    }

    private static func barsText(_ v: IVs) -> String { "\(v.atk)/\(v.def)/\(v.hp)" }

    /// Rule A, `cp-chosen-<fit>-over-<old>`. The JavaScript tries the CP reads in rank order and keeps the first one that fits within a notch of the bars (tier 1), so a read that needs the
    /// bars changed wins over an equally ranked read that fits them exactly (Dragonite 2650 read once and "CP2659" once, bars 15/12/10 and HP 146: 2650 needs 14/12/10, 2659 fits as read).
    /// A bent row (`ivs-corrected-from`, or `ambiguous-ivs` with its bars dropped) with settled bars and an HP is looked at again: when exactly one OTHER read of the row, as long as the
    /// row's own CP, gives the HP and exactly the bars as read, and was read at least as many times as the row's CP, it is the CP. Two such reads, or none: nothing changes.
    static func preferFittingRead(_ scan: ScanResult, readings: [FrameReading], ticks: [Double] = [], engine: CoreEngine, gameMaster: GameMaster?) -> (scan: ScanResult, changes: [(label: String, detail: String)]) {
        guard let gm = gameMaster else { return (scan, []) }
        let index = labelIndex(readings)
        var rows = scan.rows, changes = [(label: String, detail: String)]()
        for (n, row) in rows.enumerated() {
            guard let (hp, read) = bentInputs(row, allowNoFit: false), !tickInside(row, ticks) else { continue }
            let length = String(row.cp).count
            let reads = rowReads(row, readings: readings, labelIndex: index).filter { $0 != row.cp && String($0).count == length }
            let ids = screenIds(row, readings: readings, labelIndex: index).filter { gm.byId[$0]?.baseStats != nil }
            let fits = reads.filter { !exactFit($0, hp: hp, ivs: read, ids: ids, gameMaster: gm).ids.isEmpty }
            guard fits.count == 1, let fit = fits.first else { continue }
            // The read that fits must have been read at least as often as the CP it replaces: 3639 twice and 3630 once is a misread bar, not a misread CP. At one read each the two cannot be told apart, and the
            // CP that fits the bars as read is taken.
            let texts = frameReadTexts(row, readings: readings, labelIndex: index)
            guard texts.filter({ $0.contains(String(fit)) }).count >= texts.filter({ $0.contains(String(row.cp)) }).count else { continue }
            // A tail read counts too ("639" beside "CP3639"): a digit two readings agree on is not the misread one.
            guard digitSupport(row.cp, changing: fit, in: texts) < 2 else { continue }
            let found = exactFit(fit, hp: hp, ivs: read, ids: ids, gameMaster: gm)
            guard let fixed = taking(fit, ids: found.ids, into: row, read: read, flag: "cp-chosen-\(fit)-over-\(row.cp)", engine: engine) else { continue }
            rows[n] = fixed
            changes.append((row.frames.first?.frame ?? "", "\(row.display) CP \(row.cp): the bars \(barsText(read)) had to be changed to fit it; another reading, CP \(fit), fits the HP \(hp) and the bars as read, so it is the CP"))
        }
        guard !changes.isEmpty else { return (scan, []) }
        return (finishedScan(scan, rows: rows), changes)
    }

    /// Rule B, `cp-recovered:<cp>-from-<old>`. No single read fits, but the reads of one Pokémon are misread in different places ("4252", "262" and "1262" for 4262): the digits they offer at
    /// each place, counted from the right (a short read is the tail of the number), make a few candidate CPs. When exactly one of them gives the HP and exactly the read bars at exactly one level it is the CP.
    /// Needs two different reads of the row, and refuses when two readings agree on a digit it would change from the row's CP (as rule C does). At most `digitConsensusMaxCandidates` candidates are tried.
    static func digitConsensus(_ scan: ScanResult, readings: [FrameReading], ticks: [Double] = [], engine: CoreEngine, gameMaster: GameMaster?) -> (scan: ScanResult, changes: [(label: String, detail: String)]) {
        guard let gm = gameMaster else { return (scan, []) }
        let index = labelIndex(readings)
        var rows = scan.rows, changes = [(label: String, detail: String)]()
        for (n, row) in rows.enumerated() {
            guard let (hp, read) = bentInputs(row, allowNoFit: false), !tickInside(row, ticks) else { continue }
            let reads = rowReads(row, readings: readings, labelIndex: index)
            guard reads.count >= 2, let length = reads.map({ String($0).count }).max(), length >= 3 else { continue }
            var places = [Set<Int>](repeating: [], count: length)
            for r in reads {
                let digits = String(r).compactMap { $0.wholeNumberValue }
                for (k, d) in digits.enumerated() { places[length - digits.count + k].insert(d) }
            }
            places[0].remove(0)
            guard places.allSatisfy({ !$0.isEmpty }), places.reduce(1, { $0 * $1.count }) <= digitConsensusMaxCandidates else { continue }
            var candidates = Set<Int>([0])
            for p in places { candidates = Set(candidates.flatMap { c in p.map { c * 10 + $0 } }) }
            let ids = screenIds(row, readings: readings, labelIndex: index).filter { gm.byId[$0]?.baseStats != nil }
            guard let fit = uniqueFit(candidates, hp: hp, ivs: read, ids: ids, gameMaster: gm), fit.cp != row.cp,
                  digitSupport(row.cp, changing: fit.cp, in: frameReadTexts(row, readings: readings, labelIndex: index)) < 2,
                  let fixed = taking(fit.cp, ids: fit.ids, into: row, read: read, flag: "cp-recovered:\(fit.cp)-from-\(row.cp)", engine: engine) else { continue }
            rows[n] = fixed
            changes.append((row.frames.first?.frame ?? "", "\(row.display) CP \(row.cp): no reading fits, and the bars \(barsText(read)) had to be changed; the digits the readings (\(reads.map(String.init).joined(separator: ", "))) offer make CP \(fit.cp), the only one that fits the HP \(hp) and the bars as read"))
        }
        guard !changes.isEmpty else { return (scan, []) }
        return (finishedScan(scan, rows: rows), changes)
    }

    /// The one full-length read of a `no-level-fits` row whose own CP is a short read: of the row's own reads, the longest ones (exactly four digits: three-digit full reads are left out because nothing real asks for them and it removes those cases; measured with the restriction lifted, rule C alone, they came out wrong in 4 of 640 (0.63%) with a listed-pair short read, 10 of 2048 with any digit and 1 of 200 with the HP one off, so the rate is under 1% and is not the reason; and longer than the row's CP) when they are all ONE
    /// distinct number (Dragonite "CP2165" beside a lone "55"). Two different full-length reads, or none, give nil. `recoverLeadingDigit` refuses a row with a read of 1000 or more, so a row with a
    /// four-digit full-length read is never both's; a three-digit full read is D's alone.
    private static func fullLengthRead(_ row: ScanRow, readings: [FrameReading], labelIndex: [String: Int]) -> Int? {
        guard row.solveStatus == "none", row.flags.contains("no-level-fits") else { return nil }
        let reads = rowReads(row, readings: readings, labelIndex: labelIndex)
        guard let length = reads.map({ String($0).count }).max(), length == 4, String(row.cp).count < length else { return nil }
        let full = reads.filter { String($0).count == length }
        return full.count == 1 ? full[0] : nil
    }

    /// The CP the answers of the starts agree on: the first when all are the same, nil when they differ (or there is none).
    static func agreedCp(_ answers: [Int]) -> Int? { answers.first.flatMap { f in answers.allSatisfy { $0 == f } ? f : nil } }

    /// The row's short CP, aligned from the right, against the last digits of a candidate: every place equal, or a listed confusion with the candidate's digit as the TRUE digit and the short read's as the digit READ
    /// ("55" against 2665: the tens 6 read as 5; "79" against 2679: equal).
    static func shortReadAgrees(_ short: Int, with candidate: Int) -> Bool {
        let s = String(short).compactMap { $0.wholeNumberValue }, c = String(candidate).compactMap { $0.wholeNumberValue }
        guard s.count <= c.count else { return false }
        return s.indices.allSatisfy { k in let t = c[c.count - s.count + k]; return t == s[k] || cpDigitConfusions.contains([t, s[k]]) }
    }

    /// The most digit combinations rule B tries for one row.
    static let digitConsensusMaxCandidates = 64

    /// Rule C, `cp-recovered:<cp>-from-<old>`. The row's CP with ONE digit replaced, for a row rule A and B left alone that NO bars within a notch explain at the row's CP (and for `no-level-fits`): when exactly one such CP gives the HP and exactly the
    /// read bars at exactly one level it is the CP (Zapdos read once as 3543, HP 175, bars 14/15/15: 3513 fits, 3543 fits only with 27 other bar sets). `pairsOnly` allows only the digit
    /// pairs `cpDigitConfusions` lists; otherwise any digit. The leading digit is never 0.
    /// Two starts, under the same gates (each evaluated at the read the swap starts from): the row's own CP, and for a `no-level-fits` row whose own CP is a short read, its one full-length read
    /// (`fullLengthRead`: Dragonite "CP2165" beside "55" gives 2665). From the full-length read the answer must also agree with the short CP at its tail (`shortReadAgrees`: Bulbasaur 4003 beside "97" is not 1003).
    /// When both starts answer and the answers differ, nothing changes (a screen name with several species ids can do it: Aegislash 1109 beside 480). So a three-digit own CP beside a four-digit full read now changes nothing when the two starts disagree, where main took the row-CP answer. The flag names the read the swap started from.
    static func oneSwappedDigit(_ scan: ScanResult, readings: [FrameReading], ticks: [Double] = [], engine: CoreEngine, gameMaster: GameMaster?, pairsOnly: Bool = oneSwappedDigitPairsOnly) -> (scan: ScanResult, changes: [(label: String, detail: String)]) {
        guard let gm = gameMaster else { return (scan, []) }
        let index = labelIndex(readings)
        var rows = scan.rows, changes = [(label: String, detail: String)]()
        for (n, row) in rows.enumerated() {
            guard let (hp, read) = bentInputs(row, allowNoFit: true), !tickInside(row, ticks) else { continue }
            let ids = screenIds(row, readings: readings, labelIndex: index).filter { gm.byId[$0]?.baseStats != nil }
            // What each reading of the Pokémon shows (the row's own frames, and readings with no CP number beside them whose text still holds digits): a digit that two readings agree on is not a misread.
            var seen = frameReadTexts(row, readings: readings, labelIndex: index)
            seen += strayCpReadTexts(of: row, rows: rows, readings: readings, ticks: ticks, sameBars: false, needsBoundary: false)
            // Two starts: the row's own CP, and (for a row whose own CP is a short read) its one full-length read. Both are held to the same gates, evaluated at the read the swap starts from.
            var starts = [Int]()
            if row.cp >= 100 { starts.append(row.cp) }
            if let full = fullLengthRead(row, readings: readings, labelIndex: index) { starts.append(full) }
            // The unique fit of each start. Two starts that both answer with different CPs are two readings of the row that disagree: nothing changes.
            var answers = [(fit: (cp: Int, ids: [String], level: Double), from: Int)]()
            for start in starts {
                // A row the solver can explain with bars off by at most one notch each (tier 1: `ivs-corrected-from`, or a tier-1 `ambiguous-ivs`) is as likely a misread bar as a misread digit, and a CP that
                // swaps a digit would fit the moved bars by chance in about one case in thirty (`DigitFitMeasureTests`): left to the check. The rule is for a row no such bars explain (Zapdos: 27 sets, none within a notch).
                guard !plainFitsNearby(ids, cp: start, hp: hp, ivs: read, gameMaster: gm) else { continue }
                let candidates = swappedDigitCandidates(start, pairsOnly: pairsOnly)
                    .filter { digitSupport(start, changing: $0, in: seen) < 2 }
                    // From the full-length read the row's own short CP is the tail of the answer: it must agree with it place by place (equal, or a listed misread).
                    .filter { start == row.cp || shortReadAgrees(row.cp, with: $0) }
                if let fit = uniqueFit(candidates, hp: hp, ivs: read, ids: ids, gameMaster: gm) { answers.append((fit, start)) }
            }
            guard let (fit, from) = answers.first, agreedCp(answers.map { $0.fit.cp }) != nil,
                  let fixed = taking(fit.cp, ids: fit.ids, into: row, read: read, flag: "cp-recovered:\(fit.cp)-from-\(from)", from: from, engine: engine) else { continue }
            rows[n] = fixed
            changes.append((row.frames.first?.frame ?? "", "\(row.display) CP \(from): the bars \(barsText(read)) do not fit it; with one digit different, CP \(fit.cp) is the only one that fits the HP \(hp) and the bars as read"))
        }
        guard !changes.isEmpty else { return (scan, []) }
        return (finishedScan(scan, rows: rows), changes)
    }

    /// The most readings that show the row's own digit at one place `candidate` changes (counted from the right; a short read covers only the tail). Two readings with the same digit there
    /// are not one misread: Charizard "CP2017" and "017" on its next frame, against a fit at 2047.
    static func digitSupport(_ cp: Int, changing candidate: Int, in readings: [[String]]) -> Int {
        let old = Array(String(cp)), new = Array(String(candidate))
        // Places are counted from the right, so a candidate of another length (996 against 1000) is compared digit for digit with the tail; a place the candidate lacks counts as changed.
        func changed(_ k: Int) -> Bool { let j = new.count - (old.count - k); return j < 0 || new[j] != old[k] }
        return old.indices.filter(changed).map { k in
            readings.filter { reads in
                reads.contains { r in
                    let digits = Array(r), at = k - (old.count - digits.count)
                    return at >= 0 && at < digits.count && digits[at] == old[k]
                }
            }.count
        }.max() ?? 0
    }

    /// Only the pairs the real scans showed: with any digit a bar misread by two notches gave a unique wrong CP in 16% of the rows rule C looks at, with the pairs in 1.2% (`DigitFitMeasureTests`; the
    /// pairs gave the true CP back in 852 of the 853 misreads of those pairs that rule C looks at, and a different CP in none). A tenth pair seen on a device is one more entry in `cpDigitConfusions`.
    static let oneSwappedDigitPairsOnly = true

    static func swappedDigitCandidates(_ cp: Int, pairsOnly: Bool) -> Set<Int> {
        let digits = String(cp).compactMap { $0.wholeNumberValue }
        var out = Set<Int>()
        for k in digits.indices {
            for d in 0...9 where d != digits[k] && !(k == 0 && d == 0) {
                if pairsOnly && !cpDigitConfusions.contains([d, digits[k]]) { continue }
                var c = digits; c[k] = d
                out.insert(c.reduce(0) { $0 * 10 + $1 })
            }
        }
        return out
    }
}
