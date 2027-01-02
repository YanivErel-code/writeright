import XCTest
@testable import WriteRightCore

/// A suggestion is put into an unsent message change by change, so that what is no letter stays in it (`TextChange`).
final class TextChangeTests: XCTestCase {
    private func changes(_ typed: String, _ meant: String) -> [String]? {
        TextChange.changes(from: typed, to: meant)?.map { "\($0.range.location),\($0.range.length)>\($0.text)" }
    }

    func testOnlyTheWordThatDiffersIsReplaced() {
        XCTAssertEqual(changes("we was at the beach yesterday", "we were at the beach yesterday"), ["4,2>ere"])
        XCTAssertEqual(changes("where is you going now", "where are you going now?"), ["6,2>are", "22,0>?"])
        XCTAssertEqual(changes("the same", "the same"), [])
    }

    func testAMentionBetweenTwoChangesIsNotTouched() throws {
        let typed = "hey Robin she dont want to come, and we was there", meant = "hey Robin she doesn't want to come, and we were there"
        let name = (typed as NSString).range(of: "Robin")
        let found = try XCTUnwrap(TextChange.changes(from: typed, to: meant))
        XCTAssertEqual(found.count, 2)
        XCTAssertTrue(found.allSatisfy { NSIntersectionRange($0.range, name).length == 0 })
    }

    /// A picture stands in the text as one character, and a letter of two UTF-16 units is counted as the field counts it.
    func testPlacesAreCountedInUTF16() {
        XCTAssertEqual(changes("\u{FFFC} we was there", "\u{FFFC} we were there"), ["6,2>ere"])
        XCTAssertEqual(changes("🎉 we was there", "🎉 we were there"), ["7,2>ere"])
    }

    func testNoPictureIsTakenAwayOrBroughtIn() {
        XCTAssertNil(changes("\u{FFFC} we was there", "we were there"))
        XCTAssertNil(changes("we was there \u{FFFC}", "we were there."))
        XCTAssertNil(changes("we was there", "we were there \u{FFFC}"))
        XCTAssertNil(changes("look \u{FFFC}we was there", "look we were there \u{FFFC}"))
    }

    func testTheChangesMakeTheCorrectedText() throws {
        let pairs = [
            ("i has a question for you", "I have a question for you."), ("she dont like it", "She doesn't like it"), ("their going to be late", "They're going to be late"),
            ("ok see you than", "OK, see you then"), ("no, no no", "no no"), ("a  b", "a b"), ("👩‍👩‍👧 was here", "👩‍👩‍👧 were here"), ("", "a"), ("a", ""),
        ]
        for (typed, meant) in pairs {
            XCTAssertEqual(TextChange.applying(try XCTUnwrap(TextChange.changes(from: typed, to: meant)), to: typed), meant)
        }
    }
}
