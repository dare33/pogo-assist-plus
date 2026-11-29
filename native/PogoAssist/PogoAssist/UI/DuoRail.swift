import SwiftUI

// The control rail for the foldable iPhone Duo. Folded, and open wide, the system puts the clock and Wi-Fi icons in a vertical strip at the trailing edge
// and keeps the window's safe area out of it, so the rest of the strip is empty. When that strip exists the app draws its own rail in it: the page's circle
// buttons at the top, navigation and Scan at the bottom. Everywhere else (every other iPhone, iPad, the Duo open and rotated tall) nothing here is active
// and the screens lay out as before.

/// Where the rail sits and what it is made of.
enum Rail {
    /// Where the status icons end, measured on a real Duo on 29 Nov 2026 with Voice Control on (the app needs it, and its icon adds a row): about 200 pt down when folded
    /// and about 110 pt down open wide. These are the floors for where the page controls start, with a little air. The simulator's icons are shorter than the phone's,
    /// so a figure measured there put the buttons under the icons.
    static let controlsTopFolded: CGFloat = 212
    static let controlsTopWide: CGFloat = 124
    /// How far below the top of the window the page controls start: the floor for the layout (taller than wide is folded, wider than tall is open wide), or, when the
    /// window scene reports a status bar frame that ends lower than the floor less 8 pt, that bottom edge plus 8 pt. `statusBarMaxY` is nil when nothing was reported.
    /// The reported value is used only if `minPageButtons` page buttons and the navigation still fit below it (`pageButtonsThatFit`): a frame that is a strip rather than
    /// the icons' block, or a taller block than the screen has room for, would push the buttons into the navigation, so the floor is kept then.
    static func controlsTop(width: CGFloat, height: CGFloat, statusBarMaxY: CGFloat?, bottomInset: CGFloat = 0) -> CGFloat {
        let floor = height > width ? controlsTopFolded : controlsTopWide
        guard let reported = statusBarMaxY else { return floor }
        let top = max(floor, reported + 8)
        return pageButtonsThatFit(height: height, top: top, bottomInset: bottomInset) >= minPageButtons ? top : floor
    }
    /// The strip's width on the Duo simulator, used only if the window reports a trailing inset of 0 while the rail is active.
    static let fallbackWidth: CGFloat = 84
    /// A page button's circle and the gap between two, as the rail's headers lay them out (`IconButton`'s 44 pt target).
    static let pageButton: CGFloat = 44, pageButtonGap: CGFloat = 8
    /// The least number of page buttons the rail keeps room for (the Pokémon page has three; four leaves one spare).
    static let minPageButtons = 4
    /// The rail's own column spacing: between the page buttons and the flexible gap, and between that gap and the navigation (`RailView`).
    static let columnSpacing: CGFloat = 8
    /// The least room under the navigation: the home indicator's inset when there is one, and enough that the last label is never at the screen's edge.
    static let navigationBottom: CGFloat = 20
    /// The navigation's parts (`RailNavigation`): a tab is a 40 pt icon, a 2 pt gap and its label; Scan is a 64 pt circle; 10 pt between the three.
    static let navigationSpacing: CGFloat = 10
    static let tabIconHeight: CGFloat = 40, tabLabelGap: CGFloat = 2, scanCircle: CGFloat = 64
    /// The tab label's line at the largest size the rail allows: 10 pt Figtree relative to body, with the rail's text size clamped at xxxLarge (23 pt body against 17 at the
    /// default, so 13.5 pt, and a line of about 16.3 pt), rounded up.
    static let tabLabelHeight: CGFloat = 17
    /// The navigation block's height: two tabs, the Scan circle and the two gaps between the three.
    static let navigationHeight: CGFloat = 2 * (tabIconHeight + tabLabelGap + tabLabelHeight) + scanCircle + 2 * navigationSpacing
    /// How many page buttons fit below `top` in a window `height` high: the column is the top inset, the buttons, `columnSpacing` either side of the flexible gap,
    /// the navigation and the bottom padding (the home indicator's inset, at least `navigationBottom`).
    static func pageButtonsThatFit(height: CGFloat, top: CGFloat, bottomInset: CGFloat) -> Int {
        let free = height - top - 2 * columnSpacing - navigationHeight - max(bottomInset, navigationBottom)
        guard free >= pageButton else { return 0 }
        return Int((free + pageButtonGap) / (pageButton + pageButtonGap))
    }
    /// The Scan circle is inert when the box has a problem and on the Scan screen itself.
    static func scanDisabled(boxProblem: Bool, scanOpen: Bool) -> Bool { boxProblem || scanOpen }
    /// Room a screen leaves at its bottom for the floating tab bar; none when the navigation is in the rail instead.
    static func clearance(active: Bool) -> CGFloat { active ? 0 : FloatingTabBar.clearance }
}

private struct RailActiveKey: EnvironmentKey { static let defaultValue = false }
private struct RailTabShownKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    /// The Duo's vertical strip exists, so the control rail is drawn in it (set by `RootView`).
    var railActive: Bool {
        get { self[RailActiveKey.self] }
        set { self[RailActiveKey.self] = newValue }
    }
    /// False inside the tab that is hidden: its screens stay alive but must not put controls in the rail.
    var railTabShown: Bool {
        get { self[RailTabShownKey.self] }
        set { self[RailTabShownKey.self] = newValue }
    }
    /// Room a screen should leave at its bottom so nothing scrolls under the tab bar: `FloatingTabBar.clearance`, or 0 when the navigation is in the rail.
    var tabBarClearance: CGFloat { Rail.clearance(active: railActive) }
}

// MARK: detecting the strip

/// Reports whether the system's vertical bar is on the trailing edge, and where the status bar's frame ends. Read from the window scene's traits (as `ScreenReader` reads the idiom) when the window
/// lays out or its safe area changes, which happens again when the Duo is folded, opened or rotated. Never active below iOS 27.1, where the trait does not exist.
struct RailReader: UIViewRepresentable {
    var report: (Bool, CGFloat?) -> Void

    final class ReaderView: UIView {
        var report: (Bool, CGFloat?) -> Void = { _, _ in }
        override func didMoveToWindow() { super.didMoveToWindow(); read() }
        override func layoutSubviews() { super.layoutSubviews(); read() }
        override func safeAreaInsetsDidChange() { super.safeAreaInsetsDidChange(); read() }
        private func read() {
            // Not inside the layout pass: the report changes SwiftUI state. Read then, too, so the values are the settled ones after a fold or a turn.
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window, let scene = window.windowScene else { return }
                var active = false
                // The trait is the system's preferred edge whether or not the bar is showing (open and turned tall it still says trailing while the status
                // icons run along the top), so the strip counts only when the window also keeps its safe area out of that edge.
                if #available(iOS 27.1, *) {
                    let inset = window.effectiveUserInterfaceLayoutDirection == .rightToLeft ? window.safeAreaInsets.left : window.safeAreaInsets.right
                    active = scene.traitCollection.verticalBarEdge == .trailing && inset > 0
                }
                // How far down the system's status icons run, for `Rail.controlsTop`. Through the scene, which is where the status bar manager lives.
                let frame = scene.statusBarManager?.statusBarFrame ?? .zero
                self.report(active, frame.height > 0 ? frame.maxY : nil)
            }
        }
    }

    func makeUIView(context: Context) -> ReaderView {
        let v = ReaderView()
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        v.report = report
        return v
    }
    func updateUIView(_ v: ReaderView, context: Context) { v.report = report }
}

// MARK: what the screens publish

/// One screen's controls, built by the screen (so its menus, dialogs, bindings and identifiers keep working) and drawn by the root.
struct RailEntry {
    /// When the screen appeared, from `RailEntries.nextSequence()`: of two screens showing at once (a push or pop under way) the later one owns the rail.
    let sequence: Int
    let view: AnyView
}

enum RailEntries {
    @MainActor private static var counter = 0
    @MainActor static func nextSequence() -> Int { counter += 1; return counter }

    /// The entries to draw: the most recently appeared screen's (each screen publishes one entry, holding its buttons in order, Back first).
    /// Nothing published gives an empty rail.
    static func visible(_ entries: [RailEntry]) -> [RailEntry] {
        guard let latest = entries.map(\.sequence).max() else { return [] }
        return entries.filter { $0.sequence == latest }
    }
}

struct RailKey: PreferenceKey {
    static var defaultValue: [RailEntry] = []
    static func reduce(value: inout [RailEntry], nextValue: () -> [RailEntry]) { value += nextValue() }
}

/// A screen's header circle buttons. Rail inactive: `inline` (by default the same content) is drawn where it is, exactly as before. Rail active: nothing is drawn
/// here and the content goes to the rail while this screen is the one showing. Use one per screen, with Back first, so the screen's buttons share one appear
/// sequence and keep their order.
struct RailControls<Buttons: View, Inline: View>: View {
    let rail: Buttons
    let inline: Inline
    @Environment(\.railActive) private var active
    @Environment(\.railTabShown) private var tabShown
    @State private var appeared: Int?

    init(rail: Buttons, inline: Inline) { self.rail = rail; self.inline = inline }

    var body: some View {
        if !active {
            inline
        } else {
            Color.clear.frame(width: 0, height: 0)
                .onAppear { appeared = RailEntries.nextSequence() }
                .onDisappear { appeared = nil }
                .preference(key: RailKey.self, value: tabShown ? appeared.map { [RailEntry(sequence: $0, view: AnyView(rail))] } ?? [] : [])
        }
    }
}

extension RailControls where Inline == Buttons {
    init(@ViewBuilder _ content: () -> Buttons) { let c = content(); self.init(rail: c, inline: c) }
}

extension RailControls {
    /// For a header whose inline layout is not just the buttons in a row (Back, a spacer, then the others): `inline` is what draws when the rail is not active.
    init(@ViewBuilder rail: () -> Buttons, @ViewBuilder inline: () -> Inline) { self.init(rail: rail(), inline: inline()) }
}

// MARK: drawing the rail

/// The rail itself: an opaque strip of `Theme.bg` over the page, the screen's controls from the top, navigation and Scan at the bottom. Drawn by the root over
/// the whole window, past the safe area the system leaves for the strip.
struct RailView: View {
    let entries: [RailEntry]
    @Binding var tab: AppTab
    var scanDisabled: Bool
    /// Where the system's status icons end (`RailReader`), nil when it reported nothing.
    var statusBarMaxY: CGFloat?
    var onScan: () -> Void

    var body: some View {
        GeometryReader { g in
            let width = g.safeAreaInsets.trailing > 0 ? g.safeAreaInsets.trailing : Rail.fallbackWidth
            let bottom = max(g.safeAreaInsets.bottom, Rail.navigationBottom)
            VStack(spacing: Rail.columnSpacing) {
                // Page controls first, so VoiceOver reads them before the navigation.
                VStack(spacing: Rail.pageButtonGap) { ForEach(Array(RailEntries.visible(entries).enumerated()), id: \.offset) { $0.element.view } }
                    .padding(.top, Rail.controlsTop(width: g.size.width, height: g.size.height, statusBarMaxY: statusBarMaxY, bottomInset: bottom))
                Spacer(minLength: 0)
                RailNavigation(tab: $tab, scanDisabled: scanDisabled, onScan: onScan)
                    .padding(.bottom, bottom)
            }
            .frame(width: width)
            .frame(maxHeight: .infinity)
            .background(Theme.bg)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .ignoresSafeArea()
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// My Pokémon, Pogo Hub and Scan stacked for the rail, Scan at the bottom where the thumb rests. The same buttons as `FloatingTabBar`, with the same labels and identifiers, sized for the 84 pt strip.
struct RailNavigation: View {
    @Binding var tab: AppTab
    var scanDisabled: Bool
    var onScan: () -> Void
    @Environment(\.accent) private var accent

    var body: some View {
        VStack(spacing: Rail.navigationSpacing) {
            tabButton("My Pokémon", "square.grid.2x2", .box, identifier: "tab-box")
            tabButton("Pogo Hub", "line.3.horizontal", .next, identifier: "tab-next")
            scanButton
        }
    }

    private func tabButton(_ title: String, _ symbol: String, _ target: AppTab, identifier: String) -> some View {
        let on = tab == target
        return Button { tab = target } label: {
            VStack(spacing: Rail.tabLabelGap) {
                Image(systemName: symbol).font(.figtree(18, .bold)).accessibilityHidden(true)
                    .frame(width: 52, height: Rail.tabIconHeight)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(on ? accent.tint : Theme.surface))
                // At 10 pt "My Pokémon" fits the 84 pt strip with a little shrink; it never truncates to a stub.
                Text(title).font(.figtree(10, .bold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(on ? accent.ink : Theme.muted)
            .frame(width: 76)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(title)
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var scanButton: some View {
        Button(action: onScan) {
            ScanMark().frame(width: 52, height: 52)
                .foregroundStyle(accent.markInk)
                .frame(width: Rail.scanCircle, height: Rail.scanCircle)
                .background(Circle().fill(accent.solid))
                .opacity(scanDisabled ? 0.45 : 1)
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .disabled(scanDisabled)
        .accessibilityLabel("Scan")
    }
}

extension View {
    /// The VoiceOver escape gesture (two-finger Z) leaves a pushed screen whose system Back is hidden for the rail. It does what the system's own escape does on a pushed screen.
    func railEscape(_ dismiss: @escaping () -> Void) -> some View { accessibilityAction(.escape) { dismiss() } }
}
