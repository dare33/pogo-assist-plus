import XCTest
@testable import PogoAssist

/// Step 1 of the scan result: a scan that read nothing has no questions, and must not be called successful.
final class ReviewHeadlineTests: XCTestCase {
    func testQuestionsAreCountedWhateverWasRead() {
        XCTAssertEqual(ReviewFormat.stepOneTitle(questions: 1, pokemonRead: 12), "Answer 1 question")
        XCTAssertEqual(ReviewFormat.stepOneTitle(questions: 3, pokemonRead: 12), "Answer 3 questions")
    }

    func testNoQuestionsWithPokemonReadIsASuccessfulScan() {
        XCTAssertEqual(ReviewFormat.stepOneTitle(questions: 0, pokemonRead: 27), "Successful scan")
    }

    func testNoQuestionsAndNoPokemonReadSaysSo() {
        XCTAssertEqual(ReviewFormat.stepOneTitle(questions: 0, pokemonRead: 0), "No Pokémon could be read")
    }
}
