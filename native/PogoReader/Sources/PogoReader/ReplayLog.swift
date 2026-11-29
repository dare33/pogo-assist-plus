import Foundation

/// One line of the extension's replay log (`replay.jsonl`): what the grouper was given, in the order it was given, so a
/// device run can be replayed through any grouper offline. Readings carry the fields the grouper uses; a swipe tick is the
/// time the luma signature confirmed a swipe; a drop is the time of a frame that was kept at 5 fps but dropped because the
/// reader was busy (or skipped for low memory).
public enum ReplayLine: Equatable {
    case reading(ReplayReading)
    case tick(Double)
    case drop(Double)
    /// The extension ended the scan itself at `at` because the list ended; `last` is when the last new Pokémon appeared (`EndOfListDetector`).
    case end(at: Double, last: Double)
    /// The scan is clearly not at its end, so the extension PAUSED instead of ending it: the quiet time was reached at `at` on the card that began at `last`, `read` Pokémon
    /// are read so far, and `closed` says whether the appraisal looked closed (the last card read with no bars).
    case pause(at: Double, last: Double, read: Int, closed: Bool?)
    /// A new card was read after a pause: the scan carries on as one scan.
    case resume(at: Double)
    /// The person ended the scan ("Finish now", the notification action) rather than the end of the list; written just before the end marker.
    case stoppedByPerson(at: Double)
    /// A pause was not answered: the scan finished at the time limit (or the cap on restarts), not at the end of the list; written just before the end marker.
    case pauseTimedOut(at: Double)
}

public struct ReplayReading: Codable, Equatable {
    public var k = "r"
    public var t: Double
    public var cp: Int?
    public var cpText: String
    public var name: String?
    public var nameText: String
    public var nameWeak: Bool?
    public var nameAttached: Bool?
    public var speciesIds: [String]?
    public var hp: HP?
    public var hpText: String
    public var ivs: IVs?
    public var ivConfidence: Double
    public var flags: [String]
    /// Milliseconds the read took.
    public var ms: Double

    public init(_ r: FrameReading, time: Double, ms: Double) {
        t = time; cp = r.cp; cpText = r.cpText; name = r.name; nameText = r.nameText; nameWeak = r.nameWeak
        nameAttached = r.nameAttached; speciesIds = r.speciesIds; hp = r.hp; hpText = r.hpText; ivs = r.ivs
        ivConfidence = r.ivConfidence; flags = r.flags; self.ms = ms
    }

    /// The reading as the grouper was given it.
    public var frameReading: FrameReading {
        var r = FrameReading(frame: nil, time: t)
        r.cp = cp; r.cpText = cpText; r.cpReads = cp.map { [$0] } ?? []; r.name = name; r.nameText = nameText; r.nameWeak = nameWeak
        r.nameAttached = nameAttached; r.speciesIds = speciesIds; r.hp = hp; r.hpText = hpText; r.ivs = ivs
        r.ivConfidence = ivConfidence; r.flags = flags
        return r
    }
}

private struct ReplayEvent: Codable { var k: String; var t: Double }
private struct ReplayEnd: Codable { var k = "e"; var t: Double; var last: Double }
private struct ReplayPause: Codable { var k = "p"; var t: Double; var last: Double; var read: Int; var closed: Bool? }

/// A note in the replay log that is NOT a `ReplayLine` case: "the CP is covered from here" (kind "c"). It is deliberately outside the enum, so
/// no exhaustive `switch` over `ReplayLine` (the box engine, the tools) has to know it. `ReplayLog.decode` returns nil for the kind, so
/// `lines(in:)` and every replay skip it, and `ReplayReadings.load` counts it as a skipped non-reading line.
public struct CpCoveredNote: Codable, Equatable {
    public var k = "c"
    public var t: Double
    /// The first covered card (the stretch began there) and the last card read with a CP before it.
    public var first: String
    public var lastGood: String?
    public var lastGoodCp: Int?
    public init(t: Double, first: String, lastGood: String?, lastGoodCp: Int?) { self.t = t; self.first = first; self.lastGood = lastGood; self.lastGoodCp = lastGoodCp }
}

/// The size of a source frame and the content rectangle the reader detected in it, in the source's pixels (what `FrameProcessor.lastGeometry` holds).
public struct FrameGeometry: Codable, Equatable {
    public var sourceWidth: Int, sourceHeight: Int
    public var contentX: Int, contentY: Int, contentW: Int, contentH: Int
    public init(sourceWidth: Int, sourceHeight: Int, contentX: Int, contentY: Int, contentW: Int, contentH: Int) {
        self.sourceWidth = sourceWidth; self.sourceHeight = sourceHeight
        self.contentX = contentX; self.contentY = contentY; self.contentW = contentW; self.contentH = contentH
    }
}

/// A note in the replay log, kind "g": the source frame's size and the content rectangle the reader found, so a frame the reader cannot place (a layout it
/// was not built for: the game in a 9:16 area of a wider screen) can be diagnosed from the log alone, without a screenshot. Like `CpCoveredNote` it is
/// deliberately outside `ReplayLine`: `ReplayLog.decode` returns nil for the kind (it has `k` and `t`, so the head decodes, and the kind is unknown), so an
/// older build, `lines(in:)`, every replay and `ReplayReadings.load` skip it (the loader counts it with the other skipped lines), and nothing that switches over
/// `ReplayLine` has to know it. It carries a `t`, so the time rebasing of shared files shifts it like any other line.
public struct FrameGeometryNote: Codable, Equatable {
    public var k = "g"
    public var t: Double
    public var geometry: FrameGeometry
    public init(t: Double, geometry: FrameGeometry) { self.t = t; self.geometry = geometry }

    private enum Keys: String, CodingKey { case k, t, w, h, cx, cy, cw, ch }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        k = try c.decode(String.self, forKey: .k); t = try c.decode(Double.self, forKey: .t)
        geometry = FrameGeometry(sourceWidth: try c.decode(Int.self, forKey: .w), sourceHeight: try c.decode(Int.self, forKey: .h),
                                 contentX: try c.decode(Int.self, forKey: .cx), contentY: try c.decode(Int.self, forKey: .cy),
                                 contentW: try c.decode(Int.self, forKey: .cw), contentH: try c.decode(Int.self, forKey: .ch))
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(k, forKey: .k); try c.encode(t, forKey: .t)
        try c.encode(geometry.sourceWidth, forKey: .w); try c.encode(geometry.sourceHeight, forKey: .h)
        try c.encode(geometry.contentX, forKey: .cx); try c.encode(geometry.contentY, forKey: .cy)
        try c.encode(geometry.contentW, forKey: .cw); try c.encode(geometry.contentH, forKey: .ch)
    }
}

/// Decides when the geometry goes in the log. The first frame of a scan is often not the game (the app, the home screen, the control centre), so a note
/// at frame 0 would describe the wrong screen: a note is written when a geometry has been the same on `stableFrames` frames in a row and differs from the last
/// one written (and at most `maxNotes` per scan, so a screen that keeps changing cannot fill the log). A scan that never reads a card still gets its note,
/// which is the case the note is for.
public struct GeometryNoter {
    public static let stableFrames = 3, maxNotes = 4
    private var candidate: FrameGeometry?
    private var run = 0
    private var last: FrameGeometry?
    private var written = 0
    public init() {}

    public mutating func feed(_ g: FrameGeometry?, time: Double) -> FrameGeometryNote? {
        guard let g else { candidate = nil; run = 0; return nil }
        if g == candidate { run += 1 } else { candidate = g; run = 1 }
        guard run >= Self.stableFrames, g != last, written < Self.maxNotes else { return nil }
        last = g; written += 1
        return FrameGeometryNote(t: time, geometry: g)
    }
}

public enum ReplayLog {
    public static func encode(_ note: CpCoveredNote) -> Data { (try? JSONEncoder().encode(note)) ?? Data() }
    public static func encode(_ note: FrameGeometryNote) -> Data { (try? JSONEncoder().encode(note)) ?? Data() }

    /// The frame-geometry notes of a file (kind "g"), in file order.
    public static func frameGeometryNotes(in url: URL) -> [FrameGeometryNote] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return data.split(separator: UInt8(ascii: "\n")).compactMap { try? JSONDecoder().decode(FrameGeometryNote.self, from: Data($0)) }.filter { $0.k == "g" }
    }

    /// The notes of a file (kind "c"), in file order; for a tool or a test that wants them. Nothing else reads them.
    public static func cpCoveredNotes(in url: URL) -> [CpCoveredNote] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return data.split(separator: UInt8(ascii: "\n")).compactMap { try? JSONDecoder().decode(CpCoveredNote.self, from: Data($0)) }.filter { $0.k == "c" }
    }

    /// One compact JSON object, no newline.
    public static func encode(_ line: ReplayLine) -> Data {
        let enc = JSONEncoder()
        switch line {
        case .reading(let r): return (try? enc.encode(r)) ?? Data()
        case .tick(let t): return (try? enc.encode(ReplayEvent(k: "t", t: t))) ?? Data()
        case .drop(let t): return (try? enc.encode(ReplayEvent(k: "d", t: t))) ?? Data()
        case .end(let at, let last): return (try? enc.encode(ReplayEnd(t: at, last: last))) ?? Data()
        case .pause(let at, let last, let read, let closed): return (try? enc.encode(ReplayPause(t: at, last: last, read: read, closed: closed))) ?? Data()
        case .resume(let at): return (try? enc.encode(ReplayEvent(k: "u", t: at))) ?? Data()
        case .stoppedByPerson(let at): return (try? enc.encode(ReplayEvent(k: "s", t: at))) ?? Data()
        case .pauseTimedOut(let at): return (try? enc.encode(ReplayEvent(k: "o", t: at))) ?? Data()
        }
    }

    public static func decode(_ data: Data) -> ReplayLine? {
        let dec = JSONDecoder()
        guard let head = try? dec.decode(ReplayEvent.self, from: data) else { return nil }
        switch head.k {
        case "r": return (try? dec.decode(ReplayReading.self, from: data)).map { .reading($0) }
        case "t": return .tick(head.t)
        case "d": return .drop(head.t)
        case "e": return (try? dec.decode(ReplayEnd.self, from: data)).map { .end(at: $0.t, last: $0.last) }
        case "p": return (try? dec.decode(ReplayPause.self, from: data)).map { .pause(at: $0.t, last: $0.last, read: $0.read, closed: $0.closed) }
        case "u": return .resume(at: head.t)
        case "s": return .stoppedByPerson(at: head.t)
        case "o": return .pauseTimedOut(at: head.t)
        default: return nil
        }
    }

    /// Every decodable line of a file, in file order (a damaged or half-written last line is skipped).
    public static func lines(in url: URL) -> [ReplayLine] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return data.split(separator: UInt8(ascii: "\n")).compactMap { decode(Data($0)) }
    }

    public struct Result {
        public var rows: [LiveRow]
        public var readings: Int, ticks: Int, drops: Int
    }

    /// The lines without the tail after the end of the list: with an end marker, readings, ticks and drops later than the last new
    /// Pokémon plus `EndOfListDetector.keepAfterLast` seconds are cut. Without a marker the lines are returned as they are.
    public static func trimmed(_ lines: [ReplayLine]) -> [ReplayLine] {
        guard let last = lines.compactMap({ if case .end(_, let l) = $0 { return l } else { return nil } }).first else { return lines }
        let limit = last + EndOfListDetector.keepAfterLast
        return lines.filter {
            switch $0 {
            case .reading(let r): return r.t <= limit
            case .tick(let t), .drop(let t): return t <= limit
            case .end, .pause, .resume, .stoppedByPerson, .pauseTimedOut: return true
            }
        }
    }

    /// Feed the lines through a `LiveGrouper` in file order, which is the order the extension gave them to its own
    /// grouper (ticks drained right before the reading that followed them), and return the rows.
    public static func replay(_ lines: [ReplayLine], species: SpeciesTable?) -> Result {
        let lines = trimmed(lines)
        var g = LiveGrouper(species: species)
        var res = Result(rows: [], readings: 0, ticks: 0, drops: 0)
        for line in lines {
            switch line {
            case .reading(let r): g.add(r.frameReading); res.readings += 1
            case .tick(let t): g.swipe(at: t); res.ticks += 1
            case .drop: res.drops += 1       // a dropped frame carries no reading; it is in the log for the record
            case .end, .pause, .resume, .stoppedByPerson, .pauseTimedOut: break
            }
        }
        g.finish()
        res.rows = g.rows
        return res
    }
}

/// Appends replay lines to a file, one line at a time (nothing is buffered beyond the line being written). Capped in
/// bytes: past the cap it stops and says so. Any write error disables it for good and is reported once; it never throws.
public final class ReplayWriter {
    public enum Outcome { case written, truncatedNow, failedNow, disabled }

    public private(set) var truncated = false
    public private(set) var failed = false
    public private(set) var bytes = 0
    public private(set) var lineCount = 0
    private var handle: FileHandle?
    private var sink: ((Data) throws -> Void)?
    private let maxBytes: Int

    /// Creates (truncates) the file; nil if it cannot be opened.
    public init?(url: URL, maxBytes: Int = Tuning.maxReplayLogBytes) {
        self.maxBytes = maxBytes
        guard FileManager.default.createFile(atPath: url.path, contents: nil), let h = try? FileHandle(forWritingTo: url) else { return nil }
        handle = h
        sink = { try h.write(contentsOf: $0) }
    }

    /// Tests: a writer over any sink (to make a write fail).
    init(sink: @escaping (Data) throws -> Void, maxBytes: Int = Tuning.maxReplayLogBytes) { self.sink = sink; self.maxBytes = maxBytes }

    /// Room kept past the cap for the one end marker line, so a log that hit its cap can still say where the list ended.
    public static let endReserve = 512

    @discardableResult
    public func append(_ line: ReplayLine) -> Outcome {
        var isEnd = false
        if case .end = line { isEnd = true }
        return append(ReplayLog.encode(line), isEnd: isEnd)
    }

    /// The "CP covered from here" note, under the same cap and failure rules as any line.
    @discardableResult
    public func append(_ note: CpCoveredNote) -> Outcome { append(ReplayLog.encode(note), isEnd: false) }

    /// The frame-geometry note, under the same cap and failure rules as any line.
    @discardableResult
    public func append(_ note: FrameGeometryNote) -> Outcome { append(ReplayLog.encode(note), isEnd: false) }

    private func append(_ encoded: Data, isEnd: Bool) -> Outcome {
        guard let write = sink, !failed, !truncated || isEnd else { return .disabled }
        var data = encoded
        data.append(UInt8(ascii: "\n"))
        // Streamed: each line goes straight to the file; nothing is buffered. Past the cap only the end marker is still written.
        if !isEnd, bytes + data.count > maxBytes { truncated = true; return .truncatedNow }   // the file stays open for the end marker
        if isEnd, bytes + data.count > maxBytes + Self.endReserve { return .disabled }
        do { try write(data) } catch { failed = true; close(); return .failedNow }
        bytes += data.count; lineCount += 1
        return .written
    }

    public func close() { try? handle?.close(); handle = nil; sink = nil }
}
