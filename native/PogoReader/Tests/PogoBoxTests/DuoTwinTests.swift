import Foundation
import XCTest
@testable import PogoBox
import PogoReader

/// Two identical Pokemon in a row on the Duo (9:16 layout), where a sliding card reads as no CP and no bar rather than `mid-swipe`.
/// Fixtures/duo-twins are three live scans of one box (readings and ticks only, the replay log shape): in each, two Yveltal with the
/// same CP, HP and bars sit side by side. Run through `ScanPipeline.process` with the paging hint the app builds for a scan paged by command.
final class DuoTwinTests: XCTestCase {
    private let hint = PagingHint(pagedByCommand: true, expectedPeriod: 1.6, joinExtraSeconds: VoiceCommandFile.joinExtraSeconds)

    private func process(_ name: String) throws -> ScanResult {
        try ScanPipeline.process(replay: Fixture.url("duo-twins/\(name).replay.jsonl"), engine: sharedEngine, paging: hint).scan
    }

    /// (fixture, rows in the result)
    static let logs: [(String, Int)] = [("duo-yveltal-ticked", 26), ("duo-yveltal-ticked-fine", 26), ("duo-yveltal-paced", 24)]

    func testTwoIdenticalYveltalAreTwoRows() throws {
        for (name, count) in Self.logs {
            let rows = try process(name).rows
            XCTAssertEqual(rows.count, count, name)
            let at = try XCTUnwrap(rows.firstIndex { $0.display == "Yveltal" && $0.cp == 2638 }, name)
            XCTAssertEqual(rows.dropFirst(at - 1).prefix(4).map { "\($0.display) \($0.cp)" }, ["Xerneas 2641", "Yveltal 2638", "Yveltal 2638", "Snorlax 2636"], name)
            XCTAssertEqual([rows[at].flags.contains("same-as-previous"), rows[at + 1].flags.contains("same-as-previous")], [false, true], name)
            XCTAssertEqual(rows.filter { $0.display == "Yveltal" && $0.cp == 2638 }.count, 2, name)
        }
    }

    /// Without the paging hint the ticked logs still split (a tick, a short gap and blank readings are the evidence); the paced log has too
    /// few ticks for that and is split by its beat alone.
    func testTickedLogsSplitWithoutAHint() throws {
        for name in ["duo-yveltal-ticked", "duo-yveltal-ticked-fine"] {
            let loaded = try ReplayReadings.load(url: Fixture.url("duo-twins/\(name).replay.jsonl"))
            let base = try sharedEngine.finish(readings: loaded.readings)
            let r = try Refine.apply(to: base, readings: loaded.readings, ticks: loaded.ticks, engine: sharedEngine)
            XCTAssertTrue(r.changes.contains { $0.kind == .twinSplit && $0.detail.hasPrefix("Yveltal CP 2638") }, name)
        }
    }

    // MARK: the evidence for a cut

    private func apply(_ name: String, ticks keep: Bool = true, edit: (inout [FrameReading]) -> Void = { _ in }) throws -> Refine.Refined {
        let loaded = try ReplayReadings.load(url: Fixture.url("duo-twins/\(name).replay.jsonl"))
        var readings = loaded.readings
        edit(&readings)
        let base = try sharedEngine.finish(readings: readings)
        return try Refine.apply(to: base, readings: readings, ticks: keep ? loaded.ticks : [], engine: sharedEngine)
    }

    private func blank(_ r: inout FrameReading) {
        r.cp = nil; r.cpText = ""; r.cpReads = nil; r.name = nil; r.nameText = ""; r.hp = nil; r.hpText = ""; r.ivs = nil; r.ivConfidence = 0; r.fills = nil; r.flags = ["no-cp-text"]
        r.speciesIds = nil; r.baseName = nil; r.form = nil
    }

    func testNoTickNoCut() throws {
        let r = try apply("duo-yveltal-ticked", ticks: false)
        XCTAssertFalse(r.changes.contains { $0.kind == .twinSplit })
    }

    func testAMenuBetweenTheTwoIsNotACut() throws {
        // The two Yveltal's card readings between 39.8 and 41.0 s are taken away: five readings with no card (a menu or a notification, not a swipe) over two seconds.
        let r = try apply("duo-yveltal-ticked") { readings in
            for i in readings.indices where (readings[i].time ?? 0) > 40.1 && (readings[i].time ?? 0) < 41.7 && readings[i].name == "Yveltal" { blank(&readings[i]) }
        }
        XCTAssertFalse(r.changes.contains { $0.kind == .twinSplit }, "\(r.changes)")
    }

    func testNoBlankReadingBetweenIsNotACut() throws {
        // With the unread readings between the twins given a card again (the Pokemon's own name, CP and HP) there is no gap to cut at.
        let r = try apply("duo-yveltal-ticked") { readings in
            let card = readings.first { $0.name == "Yveltal" && $0.cp == 2638 && ($0.time ?? 0) > 39.5 }!
            for i in readings.indices where (readings[i].time ?? 0) > 40.4 && (readings[i].time ?? 0) < 41.0 && readings[i].cp == nil {
                let (frame, time, flags) = (readings[i].frame, readings[i].time, readings[i].flags)
                readings[i] = card; readings[i].frame = frame; readings[i].time = time; readings[i].flags = flags.filter { $0 != "no-cp-text" }
            }
        }
        XCTAssertFalse(r.changes.contains { $0.kind == .twinSplit }, "\(r.changes)")
    }

    // MARK: the beat near the end of a scan

    private func scan(stays: [Double], covering: Double = 0.2) -> ScanResult {
        var t = 100.0
        var rows = [ScanRow]()
        for (i, stay) in stays.enumerated() {
            let name = "Mon\(i)"
            var frames = [FrameLabel]()
            var x = t + 0.1
            while x < t + stay - covering {
                frames.append(FrameLabel(frame: "f\(i)-\(frames.count)", time: x, cp: 500 + i, cpText: "\(500 + i)", name: name, hp: "100/100", ivs: "1/2/3", ivConfidence: 0.9, sharpness: 1, clip: nil))
                x += 0.2
            }
            rows.append(ScanRow(index: i + 1, name: name, display: name, form: "", speciesId: name.lowercased(), dex: 1, cp: 500 + i, hp: 100, ivs: IVs(atk: 1, def: 2, hp: 3),
                                ivsRead: IVs(atk: 1, def: 2, hp: 3), ivsGuess: nil, level: 20, levelMax: 20, dust: 0, solveStatus: "exact", flags: [], frames: frames))
            t += stay
        }
        return ScanResult(rows: rows, review: [], unmatched: [])
    }

    private let beat = [1.6, 1.7, 1.5, 1.6, 1.7, 1.6, 1.5, 1.7]
    private let command = PagingHint(pagedByCommand: true, expectedPeriod: 1.6)

    func testATwinNextToTheLastRowIsSplitWithTheCommandsPeriod() {
        let r = Refine.splitByTiming(scan(stays: beat + [3.2, 1.6]), readings: [], paging: command)
        XCTAssertEqual(r.scan.rows.count, 11)
        XCTAssertEqual(r.scan.rows[8].flags, [])
        XCTAssertEqual(r.scan.rows[9].flags, ["same-as-previous", "split-by-timing"])
    }

    func testTheSameRowIsNotSplitWithoutThePeriod() {
        XCTAssertTrue(Refine.splitByTiming(scan(stays: beat + [3.2, 1.6]), readings: [], paging: PagingHint()).changes.isEmpty)
        XCTAssertTrue(Refine.splitByTiming(scan(stays: beat + [3.2, 1.6]), readings: [], paging: nil).changes.isEmpty)
    }

    func testTheFirstAndTheLastRowAreNeverSplit() {
        XCTAssertTrue(Refine.splitByTiming(scan(stays: beat + [1.6, 3.2]), readings: [], paging: command).changes.isEmpty)
        XCTAssertTrue(Refine.splitByTiming(scan(stays: [3.2] + beat + [1.6]), readings: [], paging: command).changes.isEmpty)
    }

    func testTheOneSidedBeatMustMatchThePeriod() {
        // a steady beat, but not the command's: 2.4 s stays against 1.6 s
        let slow = [Double](repeating: 2.4, count: 8)
        XCTAssertTrue(Refine.splitByTiming(scan(stays: slow + [4.8, 2.4]), readings: [], paging: command).changes.isEmpty)
    }

    func testATwinNextToTheFirstRowIsSplitToo() {
        let r = Refine.splitByTiming(scan(stays: [1.6, 3.2] + beat + [1.6]), readings: [], paging: command)
        XCTAssertEqual(r.scan.rows.count, 12)
        XCTAssertEqual(r.scan.rows[2].flags, ["same-as-previous", "split-by-timing"])
        XCTAssertTrue(Refine.splitByTiming(scan(stays: [1.6, 3.2] + beat + [1.6]), readings: [], paging: PagingHint()).changes.isEmpty)
    }

    func testARowWithAnUnreadStretchBesideItIsNotSplitNearTheEnd() {
        // 3.4 s stay whose own readings cover 1.8 s: 1.6 s unaccounted for, more than three reading steps
        XCTAssertTrue(Refine.splitByTiming(scan(stays: beat + [3.4, 1.6], covering: 1.6), readings: [], paging: command).changes.isEmpty)
    }
}
