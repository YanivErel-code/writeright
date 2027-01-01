import XCTest
@testable import WriteRightCore

// How far a word may be from the one that was typed (GrammarGuardReach.swift). All sentences, names and codes are made up.

final class GrammarGuardReachTests: XCTestCase {
    typealias Class = GrammarGuard.ChangeClass
    typealias Reach = GrammarGuard.Reach

    private let standard = GrammarGuard.Thresholds.standard

    private func review(_ typed: String, _ reply: String, _ doubts: [String: Double] = [:], of everything: Double = 1) -> GrammarGuard.Review {
        SureModel.review(typed, reply, doubts, of: everything)
    }

    /// The model is certain, and nothing is offered.
    private func assertStays(_ cases: [(typed: String, reply: String)], line: UInt = #line) {
        for (typed, reply) in cases { XCTAssertEqual(review(typed, reply).text, typed, "for \"\(reply)\"", line: line) }
    }

    // MARK: How far

    func testHowFarTwoWordsAre() {
        let cases: [(Reach, [(String, String)])] = [
            // Another form of the word, also one with the wrong ending, and a contraction: whatever letters they share
            (.sameWord, [("go", "went"), ("buyed", "bought"), ("dont", "don't"), ("well", "we'll"), ("is", "are")]),
            (.oneSlip, [("gardn", "garden"), ("gadren", "garden"), ("lamb", "lamp"), ("your", "you're")]),
            // Two slips by their letters, and the mix-up everybody knows
            (.oneSlip, [("there", "their"), ("write", "right"), ("rain", "reign")]),
            (.twoSlips, [("byicle", "bicycle"), ("fence", "fender"), ("there", "the")]),
            (.threeSlips, [("zebbrraa", "zebra"), ("wheilbbarow", "wheelbarrow")]),
            // Three slips leave nothing of a short word
            (.further, [("sock", "lamp"), ("ladder", "leader's"), ("cucumbre", "cabbage"), ("lantern", "lamp")]),
        ]
        for (reach, pairs) in cases {
            for (typed, proposed) in pairs { XCTAssertEqual(GrammarGuard.reach(from: typed, to: proposed), reach, "\(typed) -> \(proposed)") }
        }
    }

    func testSlipsAreCounted() {
        for (typed, meant, slips) in [
            ("", "", 0), ("", "abc", 3), ("abc", "", 3), ("lamp", "lamp", 0), ("lmap", "lamp", 1), ("lam", "lamp", 1), ("lampp", "lamp", 1), ("lomp", "lamp", 1),
            // Something comes between the two that changed places
            ("byicle", "bicycle", 2), ("ca", "abc", 2), ("sock", "lamp", 4),
        ] {
            XCTAssertEqual(GrammarGuard.slips(from: typed, to: meant), slips, "\(typed) -> \(meant)")
            XCTAssertEqual(GrammarGuard.slips(from: meant, to: typed), slips, "\(meant) -> \(typed)")
        }
    }

    /// The table: the further, the more is asked. Each change is kept at the limit of its class and reach, and dropped just
    /// below it.
    func testEveryReachHasItsLimit() throws {
        let cases: [(Class, Reach, typed: String, right: String, word: String)] = [
            (.unknownToKnown, .oneSlip, "we sat in the gardn", "we sat in the garden", "garden"),
            (.unknownToKnown, .twoSlips, "the byicle is red", "the bicycle is red", "bicycle"),
            (.unknownToKnown, .threeSlips, "we saw a zebbrraa there", "we saw a zebra there", "zebra"),
            (.unknownToKnown, .sameWord, "we buyed a lamp", "we bought a lamp", "bought"),
            (.otherWord, .oneSlip, "please writ a note", "please write a note", "write"),
            (.otherWord, .twoSlips, "we painted the fender", "we painted the fence", "fence"),
            (.otherWord, .further, "we bought a carnation at the fair", "we bought a carriage at the fair", "carriage"),
            (.meaningTurner, .oneSlip, "I do now know her", "I do not know her", "not"),
            (.meaningTurner, .twoSlips, "we sat by the door", "we sat on the door", "on"),
            (.meaningTurner, .further, "we waited for her", "we waited with her", "with"),
            (.wordForm, .sameWord, "she go to school by bus", "she goes to school by bus", "goes"),
        ]
        for (changeClass, reach, typed, right, word) in cases {
            let limit = standard[changeClass, reach], enough = review(typed, right, [word: min(1, limit + 0.001)]), tooLittle = review(typed, right, [word: limit - 0.001])
            XCTAssertEqual(enough.text, right)
            XCTAssertEqual(tooLittle.text, typed)
            for result in [enough, tooLittle] {
                XCTAssertEqual(result.changes.map(\.changeClass), [changeClass], typed)
                XCTAssertEqual(result.changes.map(\.reach), [reach], typed)
            }
            XCTAssertEqual(tooLittle.changes.map(\.reason), [.notSure], typed)
        }
    }

    func testTheFurtherTheMoreIsAsked() {
        for changeClass in [Class.unknownToKnown, .otherWord, .meaningTurner] {
            let limits = [Reach.oneSlip, .twoSlips, .threeSlips, .further].map { standard[changeClass, $0] }
            XCTAssertEqual(limits, limits.sorted(), changeClass.rawValue)
            XCTAssertLessThan(limits[0], limits[1], changeClass.rawValue)
        }
    }

    func testALimitForAReachAndForAWholeClass() {
        var table = GrammarGuard.Thresholds(table: [.otherWord: .init(0.5, [.further: 0.9])])
        XCTAssertEqual(table[.otherWord], 0.5)
        XCTAssertEqual(table[.otherWord, .further], 0.9)
        XCTAssertEqual(table[.otherWord, .twoSlips], 0.5, "the usual one where there is no other")
        XCTAssertEqual(table[.otherWord, nil], 0.5)
        XCTAssertEqual(table[.capital, .oneSlip], GrammarGuard.Thresholds.never)
        table[.otherWord] = 0.7
        XCTAssertEqual(Reach.allCases.map { table[.otherWord, $0] }, Reach.allCases.map { _ in 0.7 }, "turned as a whole")
    }

    /// Only a word put for another one has a reach.
    func testWhatHasNoReach() {
        for (typed, right) in [
            ("I want go home", "I want to go home"), ("we went to the the shop", "we went to the shop"), ("put it inthe box", "put it in the box"),
            ("the air port is closed", "the airport is closed"), ("the shop opens on monday", "the shop opens on Monday"),
        ] {
            let result = review(typed, right)
            XCTAssertEqual(result.text, right)
            XCTAssertEqual(result.changes.map(\.reach), [nil], typed)
        }
    }

    /// The writer's own letters are not far from themselves, whatever two words they make.
    func testASpaceInTheWrongPlaceIsNotFar() {
        for (typed, right) in [("fi xthe lamp", "fix the lamp"), ("bu tI went home", "but I went home"), ("i fI had a lamp", "if I had a lamp")] {
            let result = review(typed, right)
            XCTAssertEqual(result.text, right)
            XCTAssertEqual(result.changes.map(\.reach), [.sameWord, .sameWord], typed)
        }
    }

    /// A rare word that is right, and the everyday word the model knows better.
    func testARareWordThatIsRightStays() {
        for (typed, reply) in [
            ("the minaret is old", "the minute is old"), ("we saw the lamp beside the umbrella", "we saw the lamp beside the umbrage"),
            ("the fife is out of tune", "the fire is out of tune"), ("we ate a quince", "we ate a quiche"),
        ] {
            let result = review(typed, reply, of: 0.85)
            XCTAssertEqual(result.text, typed)
            XCTAssertEqual(result.changes.map(\.reason), [.notSure])
        }
        // One that no dictionary has, and the list points to several or to none
        assertStays([("we bought a mandoline for the kitchen", "we bought a mandate for the kitchen"), ("the glimbrel is on the shelf", "the glass is on the shelf")])
        XCTAssertEqual(review("the glimbrel is on the shelf", "the glass is on the shelf").changes.map(\.reason), [.notClose])
    }
}
