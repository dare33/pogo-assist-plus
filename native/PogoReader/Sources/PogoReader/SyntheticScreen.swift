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
    /// measured on a folded recording read the way the reader reads it (scaled to 750 wide through 4:2:0), as fractions of the game area:
    /// the appraisal card is a gradient from white to blue that tints the HP bar teal, the bar is 0.7% tall and runs 25 to 75% across at
    /// 55% down (58% on a Lucky card, which has a line of green "LUCKY POKÉMON" lettering above it that pushes it down), and on a Lucky card
    /// the appraisal stamp covers the bar's left end and the team leader's head its right end, so only its middle (27 to 64%) shows.
    public enum NineSixteen {
        /// An ordinary card: the whole bar shows.
        case plain
        /// A Lucky card: the extra line, the lower bar, both ends covered.
        case lucky
        /// An ordinary card with no bar at all and green lettering where a Lucky card has it: nothing there is the bar.
        case letteringOnly
        /// An ordinary card with no bar, no lettering and no HP line (the realistic card background alone: nothing for any bar search to place, and nothing under the place `findPredictedHpBar` looks at).
        case noBar
    }

    /// Bar colours as the reader sees them (interior of the bar, 750 wide through 4:2:0, 174 corpus frames): an ordinary card 53 to 55 /
    /// 163 to 164 / 146 to 148 (green minus blue 15 to 18: it is rejected by `isGreen` on most frames by one unit, which is the fault), a Lucky card 42 to 44 /
    /// 144 to 145 / 144 to 146 (blue about as high as green). `worstBar` (green minus red 46, blue green plus 5) is a bar well past the interior (interior: green minus red at
    /// least 98, blue at most 3 over green) and inside the search's limits (green minus red over 40, blue at most 10 over green; 10 was set for margin: the largest
    /// blue minus green measured in a bar's interior is 3, and the five-unit limit the search first had was reached at the ends of five ordinary frames' runs).
    public static let nineSixteenBar: (Int, Int, Int) = (54, 164, 148), nineSixteenLuckyBar: (Int, Int, Int) = (43, 144, 145), nineSixteenWorstBar: (Int, Int, Int) = (98, 144, 149)

    /// What the drawn bar looks like. `fill` is the part of the bar that is teal (the rest is the grey track); `fainted` draws the empty track
    /// instead, darker than the card by `faintContrast` on every channel (the weakest interior pixel measured on 10 corpus frames: 9; the drawn default is 10 because
    /// integer colours lose up to a unit to rounding in the drawer's gradient, which a threshold of 8 on the mean of two rows cannot take); `stripe`
    /// adds a thin dark band at 60% down (inside the faint search's 50 to 62% band, below the HP line, where no text crosses it), from `stripeFrom` to `stripeTo` of
    /// the width (the whole card by default: nothing in the layout is a bar that wide); `second` adds a second, teal bar at that fraction of the height (for a frame
    /// on which two searches would each place a bar); `damaged` draws a grey track with a short
    /// red fill, as a damaged Pokémon's bar looks on the phone.
    public struct BarLook {
        public var colour: (Int, Int, Int)?
        public var fill = 1.0
        public var fainted = false
        public var faintContrast = 10
        public var stripe = false
        public var stripeFrom = 0.02, stripeTo = 0.97
        public var second: Double?
        public var damaged = false
        /// An ordinary card has the appraisal stamp left of the bar (the damaged-bar search compares the card on both sides of a bar, and the stamp is what
        /// defeats it on the corpus); false draws none, for a test that wants that search to see the card.
        public var stamp = true
        /// With `fainted`: a steeper card gradient through the bar's rows and a track drawn 9 under the mean of the rows above and below and 4 under the row below (the
        /// corpus's weakest figures). It pins `faintSide` (4): a threshold of 5 loses it (checked by mutation). It does not pin `faintDarker`: the ordinary fainted frames, drawn 10 under the card, do (9 loses them, checked by mutation).
        public var steep = false
        /// `.noBar` draws no HP line (nothing under the place the predicted bar looks at); true draws it, for a test that wants the card with a line of HP text and no bar.
        public var hpLine = false
        public init(colour: (Int, Int, Int)? = nil, fill: Double = 1, fainted: Bool = false, faintContrast: Int = 10, stripe: Bool = false, stripeFrom: Double = 0.02, stripeTo: Double = 0.97, second: Double? = nil, damaged: Bool = false, stamp: Bool = true, steep: Bool = false, hpLine: Bool = false) {
            self.stripeFrom = stripeFrom; self.stripeTo = stripeTo; self.second = second
            self.colour = colour; self.fill = fill; self.fainted = fainted; self.faintContrast = faintContrast; self.stripe = stripe; self.damaged = damaged; self.stamp = stamp; self.steep = steep; self.hpLine = hpLine
        }
    }

    /// The bar's rows of the drawn frame, top and bottom (for tests that want the numbers: at 2034 high they are 1119 to 1134, and 1176 to 1191 on a Lucky card).
    public static func nineSixteenBarRows(_ v: NineSixteen, height h: Int) -> (y0: Int, y1: Int) {
        let y = (v == .lucky ? 0.578 : 0.55) * Double(h)
        return (Int(y.rounded()), Int((y + 0.0075 * Double(h)).rounded()))
    }

    public static func drawNineSixteen(into img: inout RGBAImage, _ s: Spec, variant: NineSixteen = .plain, fainted: Bool = false, look: BarLook = BarLook()) {
        var look = look
        if fainted { look.fainted = true }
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
            // The card: white at its top edge, then falling through the bar's rows at 0.16 of a unit a row (at 2034 high; `steep`: 0.27), then more slowly to
            // the bottom. The slope matters: a track a few units under the card is darker than the row above it by more than it is under the row below it, which is
            // what the faint search's per-side test sees.
            func lerp(_ a: (Int, Int, Int), _ b: (Int, Int, Int), _ t: CGFloat) -> (Int, Int, Int) {
                (Int(CGFloat(a.0) + CGFloat(b.0 - a.0) * t), Int(CGFloat(a.1) + CGFloat(b.1 - a.1) * t), Int(CGFloat(a.2) + CGFloat(b.2 - a.2) * t))
            }
            func cardColour(_ y: CGFloat) -> (Int, Int, Int) {
                let f = y / H
                if f < 0.50 { return lerp((252, 252, 250), (165, 196, 210), max(0, (f - 0.40) / 0.10)) }
                let low: (Int, Int, Int) = look.steep ? (99, 130, 144) : (126, 157, 171)
                if f < 0.62 { return lerp((165, 196, 210), low, (f - 0.50) / 0.12) }
                return lerp(low, (60, 110, 130), min(1, (f - 0.62) / 0.38))
            }
            for y in Int((0.40 * H).rounded())..<Int(H) { rect(cardColour(CGFloat(y)), 0.02 * W, CGFloat(y), 0.95 * W, 1) }
            let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1), ink = CGColor(red: 0.12, green: 0.30, blue: 0.34, alpha: 1)
            text("CP\(s.cp)", size: 0.035 * H, centreX: 0.46 * W, baseline: 0.10 * H, colour: white)   // the real CP text: top edge 7.0 to 8.4% of the content height, bottom edge 9.5 to 10.5% (`findPredictedHpBar` checks both)
            let barTop = CGFloat(nineSixteenBarRows(variant, height: h).y0)
            text(s.name, size: 0.03 * H, centreX: 0.5 * W, baseline: barTop - (lucky ? 0.036 : 0.016) * H - (lucky ? 0.0285 : 0) * H, colour: ink)
            if lucky || variant == .letteringOnly {
                text("LUCKY POKÉMON", size: 0.0175 * H, centreX: 0.5 * W, baseline: barTop - 0.0165 * H, colour: CGColor(red: 0.2, green: 0.6, blue: 0.5, alpha: 1))
            }
            if look.stripe {
                let y = 0.60 * H, c = cardColour(y + 0.00375 * H)
                rect((c.0 - 15, c.1 - 15, c.2 - 15), look.stripeFrom * W, y, (look.stripeTo - look.stripeFrom) * W, 0.0075 * H)
            }
            if let second = look.second { rect(nineSixteenBar, 0.25 * W, second * H, 0.5 * W, 0.0075 * H) }
            if variant != .letteringOnly && variant != .noBar {
                let track = cardColour(barTop + 0.00375 * H), barW = 0.5 * W
                if look.damaged {
                    rect((205, 216, 219), 0.25 * W, barTop, barW, 0.0075 * H)
                    rect((173, 87, 89), 0.25 * W, barTop, 0.05 * W, 0.0075 * H)
                } else if look.fainted {
                    let d = look.faintContrast
                    rect((track.0 - d, track.1 - d, track.2 - d), 0.25 * W, barTop, barW, 0.0075 * H)
                } else {
                    rect((205, 216, 219), 0.25 * W, barTop, barW, 0.0075 * H)
                    rect(look.colour ?? (lucky ? nineSixteenLuckyBar : nineSixteenBar), 0.25 * W, barTop, barW * CGFloat(look.fill), 0.0075 * H)
                }
            }
            if variant != .noBar || look.hpLine { text("\(look.fainted ? 0 : s.hp) / \(s.hp) HP", size: 0.018 * H, centreX: 0.5 * W, baseline: barTop + 0.0075 * H + 0.026 * H, colour: ink) }   // the real HP line sits about 0.02 of the height under the bar's top
            if !lucky && look.stamp { rect((250, 190, 110), 0, 0.50 * H, 0.23 * W, 0.155 * H) }   // an ordinary card's stamp, left of the bar (measured 0.01 to 0.23 across, 0.50 to 0.655 down)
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
            // `steep`: the track last, written straight into the pixels from the card as drawn (the colour conversion moves a drawn value by a unit, which at these
            // thresholds is the whole margin): under the mean of the rows 18 above and below by 9 (the faint search needs 8) and under the row below by 4 (it needs 4),
            // the corpus's weakest figures. This pins `faintSide` (see `BarLook.steep`). Only the part of the track the stamp and the head leave visible.
            if look.fainted && look.steep && variant != .letteringOnly && variant != .noBar && !look.damaged {
                ctx.flush()
                let mem = raw.baseAddress!.assumingMemoryBound(to: UInt8.self), k = Int((0.009 * H).rounded())
                let x0 = Int((lucky ? 0.30 : 0.25) * W), x1 = Int((lucky ? 0.62 : 0.75) * W)
                for y in Int(barTop)..<Int((barTop + 0.0075 * H).rounded()) {
                    for x in x0..<x1 {
                        for c in 0..<3 {
                            let u = Int(mem[((y - k) * w + x) * 4 + c]), d = Int(mem[((y + k) * w + x) * 4 + c])
                            mem[(y * w + x) * 4 + c] = UInt8(max(0, min((u + d - 18) / 2, d - 4)))
                        }
                    }
                }
            }
        }
    }
}
