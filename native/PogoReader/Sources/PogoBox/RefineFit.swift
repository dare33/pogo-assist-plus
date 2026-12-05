import Foundation
import PogoReader

extension Refine {
    /// A regional form of the screen's species whose base stats differ from every form the screen name already maps to (`meowth_galarian` for "Meowth").
    struct AltForm: Equatable { var id: String; var stats: BaseStats }

    /// The species ids the screen name mapped to for this row (the grouper's candidates), from the row's own readings; the row's solved id when none were kept.
    static func screenIds(_ row: ScanRow, readings: [FrameReading], labelIndex: [String: Int]) -> [String] {
        for f in row.frames {
            if let l = f.frame.flatMap({ labelIndex[$0] }), let ids = readings[l].speciesIds, !ids.isEmpty { return ids }
        }
        return [row.speciesId]
    }

    /// The levels at which these base stats give exactly this CP and HP with exactly these IVs (tier 0 of the solver: no tolerance on the bars).
    static func exactLevels(_ stats: BaseStats, cp: Int, hp: Int, ivs: IVs) -> [Double] {
        levels.filter { cpAt(stats, ivs, $0) == cp && hpAt(stats, ivs, $0) == hp }
    }

    /// Whether the screen's own form gives this CP and HP at some level with these bars or with any bars one notch off on any of the three (the 27 sets around them, clamped to 0 to 15),
    /// asked of the stats directly rather than of the solver's nearby list. Near-identical stats make a one-notch misread of the plain form indistinguishable from a regional form (Diglett
    /// 109/78/67 against Alolan 108/81/67: a plain Diglett read 10/5/15 instead of 10/5/14 fits the Alolan form exactly), so a regional form is taken only when the plain one cannot
    /// explain the row even with a bar misread by a notch.
    static func plainFitsNearby(_ ids: [String], cp: Int, hp: Int, ivs: IVs, gameMaster gm: GameMaster) -> Bool {
        for id in ids {
            guard let stats = gm.byId[id]?.baseStats else { continue }
            for da in -1...1 { for dd in -1...1 { for dh in -1...1 {
                let v = IVs(atk: ivs.atk + da, def: ivs.def + dd, hp: ivs.hp + dh)
                guard (0...15).contains(v.atk), (0...15).contains(v.def), (0...15).contains(v.hp) else { continue }
                if !exactLevels(stats, cp: cp, hp: hp, ivs: v).isEmpty { return true }
            } } }
        }
        return false
    }

    /// The suffixes a regional form's id carries in the game master (`meowth_galarian`). The ids themselves are found in the game master by these suffixes, not listed by species.
    static let regionalSuffixes = ["_alolan", "_galarian", "_hisuian", "_paldean"]

    /// The regional forms of the screen's species whose base stats differ from every screen form's, one per distinct set of stats: an id that is a screen id plus a regional suffix
    /// (`meowth` and `meowth_galarian`). The rule's claim is "a regional form behind a bare name", so battle-only forms with other stats under the same dex number, Mega and primal forms
    /// (their own names on screen) and costume or shadow variants (a shadow shares its base's stats) are not alternatives, and a row whose own screen ids are Mega or primal has none.
    /// Of several ids with the same stats the plainest is used, the order the solver ranks equal forms in.
    static func alternativeForms(of ids: [String], gameMaster gm: GameMaster) -> [AltForm] {
        guard !ids.contains(where: { $0.contains("_mega") || $0.contains("_primal") }) else { return [] }
        let own = Set(ids.compactMap { gm.byId[$0]?.baseStats })
        var best = [BaseStats: String]()
        for id in ids {
            for suffix in regionalSuffixes {
                let alt = id + suffix
                guard !ids.contains(alt), let stats = gm.byId[alt]?.baseStats, !own.contains(stats) else { continue }
                if let b = best[stats], (b.count, b) <= (alt.count, alt) { continue }
                best[stats] = alt
            }
        }
        return best.map { AltForm(id: $0.value, stats: $0.key) }.sorted { $0.id < $1.id }
    }

    /// The solver's row for this Pokémon taken as `speciesIds` with this CP and these exact bars: the values go in as readings of three frames and `finish` is run on them
    /// (as `LevelSolve` and the hidden-CP rule do). nil unless the answer is the one row, solved `exact` with the bars given.
    static func solvedRow(_ row: ScanRow, speciesIds: [String], cp: Int, ivs: IVs, engine: CoreEngine) -> ScanRow? {
        var frames = [FrameReading]()
        for i in 0..<3 {
            var f = FrameReading(frame: "s\(i + 1)", time: Double(i) * 0.25)
            f.cp = cp; f.cpText = String(cp); f.cpReads = [cp]
            f.name = row.display; f.nameText = row.display; f.nameConfidence = 1; f.nameWeak = false; f.nameAttached = false
            f.speciesIds = speciesIds
            if let hp = row.hp { f.hp = HP(current: hp, max: hp); f.hpText = "\(hp) / \(hp) HP" }
            f.ivs = ivs; f.ivConfidence = 1
            frames.append(f)
        }
        guard let result = try? engine.finish(readings: frames), result.rows.count == 1, let r = result.rows.first,
              r.solveStatus == "exact", r.ivs == ivs, r.cp == cp, r.level != nil else { return nil }
        return r
    }

    /// The row with the solver's answer in it: species, name, form, CP, bars, level, range and dust, status `exact`. What the old solve said against it (`no-level-fits`, `ambiguous-ivs`,
    /// `ivs-corrected-from`, the old level and form notes) goes, and the new solve's level and form notes come in. Every other flag, the frames and the index stay.
    static func adopting(_ solved: ScanRow, into row: ScanRow, ivsRead: IVs) -> ScanRow {
        var out = row
        out.speciesId = solved.speciesId; out.name = solved.name; out.form = solved.form; out.dex = solved.dex; out.cp = solved.cp
        out.ivs = solved.ivs; out.ivsRead = ivsRead; out.ivsGuess = nil
        out.level = solved.level; out.levelMax = solved.levelMax; out.dust = solved.dust; out.solveStatus = "exact"
        let old = ["no-level-fits", "ambiguous-ivs", "ivs-corrected-from", "level-ambiguous", "form-ambiguous"]
        out.flags.removeAll { f in old.contains { f == $0 || f.hasPrefix($0 + ":") || f.hasPrefix($0 + "-") } }
        out.flags += solved.flags.filter { $0.hasPrefix("level-ambiguous") || $0.hasPrefix("form-ambiguous") }
        return out
    }

    /// One bar state of a row's readings: how many readings held it, the best confidence among them, and whether one of them read the row's own CP.
    struct BarState { var ivs: IVs; var count: Int; var confidence: Double; var atRowCp: Bool }

    /// The distinct bar states of a row's readings. Readings below `settledBarsConfidence` count: the state the solver should have kept is often held by readings at 0.696 while one
    /// reading at 0.79 won the vote (Togepi, Combee, Axew), and the fit test in `chooseByFit` is what guards against a transient one.
    static func barStates(_ row: ScanRow) -> [BarState] {
        var out = [BarState]()
        for f in row.frames {
            guard let text = f.ivs else { continue }
            let p = text.split(separator: "/").compactMap { Int($0) }
            guard p.count == 3 else { continue }
            let v = IVs(atk: p[0], def: p[1], hp: p[2]), conf = f.ivConfidence ?? 0
            if let i = out.firstIndex(where: { $0.ivs == v }) { out[i].count += 1; out[i].confidence = max(out[i].confidence, conf); out[i].atRowCp = out[i].atRowCp || f.cp == row.cp }
            else { out.append(BarState(ivs: v, count: 1, confidence: conf, atRowCp: f.cp == row.cp)) }
        }
        return out
    }

    /// Rule `ivs-chosen-by-fit`. A stay whose readings hold two or more bar states keeps one: today the vote (a 0.72 reading beats a 0.70 majority of three). A real Pokémon's bars always give its CP and HP at some level, so a state that gives them at none is a misread or a
    /// card sliding in. Each state is asked whether the row's CP and HP are reachable with exactly those bars: when EXACTLY ONE state is, the row is kept whole with it, solved exact,
    /// with `ivs-chosen-by-fit:<state>` (`:<form id>` after it when the state fits another form). When none of the states fits the forms the screen name shows, the other forms of the species are asked (as `form-from-stats` does) and a
    /// state that fits exactly one of them at exactly one level is taken with that form, unless the screen's own form fits that state within a notch on any bar (`plainFitsNearby`). Two states that both fit are two real Pokémon (or one that cannot be told apart): nil, and the
    /// caller does what it did before. Same when none fits. The state taken must be held by at least two readings: one reading can be the previous card's bars on their way, and
    /// a transient value fitting the CP and HP by chance is too weak a reason to overrule the vote.
    static func chooseByFit(_ row: ScanRow, readings: [FrameReading], labelIndex: [String: Int], engine: CoreEngine, gameMaster: GameMaster?) -> (row: ScanRow, detail: String)? {
        guard let gm = gameMaster, let hp = row.hp, row.cp > 0, !row.flags.contains("name-low-confidence") else { return nil }
        let states = barStates(row)
        guard states.count >= 2 else { return nil }
        // Bars that change WITH the CP read are two Pokémon (Staraptor CP 1958 with 12/11/13 beside CP 1954 with 12/11/12, joined because the reads are one digit apart): the row's CP says
        // nothing about a state none of whose readings had it.
        guard states.allSatisfy(\.atRowCp) else { return nil }
        let screen = screenIds(row, readings: readings, labelIndex: labelIndex)
        func screenFits(_ v: IVs) -> [String] { screen.filter { id in gm.byId[id]?.baseStats.map { !exactLevels($0, cp: row.cp, hp: hp, ivs: v).isEmpty } == true } }
        let alts = alternativeForms(of: screen, gameMaster: gm)
        func altFits(_ v: IVs) -> Bool { alts.contains { !exactLevels($0.stats, cp: row.cp, hp: hp, ivs: v).isEmpty } }
        // A state that fits a regional form counts as fitting too: "A fits the plain form, B fits the Galarian" is two states that both fit (plain Meowth 4/14/1 L28 and Galarian Meowth
        // 0/0/0 L22 both give CP 506 / HP 85), so the choice is not ours. Only ONE state fitting anything at all lets the row be kept whole.
        let plainFitting = states.filter { !screenFits($0.ivs).isEmpty }
        guard states.filter({ !screenFits($0.ivs).isEmpty || altFits($0.ivs) }).count <= 1 else { return nil }
        var chosen: IVs, ids: [String], altForm: String? = nil
        if plainFitting.count == 1 {
            guard plainFitting[0].count >= 2 else { return nil }
            chosen = plainFitting[0].ivs; ids = screenFits(chosen)
        } else {
            let pairs = states.flatMap { s in alts.map { (s.ivs, $0, exactLevels($0.stats, cp: row.cp, hp: hp, ivs: s.ivs)) } }.filter { !$0.2.isEmpty }
            // Every state is held against the plain form's notch, not only the chosen one: a state the plain form nearly fits is as likely a misread of the plain card as the other state is.
            guard pairs.count == 1, pairs[0].2.count == 1, states.first(where: { $0.ivs == pairs[0].0 })!.count >= 2,
                  !states.contains(where: { plainFitsNearby(screen, cp: row.cp, hp: hp, ivs: $0.ivs, gameMaster: gm) }) else { return nil }
            chosen = pairs[0].0; ids = [pairs[0].1.id]; altForm = pairs[0].1.id
        }
        guard let solved = solvedRow(row, speciesIds: ids, cp: row.cp, ivs: chosen, engine: engine) else { return nil }
        var fixed = adopting(solved, into: row, ivsRead: chosen)
        let key = "\(chosen.atk)/\(chosen.def)/\(chosen.hp)"
        fixed.flags.append("ivs-chosen-by-fit:\(key)\(altForm.map { ":" + $0 } ?? "")")
        if let altForm { fixed.flags.append("form-from-stats:\(altForm)") }
        let others = states.filter { $0.ivs != chosen }.map { "\($0.ivs.atk)/\($0.ivs.def)/\($0.ivs.hp) x\($0.count)" }.joined(separator: ", ")
        return (fixed, "\(row.display) CP \(row.cp): bars \(key) x\(states.first { $0.ivs == chosen }!.count) fit the CP and HP, \(others) do not\(altForm.map { " (as \($0))" } ?? ""): kept as one Pokemon with \(key)")
    }

    /// With no beat to judge by, a stay that holds more readings than this is not shown to be one card: one period of the usual 1.2 s command beat at the device's 0.4 s reading step
    /// (`fragmentFallbackGapSeconds`, the step the fragment rule's no-beat path judges a pair by) holds at most four readings, first and last included. Neither `RefineBars` (it does not
    /// split with no period known) nor `RefineTiming` (it needs a regular beat) judges one card by a count of readings, so the nearest no-beat rule is the fragment rule's reading step.
    static let fitStayMaxReadingsWithoutBeat = 4

    /// Seconds a stay may exceed one beat period by: the legitimate stays span 0.80 to 0.82 s of a 1.2 s beat, and five readings at the 0.4 s step span 1.6 s.
    static let fitStaySpanSlack = 0.05

    /// `chooseByFit` for the rows the solver did not take exactly whose readings hold more than one bar state and that were not cut by `splitByBars` (the cut chooses for itself: a
    /// part of a cut is left alone here, and so is every row the cut was refused on the beat, which stays as it was). Only when the state that fits is not the one the row already has:
    /// then the row has the form it needs and `form-from-stats` (run last) says so.
    ///
    /// A row that holds two real Pokémon of the same name, CP and HP where one twin's bars are misread by a notch looks exactly like one card with a flickering bar state, so the
    /// choice is made only for a stay that could be ONE card: the readings of every state, wherever they have a CP, read the row's CP (two cards whose CP read changes with the bars are two Pokémon), and the
    /// stay lasts at most one period of the paging beat plus `fitStaySpanSlack`, taken as `splitByBars` takes it: the measured
    /// period when the beat is regular, else the command's period. One card on the beat gives at most four readings, so the stay holds no more than `fitStayMaxReadingsWithoutBeat` with or without a beat
    /// (the splitter's wider part tolerance let five readings over 1.6 s through, which is two cards: run28's Bagon 473/72). Run27's Staraptor 1951, three
    /// cards over 2.0 s with bars 11/13/11, 11/12/12 and 11/11/13, is left as it was.
    static func chooseBarsByFit(_ scan: ScanResult, readings: [FrameReading], engine: CoreEngine, hintPeriod: Double? = nil, gameMaster: GameMaster?) -> (scan: ScanResult, marks: [(label: String, detail: String)]) {
        var labelIndex = [String: Int]()
        for (i, r) in readings.enumerated() { if let f = r.frame, labelIndex[f] == nil { labelIndex[f] = i } }
        let pace = ScanPace.measure(rows: scan.rows)
        let period = (pace?.isRegular ?? false) ? pace?.medianPeriod : hintPeriod
        var rows = scan.rows, marks = [(label: String, detail: String)]()
        for (n, row) in rows.enumerated() where row.solveStatus != "exact" && !row.flags.contains("split-by-bars") {
            guard row.frames.allSatisfy({ $0.cp == nil || $0.cp == row.cp || $0.ivs == nil }) else { continue }
            if let p = period {
                let ts = row.frames.compactMap(\.time)
                guard ts.count == row.frames.count, let a = ts.min(), let b = ts.max(), b - a <= p + fitStaySpanSlack else { continue }
            }
            guard row.frames.count <= fitStayMaxReadingsWithoutBeat else { continue }
            guard let fit = chooseByFit(row, readings: readings, labelIndex: labelIndex, engine: engine, gameMaster: gameMaster), fit.row.ivsRead != row.ivsRead else { continue }
            rows[n] = fit.row
            marks.append((row.frames.first?.frame ?? "", fit.detail))
        }
        guard !marks.isEmpty else { return (scan, []) }
        return (ScanResult(rows: rows, review: rows.filter { !$0.flags.isEmpty }.map(reviewEntry), unmatched: scan.unmatched), marks)
    }

    /// Rule `form-from-stats`. The game shows a regional form's bare name ("Meowth" for a Galarian Meowth), so the read bars fit no level of the Kanto stats and the solver gives up
    /// (`no-level-fits`) or offers nearby IV sets (`ambiguous-ivs`). A row the solver did not take exactly, with HP and settled bars read, is tried against the other forms of its species
    /// (`alternativeForms`): when EXACTLY ONE of them gives this CP and HP with exactly these bars, and at exactly one level, the row is that form. Zero or several: nothing changes. Nor does anything when the screen's own form gives this CP and HP at some level with the bars read or with any bar one notch off
    /// (`plainFitsNearby`): a misread of the plain form is then as likely as the regional form. Nor when another bar state seen in the row's readings fits the plain form that way.
    /// Run last, on the finished rows: it changes one row's values and flags and never its place or its frames.
    static func formFromStats(_ scan: ScanResult, readings: [FrameReading], engine: CoreEngine, gameMaster: GameMaster?) -> (scan: ScanResult, changes: [(label: String, detail: String)]) {
        guard let gm = gameMaster else { return (scan, []) }
        var labelIndex = [String: Int]()
        for (i, r) in readings.enumerated() { if let f = r.frame, labelIndex[f] == nil { labelIndex[f] = i } }
        var rows = scan.rows, changes = [(label: String, detail: String)]()
        for (n, row) in rows.enumerated() {
            guard ["none", "ambiguous", "corrected"].contains(row.solveStatus), let hp = row.hp, let read = row.ivsRead, row.cp > 0,
                  !row.flags.contains("bars-unsettled"), !row.flags.contains("name-low-confidence") else { continue }
            let screen = screenIds(row, readings: readings, labelIndex: labelIndex)
            guard !plainFitsNearby(screen, cp: row.cp, hp: hp, ivs: read, gameMaster: gm) else { continue }
            // Another bar state seen in the stay (at any confidence) that the plain form fits, exactly or within a notch, means the stay may hold a plain Pokémon beside the regional one
            // (plain Meowth 4/14/1 and Galarian Meowth 0/0/0 both give CP 506 / HP 85): the two-card hazard again, so the row keeps its check.
            guard !barStates(row).contains(where: { $0.ivs != read && plainFitsNearby(screen, cp: row.cp, hp: hp, ivs: $0.ivs, gameMaster: gm) }) else { continue }
            let fits = alternativeForms(of: screen, gameMaster: gm)
                .map { ($0, exactLevels($0.stats, cp: row.cp, hp: hp, ivs: read)) }.filter { !$0.1.isEmpty }
            guard fits.count == 1, fits[0].1.count == 1, let solved = solvedRow(row, speciesIds: [fits[0].0.id], cp: row.cp, ivs: read, engine: engine) else { continue }
            var fixed = adopting(solved, into: row, ivsRead: read)
            fixed.flags.append("form-from-stats:\(fits[0].0.id)")
            rows[n] = fixed
            changes.append((row.frames.first?.frame ?? "", "\(row.display) CP \(row.cp): the bars \(read.atk)/\(read.def)/\(read.hp) fit no level of \(row.speciesId) and fit \(fits[0].0.id) at level \(solved.level.map { String($0) } ?? "?") only"))
        }
        guard !changes.isEmpty else { return (scan, []) }
        return (ScanResult(rows: rows, review: rows.filter { !$0.flags.isEmpty }.map(reviewEntry), unmatched: scan.unmatched), changes)
    }

    /// Rule `cp-recovered`, for a read that lost its leading digit. The JavaScript recovers a short CP read from the HP and bars only when a read of the right length does not exist and
    /// the bars were settled; here every frame of the stay is short (the model or a thumb covered the first digit: "939" for 1939, with "29" on another frame), the voted CP fits no level,
    /// and the row says `no-level-fits`, and no reading of the row carries a four-digit CP read (the grouper and the JavaScript recover only when a read of the right length does not exist). Each CP read is given one digit 1 to 9 in front (d x 1000 + read for a three-digit read; d x 100 + read and d x 1000 + read for a two-digit one),
    /// (and, for a two-digit read, two digits 10 to 99 in front of it), up to the most CP the species can have. When EXACTLY ONE of those candidates gives the row's HP and exactly its bars at exactly one level (HP pins the level, so a wrong
    /// candidate is unlikely to fit), it is the CP: taken with `cp-recovered:<cp>-from-<read>`, the flag the JavaScript's own recovery leaves. Otherwise nothing changes.
    static func recoverLeadingDigit(_ scan: ScanResult, readings: [FrameReading], engine: CoreEngine, gameMaster: GameMaster?, ticks: [Double] = []) -> (scan: ScanResult, changes: [(label: String, detail: String)]) {
        guard let gm = gameMaster else { return (scan, []) }
        var labelIndex = [String: Int]()
        for (i, r) in readings.enumerated() { if let f = r.frame, labelIndex[f] == nil { labelIndex[f] = i } }
        var rows = scan.rows, changes = [(label: String, detail: String)]()
        for (n, row) in rows.enumerated() {
            guard row.solveStatus == "none", row.flags.contains("no-level-fits"), let hp = row.hp, let read = row.ivsRead, !row.flags.contains("name-low-confidence") else { continue }
            var reads = Set([row.cp])
            for f in row.frames { if let l = f.frame.flatMap({ labelIndex[$0] }) { reads.formUnion(readings[l].cpReads ?? readings[l].cp.map { [$0] } ?? []) } }
            // The same Pokémon's readings whose CP text gave no number (a thumb or a wing over it) still show digits: "CP8/65" beside a lone "55".
            let own = reads
            reads.formUnion(strayCpReads(of: row, rows: rows, readings: readings, ticks: ticks))
            // A full-length read among the row's readings means the digit was not lost: the grouper and the JavaScript refuse a recovery when one exists, and so does this.
            guard !reads.contains(where: { $0 >= 1000 }) else { continue }
            var candidates = Set<Int>()
            for r in reads where r >= 10 && r < 1000 {
                for d in 1...9 {
                    if r >= 100 { candidates.insert(d * 1000 + r) } else { candidates.insert(d * 100 + r); candidates.insert(d * 1000 + r) }
                }
                // Two digits lost in front of a two-digit read (2665 read as "65"): only the HP-and-bars test can pick among the ninety.
                if r < 100 { for dd in 10...99 { candidates.insert(dd * 100 + r) } }
            }
            let ids = screenIds(row, readings: readings, labelIndex: labelIndex).filter { gm.byId[$0]?.baseStats != nil }
            var fits = [(cp: Int, id: String, levels: [Double])]()
            for cp in candidates.sorted() {
                for id in ids {
                    let stats = gm.byId[id]!.baseStats!
                    guard cp <= cpAt(stats, IVs(atk: 15, def: 15, hp: 15), 51) else { continue }
                    let l = exactLevels(stats, cp: cp, hp: hp, ivs: read)
                    if !l.isEmpty { fits.append((cp, id, l)) }
                }
            }
            guard fits.count == 1, fits[0].levels.count == 1, let solved = solvedRow(row, speciesIds: [fits[0].id], cp: fits[0].cp, ivs: read, engine: engine) else { continue }
            let from = reads.filter { $0 < fits[0].cp && String(fits[0].cp).hasSuffix(String($0)) }.max() ?? row.cp
            var fixed = adopting(solved, into: row, ivsRead: read)
            fixed.flags.append("cp-recovered:\(fits[0].cp)-from-\(from)")
            // The one-leading-digit recovery from the row's own reads keeps its old standing (a note on an exact row). A CP only the two-leading-digit candidates or a stray read made possible is a check.
            var oneDigit = Set<Int>()
            for r in own where r >= 10 && r < 1000 { for d in 1...9 { oneDigit.insert(d * 1000 + r); if r < 100 { oneDigit.insert(d * 100 + r) } } }
            if !oneDigit.contains(fits[0].cp) {
                if isMegaForm(fits[0].id) { continue }   // a Mega's CP is saved without the row's flags, so it is not worked out this way (see `bentInputs`)
                fixed.flags.append("cp-inferred:\(fits[0].cp)-from-\(from)")
            }
            rows[n] = fixed
            changes.append((row.frames.first?.frame ?? "", "\(row.display) CP \(row.cp): every reading is short; with HP \(hp) and bars \(read.atk)/\(read.def)/\(read.hp) only CP \(fits[0].cp) fits (level \(fits[0].levels[0]))"))
        }
        guard !changes.isEmpty else { return (scan, []) }
        return (ScanResult(rows: rows, review: rows.filter { !$0.flags.isEmpty }.map(reviewEntry), unmatched: scan.unmatched), changes)
    }
}

extension Refine {
    /// How far from the row's readings a reading with no CP number still counts as the same card: two reading steps (`fragmentDigitGapSeconds`).
    static let strayReadWindowSeconds = fragmentDigitGapSeconds

    /// The runs of two or more digits in the CP text of readings that read no CP number, when they are plainly this row's Pokémon: its screen name, its HP and (`sameBars`; `oneSwappedDigit` asks for the HP alone, since the bars of a card's first frames are still animating) its bars exactly, within
    /// `strayReadWindowSeconds` of the row's readings and outside their span, with no swipe tick between it and the row, and (`needsBoundary`) a swipe tick between it and the nearest reading of another row beyond it. One array per reading, the runs as text (a leading 0 is kept: "017"). They are extra reads
    /// for `recoverLeadingDigit` and evidence for `oneSwappedDigit`, never a CP of their own.
    static func strayCpReadTexts(of row: ScanRow, rows: [ScanRow], readings: [FrameReading], ticks: [Double], sameBars: Bool = true, needsBoundary: Bool = true) -> [[String]] {
        let times = row.frames.compactMap(\.time)
        guard let first = times.min(), let last = times.max(), times.count == row.frames.count, let hp = row.hp, let read = row.ivsRead else { return [] }
        var out = [[String]]()
        for r in readings {
            guard r.cp == nil, (r.cpReads ?? []).isEmpty, let t = r.time, r.name == row.display, r.hp?.max == hp, !sameBars || (r.ivs == read && r.ivConfidence >= settledBarsConfidence),
                  t >= first - strayReadWindowSeconds, t <= last + strayReadWindowSeconds else { continue }
            if t >= first && t <= last { continue }   // inside the row's own span: a reading of another card cannot be told from this one's
            let (lo, hi) = t < first ? (t, first) : (last, t)
            guard !ticks.contains(where: { $0 > lo && $0 <= hi }) else { continue }
            // Positive evidence that the reading is this card's and not the next card's sliding in: a swipe tick lies between it and the nearest reading of another row on its far side. With no such row
            // (the end or the start of the scan) or no tick, it is not used.
            if needsBoundary {
                let others = rows.filter { $0.index != row.index }
                let far: (lo: Double, hi: Double)?
                if t > last {
                    far = others.compactMap { $0.frames.compactMap(\.time).min() }.filter { $0 > last }.min().map { (t, $0) }
                } else {
                    far = others.compactMap { $0.frames.compactMap(\.time).max() }.filter { $0 < first }.max().map { ($0, t) }
                }
                guard let far, ticks.contains(where: { $0 > far.lo && $0 <= far.hi }) else { continue }
            }
            var runs = [String](), run = ""
            for ch in r.cpText + " " {
                if ch.isASCII, ch.isNumber { run.append(ch); continue }
                if run.count >= 2 { runs.append(run) }
                run = ""
            }
            if !runs.isEmpty { out.append(runs) }
        }
        return out
    }

    static func strayCpReads(of row: ScanRow, rows: [ScanRow], readings: [FrameReading], ticks: [Double]) -> [Int] {
        strayCpReadTexts(of: row, rows: rows, readings: readings, ticks: ticks).flatMap { $0.compactMap { Int($0) } }
    }
}
