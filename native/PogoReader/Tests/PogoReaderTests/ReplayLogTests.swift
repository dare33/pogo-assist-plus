import XCTest
import CoreVideo
@testable import PogoReader

final class ReplayLogTests: XCTestCase {
    private func tempURL() -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("replay-\(UUID().uuidString).jsonl")
        addTeardownBlock { try? FileManager.default.removeItem(at: u) }
        return u
    }

    private func reading(_ t: Double, cp: Int?, name: String? = "Moltres", hp: Int? = 140) -> FrameReading {
        var r = FrameReading(frame: nil, time: t)
        r.cp = cp; r.cpText = cp.map { "CP\($0)" } ?? ""; r.name = name; r.nameText = name ?? ""; r.nameWeak = name == nil ? nil : false
        r.speciesIds = name.map { n in names.first { $0.display == n }?.speciesIds ?? [] }
        r.hp = hp.map { HP(current: $0, max: $0) }; r.hpText = hp.map { "\($0) / \($0) HP" } ?? ""
        r.ivs = IVs(atk: 15, def: 12, hp: 12); r.ivConfidence = 0.95; r.flags = cp == nil ? ["no-cp-text"] : []
        return r
    }

    func testEveryLineKindRoundTrips() throws {
        var r = reading(1.4, cp: 2409)
        r.nameAttached = true
        let lines: [ReplayLine] = [.reading(ReplayReading(r, time: 1.4, ms: 83.5)), .tick(2.2), .drop(2.4), .reading(ReplayReading(reading(3.0, cp: nil, name: nil, hp: nil), time: 3.0, ms: 4))]
        for line in lines {
            let data = ReplayLog.encode(line)
            XCTAssertFalse(data.contains(UInt8(ascii: "\n")), "one line")
            XCTAssertEqual(ReplayLog.decode(data), line)
        }
        // The reading comes back as the grouper was given it.
        if case .reading(let rr) = ReplayLog.decode(ReplayLog.encode(lines[0]))! {
            XCTAssertEqual(rr.frameReading.cp, 2409); XCTAssertEqual(rr.frameReading.cpReads, [2409]); XCTAssertEqual(rr.frameReading.time, 1.4)
            XCTAssertEqual(rr.frameReading.speciesIds, r.speciesIds); XCTAssertEqual(rr.frameReading.hp, r.hp); XCTAssertEqual(rr.frameReading.nameAttached, true)
        } else { XCTFail("not a reading") }
        XCTAssertNil(ReplayLog.decode(Data("not json".utf8)))
    }

    /// A hand-made log: two identical Pokémon whose swipe left no readings at all, only a tick, then a dropped frame.
    func testAHandMadeLogReplaysThroughTheGrouperInFileOrder() throws {
        let url = tempURL()
        let w = try XCTUnwrap(ReplayWriter(url: url))
        for k in 0..<4 { w.append(.reading(ReplayReading(reading(Double(k) * 0.2, cp: 2409), time: Double(k) * 0.2, ms: 80))) }
        w.append(.drop(0.8)); w.append(.drop(1.0))
        w.append(.tick(1.2))
        for k in 0..<4 { w.append(.reading(ReplayReading(reading(1.6 + Double(k) * 0.2, cp: 2409), time: 1.6 + Double(k) * 0.2, ms: 80))) }
        w.close()
        let lines = ReplayLog.lines(in: url)
        XCTAssertEqual(lines.count, 11)
        let res = ReplayLog.replay(lines, species: table)
        XCTAssertEqual(res.readings, 8); XCTAssertEqual(res.ticks, 1); XCTAssertEqual(res.drops, 2)
        XCTAssertEqual(res.rows.count, 2, "the tick splits the two identical Pokémon: \(res.rows.map { $0.flags })")
        XCTAssertEqual(res.rows.map(\.cp), [2409, 2409])
        // Without the tick line they merge: the replay really feeds the ticks.
        let noTick = ReplayLog.replay(lines.filter { if case .tick = $0 { return false }; return true }, species: table)
        XCTAssertEqual(noTick.rows.count, 1)
    }

    /// A log typed by hand as the extension writes it: readings and a tick in file order, a drop line for the record.
    func testALiteralLogFileReplaysAsTheExtensionWouldHave() throws {
        let line = { (t: Double) in "{\"k\":\"r\",\"t\":\(t),\"cp\":2409,\"cpText\":\"CP2409\",\"name\":\"Moltres\",\"nameText\":\"Moltres\",\"nameWeak\":false,\"hp\":{\"current\":131,\"max\":131},\"hpText\":\"131 / 131 HP\",\"ivs\":{\"atk\":15,\"def\":13,\"hp\":13},\"ivConfidence\":0.95,\"flags\":[],\"ms\":80}" }
        let text = [line(0), line(0.2), "{\"k\":\"d\",\"t\":0.4}", "{\"k\":\"t\",\"t\":0.8}", line(1.4), "garbage"].joined(separator: "\n") + "\n"
        let url = tempURL()
        try text.write(to: url, atomically: true, encoding: .utf8)
        let res = ReplayLog.replay(ReplayLog.lines(in: url), species: table)
        XCTAssertEqual([res.readings, res.ticks, res.drops], [3, 1, 1])
        XCTAssertEqual(res.rows.map(\.frames), [2, 1])      // the tick separates the two identical Pokémon; the garbage line is skipped
    }

    func testTheWriterStopsAtItsCapAndSaysSo() throws {
        let url = tempURL()
        let w = try XCTUnwrap(ReplayWriter(url: url, maxBytes: 400))
        var outcomes = [ReplayWriter.Outcome]()
        for k in 0..<10 { outcomes.append(w.append(.reading(ReplayReading(reading(Double(k), cp: 2409), time: Double(k), ms: 1)))) }
        XCTAssertTrue(w.truncated)
        XCTAssertFalse(w.failed)
        XCTAssertEqual(outcomes.filter { $0 == .truncatedNow }.count, 1, "reported once")
        XCTAssertEqual(outcomes.last, .disabled)
        XCTAssertLessThanOrEqual(w.bytes, 400)
        XCTAssertEqual(ReplayLog.lines(in: url).count, w.lineCount)
        // A half-written last line is skipped, not an error.
        try (try Data(contentsOf: url) + Data("{\"k\":\"t\",\"t\"".utf8)).write(to: url)
        XCTAssertEqual(ReplayLog.lines(in: url).count, w.lineCount)
    }

    func testAFullLogStillTakesTheEndMarker() throws {
        let url = tempURL()
        let w = try XCTUnwrap(ReplayWriter(url: url, maxBytes: 400))
        for k in 0..<10 { w.append(.reading(ReplayReading(reading(Double(k), cp: 2409), time: Double(k), ms: 1))) }
        XCTAssertTrue(w.truncated)
        XCTAssertEqual(w.append(.end(at: 12.5, last: 9)), .written, "the marker has room past the cap")
        XCTAssertEqual(ReplayLog.lines(in: url).last, .end(at: 12.5, last: 9))
        XCTAssertEqual(w.append(.tick(14)), .disabled, "ordinary lines stay refused")
    }

    func testAWriteErrorDisablesTheLogOnceAndNeverThrows() throws {
        struct Boom: Error {}
        var writes = 0
        let w = ReplayWriter(sink: { _ in writes += 1; if writes == 3 { throw Boom() } })
        var outcomes = [ReplayWriter.Outcome]()
        for k in 0..<6 { outcomes.append(w.append(.tick(Double(k)))) }
        XCTAssertEqual(outcomes, [.written, .written, .failedNow, .disabled, .disabled, .disabled])
        XCTAssertTrue(w.failed)
        XCTAssertEqual(writes, 3, "no write after the failure")
        XCTAssertNil(ReplayWriter(url: URL(fileURLWithPath: "/nonexistent-dir-\(UUID().uuidString)/replay.jsonl")), "an unopenable file gives no writer")
        let url = tempURL()
        let closed = try XCTUnwrap(ReplayWriter(url: url))
        closed.close()
        XCTAssertEqual(closed.append(.tick(1)), .disabled)
    }

    // MARK: - the frame-geometry note (kind "g")

    private let geometry = FrameGeometry(sourceWidth: 1398, sourceHeight: 2034, contentX: 0, contentY: 0, contentW: 1144, contentH: 2034)

    func testTheGeometryNoteRoundTripsAndIsNotAReplayLine() throws {
        let note = FrameGeometryNote(t: 1.25, geometry: geometry)
        let data = ReplayLog.encode(note)
        XCTAssertEqual(try JSONDecoder().decode(FrameGeometryNote.self, from: data), note)
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("\"k\":\"g\"") && text.contains("\"w\":1398") && text.contains("\"cw\":1144"), text)
        // A build without the note (decode has no case for it) skips it, as it skips the CP-covered note.
        XCTAssertNil(ReplayLog.decode(data))
    }

    func testALogWithGeometryNotesReplaysLikeOneWithout() throws {
        let plain = tempURL(), noted = tempURL()
        for url in [plain, noted] {
            let w = try XCTUnwrap(ReplayWriter(url: url))
            if url == noted { XCTAssertEqual(w.append(FrameGeometryNote(t: 0.4, geometry: geometry)), .written) }
            for k in 0..<4 { w.append(.reading(ReplayReading(reading(Double(k) * 0.2, cp: 2409), time: Double(k) * 0.2, ms: 1))) }
            if url == noted { w.append(FrameGeometryNote(t: 2, geometry: geometry)) }
            w.append(.tick(1.5))
            w.close()
        }
        XCTAssertEqual(ReplayLog.lines(in: noted), ReplayLog.lines(in: plain))
        let a = ReplayLog.replay(ReplayLog.lines(in: plain), species: table), b = ReplayLog.replay(ReplayLog.lines(in: noted), species: table)
        XCTAssertEqual(a.rows.map(\.frames), b.rows.map(\.frames))
        XCTAssertEqual(ReplayLog.frameGeometryNotes(in: noted).map(\.geometry), [geometry, geometry])
        XCTAssertTrue(ReplayLog.frameGeometryNotes(in: plain).isEmpty)
    }

    /// Logs written before the note existed (the bundled fixture is one) still decode, and have no notes.
    func testAnOldLogStillDecodesAndHasNoGeometryNote() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/run25-alarm-stretch.replay.jsonl")
        XCTAssertFalse(ReplayLog.lines(in: url).isEmpty)
        XCTAssertTrue(ReplayLog.frameGeometryNotes(in: url).isEmpty)
    }

    /// The note is written once the geometry has held for three frames, again only if it then changes, and never more than four times.
    func testTheNoterWaitsForAStableGeometryAndWritesAtMostFour() {
        var n = GeometryNoter()
        func g(_ w: Int) -> FrameGeometry { FrameGeometry(sourceWidth: 1398, sourceHeight: 2034, contentX: 0, contentY: 0, contentW: w, contentH: 2034) }
        XCTAssertNil(n.feed(g(1398), time: 0))           // the home screen: not stable yet
        XCTAssertNil(n.feed(g(1144), time: 0.2))
        XCTAssertNil(n.feed(g(1144), time: 0.4))
        XCTAssertEqual(n.feed(g(1144), time: 0.6)?.geometry, g(1144), "stable on the third frame")
        XCTAssertNil(n.feed(g(1144), time: 0.8), "the same geometry is not written again")
        XCTAssertNil(n.feed(nil, time: 1.0), "no rectangle found: nothing, and the run starts over")
        XCTAssertNil(n.feed(g(1144), time: 1.2))
        var written = 1
        for (i, w) in [1000, 1100, 1200, 1300, 1350].enumerated() {
            for k in 0..<3 { if n.feed(g(w), time: 2 + Double(i * 3 + k)) != nil { written += 1 } }
        }
        XCTAssertEqual(written, GeometryNoter.maxNotes)
    }

    /// What the processor reports for a frame, in the source's own pixels, on every path and at a scaled width.
    func testTheProcessorReportsTheSourceSizeAndTheContentRectangle() throws {
        var img = RGBAImage(width: 1398, height: 2034)
        SyntheticScreen.drawNineSixteen(into: &img, SyntheticScreen.spec(frame: 0))
        for width in [Int?.some(750), nil] {
            let p = FrameProcessor(textReader: NullTextReader(), names: [], targetWidth: width)
            _ = p.analyse(img, time: 0)
            let a = try XCTUnwrap(p.lastGeometry, "RGBA \(String(describing: width))")
            XCTAssertEqual([a.sourceWidth, a.sourceHeight, a.contentX, a.contentY], [1398, 2034, 0, 0])
            XCTAssertEqual(a.contentW, 1144, accuracy: 6)
            XCTAssertEqual(a.contentH, 2034, accuracy: 8)
            let q = FrameProcessor(textReader: NullTextReader(), names: [], targetWidth: width)
            _ = q.analyse(try Pixel420Maker(fullRange: false).make(from: img), time: 0)
            XCTAssertEqual(q.lastGeometry?.contentW ?? 0, 1144, accuracy: 8, "420 \(String(describing: width))")
            XCTAssertEqual(q.lastGeometry?.sourceWidth, 1398)
        }
    }

    /// The note reports the rectangle that read the frame: a card whose backdrop is near black in bands is read on the wider rectangle of the dark-backdrop
    /// retry, and the ordinary one (the card alone) was rejected.
    func testTheGeometryIsTheRectangleThatActuallyReadTheFrame() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/normal-nickit-212.png")
        let img = try decodeRGBA(contentsOf: url)
        let ordinary = contentRect(img), wider = contentRect(img, rowBridge: FrameReader.darkBackdropRowBridge)
        XCTAssertNotEqual(ordinary, wider, "the fixture is one the retry reads")
        let reader = FrameReader(text: NullTextReader(), names: names)
        let (a, _) = reader.analyse(img)
        XCTAssertTrue(a.needsText && a.hasCpText, "the retry read it: \(a.flags)")
        XCTAssertEqual(reader.lastContentRect, wider)
        let p = FrameProcessor(textReader: NullTextReader(), names: names, targetWidth: nil)
        _ = p.analyse(img, time: 0)
        let g = try XCTUnwrap(p.lastGeometry)
        XCTAssertEqual([g.contentX, g.contentY, g.contentW, g.contentH], [wider.x, wider.y, wider.w, wider.h])
        // A frame the ordinary rectangle reads keeps it.
        var plain = RGBAImage(width: 400, height: 800)
        SyntheticScreen.draw(into: &plain, SyntheticScreen.spec(frame: 0))
        let r2 = FrameReader(text: NullTextReader(), names: names)
        _ = r2.analyse(plain)
        XCTAssertEqual(r2.lastContentRect, contentRect(plain))
    }

    /// A frame that cannot be read (an unsupported pixel format) leaves no geometry behind, so the noter cannot count the previous frame's value for it.
    func testAnUnreadableFrameClearsTheGeometry() throws {
        var img = RGBAImage(width: 400, height: 800)
        SyntheticScreen.draw(into: &img, SyntheticScreen.spec(frame: 0))
        let p = FrameProcessor(textReader: NullTextReader(), names: names, targetWidth: nil)
        _ = p.analyse(img, time: 0)
        XCTAssertNotNil(p.lastGeometry)
        var pb: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, 64, 64, kCVPixelFormatType_32ARGB, nil, &pb), kCVReturnSuccess)
        let (a, _) = p.analyse(try XCTUnwrap(pb), time: 1)
        XCTAssertTrue(a.flags.contains("unsupported-pixel-format"))
        XCTAssertNil(p.lastGeometry, "analyse")
        _ = p.analyse(img, time: 2)
        XCTAssertNotNil(p.lastGeometry)
        let r = p.process(try XCTUnwrap(pb), time: 3)
        XCTAssertTrue(r.flags.contains("unsupported-pixel-format"))
        XCTAssertNil(p.lastGeometry, "process")
    }

    /// No content (an all-black frame) is no geometry: `contentRect` answers a zero rectangle for it, and a zero rectangle is not a rectangle found.
    func testAnAllBlackFrameHasNoGeometry() throws {
        var card = RGBAImage(width: 400, height: 800)
        SyntheticScreen.draw(into: &card, SyntheticScreen.spec(frame: 0))
        let p = FrameProcessor(textReader: NullTextReader(), names: names, targetWidth: nil)
        _ = p.analyse(card, time: 0)
        XCTAssertNotNil(p.lastGeometry)
        var black = RGBAImage(width: 400, height: 800)
        black.fill(Rect(x: 0, y: 0, w: 400, h: 800), (0, 0, 0))
        _ = p.analyse(black, time: 1)
        XCTAssertNil(p.lastGeometry, "RGBA")
        _ = p.analyse(card, time: 2)
        _ = p.analyse(try Pixel420Maker(fullRange: false).make(from: black), time: 3)
        XCTAssertNil(p.lastGeometry, "pixel buffer")
        var noter = GeometryNoter()
        for k in 0..<5 { XCTAssertNil(noter.feed(p.lastGeometry, time: Double(k))) }
    }
}
