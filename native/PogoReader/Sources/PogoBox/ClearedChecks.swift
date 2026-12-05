import Foundation
import PogoReader

extension BoxMerge {
    /// The scanned rows whose `no-level-fits` check the answers cleared: a part-read question (`partialRead`) on a row carrying that flag, answered "it is the saved one" (the row only
    /// marks the saved entry seen, nothing of the row is written) or "leave it out". Answered "It is new" the row is added with its misread CP, and unanswered it is still open, so
    /// neither clears. Other kinds of question are never cleared here. Only the `no-level-fits` flag is cleared; a row's other check flags stay (`rowsToCheck`).
    public static func clearedChecks(_ plan: Plan, resolutions: [Int: Resolution]) -> Set<Int> {
        var out = Set<Int>()
        for u in plan.unsure where u.kind == .partialRead && plan.scanned.indices.contains(u.scanned) && hasNoLevelFits(plan.scanned[u.scanned]) {
            switch resolutions[u.scanned] {
            case .leaveOut?: out.insert(u.scanned)
            case .existing(let id)?: if u.candidates.contains(id), onlyMarksSeen(plan, u, id) { out.insert(u.scanned) }
            case .new?, nil: break
            }
        }
        return out
    }

    /// The positions in `plan.scanned` that still need a check in the game after the answers: every row with a check flag (`ScanRow.needsCheck`), less those whose only check flag
    /// was the `no-level-fits` one that `clearedChecks` cleared. With no answers this is every `needsCheck` row, so the number the answers cleared is the difference.
    public static func rowsToCheck(_ plan: Plan, resolutions: [Int: Resolution]) -> [Int] {
        let cleared = clearedChecks(plan, resolutions: resolutions)
        return plan.scanned.indices.filter { i in
            let r = plan.scanned[i]
            guard cleared.contains(i) else { return r.needsCheck }
            return r.checkFlags.contains { $0 != "no-level-fits" && !$0.hasPrefix("no-level-fits:") }
        }
    }

    /// What `apply` does with the scanned row at this position, decided from the same pieces `apply` follows: the plan's own new and updated rows, and for a question the answer and
    /// `effect` (the one decision `apply` and the review card share). The review's Find sheet (`ReviewContext.fate`) and Save's ask about worked-out CPs both read it.
    public enum RowWrite: Equatable {
        /// Added to the box as a new entry.
        case addsEntry
        /// Its values are written onto this saved entry.
        case updatesEntry(String)
        /// Matched to a saved entry that is only marked seen, joined or left alone; or not included; or a part read paired to its saved entry.
        case marksSeenOnly
        /// Its question has no answer yet (`apply` refuses until it has).
        case open
        /// The plan has no decision for this row.
        case unplanned
    }

    public static func rowWrite(_ plan: Plan, resolutions: [Int: Resolution], row i: Int, saved: [String: BoxEntry], gameMaster gm: GameMaster?) -> RowWrite {
        if plan.new.contains(i) { return .addsEntry }
        if let u = plan.updated.first(where: { $0.scanned == i }) { return .updatesEntry(u.savedId) }
        if plan.same.contains(where: { $0.scanned == i }) || plan.partMatches.contains(where: { $0.scanned == i }) { return .marksSeenOnly }
        guard let u = plan.unsure.first(where: { $0.scanned == i }) else { return .unplanned }
        switch resolutions[i] {
        case nil: return .open
        case .leaveOut?: return .marksSeenOnly
        case .new?: return u.kind == .megaPair ? .marksSeenOnly : .addsEntry
        case .existing(let id)?:
            guard u.kind != .megaPair, let e = saved[id] else { return .marksSeenOnly }
            switch effect(plan, u, candidate: e, gameMaster: gm) {
            case .replacesValues, .replacesIVs: return .updatesEntry(id)
            default: return .marksSeenOnly
            }
        }
    }

    /// The rows still to check after the answers (`rowsToCheck`) with a `cp-inferred` flag that THIS save writes onto the box: Save asks once about these before saving (owner's decision,
    /// 5 Dec 2026: ask at Save, Save is not held). A row only counts when `apply` puts its flag in the box: added as new (not as a Mega, whose row `asBase` replaces with its base Pokemon's
    /// without the flag), or written onto a saved entry (`updated` keeps the flag unless a hand correction of the CP is kept). A row paired as Same, one that only marks a saved entry seen,
    /// one answered "Don't include", and one whose question is still open (Save is blocked then, so none is asked about) never count. `cp-computed` and `cp-recovered` rows never count.
    public static func inferredCpRowsToSave(_ plan: Plan, resolutions: [Int: Resolution], saved: [BoxEntry], gameMaster gm: GameMaster?) -> [Int] {
        let byId = Dictionary(saved.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        func carries(_ flags: [String]) -> Bool { flags.contains { $0 == "cp-inferred" || $0.hasPrefix("cp-inferred:") } }
        return rowsToCheck(plan, resolutions: resolutions).filter { i in
            let row = plan.scanned[i]
            guard carries(row.checkFlags) else { return false }
            switch rowWrite(plan, resolutions: resolutions, row: i, saved: byId, gameMaster: gm) {
            case .addsEntry: return plan.megaBases[i] == nil
            case .updatesEntry(let id): return byId[id].map { carries(updated($0, with: row, date: plan.scanDate).row.flags) } ?? false
            case .marksSeenOnly, .open, .unplanned: return false
            }
        }
    }
}
