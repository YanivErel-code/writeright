import XCTest
@testable import WriteRightCore

/// The two lists of words that are not the spell checker's (WordLists.swift).
final class WordListsTests: XCTestCase {
    func testAWordInUse() {
        for word in ["cucumber", "lanterns", "website", "headcount", "academia"] { XCTAssertTrue(WordLists.shared.isInUse(word), word) }
        for word in ["", "cucumbre", "overexubernt", "moldboards", "zorbelk"] { XCTAssertFalse(WordLists.shared.isInUse(word), word) }
    }

    func testTheOldDictionary() {
        for word in ["acidemia", "cucumber", "mandolin", "mandolins"] { XCTAssertTrue(WordLists.shared.isInWebster(word), word) }
        for word in ["", "website", "cucumbre", "overexubernt", "cucumber's", "crudit\u{E9}s", "two words"] { XCTAssertFalse(WordLists.shared.isInWebster(word), word) }
    }

    /// Every word is found where it stands: the first, the last, those with a capital, and some hundreds between them.
    func testEveryPlaceOfTheFileIsFound() throws {
        let words = try String(contentsOfFile: "/usr/share/dict/words", encoding: .utf8).split(separator: "\n").map { $0.lowercased() }.filter { $0.allSatisfy(\.isLetter) }
        XCTAssertGreaterThan(words.count, 200_000)
        let some = [words[0], words[1], words[words.count - 2], words[words.count - 1]] + stride(from: 0, to: words.count, by: 501).map { words[$0] }
        for word in some {
            XCTAssertTrue(WordLists.shared.isInWebster(word), word)
            XCTAssertFalse(WordLists.shared.isInWebster(word + "qx"), word)
        }
    }
}
