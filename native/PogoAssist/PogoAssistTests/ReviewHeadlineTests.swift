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
