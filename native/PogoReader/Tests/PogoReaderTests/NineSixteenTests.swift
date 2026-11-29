import XCTest
import CoreVideo
@testable import PogoReader

/// The 9:16 appraisal layout in a wider frame (a game not built for the foldable's outer screen, left-aligned beside a black strip):
/// the blue gradient tints the HP bar teal, so `findHpBar`'s green test rejects it, and a Lucky card also covers the bar's two ends.
/// Everything here is drawn by `SyntheticScreen.drawNineSixteen`; no real frame is in the repository.
final class NineSixteenTests: XCTestCase {
    private let spec = SyntheticScreen.Spec(name: "Pikachu", cp: 2222, hp: 140, ivs: IVs(atk: 15, def: 12, hp: 14))
    private let wide = (1398, 2034)

    private func frame(_ v: SyntheticScreen.NineSixteen, fainted: Bool = false, size: (Int, Int)? = nil) -> RGBAImage {
        let (w, h) = size ?? wide
        var img = RGBAImage(width: w, height: h)
        SyntheticScreen.drawNineSixteen(into: &img, spec, variant: v, fainted: fainted)
        return img
    }

    func testTheContentRectIsTheGameAreaNotTheBlackStrip() {
        let r = contentRect(frame(.plain))
        XCTAssertEqual(r.x, 0)
        XCTAssertEqual(r.w, 1144, accuracy: 6)
        XCTAssertEqual(r.h, 2034, accuracy: 8)
    }

    func testTheTealBarIsFoundOnAnOrdinaryAndALuckyCardAtItsRows() {
        for v in [SyntheticScreen.NineSixteen.plain, .lucky] {
            let img = frame(v)
            let rect = contentRect(img)
            XCTAssertNil(findHpBar(img, rect), "\(v): the green test rejects this bar, which is the fault")
            let bar = findTealHpBar(img, rect)
            let rows = SyntheticScreen.nineSixteenBarRows(v, height: img.height)
            XCTAssertNotNil(bar, "\(v)")
            XCTAssertEqual(bar?.y0 ?? -99, rows.y0, accuracy: 3, "\(v)")
            XCTAssertEqual(bar?.y1 ?? -99, rows.y1, accuracy: 3, "\(v)")
            // Whole bar 25 to 75% of the game area; a Lucky card shows its middle only (27 to 64%).
            let x0 = v == .lucky ? Int(0.27 * 1144) : Int(0.25 * 1144), x1 = v == .lucky ? Int(0.64 * 1144) : Int(0.75 * 1144)
            XCTAssertEqual(bar?.x0 ?? -99, x0, accuracy: 12, "\(v)")
            XCTAssertEqual(bar?.x1 ?? -99, x1, accuracy: 12, "\(v)")
        }
    }

    /// Regression: the green lettering above the bar is not the bar. With a bar present the bar's rows are chosen; with no bar, nothing is.
    func testTheLetteringAboveTheBarIsNotTakenForIt() {
        let lucky = frame(.lucky)
        let bar = findTealHpBar(lucky, contentRect(lucky))
        let rows = SyntheticScreen.nineSixteenBarRows(.lucky, height: lucky.height)
        XCTAssertTrue(bar.map { $0.y0 >= rows.y0 - 3 } ?? false, "chosen rows \(String(describing: bar)), bar at \(rows)")
        let only = frame(.letteringOnly)
        XCTAssertNil(findTealHpBar(only, contentRect(only)))
        XCTAssertNil(findFaintBar(only, contentRect(only)))
        // The lettering colour alone, as a solid thin band that is NOT long enough, is not a bar either.
        var short = frame(.letteringOnly)
        short.fill(Rect(x: 0.35 * 1144, y: 0.55 * 2034, w: 0.12 * 1144, h: 0.0075 * 2034), (41, 159, 141))
        XCTAssertNil(findTealHpBar(short, contentRect(short)))
    }

    func testTheFaintedTrackIsFoundOnAnOrdinaryAndALuckyCard() {
        for v in [SyntheticScreen.NineSixteen.plain, .lucky] {
            let img = frame(v, fainted: true)
            let rect = contentRect(img)
            XCTAssertNil(findTealHpBar(img, rect), "\(v)")
            let bar = findFaintBar(img, rect)
            let rows = SyntheticScreen.nineSixteenBarRows(v, height: img.height)
            XCTAssertNotNil(bar, "\(v)")
            XCTAssertEqual(bar?.y0 ?? -99, rows.y0, accuracy: 4, "\(v)")
        }
    }

    func testAScreenWithNoBarHasNeitherFallbackBar() {
        for fainted in [false, true] {
            var img = frame(.plain, fainted: fainted)
            img.fill(Rect(x: 0.02 * 1144, y: 0.53 * 2034, w: 0.95 * 1144, h: 0.04 * 2034), (130, 170, 190))   // wipe the bar band flat
            let rect = contentRect(img)
            XCTAssertNil(findTealHpBar(img, rect), "fainted \(fainted)")
            XCTAssertNil(findFaintBar(img, rect), "fainted \(fainted)")
        }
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

    /// First name read is the "LUCKY POKÉMON" line, the second look (one line up) the name with a nickname after it.
    private final class TwoLines: TextReader {
        var names = 0
        func read(_ image: RGBAImage, kind: TextKind) -> TextRead {
            switch kind {
            case .cp: return line("CP1234", 90)
            case .hp: return line("129 / 129 HP", 90)
            case .name: names += 1; return names % 2 == 1 ? line("LUCKY POKÉMON", 95) : line("Pikachu ☆50", 95)
            }
        }
    }

    /// Only the Lucky second look takes a nickname after the name, and only where the bar came from the 9:16 rules.
    func testALuckyNameFollowedByANicknameIsReadOnlyOnTheNineSixteenBar() {
        let lucky = FrameReader(text: TwoLines(), names: names).read(frame(.lucky), frame: "f", time: 0, wantBars: false)
        XCTAssertEqual(lucky.name, "Pikachu", "\(lucky.flags)")
        // A phone-layout Lucky card (green bar) keeps the strict rule.
        let strict = FrameReader(text: TwoLines(), names: names).read(cardScreen(lucky: true, w: 750, h: 1630), frame: "f", time: 0, wantBars: false)
        XCTAssertNil(strict.name)
    }
}
