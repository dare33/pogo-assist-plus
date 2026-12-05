import XCTest
@testable import PogoReader

/// A Mega Pokémon's CP is drawn in pink over its aura. Handed the colour crop, Vision read a plain, legible pink 4382 as 4882, 4082, 1382 and
/// worse on about half the frames of a card that stayed on screen for 9 s (folded phone frames, 1080 wide); handed the same crop as black ink on
/// white it read the card right on all but two frames. These tests draw the cards (blocks of the two colours, as `LayoutBarsTests` does); no
/// real frame is in the repository.
final class PinkCpTests: XCTestCase {
    /// Keeps the crops the CP read was handed.
    private final class Recorder: TextReader {
        var cpCrops = [RGBAImage]()
        func read(_ image: RGBAImage, kind: TextKind) -> TextRead {
            switch kind {
            case .cp: cpCrops.append(image); return line("CP4382", 90)
            case .hp: return line("129 / 129 HP", 90)
            case .name: return line("Zapdos", 92)
            }
        }
    }

    private func card(_ ink: (UInt8, UInt8, UInt8)) -> RGBAImage {
        var img = cardScreen(cp: false)
        for i in 0..<4 { img.fill(Rect(x: 168 + Double(i) * 18, y: 48, w: 8, h: 20), ink) }
        return img
    }

    private func isBlackOrWhite(_ img: RGBAImage) -> Bool {
        var i = 0
        while i < img.bytes.count {
            let r = img.bytes[i], g = img.bytes[i + 1], b = img.bytes[i + 2]
            if (r != 0 && r != 255) || g != r || b != r { return false }
            i += 4
        }
        return true
    }

    private func inkCount(_ img: RGBAImage) -> Int {
        var n = 0, i = 0
        while i < img.bytes.count { if img.bytes[i] == 0 { n += 1 }; i += 4 }
        return n
    }

    func testInkOnWhiteIsBlackWhereTheMaskHoldsAndWhiteElsewhere() {
        var img = RGBAImage(width: 4, height: 1)
        img.fill(Rect(x: 0, y: 0, w: 4, h: 1), (30, 90, 40))
        img.fill(Rect(x: 1, y: 0, w: 1, h: 1), (230, 100, 140))
        let out = inkOnWhite(img, mask: cpMasks[1].mask)
        XCTAssertEqual(Array(out.bytes), [255, 255, 255, 255, 0, 0, 0, 255, 255, 255, 255, 255, 255, 255, 255, 255])
    }

    func testAPinkCpIsHandedToTheReadAsBlackInkOnWhite() {
        let recorder = Recorder()
        let (a, crops) = FrameReader(text: recorder, names: names).analyse(card((230, 100, 140)))
        XCTAssertTrue(a.needsText)
        let crop = try! XCTUnwrap(crops?.cp)
        XCTAssertTrue(isBlackOrWhite(crop), "the pink crop is two-tone")
        // four 8 x 20 blocks of ink: what the pixel half found the figure by, and nothing else
        XCTAssertEqual(inkCount(crop), 4 * 8 * 20)
        let reading = FrameReader(text: recorder, names: names).complete(a, crops)
        XCTAssertEqual(reading.cp, 4382)
        XCTAssertEqual(recorder.cpCrops.count, 1)
        XCTAssertTrue(isBlackOrWhite(recorder.cpCrops[0]), "the read gets the ink crop")
    }

    func testAWhiteCpKeepsItsColourCrop() {
        let (a, crops) = FrameReader(text: Recorder(), names: names).analyse(card((255, 255, 255)))
        XCTAssertTrue(a.needsText)
        let crop = try! XCTUnwrap(crops?.cp)
        XCTAssertFalse(isBlackOrWhite(crop), "the card's own colours are still in the crop")
        XCTAssertEqual(crop.pixel(0, 0).r, 60, "the dark header behind the figure")
    }

    func testACpOnlyFrameWithAPinkCpIsInkToo() {
        var img = card((230, 100, 140))
        img.fill(Rect(x: 0, y: 0.45 * 800, w: 400, h: 8), (250, 250, 245))   // no HP bar: the CP-only path
        let (a, crops) = FrameReader(text: Recorder(), names: names).analyse(img)
        XCTAssertTrue(a.cpOnly)
        XCTAssertTrue(isBlackOrWhite(try! XCTUnwrap(crops?.cp)))
    }
}
