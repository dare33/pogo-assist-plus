import XCTest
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
}
