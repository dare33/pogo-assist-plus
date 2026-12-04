import SwiftUI
import PogoBox

/// My Pokémon on a wide screen (the opened Duo held wide, an iPad): the list and the Pokémon page side by side. The rules are here as pure functions and a small state value,
/// so a unit test pins them; `BoxView` lays the two panes out, and the screens inside the left pane read `BoxPane` to choose instead of push.
enum BoxSplit {
    /// The list pane's width: 380 pt on the Duo (867 pt wide), a little more as the window widens, never more than 420 pt, so a 13-inch iPad gets a roomier page and not a huge list.
    static let listMin: CGFloat = 380
    static let listMax: CGFloat = 420
    static let listShare: CGFloat = 0.4

    static func listWidth(container: CGFloat) -> CGFloat { min(max(listMin, container * listShare), listMax) }

    /// The spare width the page pane keeps on its trailing side, where the tab screens keep their own margin.
    static let trailingMargin = Theme.Space.screen
    /// The species the page pane names before a copy is chosen: the one whose copies cover the list, else the one opened in place, but only while that species is in the list as
    /// it is shown now (a search or chip that hides it, or its last copy deleted, leaves the pane with nothing open). `shown` is the titles in the list.
    static func paneSpecies(copies: SpeciesRoute?, opened: String?, shown: Set<String>) -> String? {
        if let copies { return copies.title }
        guard let opened, shown.contains(opened) else { return nil }
        return opened
    }

    /// The list's search field sits this far under the header; the page pane's first card starts at the same line.
    static let searchTop: CGFloat = 2
    /// The header's height before it has been measured (its minimum, `TabHeader`).
    static let headerFallback: CGFloat = 52
    /// How far the fade reaches in from the edge of a row that scrolls sideways.
    static let fadeWidth: CGFloat = 24
}

/// A screen pushed from My Pokémon's list while the window is narrow.
enum PushedRoute: Equatable {
    case copies(SpeciesRoute)
    case copy(CopyRoute)
}

/// The pushed screens in order, kept from what each reports as it appears (a `NavigationPath` cannot be read back). A screen that appears again, because the one above it
/// was popped, drops what was above it; the stack's depth drops what a swipe-back or Back removed.
struct PushedStack: Equatable {
    private(set) var routes: [PushedRoute] = []
    /// The league a pushed page shows now, once the person has changed its tab or league tile (nil: not on the PvP tab). A page they have not touched has no entry.
    private var shown: [String: String?] = [:]
    /// Pushed screens with something open that a move would throw away: a sheet, a dialog, Select mode.
    private(set) var busy = Set<String>()

    mutating func appeared(_ route: PushedRoute) {
        if let i = routes.lastIndex(of: route) { routes.removeSubrange((i + 1)...) } else {
            routes.append(route)
            if case .copy(let r) = route { shown[r.id] = nil }   // a page pushed afresh starts from its own route
        }
    }

    mutating func popped(toDepth depth: Int) {
        if routes.count > depth { routes.removeSubrange(max(depth, 0)...) }
        if routes.isEmpty { shown = [:]; busy = [] }
    }

    mutating func showing(id: String, league: String?) { shown[id] = .some(league) }

    mutating func setBusy(_ key: String, _ on: Bool) { if on { busy.insert(key) } else { busy.remove(key) } }

    /// What moves into the split: the routes, each page with the league it shows now.
    var adopted: [PushedRoute] {
        routes.map { route in
            if case .copy(let r) = route, let league = shown[r.id] { return .copy(CopyRoute(id: r.id, league: league)) }
            return route
        }
    }
}

/// How a screen pushed from My Pokémon's list tells the list what it shows and whether it has something open. Nil everywhere else (the split's panes, the Hub's pages).
struct PushedReport {
    var showing: (_ id: String, _ league: String?) -> Void
    var busy: (_ key: String, _ on: Bool) -> Void
}

private struct PushedReportKey: EnvironmentKey { static let defaultValue: PushedReport? = nil }

extension EnvironmentValues {
    var pushedReport: PushedReport? {
        get { self[PushedReportKey.self] }
        set { self[PushedReportKey.self] = newValue }
    }
}

/// What the split remembers: the copy shown in the page pane, and the species whose copies replace the list in the left pane ("See all N copies").
struct BoxSplitState: Equatable {
    var chosen: CopyRoute?
    var copies: SpeciesRoute?

    var chosenId: String? { chosen?.id }

    mutating func choose(_ route: CopyRoute) { chosen = route }
    mutating func close() { chosen = nil }
    mutating func openCopies(_ route: SpeciesRoute) { copies = route }
    mutating func closeCopies() { copies = nil }

    /// The window turned wide with these screens pushed: the last copies list covers the list and the last copy is the chosen one, in place of anything kept from before (what
    /// the person has just been looking at is the newer). A copy that is gone from the box goes at the next `reconcile`.
    mutating func adopt(_ pushed: [PushedRoute]) {
        self = BoxSplitState()
        for route in pushed {
            switch route {
            case .copies(let r): copies = r
            case .copy(let r): chosen = r
            }
        }
    }

    /// A different account is a different box: nothing carries over.
    mutating func accountChanged() { self = BoxSplitState() }

    /// After the box changed (a scan, an import, a delete). The choice goes when the Pokémon is gone from the box. It does not go when the split stops applying (the Duo
    /// folded or turned tall, an accessibility text size): the single column shows as a phone's does with nothing pushed, and the choice and the open copies list are
    /// shown again when the split comes back.
    mutating func reconcile(exists: (String) -> Bool) {
        if let id = chosen?.id, !exists(id) { chosen = nil }
    }
}

/// What the screens in the split's panes need: which copy is chosen, and how to choose one, open a species' copies or go back from them. Nil everywhere else, where a tap pushes
/// as before.
struct BoxPane {
    var chosen: String?
    var choose: (CopyRoute) -> Void
    var openCopies: (SpeciesRoute) -> Void
    var closeCopies: () -> Void
}

private struct BoxPaneKey: EnvironmentKey { static let defaultValue: BoxPane? = nil }

extension EnvironmentValues {
    var boxPane: BoxPane? {
        get { self[BoxPaneKey.self] }
        set { self[BoxPaneKey.self] = newValue }
    }
}

extension View {
    /// The look of the chosen copy's row in the split: the accent's tint with a 2 pt accent outline, as the chosen chip and tab are drawn.
    func chosenCopy(_ chosen: Bool, accent: Accent, radius: CGFloat) -> some View {
        overlay { if chosen { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(accent.ink, lineWidth: 2) } }
            .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

// MARK: the page pane

/// The pane beside the list before a copy is chosen. With a species open: its name over its "YOUR BEST" cards (a tap chooses the copy), or, when it has none, over a quiet
/// line that says what to do. With nothing open: the placeholder.
struct BoxSplitBest: View {
    let title: String?
    let cards: [BestCard]

    var body: some View {
        if let title {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(title).font(.figtree(24, .heavy, relativeTo: .title)).foregroundStyle(Theme.ink).padding(.horizontal, 6)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("box-split-species")
                    if cards.isEmpty {
                        Text("Choose a copy on the left").font(.figtree(15, .semibold, relativeTo: .subheadline)).foregroundStyle(Theme.muted).padding(.horizontal, 6)
                            .accessibilityIdentifier("box-split-choose-copy")
                    } else {
                        SpeciesBestSection(cards: cards, inert: false)
                    }
                }
                .padding(.bottom, 24)
            }
        } else {
            BoxSplitPlaceholder()
        }
    }
}

struct BoxSplitPlaceholder: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "square.grid.2x2").font(.figtree(44, .regular, relativeTo: .largeTitle)).foregroundStyle(Theme.faint)
            Text("Open a Pokémon on the left").font(.figtree(16, .semibold, relativeTo: .body)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Open a Pokémon on the left")
        .accessibilityIdentifier("box-split-placeholder")
    }
}

// MARK: the page's buttons

/// Search, edit and close as small round buttons on the page's name line (the rail and the header are the list's here). Search and edit do what the page's own buttons do.
struct PagePaneButtons: View {
    /// The Pokémon's name, for the Close button's label.
    let name: String
    /// The game search for this copy, nil when it has none (the page then has no search button either).
    let search: String?
    let editDisabled: Bool
    let onSearch: () -> Void
    let onEdit: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            if let search {
                circle("magnifyingglass", "Copy search", ink: Theme.orangeInk, identifier: "search-chip", action: onSearch).accessibilityValue(search)
            }
            circle("pencil", "Fix a value", identifier: "box-split-edit", action: onEdit)
                .disabled(editDisabled).opacity(editDisabled ? 0.4 : 1)
                .accessibilityHint(editDisabled ? "Fixing changes the normal values. Switch to Normal first." : "")
            circle("xmark", "Close \(name)", identifier: "box-split-close", action: onClose)
        }
        // The glyphs sit in 32 pt circles that would outgrow their row at the accessibility sizes (the split does not apply there, but a page may be kept while the size changes).
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func circle(_ glyph: String, _ label: String, ink: Color = Theme.ink, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: glyph).font(.figtree(14, .bold)).foregroundStyle(ink)
                .frame(width: 32, height: 32).background(Circle().fill(Theme.surface2))
                .frame(minWidth: 40, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}

extension View {
    /// The VoiceOver escape gesture (two-finger Z) does `action` in a pane of the split, where the system's own escape has no pushed screen to leave. Nothing when there is none.
    @ViewBuilder func paneEscape(_ action: (() -> Void)?) -> some View {
        if let action { accessibilityAction(.escape) { action() } } else { self }
    }
}

// MARK: a row that scrolls sideways, faded at its ends

/// Where a sideways row has more to scroll: its content ends beyond the width it is shown in (after), or starts before the edge it is shown from (before).
enum SideScroll {
    static func hasMore(contentMaxX: CGFloat, width: CGFloat) -> Bool { contentMaxX - width > 1 }
    static func hasMoreBefore(contentMinX: CGFloat) -> Bool { contentMinX < -1 }
}

/// A horizontal scroll row for the split. It is cut at the width it is given (the list's content width, the page's), so a part-visible chip or tab is never sliced in the gap
/// between the panes; while there is more to scroll past an edge, that edge's 24 pt fade out instead. A mask, not a painted colour, so the fade is to the real background in light and dark.
/// With `fades` off it is a plain row, as everywhere else.
struct FadingHScroll<Content: View>: View {
    let fades: Bool
    @ViewBuilder var content: Content
    @State private var contentMaxX: CGFloat = 0
    @State private var contentMinX: CGFloat = 0
    @State private var width: CGFloat = 0
    private let space = "fading-hscroll"

    var body: some View {
        let scroll = ScrollView(.horizontal, showsIndicators: false) {
            content.background {
                if fades {
                    Color.clear.onGeometryChange(for: CGRect.self) { $0.frame(in: .named(space)) } action: { contentMaxX = $0.maxX; contentMinX = $0.minX }
                }
            }
        }
        if fades {
            scroll
                .coordinateSpace(name: space)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                // The mask is taller than the row so what a row draws above and below (a chip's shadow) is not cut, only what falls past its two sides.
                .mask {
                    HStack(spacing: 0) {
                        if SideScroll.hasMoreBefore(contentMinX: contentMinX) {
                            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: BoxSplit.fadeWidth)
                        }
                        Rectangle()
                        if SideScroll.hasMore(contentMaxX: contentMaxX, width: width) {
                            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: BoxSplit.fadeWidth)
                        }
                    }
                    .padding(.vertical, -24)
                }
        } else {
            scroll
        }
    }
}
