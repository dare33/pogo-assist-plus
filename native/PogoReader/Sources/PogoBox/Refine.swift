import Foundation
import PogoReader

/// A Swift post-pass over the JavaScript `finish()` result. It does not change the JavaScript logic or its output:
/// `CoreEngine.finish` stays a pure pass-through, and this layer reads its result and the readings and adds what the
/// JavaScript grouping cannot know. `apply` reconciles the result with `LiveGrouper` (run over the same readings and
/// ticks); the JavaScript rows are the base for every value. Three rules, each needing evidence of a real swipe or of a
/// real second Pokemon, because `LiveGrouper` cuts one Pokemon in pieces when the menu or the notification centre opens,
/// the team leader covers the CP or a frame is missing (see TwinSplitTests, cut from real clips):
///
/// (a) Twin split. ONE JavaScript row whose time span covers two or more consecutive `LiveGrouper` rows of the same name,
///     the same HP and bars (each other's and the row's) and related CP is cut where the pieces' card readings are at
///     least `minSwipeGap` (0.55 s, a swipe takes 0.6 s or more) apart AND either at least one reading in that gap is flagged
///     `mid-swipe` (the card sliding sideways) or, for a pair under a command's paging hint (the Duo's 9:16 layout cannot flag a sliding card), `tickEvidence`: a
///     swipe tick in a gap of at most `swipeGapMaxSeconds` with a reading that shows no card, and a row that stayed two periods of the command's period. Later pieces are flagged `same-as-previous`. HP, bars or CP that disagree
///     are recorded in `disagreements` and nothing is split.
/// (b) Hidden-CP row. An `unmatched` `cp-not-read` entry with a name, an HP, settled bars and exactly one possible CP
///     becomes a row (`cp-computed:<cp>`, values from the JavaScript `finish` over the entry's own readings) when
///     `LiveGrouper` has a row for the stretch with that CP computed or recovered.
/// (c) Duplicate. Such an entry is dropped only when it is the Pokemon on the row beside it: same name and HP, that row's
///     CP is the option, settled bars equal on both sides, no swipe evidence between the two (no tick, no `mid-swipe`
///     reading, no 0.55 s gap between card readings) and `LiveGrouper` has no row of its own for the stretch. The row that
///     absorbed it gets the flag `absorbed-unread` (so it shows in `review`) and `changes` records it.
///
/// Order of the steps: (1) fragment absorption, the lone-CP-outlier fix and the bars split on the JavaScript rows (see `absorbFragments`,
/// `dropCpOutliers`, `splitByBars`), then (2) the twin split, hidden-CP and duplicate rules above, then (3) the timing split (`splitByTiming`), so a
/// fragment cannot be taken for a twin half and the twin Staraptor pair is still found by its beat.
///
/// Rows are renumbered, `review` is rebuilt from the rows that carry flags, and `changes` says what Refine did. Readings
/// without frame labels are labelled `r<n>` (by position) and the JavaScript is run again on them, so the rows it returns
/// carry those labels. `applyTickOnly` is the first, tick-only version (no `LiveGrouper`).
public enum Refine {
    /// A swipe needs at least this long, so card readings closer than this cannot have a swipe between them.
    public static let minSwipeGap = 0.55
    /// Between two cards cut by a tick and blank readings (no `mid-swipe`): the longest gap, in seconds, between the card readings that bracket a swipe (the two identical Yveltal are 1.00 and 1.20 s apart on the two ticked
    /// Duo logs, with three and two blank readings, so the cap has 0.05 s over the larger; an ordinary Duo swipe measures 0.8 to 1.0 s; a menu or notification peek on the labelled clips is also about 1.0 s, which is why the beat is needed as well).
    public static let swipeGapMaxSeconds = 1.25

    public struct Change: Equatable {
        public enum Kind: String { case twinSplit, hiddenCP, duplicateDropped, timingSplit, fragmentAbsorbed, cpOutlierDropped, barsSplit, formFromStats, ivsChosenByFit, cpRecovered, cpChosenByFit }
        public var kind: Kind
        /// The row's index in the refined result.
        public var rowIndex: Int
        public var detail: String
    }

    public struct Refined: Equatable {
        public var scan: ScanResult
        /// How many rows the JavaScript gave.
        public var baseRowCount: Int
        public var changes: [Change]
        /// Entries Refine could have converted but the JavaScript refused (an exception): they stay as they were.
        public var notices: [String] = []
        /// Reconciliation only: places where `LiveGrouper` and the JavaScript row disagree (HP, bars, CP) and nothing was split.
        public var disagreements: [String] = []
    }

    private enum Mode {
        case tickOnly([Double])
        case reconcile([LiveRow], [Double])
    }

    /// Reconcile the JavaScript result with `LiveGrouper` over the same readings and ticks (rules in the type's description).
    public static func apply(to base: ScanResult, readings: [FrameReading], ticks: [Double], engine: CoreEngine, species: SpeciesTable? = try? SpeciesTable.bundled(), paging: PagingHint? = nil, gameMaster: GameMaster? = try? GameMaster.bundled()) throws -> Refined {
        let live = GrouperDiff.liveRows(readings: readings, ticks: ticks, species: species)
        var base = base, readings = readings
        if readings.contains(where: { $0.frame == nil }) {
            for i in readings.indices where readings[i].frame == nil { readings[i].frame = "r\(i + 1)" }
            base = try engine.finish(readings: readings)
        }
        // step 1: one Pokemon cut into two rows by a single disagreeing frame
        var fragments = absorbFragments(base)
        let opening = joinOpeningCard(fragments.scan, period: paging?.pagedByCommand == true ? paging?.expectedPeriod : nil, ticks: ticks.filter { $0.isFinite })
        if !opening.marks.isEmpty { fragments.scan = opening.scan; fragments.marks += opening.marks }
        let outliers = try dropCpOutliers(fragments.scan, readings: readings, engine: engine)
        let hintPeriod = paging?.pagedByCommand == true ? paging?.expectedPeriod : nil
        let bars = try splitByBars(outliers.scan, readings: readings, engine: engine, hintPeriod: hintPeriod, pauses: paging?.pauses ?? [])
        // a row left whole that the solver did not take exactly, whose readings hold two bar states: the one that fits (rule `ivs-chosen-by-fit`)
        let chosen = chooseBarsByFit(bars.scan, readings: readings, engine: engine, hintPeriod: hintPeriod, gameMaster: gameMaster)
        var r = try run(chosen.scan, readings: readings, engine: engine, mode: .reconcile(live, ticks.filter { $0.isFinite }.sorted()), paging: paging)
        // then the timing step (off when the app says the player paged by hand)
        let t = splitByTiming(r.scan, readings: readings, paging: paging)
        r.changes = r.changes.map { var c = $0; c.rowIndex = t.indexMap[c.rowIndex] ?? c.rowIndex; return c } + t.changes
        r.scan = t.scan; r.notices += t.notices
        // the step-1 actions, found again by the flag they left on the surviving row
        // by the kept row's first frame label, so a repeated flag string cannot send a change to the wrong row
        func place(_ marks: [(flag: String, detail: String, label: String)], _ kind: Change.Kind) {
            for m in marks {
                let row = r.scan.rows.first { $0.frames.contains { $0.frame == m.label } } ?? r.scan.rows.first { $0.flags.contains(m.flag) }
                r.changes.append(Change(kind: kind, rowIndex: row?.index ?? 0, detail: m.detail))
            }
        }
        place(fragments.marks, .fragmentAbsorbed); place(outliers.marks, .cpOutlierDropped)
        for m in bars.marks { r.changes.append(Change(kind: .barsSplit, rowIndex: r.scan.rows.first { $0.frames.first?.frame == m.label }?.index ?? 0, detail: m.detail)) }
        for m in chosen.marks { r.changes.append(Change(kind: .ivsChosenByFit, rowIndex: r.scan.rows.first { $0.frames.first?.frame == m.label }?.index ?? 0, detail: m.detail)) }
        r.notices += bars.notices
        // last: a row the solver did not take exactly may be a regional form the screen names plainly (rule `form-from-stats`)
        let forms = formFromStats(r.scan, readings: readings, engine: engine, gameMaster: gameMaster)
        r.scan = forms.scan
        for m in forms.changes { r.changes.append(Change(kind: .formFromStats, rowIndex: r.scan.rows.first { $0.frames.first?.frame == m.label }?.index ?? 0, detail: m.detail)) }
        // and a row whose CP lost its first digit on every frame (rule `cp-recovered` for a leading digit), after the form: a read that fits another form as it stands is not a short one
        let digits = recoverLeadingDigit(r.scan, readings: readings, engine: engine, gameMaster: gameMaster, ticks: ticks.filter { $0.isFinite })
        r.scan = digits.scan
        for m in digits.changes { r.changes.append(Change(kind: .cpRecovered, rowIndex: r.scan.rows.first { $0.frames.first?.frame == m.label }?.index ?? 0, detail: m.detail)) }
        // then the rows the solver still bent: a CP that fits the HP and the bars as read beats one that needs them changed (rules A, B and C in RefineDigits.swift)
        let chosenRead = preferFittingRead(r.scan, readings: readings, ticks: ticks.filter { $0.isFinite }, engine: engine, gameMaster: gameMaster)
        r.scan = chosenRead.scan
        for m in chosenRead.changes { r.changes.append(Change(kind: .cpChosenByFit, rowIndex: r.scan.rows.first { $0.frames.first?.frame == m.label }?.index ?? 0, detail: m.detail)) }
        let consensus = digitConsensus(r.scan, readings: readings, ticks: ticks.filter { $0.isFinite }, engine: engine, gameMaster: gameMaster)
        r.scan = consensus.scan
        for m in consensus.changes { r.changes.append(Change(kind: .cpRecovered, rowIndex: r.scan.rows.first { $0.frames.first?.frame == m.label }?.index ?? 0, detail: m.detail)) }
        let swapped = oneSwappedDigit(r.scan, readings: readings, ticks: ticks.filter { $0.isFinite }, engine: engine, gameMaster: gameMaster)
        r.scan = swapped.scan
        for m in swapped.changes { r.changes.append(Change(kind: .cpRecovered, rowIndex: r.scan.rows.first { $0.frames.first?.frame == m.label }?.index ?? 0, detail: m.detail)) }
        r.baseRowCount = base.rows.count
        return r
    }

    /// The first version: split at swipe ticks alone (no `LiveGrouper`) and turn every `cp-not-read` entry with one
    /// possible CP into a row. Kept for comparison and for readings with no ticks.
    public static func applyTickOnly(to base: ScanResult, readings: [FrameReading], ticks: [Double], engine: CoreEngine) throws -> Refined {
        try run(base, readings: readings, engine: engine, mode: .tickOnly(ticks.filter { $0.isFinite }.sorted()))
    }

    private static func run(_ base: ScanResult, readings: [FrameReading], engine: CoreEngine, mode: Mode, paging: PagingHint? = nil) throws -> Refined {
        var base = base, readings = readings
        // Rows and entries find their readings by frame label. Readings with none (ReplayLog.frameReading) get one by
        // position, and the JavaScript is run again so that its rows and entries carry the labels.
        if readings.contains(where: { $0.frame == nil }) {
            for i in readings.indices where readings[i].frame == nil { readings[i].frame = "r\(i + 1)" }
            base = try engine.finish(readings: readings)
        }
        var labelIndex = [String: Int]()
        for (i, r) in readings.enumerated() { if let f = r.frame, labelIndex[f] == nil { labelIndex[f] = i } }

        struct Placed { var key: Int; var row: ScanRow; var change: (Change.Kind, String)?; var baseIndex: Int? = nil }
        var placed = [Placed]()
        var disagreements = [String]()

        // The stay of each row, as the timing split measures it (the tick evidence of rule (a) is judged against the beat).
        let rowSpans = ScanPace.spans(of: base.rows)
        let rowStays: [Double?] = rowSpans.allSatisfy({ $0 != nil }) ? ScanPace.stays(spans: rowSpans.compactMap { $0 }) : [Double?](repeating: nil, count: base.rows.count)

        // (a) twin split
        for (n, row) in base.rows.enumerated() {
            let fallback = n * 1000   // keeps unresolvable rows in the JavaScript's order relative to each other
            let pieces: [ScanRow], why: String
            switch mode {
            case .tickOnly(let ticks): pieces = ticks.isEmpty ? [row] : split(row, ticks: ticks); why = "at a swipe tick"
            case .reconcile(let live, let ticks):
                let r = reconcileTwins(row, live: live, readings: readings, ticks: ticks, paging: paging, stay: rowStays[n])
                pieces = r.pieces; why = "where LiveGrouper has \(r.pieces.count) rows"
                if let note = r.disagreement { disagreements.append(note) }
            }
            for (k, piece) in pieces.enumerated() {
                let key = piece.frames.first?.frame.flatMap { labelIndex[$0] } ?? labelKey(piece, readings: readings) ?? Int.max / 2 + fallback
                placed.append(Placed(key: key, row: piece, change: k == 0 ? nil : (.twinSplit, "\(row.display) CP \(row.cp): split from the row before \(why)"), baseIndex: n))
            }
        }

        // (b) hidden-CP rows
        var unmatched = [Unmatched](), notices = [String]()
        var dropped = [(of: ScanRow, text: String)]()
        for u in base.unmatched {
            if case .reconcile(let live, let ticks) = mode {
                switch hiddenGate(u, readings: readings, labelIndex: labelIndex, live: live, ticks: ticks, rows: base.rows) {
                case .keep: unmatched.append(u); continue
                case .duplicate(let n, let at):
                    let of = base.rows[n]
                    // the row that absorbed it says so (and so shows in review)
                    if let k = placed.firstIndex(where: { $0.baseIndex == n && $0.row.frames.contains { $0.time == at } }) ?? placed.firstIndex(where: { $0.baseIndex == n }) {
                        if !placed[k].row.flags.contains("absorbed-unread") { placed[k].row.flags.append("absorbed-unread") }
                    }
                    dropped.append((of, "unmatched \(u.name ?? "?") at \(u.frame ?? "?") is the same Pokemon as \(of.display) CP \(of.cp) beside it; dropped, the row is flagged absorbed-unread")); continue
                case .convert: break
                }
            }
            do {
                if let (row, key) = try hiddenRow(u, readings: readings, labelIndex: labelIndex, engine: engine) {
                    placed.append(Placed(key: key, row: row, change: (.hiddenCP, "\(row.display) CP \(row.cp): computed from HP and bars, was unmatched")))
                } else { unmatched.append(u) }
            } catch CoreEngine.Failure.script(let message, _) {
                // One Pokémon the JavaScript cannot solve must not lose the whole scan: it stays unmatched.
                unmatched.append(u)
                notices.append("\(u.name ?? "?") at \(u.frame ?? "?"): left unmatched, the JavaScript failed on it: \(message)")
            }
        }

        // Stable order by first frame; rows from the JavaScript keep their order among equal keys.
        let order = placed.enumerated().sorted { ($0.element.key, $0.offset) < ($1.element.key, $1.offset) }.map(\.element)
        var rows = [ScanRow](), changes = [Change]()
        for (i, p) in order.enumerated() {
            var row = p.row
            row.index = i + 1
            rows.append(row)
            if let (kind, detail) = p.change { changes.append(Change(kind: kind, rowIndex: row.index, detail: detail)) }
        }
        for d in dropped {
            let at = rows.firstIndex { $0.cp == d.of.cp && $0.frames.first?.frame == d.of.frames.first?.frame && $0.frames.first?.time == d.of.frames.first?.time }
            changes.append(Change(kind: .duplicateDropped, rowIndex: at.map { rows[$0].index } ?? 0, detail: d.text))
        }
        let review = rows.filter { !$0.flags.isEmpty }.map(reviewEntry)
        return Refined(scan: ScanResult(rows: rows, review: review, unmatched: unmatched), baseRowCount: base.rows.count, changes: changes, notices: notices, disagreements: disagreements)
    }

    // MARK: - (a)

    /// The row cut at every tick that passes the rule; the row itself when none does.
    static func split(_ row: ScanRow, ticks: [Double]) -> [ScanRow] {
        guard row.frames.count >= 2, row.frames.allSatisfy({ $0.time != nil }) else { return [row] }
        let frames = row.frames.sorted { $0.time! < $1.time! }
        guard let first = frames.first?.time, let last = frames.last?.time else { return [row] }
        var parts = [frames]
        for t in ticks where t > first && t < last {
            let current = parts[parts.count - 1]
            let cards = current.filter { $0.cp != nil }
            guard let before = cards.last(where: { $0.time! < t }), let after = cards.first(where: { $0.time! >= t }) else { continue }
            guard after.time! - before.time! >= minSwipeGap - 1e-9 else { continue }
            parts[parts.count - 1] = current.filter { $0.time! < t }
            parts.append(current.filter { $0.time! >= t })
        }
        guard parts.count > 1 else { return [row] }
        return parts.enumerated().map { k, frames in
            var r = row
            r.frames = frames
            if k > 0 && !r.flags.contains("same-as-previous") { r.flags.append("same-as-previous") }
            return r
        }
    }

    private static func labelKey(_ row: ScanRow, readings: [FrameReading]) -> Int? {
        guard let t = row.frames.first?.time else { return nil }
        return readings.firstIndex { ($0.time ?? -1) >= t }
    }

    // MARK: - reconciliation with LiveGrouper

    private static func sameName(_ r: ScanRow, _ l: LiveRow) -> Bool { l.name == r.display || l.name == r.name }
    /// CP the same Pokemon can show: equal, one unread, or one the tail of the other ("919" read of 1919).
    private static func cpRelated(_ a: Int?, _ b: Int?) -> Bool {
        guard let a, let b else { return true }
        return a == b || String(a).hasSuffix(String(b)) || String(b).hasSuffix(String(a))
    }
    private static func agrees<T: Equatable>(_ a: T?, _ b: T?) -> Bool { a == nil || b == nil || a == b }

    static func rowSpan(_ row: ScanRow) -> (Double, Double)? {
        let ts = row.frames.compactMap(\.time)
        guard let a = ts.min(), let b = ts.max() else { return nil }
        return (a, b)
    }

    /// Swipe evidence for a cut between two card readings without a `mid-swipe` reading, only with the app's hint that a command paged the scan: a swipe tick in the gap (`t0 < tick <= t1`, as
    /// `LiveGrouper` takes it), one or more readings in the gap that carry neither a CP nor an HP, the gap itself no longer than `swipeGapMaxSeconds`, and the undivided row's stay two periods of the
    /// command's period (the timing split's own test). Readings alone cannot tell a swipe from a short peek (a notification centre opened for a second fires a tick and leaves the same blanks), but a single
    /// Pokemon under a command stays one period whatever opens over it. Two pieces only: a row of three or more needs the evidence it always needed.
    static func tickEvidence(gap: [FrameReading], from t0: Double, to t1: Double, ticks: [Double], stay: Double?, paging: PagingHint?) -> Bool {
        guard let paging, paging.pagedByCommand, let period = paging.expectedPeriod, let stay else { return false }
        guard t1 - t0 <= swipeGapMaxSeconds, ticks.contains(where: { $0 > t0 && $0 <= t1 }), gap.contains(where: { $0.cp == nil && $0.hp == nil }) else { return false }
        guard let fit = periodsFit(stay: stay, period: period, join: paging.joinExtraSeconds ?? defaultJoinExtraSeconds) else { return false }
        return fit.n == 2
    }

    /// The row as the pieces `LiveGrouper` shows, cut only where a swipe is evidenced; [row] when it is not cut.
    static func reconcileTwins(_ row: ScanRow, live: [LiveRow], readings: [FrameReading], ticks: [Double] = [], paging: PagingHint? = nil, stay: Double? = nil) -> (pieces: [ScanRow], disagreement: String?) {
        guard let (first, last) = rowSpan(row), row.frames.allSatisfy({ $0.time != nil }) else { return ([row], nil) }
        // LiveGrouper rows of this name that sit in the row's time span (midpoint inside, a quarter second of slack).
        let inside = live.indices.filter { i in
            guard sameName(row, live[i]), let a = live[i].firstTime, let b = live[i].lastTime else { return false }
            let mid = (a + b) / 2
            return mid >= first - 0.25 && mid <= last + 0.25
        }
        guard inside.count >= 2 else { return ([row], nil) }
        // They must be next to each other in LiveGrouper's order: another Pokemon between them is not a twin.
        guard zip(inside, inside.dropFirst()).allSatisfy({ $1 == $0 + 1 }) else { return ([row], nil) }
        let group = inside.map { live[$0] }
        let label = "\(row.display) CP \(row.cp) at \(String(format: "%.1f", first)) s"
        let rowIvs = row.ivs ?? row.ivsRead
        for (n, l) in group.enumerated() {
            if !agrees(l.hp, row.hp) { return ([row], "grouper-disagrees: \(label): LiveGrouper row \(n + 1) of \(group.count) has HP \(l.hp.map(String.init) ?? "?"), the JavaScript row \(row.hp.map(String.init) ?? "?")") }
            if !agrees(l.ivs, rowIvs) { return ([row], "grouper-disagrees: \(label): LiveGrouper row \(n + 1) of \(group.count) has different bars") }
            if !cpRelated(l.cp, row.cp) { return ([row], "grouper-disagrees: \(label): LiveGrouper row \(n + 1) of \(group.count) has CP \(l.cp.map(String.init) ?? "?"), the JavaScript row \(row.cp)") }
            if n > 0 {
                let p = group[n - 1]
                if !agrees(p.hp, l.hp) || !agrees(p.ivs, l.ivs) || !cpRelated(p.cp, l.cp) { return ([row], "grouper-disagrees: \(label): the \(group.count) LiveGrouper rows differ from each other in HP, bars or CP") }
            }
        }
        // A cut needs a swipe: card readings of the row at least `minSwipeGap` apart across it AND swipe evidence between them (see the type's rule (a)).
        let frames = row.frames.sorted { $0.time! < $1.time! }
        var cuts = [Double]()
        for (a, b) in zip(group, group.dropFirst()) {
            let cut = ((a.lastTime ?? 0) + (b.firstTime ?? 0)) / 2
            guard let before = frames.last(where: { $0.time! < cut }), let after = frames.first(where: { $0.time! >= cut }) else { continue }
            let (t0, t1) = (before.time!, after.time!)
            guard t1 - t0 >= minSwipeGap - 1e-9 else { continue }
            let gap = readings.filter { ($0.time ?? -1) > t0 && ($0.time ?? -1) < t1 }
            // Either a sliding card was read (`mid-swipe`), or the Duo's 9:16 layout, which cannot flag one, shows it by the beat: see `tickEvidence`.
            let slid = gap.contains { $0.flags.contains("mid-swipe") }
            let ticked = group.count == 2 && tickEvidence(gap: gap, from: t0, to: t1, ticks: ticks, stay: stay, paging: paging)
            guard slid || ticked else { continue }
            cuts.append(cut)
        }
        guard !cuts.isEmpty else { return ([row], nil) }
        var parts = [[FrameLabel]](repeating: [], count: cuts.count + 1)
        for f in frames { parts[cuts.filter { $0 <= f.time! }.count].append(f) }
        guard parts.allSatisfy({ !$0.isEmpty }) else { return ([row], "grouper-disagrees: \(label): a part of the cut row would have no frames") }
        return (parts.enumerated().map { k, frames in
            var r = row
            r.frames = frames
            if k > 0 && !r.flags.contains("same-as-previous") { r.flags.append("same-as-previous") }
            return r
        }, nil)
    }

    private enum Gate { case keep, convert, duplicate(of: Int, at: Double) }

    /// The readings of an unmatched entry's stretch: from its first frame, those with its name and no CP, up to the
    /// `frames` the JavaScript counted for it (so it stops where the JavaScript's stretch stopped, not at a following
    /// entry of the same species), skipping unreadable frames, up to the next card of anything else.
    static func stretch(_ u: Unmatched, name: String, readings: [FrameReading], start: Int) -> [Int] {
        var out = [Int](), i = start
        let limit = u.frames ?? Int.max
        while i < readings.count, out.count < limit {
            let r = readings[i]
            if r.cp != nil { break }
            if let n = r.name, n != name { break }
            if r.name == name { out.append(i) }
            i += 1
        }
        return out
    }

    /// Evidence of a swipe between two times: a tick, a `mid-swipe` reading, or card readings (a CP or an HP read)
    /// at least `minSwipeGap` apart with nothing card-like between them.
    static func swipeEvidence(from a: Double, to b: Double, readings: [FrameReading], ticks: [Double]) -> Bool {
        if ticks.contains(where: { $0 > a && $0 <= b }) { return true }
        let between = readings.filter { ($0.time ?? -1) >= a && ($0.time ?? -1) <= b }
        if between.contains(where: { $0.flags.contains("mid-swipe") }) { return true }
        let cardTimes = between.filter { $0.cp != nil || $0.hp != nil }.compactMap(\.time)
        let edges = [a] + cardTimes + [b]
        return zip(edges, edges.dropFirst()).contains { $1 - $0 >= minSwipeGap - 1e-9 }
    }

    /// Reconciliation's rule for one `cp-not-read` entry (see the type's description).
    private static func hiddenGate(_ u: Unmatched, readings: [FrameReading], labelIndex: [String: Int], live: [LiveRow], ticks: [Double], rows: [ScanRow]) -> Gate {
        guard u.reason == "cp-not-read", let name = u.name, !name.isEmpty, let hp = u.hp, let ivs = u.ivs,
              let options = u.cpOptions, options.count == 1, let cp = options.first,
              let frame = u.frame, let start = labelIndex[frame] else { return .keep }
        let idx = stretch(u, name: name, readings: readings, start: start)
        let times = idx.compactMap { readings[$0].time }
        guard let t0 = times.min(), let t1 = times.max() else { return .keep }
        // (c) a duplicate of the row beside it: the same Pokemon, settled equal bars, no swipe between, and LiveGrouper
        // has no row of its own for the stretch.
        func rowStart(_ r: ScanRow) -> Double { r.frames.compactMap(\.time).min() ?? .infinity }
        let beforeIdx = rows.indices.last { rowStart(rows[$0]) <= t0 }
        let afterIdx = rows.indices.first { rowStart(rows[$0]) > t0 }
        for candidate in [(beforeIdx, true), (afterIdx, false)] {
            guard let n = candidate.0 else { continue }
            let r = rows[n]
            let times = r.frames.compactMap(\.time)
            guard (r.display == name || r.name == name), r.hp == hp, options.contains(r.cp),
                  let rIvs = r.ivs, rIvs == ivs, !r.flags.contains("bars-unsettled"),
                  let tn = candidate.1 ? times.filter({ $0 <= t0 }).max() : times.filter({ $0 >= t1 }).min() else { continue }
            let (a, b) = candidate.1 ? (tn, t0) : (t1, tn)
            guard a <= b, !swipeEvidence(from: a, to: b, readings: readings, ticks: ticks) else { continue }
            return .duplicate(of: n, at: tn)
        }
        // (b) a Pokemon is not made from one frame: at least two readings that agree on HP and on the settled bars
        let hps = Set(idx.compactMap { readings[$0].hp?.max })
        let agreeing = idx.filter { readings[$0].ivConfidence >= settledBarsConfidence && readings[$0].ivs == ivs }.count
        guard idx.count >= 2, hps.count == 1, agreeing >= 2 else { return .keep }
        // LiveGrouper has a row for the stretch with this CP computed or recovered.
        let hasRow = live.contains { l in
            guard l.name == name, l.cp == cp, let a = l.firstTime, let b = l.lastTime, a <= t1 && b >= t0 else { return false }
            return l.flags.contains { $0.hasPrefix("cp-computed:") || $0.hasPrefix("cp-recovered:") }
        }
        return hasRow ? .convert : .keep
    }

    // MARK: - (b)

    private static func hiddenRow(_ u: Unmatched, readings: [FrameReading], labelIndex: [String: Int], engine: CoreEngine) throws -> (ScanRow, Int)? {
        guard u.reason == "cp-not-read", let name = u.name, !name.isEmpty, let hp = u.hp, u.ivs != nil,
              let options = u.cpOptions, options.count == 1, let cp = options.first,
              let frame = u.frame, let start = labelIndex[frame] else { return nil }
        // The Pokémon's own readings: the entry's stretch (as many frames as the JavaScript counted for it).
        let own: [FrameReading] = stretch(u, name: name, readings: readings, start: start).map { i in
            var c = readings[i]; c.cp = cp; c.cpText = String(cp); c.cpReads = nil   // no partial reads: the JS would rank those, not the CP
            return c
        }
        guard !own.isEmpty else { return nil }
        let result = try engine.finish(readings: own)
        guard result.rows.count == 1, var row = result.rows.first, row.cp == cp, row.hp == nil || row.hp == hp else { return nil }
        row.flags.append("cp-computed:\(cp)")
        return (row, start)
    }

    static func reviewEntry(_ r: ScanRow) -> ReviewEntry {
        ReviewEntry(index: r.index, name: r.name, cp: r.cp, hp: r.hp, ivs: r.ivs, ivsRead: r.ivsRead, ivsGuess: r.ivsGuess, level: r.level,
                    levelMax: r.levelMax, flags: r.flags, frames: r.frames, clip: r.clip, shadow: r.shadow)
    }
}
