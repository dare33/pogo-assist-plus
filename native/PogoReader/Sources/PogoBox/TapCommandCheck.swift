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

    /// The records the player's "I've deleted it" clears: exactly the ones the warning flags. `voice` holds each account's tap pace records whose screen is not
    /// `current` (or was not recorded), `sets` the accounts whose TAP set record is for another screen. Swipe records and records for `current` are never listed.
    public static func recordsToClear(voice: [String: [(pace: VoiceCommandFile.Pace, screen: String?)]], sets: [String: [(kind: VoiceCommandFile.SetKind, screen: String?)]],
                                      current: String) -> (voice: [(account: String, pace: VoiceCommandFile.Pace)], sets: [String]) {
        let paces = voice.keys.sorted().flatMap { account in
            voice[account]!.filter { $0.pace.isTap && $0.screen != current }.map { (account: account, pace: $0.pace) }
        }
        let accounts = sets.keys.sorted().filter { account in sets[account]!.contains { $0.kind == .tap && $0.screen != current } }
        return (paces, accounts)
    }

    /// The distinct screens the flagged records were made for (nil for a record with none), in a fixed order: the same records `recordsToClear` lists.
    public static func flaggedScreens(voice: [String: [(pace: VoiceCommandFile.Pace, screen: String?)]], sets: [String: [(kind: VoiceCommandFile.SetKind, screen: String?)]],
                                      current: String) -> [String?] {
        var all = [String?]()
        for r in voice.values.joined() where r.pace.isTap && r.screen != current { all.append(r.screen) }
        for r in sets.values.joined() where r.kind == .tap && r.screen != current { all.append(r.screen) }
        var out = [String?]()
        for s in all.sorted(by: { ($0 ?? "") < ($1 ?? "") }) where !out.contains(where: { $0 == s }) { out.append(s) }
        return out
    }

    /// "440x956 iPhone" as the size and kind it was made on: ("440 x 956", "iPhone"), or nil when the label is not in that form.
    static func parts(of label: String) -> (size: String, kind: String)? {
        let words = label.split(separator: " ").map(String.init)
        guard words.count == 2, ["iPhone", "iPad"].contains(words[1]) else { return nil }
        let dims = words[0].split(separator: "x").map(String.init)
        guard dims.count == 2, dims.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
        return ("\(dims[0]) x \(dims[1])", words[1])
    }

    private static func names(for paces: [VoiceCommandFile.Pace], set: Bool) -> String {
        var names = paces.map { "\"\($0.commandName)\"" }
        if set { names.append("the \"Pogo scan\" set (\"Pogo scan \(VoiceCommandFile.setSizes.first!)\" to \"Pogo scan \(VoiceCommandFile.setSizes.last!)\")") }
        return names.count == 1 ? names[0] : names.dropLast().joined(separator: ", ") + " and " + names.last!
    }

    /// Whether the warning speaks of more than one command (the set counts as several).
    public static func isPlural(paces: [VoiceCommandFile.Pace], set: Bool) -> Bool { paces.count + (set ? 1 : 0) > 1 || set }

    /// The label of the action under the warning.
    public static func deletedLabel(paces: [VoiceCommandFile.Pace], set: Bool) -> String {
        isPlural(paces: paces, set: set) ? "I've deleted them" : "I've deleted it"
    }

    /// The question asked before the app forgets the records: names the same commands as the warning, says the app cannot see Voice Control.
    public static func deletedConfirmation(for paces: [VoiceCommandFile.Pace], set: Bool = false) -> String? {
        guard !paces.isEmpty || set else { return nil }
        let plural = isPlural(paces: paces, set: set)
        return "\(names(for: paces, set: set)). Pogo Assist cannot see Voice Control, so it is taking your word. Confirm only if \(plural ? "they no longer appear" : "it no longer appears") in Settings > Accessibility > Voice Control > Commands."
    }

    /// What the Scan screen says, or nil when nothing is unsafe. Names every command, says not to say them here and where to delete them. `screens` are the
    /// screens the flagged records were made for (`flaggedScreens`): when they are all one recorded screen, and `current` is a label, the text says which
    /// screen they were made for and which this is; otherwise it says "another screen" and does not guess. `tapAvailable` is whether tap commands can be
    /// made on this screen: where they cannot, the way on is the swipe set, not making the command again.
    public static func warning(for paces: [VoiceCommandFile.Pace], set: Bool = false, screens: [String?] = [], current: String? = nil, tapAvailable: Bool = true) -> String? {
        guard !paces.isEmpty || set else { return nil }
        let plural = isPlural(paces: paces, set: set)
        let them = plural ? "them" : "it"
        let these = plural ? "These commands were" : "This command was"
        var madeFor = "another screen"
        if screens.count == 1, let label = screens[0], let made = parts(of: label) {
            madeFor = "a \(made.size) \(made.kind) screen"
            if let current, let here = parts(of: current) { madeFor += ", and this screen is \(here.size)" }
        }
        let closing = tapAvailable ? "then make the command again here." : "This screen uses the swipe commands (the \"Pogo scan\" set) instead."
        let delete = "Delete \(them) in Settings > Accessibility > Voice Control > Commands" + (tapAvailable ? ", " : ". ")
        return "\(these) made for \(madeFor): \(names(for: paces, set: set)). Do not say \(them) on this screen: the taps are placed for the other screen and can press a button in the game. \(delete)\(closing)"
    }
}
