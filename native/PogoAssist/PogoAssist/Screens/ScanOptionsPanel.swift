import SwiftUI
import PogoBox
import PogoReader

/// The one summary line of the remembered options: "Full scan · 1,698 in storage · Scan Options".
struct ScanOptionsSummary: View {
    @EnvironmentObject var model: AppModel
    var onEdit: () -> Void
    @Environment(\.accent) private var accent

    private var text: String {
        if let pass = model.scanPass { return PassWording.summary(pass) }
        if model.scanKind == .partial { return "Add and update" }
        if let n = model.storageCount { return "Full scan · \(n.formatted()) in storage" }
        return "Full scan · no count typed"
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "slider.horizontal.3").font(.figtree(16, .bold)).foregroundStyle(accent.ink).accessibilityHidden(true)
            Text(text).font(.figtree(14, .bold, relativeTo: .subheadline)).foregroundStyle(accent.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onEdit) {
                Text("Scan Options").font(.figtree(13, .heavy, relativeTo: .footnote)).foregroundStyle(accent.ink)
                    .padding(.horizontal, 14).frame(minHeight: 34)
                    .background(Capsule().fill(Theme.surface))
                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Scan Options")
        }
        .padding(.leading, 14).padding(.trailing, 4).padding(.vertical, 2)
        .background(accent.tint, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

/// "Scan options" (frame 2b): the kind, the storage count and the eggs (or, for Add and update, how many to scan), remembered for the account. Replaces the steps while it is open.
struct ScanOptionsEditor: View {
    @EnvironmentObject var model: AppModel
    var onDone: () -> Void
    @FocusState private var countFocused: Bool
    @FocusState private var eggsFocused: Bool
    @FocusState private var partialFocused: Bool
    @Environment(\.accent) private var accent
    /// The least width of a number field: room for four digits (and the "Count" prompt) in its 20 pt heavy face. It grows with the text size up to the field's 120 pt limit, so at the largest sizes the digits scroll in the field as they did before.
    @ScaledMetric(relativeTo: .title3) private var fieldMin: CGFloat = 72

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Scan options").font(.figtree(19, .bold, relativeTo: .title3)).foregroundStyle(Theme.ink)
                Text("remembered for \(model.account ?? "this account")").font(.secondary).foregroundStyle(Theme.muted)
            }
            kindPicker
            // Both kinds' sections are laid out in one place and the other one hidden, so the card is as tall for either and switching moves nothing but the fields.
            ZStack(alignment: .top) {
                fullSection.opacity(model.scanKind == .full ? 1 : 0).allowsHitTesting(model.scanKind == .full).accessibilityHidden(model.scanKind != .full)
                partialSection.opacity(model.scanKind == .partial ? 1 : 0).allowsHitTesting(model.scanKind == .partial).accessibilityHidden(model.scanKind != .partial)
            }
            PillButton("Done", style: .filled) { countFocused = false; eggsFocused = false; partialFocused = false; onDone() }
        }
        .toolbar { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Hide keyboard") { countFocused = false; eggsFocused = false; partialFocused = false } } }
    }

    /// One short line per kind (Greg, 6 Oct 2026), then the fields. The long explanation of the count, the eggs and how a scan ends is no longer shown here.
    private var fullSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Put in the number of Pokémon in your storage and scan them all.")
                .font(.secondary).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            field("Number of Pokémon in storage", prompt: "Count", text: $model.storageCountText, focus: $countFocused)
            field("Maximum Eggs", prompt: "Eggs", text: $model.eggText, focus: $eggsFocused)
            if let problem = model.storageCountProblem ?? model.eggProblem {
                Text(problem).font(.secondary).foregroundStyle(Theme.red)
            } else {
                Text(model.eggCount == nil
                     ? "No egg count typed: the scan allows for up to \(StorageCountRules.maxEggSlots) eggs."
                     : "Expected Pokémon: the game's count less \(model.eggCount ?? 0) eggs.")
                    .font(.secondary).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var partialSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let pass = model.scanPass {
                PassPicker()
                CopySearchRow(pass: pass)
                Text(PassWording.optionsLine(pass) + (model.pagedByHand ? "" : " The voice command you say sets how many."))
                    .font(.secondary).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("pass-options-line")
            } else {
                Text("Scan part of your storage. Nothing is removed from your box." + (model.pagedByHand ? "" : " The voice command you say sets how many."))
                    .font(.secondary).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            // Paging by hand has no command to size, so the number is asked for only when a voice command will be said.
            if !model.pagedByHand, let shown = model.rescanShown, model.rescanCount != nil {
                // A re-scan from the Box: the number is not the remembered one but what the search shows, so it is said as that and not offered as a field that would name another size.
                VStack(alignment: .leading, spacing: 6) {
                    Text("How many Pokémon to scan?").font(.secondary).foregroundStyle(Theme.muted)
                    Text(model.rescanCommandSize.map { "\($0.formatted()) for this re-scan: the search shows \(shown.formatted()) and the command adds a margin." }
                         ?? "More than the largest command covers (\((VoiceCommandFile.setSizes.last ?? 0).formatted())): scan the first part, then the rest.")
                        .font(.secondary).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("rescan-size")
                }
            } else if !model.pagedByHand {
                field("How many Pokémon to scan?", prompt: "200", text: $model.partialCountText, focus: $partialFocused)
                if let problem = model.partialCountProblem {
                    Text(problem).font(.secondary).foregroundStyle(Theme.red)
                } else if (model.partialCount ?? 0) > (VoiceCommandFile.setSizes.last ?? 0) {
                    Text("The largest command covers \((VoiceCommandFile.setSizes.last ?? 0).formatted()) Pokémon.").font(.secondary).foregroundStyle(Theme.orangeInk)
                } else {
                    Text("Left empty, it scans 200.").font(.secondary).foregroundStyle(Theme.muted)
                }
            }
        }
    }

    private var kindPicker: some View {
        HStack(spacing: 0) {
            kindButton("Full scan", on: model.scanKind == .full) { model.scanKind = .full }
            kindButton("Add and update", on: model.scanKind == .partial && model.scanPass == nil) { model.scanPass = nil; model.scanKind = .partial }
            // One option for the filtered passes; the kind (Shadow, Purified, Dynamax, Gigantamax; Lucky, Shiny and Background are listed as coming soon) is chosen inside it, and each kind is its own run and its own save.
            kindButton("Special scan", on: model.scanPass != nil, id: "scan-kind-special") { if model.scanPass == nil { model.scanPass = .shadow } }
        }
        .padding(4).background(Theme.off, in: Capsule())
    }

    private func kindButton(_ title: String, on: Bool, id: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.figtree(14, .bold, relativeTo: .subheadline)).foregroundStyle(on ? accent.onSolid : Theme.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(on ? accent.solid : Color.clear, in: Capsule())
                .frame(minHeight: 44).contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
        .modifier(OptionalIdentifier(id: id))
    }

    private func field(_ title: String, prompt: String, text: Binding<String>, focus: FocusState<Bool>.Binding) -> some View {
        HStack(spacing: 12) {
            // The title is laid out first: the number field would otherwise take its full 120 pt and wrap the title onto three lines on a narrow screen (the folded iPhone Duo). The field keeps `fieldMin`.
            Text(title).paText(.rowTitle).foregroundStyle(Theme.ink).layoutPriority(1)
            Spacer(minLength: 8)
            TextField(prompt, text: text)
                .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                .font(.figtree(20, .heavy, relativeTo: .title3)).foregroundStyle(accent.ink)
                .frame(minWidth: min(fieldMin, 120), maxWidth: 120).focused(focus)
            Image(systemName: "pencil").font(.figtree(14, .bold)).foregroundStyle(accent.ink).accessibilityHidden(true)
        }
        .padding(.horizontal, 14).frame(minHeight: 56)
        .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { focus.wrappedValue = true }
    }
}

/// An accessibility identifier only where one is given: the older kind buttons are found by their labels and keep none.
private struct OptionalIdentifier: ViewModifier {
    let id: String?
    func body(content: Content) -> some View { if let id { content.accessibilityIdentifier(id) } else { content } }
}
