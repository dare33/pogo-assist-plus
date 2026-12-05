import XCTest
import PogoBox
import PogoReader
@testable import PogoAssist

/// Step 1 of the scan result: a scan that read nothing has no questions, and must not be called successful.
final class ReviewHeadlineTests: XCTestCase {
    func testQuestionsAreCountedWhateverWasRead() {
        XCTAssertEqual(ReviewFormat.stepOneTitle(questions: 1, namedRows: 12), "Answer 1 question")
        XCTAssertEqual(ReviewFormat.stepOneTitle(questions: 3, namedRows: 12), "Answer 3 questions")
    }

    func testNoQuestionsWithPokemonReadIsASuccessfulScan() {
        XCTAssertEqual(ReviewFormat.stepOneTitle(questions: 0, namedRows: 27), "Successful scan")
    }

    func testNoQuestionsAndNoNamedRowSaysSo() {
        XCTAssertEqual(ReviewFormat.stepOneTitle(questions: 0, namedRows: 0), "No Pokémon could be read")
    }

    private func row(_ name: String, _ index: Int) -> ScanRow {
        ScanRow(index: index, name: name, display: name, form: "", speciesId: name.lowercased(), dex: nil, cp: 1000 + index, hp: 100, ivs: nil, ivsRead: nil, ivsGuess: nil,
                level: nil, levelMax: nil, dust: nil, solveStatus: "exact", flags: [], frames: [])
    }

    /// Rows of cards whose names could not be read are not Pokémon read: none named, of any number of rows, is the "No Pokémon could be read" headline.
    func testNamedRowsAreCountedAndZeroNamedOfSeveralRowsSaysSo() {
        let unread = (1...5).map { row(LiveRow.nameNotRead, $0) }
        XCTAssertEqual(ReviewFormat.namedRowCount(unread), 0)
        XCTAssertEqual(ReviewFormat.stepOneTitle(questions: 0, namedRows: ReviewFormat.namedRowCount(unread)), "No Pokémon could be read")
        let mixed = unread + [row("Pikachu", 6), row("", 7)]
        XCTAssertEqual(ReviewFormat.namedRowCount(mixed), 1)
        XCTAssertEqual(ReviewFormat.stepOneTitle(questions: 0, namedRows: ReviewFormat.namedRowCount(mixed)), "Successful scan")
    }
}

/// The words Save uses when it asks about CPs that were worked out, not read (`ReviewWording.inferredCpAsk`).
final class InferredCpAskTests: XCTestCase {
    private func row(_ name: String, _ cp: Int) -> ScanRow {
        ScanRow(index: 1, name: name, display: name, form: "", speciesId: name.lowercased(), dex: nil, cp: cp, hp: 100, ivs: nil, ivsRead: nil, ivsGuess: nil,
                level: nil, levelMax: nil, dust: nil, solveStatus: "exact", flags: ["cp-inferred:\(cp)-from-\(cp / 10)"], frames: [])
    }
    private let rows = [("Dragonite", 2665), ("Rayquaza", 4262), ("Garchomp", 3100), ("Snorlax", 2410), ("Pidgey", 301)]
    private func ask(_ n: Int) -> (title: String, message: String, check: String, save: String) { ReviewWording.inferredCpAsk(rows.prefix(n).map { row($0.0, $0.1) }) }
    private let plural = "Check them in the game, or save them with their check marks."

    func testOne() {
        let a = ask(1)
        XCTAssertEqual(a.title, "1 CP was worked out, not read")
        XCTAssertEqual(a.message, "Dragonite CP 2665. Check it in the game, or save it with its check mark.")
        XCTAssertEqual(a.check, "Check it now"); XCTAssertEqual(a.save, "Save with the check mark")
    }

    func testTwo() {
        let a = ask(2)
        XCTAssertEqual(a.title, "2 CPs were worked out, not read")
        XCTAssertEqual(a.message, "Dragonite CP 2665 and Rayquaza CP 4262. \(plural)")
        XCTAssertEqual(a.check, "Check them now"); XCTAssertEqual(a.save, "Save with the check marks")
    }

    func testThree() {
        let a = ask(3)
        XCTAssertEqual(a.title, "3 CPs were worked out, not read")
        XCTAssertEqual(a.message, "Dragonite CP 2665, Rayquaza CP 4262 and Garchomp CP 3100. \(plural)")
        XCTAssertEqual(a.check, "Check them now"); XCTAssertEqual(a.save, "Save with the check marks")
    }

    func testFourListsThreeThenOneMore() {
        let a = ask(4)
        XCTAssertEqual(a.title, "4 CPs were worked out, not read")
        XCTAssertEqual(a.message, "Dragonite CP 2665, Rayquaza CP 4262, Garchomp CP 3100 and 1 more. \(plural)")
        XCTAssertEqual(a.check, "Check them now"); XCTAssertEqual(a.save, "Save with the check marks")
    }

    func testFiveListsThreeThenTwoMore() {
        let a = ask(5)
        XCTAssertEqual(a.title, "5 CPs were worked out, not read")
        XCTAssertEqual(a.message, "Dragonite CP 2665, Rayquaza CP 4262, Garchomp CP 3100 and 2 more. \(plural)")
        XCTAssertEqual(a.check, "Check them now"); XCTAssertEqual(a.save, "Save with the check marks")
    }
}
