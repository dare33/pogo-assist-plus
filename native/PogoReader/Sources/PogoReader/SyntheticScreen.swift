import Foundation
import CoreGraphics
import CoreText

/// Draws a Pokémon detail screen the reader's anchors can find: dark header with white "CP1234", the
/// name, a green HP bar with "145 / 145 HP" under it, and a white appraisal panel with three
/// bars. Everything is placed by fractions of the frame, like the real layout, so any size works.
public struct SyntheticScreen {
    /// Colours of the drawn screen. `.phone` is the iPhone's bright layout; `.padMuted` the iPad's red-tinted
    /// card with its muted green HP bar (about 120/142/108), which only just passes the green test and is the
    /// first thing a 4:2:0 round trip loses.
    public struct Style {
        public var header: (Int, Int, Int), card: (Int, Int, Int), hpBar: (Int, Int, Int)
        /// A thin stroke along the card's top edge (nil: none).
        public var edgeStroke: (Int, Int, Int)?
        /// A dark band along the very top (1.35% of the height), as the darkest real skies have (darentas-02 f3049: 22 rows
        /// at 750 px wide averaging under 30); `contentRect` cuts it as a border, which must not matter.
        public var topBand: (Int, Int, Int)?
        public init(header: (Int, Int, Int), card: (Int, Int, Int), hpBar: (Int, Int, Int), edgeStroke: (Int, Int, Int)? = nil, topBand: (Int, Int, Int)? = nil) { self.header = header; self.card = card; self.hpBar = hpBar; self.edgeStroke = edgeStroke; self.topBand = topBand }
        public static let phone = Style(header: (60, 80, 100), card: (250, 250, 245), hpBar: (102, 231, 170))
        public static let padMuted = Style(header: (110, 115, 125), card: (218, 149, 149), hpBar: (120, 142, 108))
        /// A Poison- or Ghost-type background: a dark purple sky (about 8,7,52 to 40,20,80) over a white card whose top edge has a
        /// thin dark stroke, as the real screens have. Dark enough that one row (the stroke) averages near the black-border test.
        public static let darkTopBand = Style(header: (24, 14, 66), card: (252, 252, 250), hpBar: (102, 231, 170), edgeStroke: (33, 31, 36), topBand: (6, 6, 40))
        public static let darkSky = Style(header: (24, 14, 66), card: (252, 252, 250), hpBar: (102, 231, 170), edgeStroke: (33, 31, 36))
    }

    public static let names = ["Pikachu", "Bulbasaur", "Charizard", "Mewtwo", "Zapdos", "Eevee", "Machamp", "Dragonite", "Snorlax", "Gengar"]
    /// How many consecutive frames show one Pokémon.
    public static let framesPerPokemon = 6

    public struct Spec {
        public var name: String
        public var cp: Int
        public var hp: Int
        public var ivs: IVs
        public init(name: String, cp: Int, hp: Int, ivs: IVs) { self.name = name; self.cp = cp; self.hp = hp; self.ivs = ivs }
    }

    public static func spec(frame i: Int) -> Spec {
        let k = i / framesPerPokemon
        return Spec(name: names[k % names.count], cp: 1000 + (k * 137) % 2900, hp: 100 + (k * 11) % 90,
                    ivs: IVs(atk: (k * 7) % 16, def: (k * 5 + 3) % 16, hp: (k * 3 + 9) % 16))
    }

    public static func draw(into img: inout RGBAImage, _ s: Spec, style: Style = .phone) {
        let w = img.width, h = img.height
        let W = CGFloat(w), H = CGFloat(h)
        img.bytes.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
            // CoreGraphics' origin is bottom-left; flip so fractions read top-down like the frame.
            ctx.translateBy(x: 0, y: H)
            ctx.scaleBy(x: 1, y: -1)
            func rect(_ c: (Int, Int, Int), _ x: CGFloat, _ y: CGFloat, _ rw: CGFloat, _ rh: CGFloat) {
                ctx.setFillColor(CGColor(red: CGFloat(c.0) / 255, green: CGFloat(c.1) / 255, blue: CGFloat(c.2) / 255, alpha: 1))
                ctx.fill(CGRect(x: x.rounded(), y: y.rounded(), width: rw.rounded(), height: rh.rounded()))
            }
            func text(_ str: String, size: CGFloat, centreX: CGFloat, baseline: CGFloat, colour: CGColor) {
                let font = CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
                let attrs: [CFString: Any] = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: colour]
                let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, str as CFString, attrs as CFDictionary)!)
                let width = CTLineGetTypographicBounds(line, nil, nil, nil)
                ctx.saveGState()
                ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)     // text upright in the flipped space
                ctx.textPosition = CGPoint(x: centreX - CGFloat(width) / 2, y: baseline)
                CTLineDraw(line, ctx)
                ctx.restoreGState()
            }
            rect(style.header, 0, 0, W, H)                                    // header / scene
            if let band = style.topBand { rect(band, 0, 0, W, 0.0135 * H) }
            rect(style.card, 0, 0.35 * H, W, 0.65 * H)                        // card
            if let stroke = style.edgeStroke { rect(stroke, 0, 0.35 * H - 0.0012 * H, W, 0.0022 * H) }   // the card's dark top edge
            let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1), ink = CGColor(red: 0.12, green: 0.14, blue: 0.16, alpha: 1)
            text("CP\(s.cp)", size: 0.035 * H, centreX: 0.5 * W, baseline: 0.06 * H + 0.026 * H, colour: white)
            let barY = 0.45 * H
            rect(style.hpBar, 0.26 * W, barY, 0.48 * W, 0.006 * H)           // HP bar
            text(s.name, size: 0.03 * H, centreX: 0.5 * W, baseline: barY - 0.022 * H, colour: ink)
            text("\(s.hp) / \(s.hp) HP", size: 0.018 * H, centreX: 0.5 * W, baseline: barY + 0.006 * H + 0.004 * H + 0.019 * H, colour: ink)
            rect((255, 255, 255), 0.04 * W, 0.58 * H, 0.58 * W, 0.34 * H)    // the appraisal panel's white box
            // Appraisal panel: three tracks of 3 blocks x 5 units, orange fill (pink at 15).
            let left = 0.08 * W, gap = (0.008 * W).rounded(), total = 0.45 * W
            let block = ((total - 2 * gap) / 3).rounded(), unit = block / 5, barH = (0.012 * H).rounded()
            for (k, v) in [s.ivs.atk, s.ivs.def, s.ivs.hp].enumerated() {
                let y = 0.62 * H + CGFloat(k) * 0.075 * H
                let fillColour = v == 15 ? (218, 113, 120) : (242, 155, 65)
                for b in 0..<3 {
                    let bx = left + CGFloat(b) * (block + gap)
                    rect((222, 221, 223), bx, y, block, barH)
                    let filled = max(0, min(5, v - 5 * b))
                    if filled > 0 { rect(fillColour, bx, y, unit * CGFloat(filled), barH) }
                }
            }
        }
    }

    /// The 9:16 appraisal layout in a wider frame: the game, not built for the foldable's outer screen, runs left-aligned in a 9:16 area
    /// (1144 x 2034 of 1398 x 2034) with a black strip on the right that holds the system's status icons. Colours and positions are
    /// measured on a folded recording scaled to 750 wide, as fractions of the game area: the appraisal card is a gradient from white
    /// to blue that tints the HP bar teal (about 41/159/141, `.lucky`: 30/140/138), the bar is 0.7% tall and runs 25 to 75% across at
    /// 55% down (58% on a Lucky card, which has a line of green "LUCKY POKÉMON" lettering above it that pushes it down), and on a Lucky card
    /// the appraisal stamp covers the bar's left end and the team leader's head its right end, so only its middle (27 to 64%) shows.
    public enum NineSixteen {
        /// An ordinary card: the whole bar shows.
        case plain
        /// A Lucky card: the extra line, the lower bar, both ends covered.
        case lucky
        /// An ordinary card with no bar at all and green lettering where a Lucky card has it: nothing there is the bar.
        case letteringOnly
    }

    /// The bar's rows as fractions of the frame height: top and bottom (for tests that check where the reader placed it).
    public static func nineSixteenBarRows(_ v: NineSixteen, height h: Int) -> (y0: Int, y1: Int) {
        let y = (v == .lucky ? 0.578 : 0.55) * Double(h)
        return (Int(y.rounded()), Int((y + 0.0075 * Double(h)).rounded()))
    }

    /// `fainted` draws the empty track instead of the teal fill: the card's own colour 15 lower on every channel (measured 12 to 16 on a folded recording).
    public static func drawNineSixteen(into img: inout RGBAImage, _ s: Spec, variant: NineSixteen = .plain, fainted: Bool = false) {
        let w = img.width, h = img.height
        let H = CGFloat(h), gw = (H * 9 / 16).rounded(), W = min(CGFloat(w), gw)
        let lucky = variant == .lucky
        img.bytes.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
            ctx.translateBy(x: 0, y: H)
            ctx.scaleBy(x: 1, y: -1)
            func rect(_ c: (Int, Int, Int), _ x: CGFloat, _ y: CGFloat, _ rw: CGFloat, _ rh: CGFloat) {
                ctx.setFillColor(CGColor(red: CGFloat(c.0) / 255, green: CGFloat(c.1) / 255, blue: CGFloat(c.2) / 255, alpha: 1))
                ctx.fill(CGRect(x: x.rounded(), y: y.rounded(), width: rw.rounded(), height: rh.rounded()))
            }
            func text(_ str: String, size: CGFloat, centreX: CGFloat, baseline: CGFloat, colour: CGColor) {
                let font = CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
                let attrs: [CFString: Any] = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: colour]
                let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, str as CFString, attrs as CFDictionary)!)
                let width = CTLineGetTypographicBounds(line, nil, nil, nil)
                ctx.saveGState()
                ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
                ctx.textPosition = CGPoint(x: centreX - CGFloat(width) / 2, y: baseline)
                CTLineDraw(line, ctx)
                ctx.restoreGState()
            }
            // The frame is black; the game area and the strip's status icons are drawn over it.
            rect((0, 0, 0), 0, 0, CGFloat(w), H)
            rect((235, 235, 240), CGFloat(w) - 0.1 * CGFloat(w), 0.2 * H, 0.04 * CGFloat(w), 0.012 * H)
            rect((78, 56, 34), 0, 0, W, H)                                           // the scene behind the Pokémon
            // The card: white at its top edge, blue by the bar and darker below (measured 252/252/250, 148/184/201 at 53%, 128/172/190 at 57%, 60/130/170 low).
            let top = Int((0.40 * H).rounded()), bottom = Int(H)
            func cardColour(_ y: CGFloat) -> (Int, Int, Int) {
                let t = (y - 0.40 * H) / (0.60 * H)
                return t < 0.22
                    ? (Int(252 - 104 * t / 0.22), Int(252 - 68 * t / 0.22), Int(250 - 49 * t / 0.22))
                    : (Int(148 - 88 * (t - 0.22) / 0.78), Int(184 - 54 * (t - 0.22) / 0.78), Int(201 - 31 * (t - 0.22) / 0.78))
            }
            for y in top..<bottom { rect(cardColour(CGFloat(y)), 0.02 * W, CGFloat(y), 0.95 * W, 1) }
            let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1), ink = CGColor(red: 0.12, green: 0.30, blue: 0.34, alpha: 1)
            text("CP\(s.cp)", size: 0.035 * H, centreX: 0.46 * W, baseline: 0.06 * H + 0.026 * H, colour: white)
            let barY = nineSixteenBarRows(variant, height: h).y0
            let barTop = CGFloat(barY)
            text(s.name, size: 0.03 * H, centreX: 0.5 * W, baseline: barTop - (lucky ? 0.036 : 0.016) * H - (lucky ? 0.0285 : 0) * H, colour: ink)
            if lucky || variant == .letteringOnly {
                text("LUCKY POKÉMON", size: 0.0175 * H, centreX: 0.5 * W, baseline: barTop - 0.0165 * H, colour: CGColor(red: 0.2, green: 0.6, blue: 0.5, alpha: 1))
            }
            if variant != .letteringOnly {
                let track = cardColour(barTop + 0.00375 * H)
                rect(fainted ? (track.0 - 15, track.1 - 15, track.2 - 15) : lucky ? (30, 140, 138) : (41, 159, 141), 0.25 * W, barTop, 0.5 * W, 0.0075 * H)
            }
            text("\(fainted ? 0 : s.hp) / \(s.hp) HP", size: 0.018 * H, centreX: 0.5 * W, baseline: barTop + 0.0075 * H + 0.026 * H, colour: ink)   // the real HP line sits about 0.02 of the height under the bar's top
            if lucky {
                rect((250, 190, 110), 0, barTop - 0.04 * H, 0.27 * W, 0.12 * H)      // the appraisal stamp over the bar's left end
                rect((205, 175, 140), 0.64 * W, barTop - 0.03 * H, 0.2 * W, 0.15 * H)   // the team leader's head over its right end
            }
            // The appraisal panel, 10% of the height lower than the phone layout draws it.
            let shift = 0.10 * H
            rect((255, 255, 255), 0.07 * W, 0.58 * H + shift, 0.43 * W, 0.26 * H)
            let left = 0.115 * W, gap = (0.008 * W).rounded(), total = 0.34 * W
            let block = ((total - 2 * gap) / 3).rounded(), unit = block / 5, barH = (0.012 * H).rounded()
            for (k, v) in [s.ivs.atk, s.ivs.def, s.ivs.hp].enumerated() {
                let y = 0.62 * H + shift + CGFloat(k) * 0.065 * H
                let fillColour = v == 15 ? (218, 113, 120) : (242, 155, 65)
                for b in 0..<3 {
                    let bx = left + CGFloat(b) * (block + gap)
                    rect((222, 221, 223), bx, y, block, barH)
                    let filled = max(0, min(5, v - 5 * b))
                    if filled > 0 { rect(fillColour, bx, y, unit * CGFloat(filled), barH) }
                }
            }
        }
    }
}
