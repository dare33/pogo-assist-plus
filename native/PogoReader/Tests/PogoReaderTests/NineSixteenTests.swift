import XCTest
import CoreVideo
@testable import PogoReader

/// The 9:16 appraisal layout in a wider frame (a game not built for the foldable's outer screen, left-aligned beside a black strip):
/// the blue gradient tints the HP bar teal, so `findHpBar`'s green test rejects it, and a Lucky card also covers the bar's two ends.
/// Everything here is drawn by `SyntheticScreen.drawNineSixteen`; no real frame is in the repository. The drawn cases sit at the worst values
/// measured on the corpus (see the drawer's comments and `Layout.swift`), not at comfortable ones, and the expected rows are literal numbers.
final class NineSixteenTests: XCTestCase {
    private let spec = SyntheticScreen.Spec(name: "Pikachu", cp: 2222, hp: 140, ivs: IVs(atk: 15, def: 12, hp: 14))
    private let wide = (1398, 2034)
    /// The bar's rows at 2034 high: 55% down, 0.75% tall; a Lucky card 57.8% down. Literal, not taken from the drawer.
    private let plainRows = (y0: 1119, y1: 1134), luckyRows = (y0: 1176, y1: 1191)

    private func frame(_ v: SyntheticScreen.NineSixteen, fainted: Bool = false, look: SyntheticScreen.BarLook = .init(), size: (Int, Int)? = nil) -> RGBAImage {
        let (w, h) = size ?? wide
        var img = RGBAImage(width: w, height: h)
        SyntheticScreen.drawNineSixteen(into: &img, spec, variant: v, fainted: fainted, look: look)
        return img
    }

    /// The pixel half on the device path (420 video range, scaled to 750 wide): what the reader sees.
    private func analysis(_ img: RGBAImage) throws -> FrameAnalysis {
        FrameProcessor(textReader: NullTextReader(), names: names, targetWidth: 750).analyse(try Pixel420Maker(fullRange: false).make(from: img), time: 0).0
    }

    func testTheContentRectIsTheGameAreaNotTheBlackStrip() {
        let r = contentRect(frame(.plain))
        XCTAssertEqual(r.x, 0)
        XCTAssertEqual(r.w, 1144, accuracy: 6)
        XCTAssertEqual(r.h, 2034, accuracy: 8)
        XCTAssertTrue(nineSixteenAspect.contains(Double(r.w) / Double(r.h)))
        XCTAssertFalse(nineSixteenAspect.contains(1320.0 / 2868), "a phone")
        XCTAssertFalse(nineSixteenAspect.contains(1488.0 / 2266), "an iPad")
    }

    func testTheTealBarIsFoundOnAnOrdinaryAndALuckyCardAtItsRows() {
        for (v, rows, x0, x1) in [(SyntheticScreen.NineSixteen.plain, plainRows, 286, 858), (.lucky, luckyRows, 309, 732)] {
            let img = frame(v)
            let rect = contentRect(img)
            XCTAssertNil(findHpBar(img, rect), "\(v): the green test rejects the measured bar colour, which is the fault")
            let bar = findTealHpBar(img, rect)
            XCTAssertNotNil(bar, "\(v)")
            XCTAssertEqual(bar?.y0 ?? -99, rows.y0, accuracy: 3, "\(v)")
            XCTAssertEqual(bar?.y1 ?? -99, rows.y1, accuracy: 3, "\(v)")
            // Whole bar 25 to 75% of the game area; a Lucky card shows its middle only (27 to 64%).
            XCTAssertEqual(bar?.x0 ?? -99, x0, accuracy: 12, "\(v)")
            XCTAssertEqual(bar?.x1 ?? -99, x1, accuracy: 12, "\(v)")
        }
    }

    /// A bar well inside the search's limits but far from the interior's colour: green minus red 46, blue 5 over green (the interior measured at least 98 and at most 3). Also
    /// through the device path. The limits themselves are exact in `testTheTealLimitsAreExact`.
    func testTheWeakestMeasuredTealIsStillFound() throws {
        for v in [SyntheticScreen.NineSixteen.plain, .lucky] {
            let img = frame(v, look: .init(colour: SyntheticScreen.nineSixteenWorstBar))
            XCTAssertNotNil(findTealHpBar(img, contentRect(img)), "\(v) full size")
            let a = try analysis(img)
            XCTAssertEqual(a.nineSixteenBar, true, "\(v) through 420 at 750 wide: \(a.flags)")
            // and a bar well past each limit is not (the exact limits are in `testTheTealLimitsAreExact`)
            let tooBlue = frame(v, look: .init(colour: (98, 144, 156)))
            XCTAssertNil(findTealHpBar(tooBlue, contentRect(tooBlue)), "\(v): blue 12 over green")
            let tooRed = frame(v, look: .init(colour: (110, 144, 140)))
            XCTAssertNil(findTealHpBar(tooRed, contentRect(tooRed)), "\(v): green only 34 over red")
        }
    }

    /// A healthy bar that is not full: a teal fill of 50% and more is found (the run is at least 20% of the width, and its centre
    /// moves left as the fill shrinks).
    func testAPartlyFilledTealBarIsFound() throws {
        for fill in [0.5, 0.6, 1.0] {
            let img = frame(.plain, look: .init(fill: fill))
            let bar = findTealHpBar(img, contentRect(img))
            XCTAssertNotNil(bar, "fill \(fill)")
            XCTAssertEqual(bar?.x1 ?? -99, Int((0.25 + 0.5 * fill) * 1144), accuracy: 14, "fill \(fill)")
            XCTAssertEqual(try analysis(img).nineSixteenBar, true, "fill \(fill) through the device path")
        }
        let img = frame(.plain, look: .init(fill: 0.3))
        XCTAssertNil(findTealHpBar(img, contentRect(img)), "a run under 20% of the width is not a bar")
    }

    /// Regression: the green lettering above the bar is not the bar. With a bar present the bar's rows are chosen; with no bar, nothing is.
    func testTheLetteringAboveTheBarIsNotTakenForIt() {
        let lucky = frame(.lucky)
        let bar = findTealHpBar(lucky, contentRect(lucky))
        XCTAssertTrue(bar.map { $0.y0 >= luckyRows.y0 - 3 } ?? false, "chosen rows \(String(describing: bar)), bar at \(luckyRows)")
        let only = frame(.letteringOnly)
        XCTAssertNil(findTealHpBar(only, contentRect(only)))
        XCTAssertNil(findFaintBar(only, contentRect(only)))
        // The bar colour alone, as a solid thin band that is NOT long enough, is not a bar either.
        var short = frame(.letteringOnly)
        short.fill(Rect(x: 0.35 * 1144, y: 0.55 * 2034, w: 0.12 * 1144, h: 0.0075 * 2034), (54, 164, 148))
        XCTAssertNil(findTealHpBar(short, contentRect(short)))
    }

    /// The fainted track at the weakest contrast measured (9 under the card on every channel on the corpus, drawn as 10 for the drawer's rounding; 4 per side after the gradient), full size and through
    /// the device path; and a track weaker than the threshold is not found.
    func testTheFaintedTrackIsFoundAtTheMeasuredWorstContrast() throws {
        for (v, rows) in [(SyntheticScreen.NineSixteen.plain, plainRows), (.lucky, luckyRows)] {
            let img = frame(v, fainted: true)
            let rect = contentRect(img)
            XCTAssertNil(findTealHpBar(img, rect), "\(v)")
            let bar = findFaintBar(img, rect)
            XCTAssertNotNil(bar, "\(v)")
            XCTAssertEqual(bar?.y0 ?? -99, rows.y0, accuracy: 4, "\(v)")
            XCTAssertEqual(try analysis(img).nineSixteenBar, true, "\(v) through 420 at 750 wide")
            let weak = frame(v, look: .init(fainted: true, faintContrast: 5))
            XCTAssertNil(findFaintBar(weak, contentRect(weak)), "\(v): a track 5 under the card is below the threshold")
        }
    }

    /// The per-side margin: a track drawn 9 under the mean of the rows above and below and 4 under the row below (the corpus's weakest figures) on a steeper card. It pins
    /// `faintSide`: a threshold of 5 loses it (faintSide 5 lost every real fainted frame). It does not pin `faintDarker`; the default fainted frames above do (9 loses them).
    func testTheFaintedTrackIsFoundWhenItIsOnlyJustUnderTheRowBelow() {
        for v in [SyntheticScreen.NineSixteen.plain, .lucky] {
            let img = frame(v, look: .init(fainted: true, steep: true))
            XCTAssertNotNil(findFaintBar(img, contentRect(img)), "\(v)")
        }
    }

    /// A card with no bar at all, on the realistic gradient background: neither search places anything, with or without a faint stripe across the card.
    func testAScreenWithNoBarHasNeitherFallbackBar() throws {
        for stripe in [false, true] {
            let img = frame(.noBar, look: .init(stripe: stripe))
            let rect = contentRect(img)
            XCTAssertNil(findTealHpBar(img, rect), "stripe \(stripe)")
            XCTAssertNil(findFaintBar(img, rect), "stripe \(stripe)")
            let a = try analysis(img)
            XCTAssertNil(a.nineSixteenBar, "stripe \(stripe)")
            XCTAssertEqual(a.flags, ["no-hp-bar"], "stripe \(stripe)")
        }
    }

    /// A real fainted track is still found when a clean stripe lies below it (the stripe is at 60% down, where no text crosses it).
    func testAFullWidthStripeDoesNotHideARealFaintedTrack() {
        let img = frame(.plain, look: .init(fainted: true, stripe: true))
        let bar = findFaintBar(img, contentRect(img))
        XCTAssertNotNil(bar, "the real track")
        XCTAssertEqual(bar?.y0 ?? -99, plainRows.y0, accuracy: 4, "not the stripe at 60%")
    }

    /// A clean stripe (nothing crosses it) is found as a run when it is a bar's width, so the next two tests are about the guards and not about the drawing.
    func testACleanStripeOfABarsWidthIsFoundAsAFaintBar() {
        let img = frame(.noBar, look: .init(stripe: true, stripeFrom: 0.20, stripeTo: 0.75))
        let bar = findFaintBar(img, contentRect(img))
        XCTAssertNotNil(bar)
        XCTAssertEqual(bar?.y0 ?? -99, 1220, accuracy: 4)
    }

    /// Guard: the run must END inside the span. A stripe that starts where a bar would (32%) and goes across the card to its far edge is 58% of the width and centred
    /// at 61%, so every other test of the shape passes it; only the end of the run reaching the edge of the span rejects it. (The start half of the guard is covered
    /// by `barLeftRange`: a run that reaches the span's left edge starts at 10%, outside 16 to 36%, so it cannot be pinned separately.)
    func testAStripeThatReachesTheEdgeOfTheSpanIsNotAFaintBar() {
        for from in [0.32, 0.02] {
            let img = frame(.noBar, look: .init(stripe: true, stripeFrom: from, stripeTo: 0.97))
            XCTAssertNil(findFaintBar(img, contentRect(img)), "stripe from \(from)")
        }
    }

    /// Guard: the width is at most 60%. A clean run from 20% to 85% (65% wide, ending inside the span, centred, starting in range) is rejected only by that.
    func testARunWiderThanSixtyPercentIsNotAFaintBar() {
        let img = frame(.noBar, look: .init(stripe: true, stripeFrom: 0.20, stripeTo: 0.85))
        XCTAssertNil(findFaintBar(img, contentRect(img)))
    }

    /// The gate: a phone-shaped frame (0.46) carrying the same teal bar gets no 9:16 search, whatever the colour says.
    func testAPhoneShapedFrameIsNeverGivenTheNineSixteenSearches() throws {
        let img = frame(.plain, size: (1320, 2868))
        let rect = contentRect(img)
        XCTAssertEqual(Double(rect.w) / Double(rect.h), 0.46, accuracy: 0.01)
        XCTAssertNotNil(findTealHpBar(img, rect), "the search alone would find it, so only the gate stops it")
        let (a, _) = FrameReader(text: FakeText(), names: names).analyse(img)
        XCTAssertNil(a.nineSixteenBar)
        XCTAssertTrue(a.flags.contains("no-hp-bar"), "\(a.flags)")
        let r = FrameReader(text: FakeText(), names: names).read(img, frame: "f", time: 0)
        XCTAssertNil(r.name)
    }

    /// The order: on one 9:16 frame BOTH the damaged-bar search (a grey track with a short red fill at 55%) and the teal search (a teal bar at 60%) would place a bar,
    /// at different rows, and the damaged one is used, so the frame is not counted as a 9:16-searched one. Moving the 9:16 searches ahead of the damaged-bar search
    /// makes this fail.
    func testTheDamagedBarSearchComesBeforeTheNineSixteenSearches() throws {
        let img = frame(.plain, look: .init(second: 0.60, damaged: true, stamp: false))
        let rect = contentRect(img)
        XCTAssertNil(findHpBar(img, rect))
        let damaged = try XCTUnwrap(findDamagedHpBar(img, rect))
        let teal = try XCTUnwrap(findTealHpBar(img, rect))
        XCTAssertEqual(damaged.y0, plainRows.y0, accuracy: 4)
        XCTAssertEqual(teal.y0, 1220, accuracy: 4)
        let (a, _) = FrameReader(text: FakeText(), names: names).analyse(img)
        XCTAssertEqual(a.damagedBar, true)
        XCTAssertNil(a.nineSixteenBar, "the damaged search found it first")
        XCTAssertLessThan(a.hpRect?.y ?? 9999, 1200, "the HP text is read under the damaged bar, not the teal one")
    }

    /// Where the teal search's comparisons are exact: blue at most 10 over green, green more than 40 over red. The bar is written straight into the pixels so that
    /// no colour conversion moves a value.
    func testTheTealLimitsAreExact() {
        func found(_ c: (UInt8, UInt8, UInt8)) -> Bool {
            var img = frame(.noBar)
            img.fill(Rect(x: 0.25 * 1144, y: Double(plainRows.y0), w: 0.5 * 1144, h: 15), c)
            return findTealHpBar(img, contentRect(img)) != nil
        }
        XCTAssertTrue(found((98, 144, 154)), "blue 10 over green")
        XCTAssertFalse(found((98, 144, 155)), "blue 11 over green")
        XCTAssertTrue(found((103, 144, 140)), "green 41 over red")
        XCTAssertFalse(found((104, 144, 140)), "green 40 over red")
    }

    private func check(_ r: FrameReading, _ label: String, hp: HP, name: String? = nil) {
        XCTAssertEqual(r.cp, spec.cp, "\(label): \(r.cpText)")
        XCTAssertEqual(r.name, name ?? spec.name, "\(label): \(r.nameText) \(r.flags)")
        XCTAssertEqual(r.hp, hp, "\(label): \(r.hpText)")
        XCTAssertEqual(r.ivs, spec.ivs, "\(label)")
        XCTAssertEqual(r.flags, [], "\(label)")
    }

    /// Both paths read the card: RGBA and the device's pixel buffers (BGRA, 420 video and full range), whole frame and scaled to 750.
    func testEveryPathReadsTheCardsAtTheWideSize() throws {
        for (v, fainted) in [(SyntheticScreen.NineSixteen.plain, false), (.lucky, false), (.plain, true), (.lucky, true)] {
            let img = frame(v, fainted: fainted)
            let hp = HP(current: fainted ? 0 : spec.hp, max: spec.hp)
            for width in [Int?.some(750), nil] {
                let label = "\(v) fainted \(fainted) width \(String(describing: width))"
                check(FrameProcessor(textReader: VisionTextReader(), names: names, targetWidth: width).process(img, time: 0, frame: "rgba"), "RGBA \(label)", hp: hp)
                var buffers: [(String, CVPixelBuffer)] = [("BGRA", try PixelBuffers.bgra(from: img))]
                buffers.append(("420v", try Pixel420Maker(fullRange: false).make(from: img)))
                buffers.append(("420f", try Pixel420Maker(fullRange: true).make(from: img)))
                for (format, pb) in buffers {
                    check(FrameProcessor(textReader: VisionTextReader(), names: names, targetWidth: width).process(pb, time: 0, frame: format), "\(format) \(label)", hp: hp)
                }
            }
        }
    }

    // MARK: the predicted bar (a fainted card whose track cannot be seen)

    /// A track drawn in the card's own colour (`faintContrast: 0`) is what the broadcast's noise does to the real one: no search that looks at pixels can see it. The bar is placed where
    /// the layout puts it, an ordinary card's at 55% down and a Lucky card's, with its extra line, at 57.8%, whichever the HP text under it shows.
    func testAnInvisibleTrackIsPlacedWhereTheLayoutPutsIt() throws {
        for (v, rows) in [(SyntheticScreen.NineSixteen.plain, plainRows), (.lucky, luckyRows)] {
            let img = frame(v, look: .init(fainted: true, faintContrast: 0))
            let rect = contentRect(img)
            XCTAssertNil(findTealHpBar(img, rect), "\(v)")
            XCTAssertNil(findFaintBar(img, rect), "\(v)")
            let bar = try XCTUnwrap(findPredictedHpBar(img, rect, cp: try XCTUnwrap(findCpText(img, rect))), "\(v)")
            XCTAssertEqual(bar.y0, rows.y0, accuracy: 6, "\(v)")
            XCTAssertEqual(Double(bar.x0 - rect.x) / Double(rect.w), 0.25, accuracy: 0.01, "\(v)")
            XCTAssertEqual(Double(bar.x1 - rect.x) / Double(rect.w), 0.75, accuracy: 0.01, "\(v)")
            let a = try analysis(img)
            XCTAssertEqual(a.nineSixteenBar, true, "\(v) through 420 at 750 wide")
            XCTAssertEqual(a.damagedBar, true, "\(v): trusted only when the HP text parses")
            XCTAssertEqual(a.needsText, true, "\(v)")
        }
    }

    /// The same card read all the way through, on both paths and at both sizes: name, "0 / 140 HP", bars. The Lucky card needs the name's second look, which the shifted position gives it.
    func testAFaintedCardWithAnInvisibleTrackIsRead() throws {
        for v in [SyntheticScreen.NineSixteen.plain, .lucky] {
            let img = frame(v, look: .init(fainted: true, faintContrast: 0))
            let hp = HP(current: 0, max: spec.hp)
            for width in [Int?.some(750), 1080, nil] {
                let label = "\(v) width \(String(describing: width))"
                check(FrameProcessor(textReader: VisionTextReader(), names: names, targetWidth: width).process(img, time: 0, frame: "rgba"), "RGBA \(label)", hp: hp)
                let pb = try Pixel420Maker(fullRange: false).make(from: img)
                check(FrameProcessor(textReader: VisionTextReader(), names: names, targetWidth: width).process(pb, time: 0, frame: "420v"), "420v \(label)", hp: hp)
            }
        }
    }

    /// Both places hold text-less card, or both hold text: no place is chosen. A card with no bar and no HP line has no predicted bar, and a phone-shaped frame never reaches the search.
    func testThePredictedBarNeedsTheHpTextUnderIt() throws {
        let bare = frame(.noBar)
        XCTAssertNil(findPredictedHpBar(bare, contentRect(bare), cp: try XCTUnwrap(findCpText(bare, contentRect(bare)))))
        let phone = frame(.plain, look: .init(fainted: true, faintContrast: 0), size: (1320, 2868))
        XCTAssertEqual(Double(contentRect(phone).w) / Double(contentRect(phone).h), 0.46, accuracy: 0.01)
        let a = try analysis(phone)
        XCTAssertNil(a.nineSixteenBar)
        XCTAssertTrue(a.flags.contains("no-hp-bar"), "\(a.flags)")
    }

    /// The guards that keep a screen that is not a card out: the CP text must sit where it does on a card, and the HP line must be one line of text, not a page of it.
    func testThePredictedBarIsNotPlacedOnAPageOfTextOrAMovedCpLine() throws {
        let img = frame(.plain, look: .init(fainted: true, faintContrast: 0))
        let rect = contentRect(img)
        let cp = try XCTUnwrap(findCpText(img, rect))
        XCTAssertNotNil(findPredictedHpBar(img, rect, cp: cp))
        for (top, bottom) in [(0.04, 0.075), (0.07, 0.088), (0.10, 0.125)] {
            var moved = cp
            moved.y0 = rect.y + Int(top * Double(rect.h)); moved.y1 = rect.y + Int(bottom * Double(rect.h))
            XCTAssertNil(findPredictedHpBar(img, rect, cp: moved), "CP text from \(top) to \(bottom) of the height")
        }
        // stripes of 3 px across the middle of the card under the ordinary bar: 40-odd edges a row, a page of text
        var page = img
        let ya = rect.y + Int(0.5593 * Double(rect.h)), yb = rect.y + Int(0.5803 * Double(rect.h))
        for y in ya..<yb { for x in (rect.x + Int(0.36 * Double(rect.w)))..<(rect.x + Int(0.64 * Double(rect.w))) {
            let v: UInt8 = (x / 3) % 2 == 0 ? 0 : 255
            let i = (y * page.width + x) * 4
            page.bytes[i] = v; page.bytes[i + 1] = v; page.bytes[i + 2] = v
        } }
        XCTAssertGreaterThan(inkDensity(page, rect, y0: 0.5593, y1: 0.5803), 24)
        XCTAssertNil(findPredictedHpBar(page, rect, cp: cp))
    }

    /// A barless card that DOES have an HP line: the teal and faint searches place nothing on it (they look at pixels, and there is no bar), whatever the text under it; only the predicted bar,
    /// which looks at where the line is, does. Pins the two searches that the `.noBar` drawer's missing HP line no longer exercises.
    func testABarlessCardWithAnHpLineGetsNoBarFromTheTealOrFaintSearch() throws {
        for stripe in [false, true] {
            let img = frame(.noBar, look: .init(stripe: stripe, hpLine: true))
            let rect = contentRect(img)
            XCTAssertNil(findTealHpBar(img, rect), "stripe \(stripe)")
            XCTAssertNil(findFaintBar(img, rect), "stripe \(stripe)")
            XCTAssertNotNil(findPredictedHpBar(img, rect, cp: try XCTUnwrap(findCpText(img, rect))), "the HP line is what the predicted bar goes by")
        }
    }

    /// A bar that is found is never replaced by the predicted one: the teal and the faint searches come first.
    func testAFoundBarIsNotReplacedByThePredictedOne() throws {
        let teal = frame(.lucky)
        let tealBar = try XCTUnwrap(findTealHpBar(teal, contentRect(teal)))
        var analysed = try analysis(teal)
        XCTAssertEqual(analysed.nineSixteenBar, true)
        // (the analysis is of the frame scaled to 750 wide)
        XCTAssertEqual((analysed.hpRect?.y ?? 0) * Double(wide.0) / 750, Double(tealBar.y1) + 0.004 * Double(contentRect(teal).h), accuracy: 12)
        analysed = try analysis(frame(.plain, fainted: true))
        XCTAssertEqual(analysed.nineSixteenBar, true)
    }

    // MARK: the Lucky name rule

    /// First name read is the "LUCKY POKÉMON" line, the second look (one line up) the name with whatever follows it.
    private final class TwoLines: TextReader {
        var names = 0
        let second: String
        init(_ second: String) { self.second = second }
        func read(_ image: RGBAImage, kind: TextKind) -> TextRead {
            switch kind {
            case .cp: return line("CP1234", 90)
            case .hp: return line("129 / 129 HP", 90)
            case .name: names += 1; return names % 2 == 1 ? line("LUCKY POKÉMON", 95) : line(second, 95)
            }
        }
    }

    private func luckyName(_ second: String, on img: RGBAImage) -> String? {
        FrameReader(text: TwoLines(second), names: names).read(img, frame: "f", time: 0, wantBars: false).name
    }

    /// Only the Lucky second look takes a nickname after the name, and only where the bar came from the 9:16 rules.
    func testALuckyNameFollowedByANicknameIsReadOnlyOnTheNineSixteenBar() {
        XCTAssertEqual(luckyName("Pikachu ☆50", on: frame(.lucky)), "Pikachu")
        XCTAssertEqual(luckyName("Pikachu *50 /", on: frame(.lucky)), "Pikachu")
        // A phone-layout Lucky card (green bar) keeps the strict rule.
        XCTAssertNil(luckyName("Pikachu ☆50", on: cardScreen(lucky: true, w: 750, h: 1630)))
    }

    /// The narrow rule, on the matcher's own output: the species at the START, an exact match, and nothing after it that is a species or a form word.
    func testTheNicknameRuleAcceptsOnlyASpeciesAtTheStartFollowedByNonNames() throws {
        func accepts(_ text: String) -> Bool {
            guard let m = matchName(text, names) else { return false }
            return m.distance == 0 && !m.whole && nicknameFollowsName(text, m, names)
        }
        XCTAssertTrue(accepts("Pikachu ☆50"))
        XCTAssertTrue(accepts("Pikachu *50 /"))
        XCTAssertTrue(accepts("Pikachu Kevin"))
        XCTAssertFalse(accepts("Pikachu Raichu"), "a species after the species")
        XCTAssertFalse(accepts("Raichu Pikachu"), "a species after the species, the other way round")
        XCTAssertFalse(accepts("Kevin Pikachu"), "the species is not at the start")
        XCTAssertFalse(accepts("Pikachu Alolan"), "a form word after it")
        XCTAssertFalse(accepts("Pikachu 50 Mega"), "a form word among what follows")
        XCTAssertFalse(accepts("Alolxx Raichu"), "a misread regional prefix drops the form")
        XCTAssertFalse(accepts("Alolon Raichu"), "a misread regional prefix")
        // A regional form written in full is matched whole by the normal path and never needs this rule.
        let full = try XCTUnwrap(matchName("Alolan Raichu", names))
        XCTAssertTrue(full.whole)
        XCTAssertEqual(full.candidate.display, "Alolan Raichu")
        // And through the reader: the rejected shapes stay "name not read" on a 9:16 Lucky card.
        for rejected in ["Pikachu Raichu", "Raichu Pikachu", "Kevin Pikachu", "Alolxx Raichu"] {
            XCTAssertNil(luckyName(rejected, on: frame(.lucky)), rejected)
        }
    }
}
