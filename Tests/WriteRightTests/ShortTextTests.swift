import XCTest
@testable import WriteRightCore

/// The check by confidence for what people write in a chat: one word, or a line of a few (GrammarGuardShortText.swift).
/// All lines and names are made up.
final class ShortTextTests: XCTestCase {
    private let tables = [GrammarGuard.Thresholds.standard, .compactReader, .largeReader]

    private func offer(_ typed: String, _ reply: String, sure: Double = 1, _ thresholds: GrammarGuard.Thresholds = .standard) -> String {
        SureModel.review(typed, reply, of: sure, thresholds: thresholds).text
    }

    private func isSent(_ text: String) -> Bool { GrammarGuard.hasSomethingToRead(text, personalDictionary: ["zimtor"]) }

    // MARK: One word

    /// Fails without: `isOneUnknownWord`, in the question whether a text is sent and in the check.
    func testASingleMisspeltWordIsPutRight() {
        for (typed, right) in [("definatly", "definitely"), ("Tommorow", "Tomorrow"), ("intresting", "interesting"), ("relaly?", "really?"), ("awsome", "awesome"), ("agian", "again")] {
            XCTAssertTrue(isSent(typed), typed)
            for table in tables { XCTAssertEqual(offer(typed, right, table), right) }
        }
    }

    private func offer(_ typed: String, _ reply: String, _ thresholds: GrammarGuard.Thresholds) -> String { offer(typed, reply, sure: 1, thresholds) }

    /// A first name or a surname with an initial is the most usual login there is, and the model takes the initial for a slip.
    ///
    /// Fails with `edgeSlip` ("johnb") or `shortWord` ("timw") in `limitForOneWord`, and without `isAnInitialAndAWord` ("lcook").
    func testALoginStays() {
        for (typed, reply) in [
            ("johnb", "john"), ("daveb", "dave"), ("danm", "dan"), ("markw", "mark"), ("timw", "time"), ("jimw", "jim"), ("Johnb", "John"),
            ("wsmith", "smith"), ("rgreen", "green"), ("lcook", "look"), ("whill", "will"), ("lbush", "blush"), ("Wsmith", "Smith"),
        ] {
            for table in tables { XCTAssertEqual(offer(typed, reply, table), typed) }
        }
        XCTAssertTrue(isSent("johnb"), "the check decides, not how many letters it has")
        // With a word beside it that is right, it is a slip like any other
        XCTAssertEqual(offer("a beautifull day", "a beautiful day"), "a beautiful day")
    }

    /// Codes, short ones, words of the person's own, words with a capital inside and names with an initial are not even asked about. Fails
    /// without: each of the conditions in `isOneUnknownWord`.
    func testWhatIsNotSent() {
        for text in ["KX4471", "zimtor", "xqz", "webAdmin", "zim-tor", "KX4471 xzimtor", "wsmith", "lcook", "whill", "lbush", "Rgreen"] { XCTAssertFalse(isSent(text), text) }
    }

    /// A name for a machine, a person or a dish. Fails without: each of the conditions in `limitForOneWord`, and the one word of a text in
    /// `isAName` ("Thuy", whom the dictionary knows).
    func testANameStaysHoweverSureTheModelWas() {
        for (typed, reply) in [
            ("buildbox", "build box"), ("buildbox", "building"), ("Solveig", "Solving"), ("solveig", "solve"), ("Thuy", "They"), ("bulgogi", "bulgarian"), ("rendang", "rendering"),
        ] {
            for table in tables { XCTAssertEqual(offer(typed, reply, table), typed) }
        }
    }

    /// One slip, and the model has to be as sure as `alone` says. The spell checker's nearest spelling needs nobody to be sure.
    ///
    /// Fails without: `alone` in `limitForOneWord`.
    func testHowSureTheModelHasToBeOfASingleWord() {
        for table in tables {
            XCTAssertGreaterThan(table.alone, table[.unknownToKnown])
            XCTAssertEqual(offer("awsome", "awesome", sure: table.alone - 0.01, table), "awsome")
            XCTAssertEqual(offer("awsome", "awesome", sure: table.alone + 0.01, table), "awesome")
            // With a word beside it that is right, less is enough
            XCTAssertEqual(offer("awsome idea", "awesome idea", sure: table.alone - 0.01, table), "awesome idea")
            XCTAssertEqual(offer("tommorow", "tomorrow", sure: 0.1, table), "tomorrow")
        }
    }

    // MARK: A few words

    /// "see you than": two words everybody mixes up. In a longer line the limit is the usual one.
    ///
    /// Fails without: `Thresholds.short`, `forAText(ofWords:)` and `Reach.mixedUp`.
    func testWordsThatAreMixedUpInAShortLine() {
        for table in tables {
            let short = table.forAText(ofWords: 4)[.meaningTurner, .mixedUp], usual = table[.meaningTurner, .mixedUp], between = (short + usual) / 2
            XCTAssertLessThan(short, usual)
            for (typed, right) in [("see you than", "see you then"), ("to late", "too late"), ("that's there house", "that's their house")] {
                XCTAssertEqual(offer(typed, right, sure: between, table), right)
                XCTAssertEqual(offer(typed, right, sure: short - 0.01, table), typed)
            }
            XCTAssertEqual(offer("we can all see you than", "we can all see you then", sure: between, table), "we can all see you than")
            // One slip apart, and no mix-up: "np" is no "no"
            XCTAssertEqual(offer("me neither", "I neither", sure: between, table), "me neither")
            XCTAssertEqual(offer("we do now know", "we do not know", sure: between, table), "we do now know")
        }
    }

    /// A table that was fitted to short lines may name one reach, and the others stay as they are.
    func testWhatIsNotNamedForAShortLineStays() {
        var table = GrammarGuard.Thresholds(table: [.otherWord: .init(0.9, [.further: 0.99]), .wordForm: .init(0.8)])
        table.short = [.otherWord: .init(0.7, [.twoSlips: 0.8]), .wordAdded: .init(0.6)]
        let short = table.forAText(ofWords: GrammarGuard.mostWordsOfAShortLine)
        XCTAssertEqual([short[.otherWord], short[.otherWord, .twoSlips], short[.otherWord, .further], short[.wordForm], short[.wordAdded]], [0.7, 0.8, 0.99, 0.8, 0.6])
        XCTAssertEqual(table.forAText(ofWords: GrammarGuard.mostWordsOfAShortLine + 1), table)
    }

    /// No word of the line is in the dictionary, and "gg" or "lol" can be read all the same. A word nobody can read may belong to another
    /// language. Fails without: `isInUse` in `decide`.
    func testAMisspeltWordBesideAShortForm() {
        XCTAssertEqual(offer("gg everyoen", "gg everyone"), "gg everyone")
        XCTAssertEqual(offer("frikandel everyoen", "frikandel everyone"), "frikandel everyoen")
    }

    /// Fails without: `isDrawnOut` in the check.
    func testWhatIsDrawnOutOnPurposeStays() {
        for (typed, reply) in [("yeahh", "yeah"), ("heyyy you", "hey you"), ("that is soooo good", "that is so good"), ("Yeahh we can", "Yeah we can")] {
            for table in tables { XCTAssertEqual(offer(typed, reply, table), typed) }
        }
        XCTAssertEqual(offer("a beautifull day", "a beautiful day"), "a beautiful day")
        XCTAssertEqual(offer("a goodd day", "a good day"), "a good day", "nobody can hold a d")
        XCTAssertFalse(GrammarGuard.isDrawnOut("yeah"))
        XCTAssertFalse(GrammarGuard.isDrawnOut("yeahs"))
    }
}
