import XCTest
@testable import WriteRightCore

/// What the card and the underlines show of a change (`WordDiff.shownDiff`), where only a space comes in between two words.
final class WordDiffShownTests: XCTestCase {
    private func marked(_ typed: String, _ right: String) -> [String] {
        WordDiff.issueSpans(original: typed, corrected: right).map {
            XCTAssertEqual((typed as NSString).substring(with: $0.rangeInSentence), $0.originalText)
            return "\($0.originalText) > \($0.replacementText)"
        }
    }

    func testAMissingSpaceMarksTheTwoWordsAndNothingElse() {
        for (typed, right, marks) in [
            ("you can pick one:red or blue", "you can pick one: red or blue", ["one:red > one: red"]),
            ("make it shorter,and send it to me", "make it shorter, and send it to me", ["shorter,and > shorter, and"]),
            ("take the small one;it fits", "take the small one; it fits", ["one;it > one; it"]),
            ("the shop is closed.We can go home", "the shop is closed. We can go home", ["closed.We > closed."]),
            ("we need apples,pears,plums and a melon", "we need apples, pears, plums and a melon", ["apples,pears,plums > apples, pears, plums"]),
            // With a slip in one of the two
            ("mind my expresion,please", "mind my expression, please", ["expresion,please > expression, please"]),
            // At the start, and at the end, and with letters outside of the first plane in front of it
            ("first,we eat", "first, we eat", ["first,we > first, we"]),
            ("🎉🎉 that is for you,friend", "🎉🎉 that is for you, friend", ["you,friend > you, friend"]),
            // In a text with more in it
            ("The soup is to hot. Make it shorter,and send it.", "The soup is too hot. Make it shorter, and send it.", ["to > too", "shorter,and > shorter, and"]),
            ("We met by the old mill.\nMake it shorter,and send it.", "We met by the old mill.\nMake it shorter, and send it.", ["shorter,and > shorter, and"]),
        ] { XCTAssertEqual(marked(typed, right), marks, typed) }
    }

    private func told(_ segments: [DiffSegment]) -> [String] { segments.map { "\($0.kind) \($0.text)" } }

    func testTheCardShowsTheWordsBesideTheSpace() {
        XCTAssertEqual(
            told(WordDiff.shownDiff(original: "pick one:red or blue", corrected: "pick one: red or blue")),
            ["unchanged pick ", "removed one:red", "added one: red", "unchanged  or blue"]
        )
    }

    func testEveryOtherChangeIsShownAsItWas() {
        for (typed, right) in [
            ("hi, jgio do I change my setting?", "Hi, how do I change my settings?"),
            ("we went to store", "we went to the store"),
            ("we had alot of fun", "we had a lot of fun"),
            ("we had alot, and then we left", "we had a lot, and then we left"),
            ("give it to, and then we left", "give it to him, and then we left"),
            ("noone: that is right", "no one: that is right"),
            ("no we do not", "no, we do not"),
            ("what is my default model ad can i change it?", "What is my default model, and can I change it?"),
            ("he he is here", "he is here"),
            ("some thing is here", "something is here"),
            ("is it here ?", "is it here?"),
            ("", "a word"), ("a word", ""), ("the same", "the same"),
        ] {
            XCTAssertEqual(told(WordDiff.shownDiff(original: typed, corrected: right)), told(WordDiff.diff(original: typed, corrected: right)), typed)
        }
    }

    /// The pieces make both texts again, whatever changes.
    func testBothTextsAreInIt() {
        let words = ["one", "red,blue", "a:b", "x;", ",", ":y", "two", "three.Four", "🎉"]
        var random = SystemRandomNumberGenerator()
        for _ in 0..<2_000 {
            func text() -> String { (0..<Int.random(in: 0...6, using: &random)).map { _ in words.randomElement(using: &random)! }.joined(separator: [" ", "  ", "\n"].randomElement(using: &random)!) }
            let typed = text(), right = Bool.random(using: &random) ? text() : typed.replacingOccurrences(of: ",", with: ", ")
            let shown = WordDiff.shownDiff(original: typed, corrected: right)
            XCTAssertEqual(shown.filter { $0.kind != .added }.map(\.text).joined(), typed)
            XCTAssertEqual(shown.filter { $0.kind != .removed }.map(\.text).joined(), right)
            for span in WordDiff.issueSpans(original: typed, corrected: right) {
                XCTAssertEqual((typed as NSString).substring(with: span.rangeInSentence), span.originalText)
            }
        }
    }

    /// What is put into the text stays as small as it was: a mention or a word in bold beside the space is not typed anew.
    func testOnlyTheSpaceIsTyped() {
        XCTAssertEqual(TextChange.changes(from: "pick one:red", to: "pick one: red"), [TextChange(range: NSRange(location: 9, length: 0), text: " ")])
    }

    func testTheDebugLogNamesTheLimitOfTheSpace() {
        let change = GrammarGuard.Change(from: "one:red", to: "one: red", kept: true, reason: .missingSpace, changeClass: .split, confidence: 0.6)
        XCTAssertEqual(GrammarGuard.limit(for: change, in: "pick one:red", personalDictionary: [], MeasuredModel.newest.thresholds), GrammarGuard.sureOfASpace)
    }
}
