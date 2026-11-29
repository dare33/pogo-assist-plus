import Foundation

/// A tap command holds absolute screen points, so it is only safe on the screen it was made for, and the app cannot see what is installed in
/// Voice Control. It knows what it made and for which screen, so every tap command it made is checked against the current screen whatever
/// pace is selected: Display Zoom, or a restore onto another phone, can leave an installed command that is unsafe here.
public enum TapCommandCheck {
    /// The tap paces whose last command was made for a screen other than `current`, or for a screen that was not recorded. `made` is each
    /// pace with a record and the screen label it recorded. Swipe paces never appear: a swipe does not press anything.
    public static func onOtherScreens(made: [(pace: VoiceCommandFile.Pace, screen: String?)], current: String) -> [VoiceCommandFile.Pace] {
        let unsafe = made.filter { $0.pace.isTap && $0.screen != current }.map { $0.pace }
        return VoiceCommandFile.Pace.allCases.filter { unsafe.contains($0) }   // a fixed order, however the records were listed
    }

    /// The same check over the records of EVERY account on the device. Voice Control's commands are device-wide and share their names
    /// ("Pogo scan"), so a record under another account says what may be installed just as one under the selected account does. If any
    /// account's record of a tap pace is for another screen, that command is flagged: which import is the installed one cannot be known.
    public static func onOtherScreens(accounts: [String: [(pace: VoiceCommandFile.Pace, screen: String?)]], current: String) -> [VoiceCommandFile.Pace] {
        onOtherScreens(made: accounts.values.flatMap { $0 }, current: current)
    }

    /// The one-time set: whether a TAP set was made for a screen other than `current` (or none recorded). `records` are the kind and screen each
    /// account recorded. A swipe set presses nothing, so it never counts.
    public static func setOnOtherScreens(records: [(kind: VoiceCommandFile.SetKind, screen: String?)], current: String) -> Bool {
        records.contains { $0.kind == .tap && $0.screen != current }
    }

    /// The records the player's "I've done that" clears: the ones the warning flags, with one limit. `voice` holds each account's tap pace records whose screen
    /// is not `current` (or was not recorded). `sets` holds the accounts whose TAP set record is for another screen, but ONLY when something has been made on this
    /// phone since: some account has a set record that is not flagged (a swipe set, or a tap set made for `current`) and is dated LATER than the newest flagged
    /// tap set. A record of the same date or older may be one a restore carried over, so it proves nothing. The set shares its spoken names and identifiers with the
    /// set for this phone, so importing that replaces the old one; without a newer record nothing says the old one is gone, and it stays flagged.
    /// Swipe records and records for `current` are never listed.
    /// Limit: this is judged against the screen label at the moment the player confirms, and it assumes a device has one checked screen. Before a second
    /// posture or orientation of the same device is added to `checkedScreens`, records need to carry more than one screen, or clearing would drop a set that is
    /// valid in the other posture.
    public static func recordsToClear(voice: [String: [(pace: VoiceCommandFile.Pace, screen: String?)]], sets: [String: [(kind: VoiceCommandFile.SetKind, screen: String?, date: Date)]],
                                      current: String) -> (voice: [(account: String, pace: VoiceCommandFile.Pace)], sets: [String]) {
        let paces = voice.keys.sorted().flatMap { account in
            voice[account]!.filter { $0.pace.isTap && $0.screen != current }.map { (account: account, pace: $0.pace) }
        }
        func flagged(_ r: (kind: VoiceCommandFile.SetKind, screen: String?, date: Date)) -> Bool { r.kind == .tap && r.screen != current }
        var newestFlagged: Date?
        for r in sets.values.joined() where flagged(r) { newestFlagged = max(newestFlagged ?? r.date, r.date) }
        var accounts = [String]()
        if let newestFlagged, sets.values.joined().contains(where: { !flagged($0) && $0.date > newestFlagged }) {
            accounts = sets.keys.sorted().filter { account in sets[account]!.contains(where: flagged) }
        }
        return (paces, accounts)
    }

    /// The distinct screens the flagged records were made for (nil for a record with none), in a fixed order. It covers every record the warning flags, including an old tap set that `recordsToClear` leaves alone for want of a newer set, so it names the screens the warning is about.
    public static func flaggedScreens(voice: [String: [(pace: VoiceCommandFile.Pace, screen: String?)]], sets: [String: [(kind: VoiceCommandFile.SetKind, screen: String?)]],
                                      current: String) -> [String?] {
        var all = [String?]()
        for r in voice.values.joined() where r.pace.isTap && r.screen != current { all.append(r.screen) }
        for r in sets.values.joined() where r.kind == .tap && r.screen != current { all.append(r.screen) }
        var out = [String?]()
        for s in all.sorted(by: { ($0 ?? "") < ($1 ?? "") }) where !out.contains(where: { $0 == s }) { out.append(s) }
        return out
    }

    /// "440x956 iPhone" as the size and kind it was made on: ("440 x 956", "iPhone"), or nil when the label is not in that form (empty parts and anything but
    /// ASCII digits in a size are refused).
    static func parts(of label: String) -> (size: String, kind: String)? {
        let words = label.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard words.count == 2, ["iPhone", "iPad"].contains(words[1]) else { return nil }
        let dims = words[0].split(separator: "x", omittingEmptySubsequences: false).map(String.init)
        guard dims.count == 2, dims.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }) else { return nil }
        return ("\(dims[0]) x \(dims[1])", words[1])
    }

    private static func list(_ names: [String]) -> String { names.count == 1 ? names[0] : names.dropLast().joined(separator: ", ") + " and " + names.last! }
    private static func singles(_ paces: [VoiceCommandFile.Pace]) -> [String] { paces.map { "\"\($0.commandName)\"" } }
    private static func gestures(_ paces: [VoiceCommandFile.Pace]) -> [String] { paces.map { "\"\($0.gestureName)\"" } }
    /// The old set, named so it is not mistaken for the set made for this phone, which uses the same phrases.
    private static let oldSet = "the old tap set (\"Pogo scan \(VoiceCommandFile.setSizes.first!)\" to \"Pogo scan \(VoiceCommandFile.setSizes.last!)\")"

    /// Whether the warning speaks of more than one command (the set counts as several).
    public static func isPlural(paces: [VoiceCommandFile.Pace], set: Bool) -> Bool { paces.count + (set ? 1 : 0) > 1 || set }

    /// The label of the action under the warning.
    public static let doneLabel = "I've done that"
    public static let confirmTitle = "Have you done this?"
    public static let confirmButton = "Yes, done"

    /// The question asked before the app forgets the records, for the commands it is about to forget: `paces` the single commands, `set` the old set. It says
    /// the app cannot see Voice Control, and what to have done first. nil when there is nothing to forget.
    public static func deletedConfirmation(for paces: [VoiceCommandFile.Pace], set: Bool = false) -> String? {
        guard !paces.isEmpty || set else { return nil }
        var text = "Pogo Assist cannot see Voice Control, so it is taking your word."
        var conditions = [String]()
        if !paces.isEmpty { conditions.append("\(list(singles(paces) + gestures(paces))) no longer appear in Settings > Accessibility > Voice Control > Commands") }
        if set { conditions.append("you have imported the commands made on this phone since the old ones") }
        text += " Confirm only if " + conditions.joined(separator: ", and ") + "."
        return text
    }

    /// What the Scan screen says, or nil when nothing is unsafe: what was made and for which screen, why not to say it, and what to do. `screens` are the
    /// screens the flagged records were made for (`flaggedScreens`): when they are all one recorded screen of a different size from `current`, the text gives
    /// both sizes; otherwise it says "another screen" and does not guess. The remedy follows what is flagged: single commands are deleted in Voice Control, and
    /// the old set is replaced by importing the one for this phone (never deleted: its phrases are the valid set's once that is imported).
    public static func warning(for paces: [VoiceCommandFile.Pace], set: Bool = false, screens: [String?] = [], current: String? = nil) -> String? {
        guard !paces.isEmpty || set else { return nil }
        let plural = isPlural(paces: paces, set: set)
        let them = plural ? "them" : "it"
        let these = plural ? "These commands were" : "This command was"
        var names = singles(paces)
        if set { names.append(oldSet) }
        var made = "\(these) made for another screen: \(list(names))."
        if screens.count == 1, let label = screens[0], let there = parts(of: label), let current, let here = parts(of: current), there.size != here.size {
            made = "\(these) made for another screen, \(there.size): \(list(names)). This screen is \(here.size)."
        }
        var remedy = [String]()
        if !paces.isEmpty {
            let spoken = list(singles(paces)), taps = list(gestures(paces))
            remedy.append("Delete \(spoken) and \(paces.count > 1 ? "their gestures" : "its gesture") \(taps) in Settings > Accessibility > Voice Control > Commands. Leave \"Pogo scan \(VoiceCommandFile.setSizes.first!)\" and the other numbered commands.")
        }
        if set { remedy.append("Get the commands on this phone (Get ready to scan, step 2) and import them: they replace the old set.") }
        else { remedy.append("The commands for this phone come from Get ready to scan, step 2.") }
        return "\(made) Do not say \(them) on this screen: the taps are placed for the other screen and can press a button in the game. \(remedy.joined(separator: " "))"
    }
}
