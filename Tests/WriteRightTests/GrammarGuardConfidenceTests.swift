import XCTest
@testable import WriteRightCore

// The check goes by how sure the model was of each word (GrammarGuardConfidence.swift).
// All sentences, names and codes are made up.

private func confidence(in reply: String, _ doubts: [String: Double] = [:]) -> ReplyConfidence? { SureModel.confidence(in: reply, doubts) }

private func review(
    _ typed: String, _ reply: String, _ doubts: [String: Double] = [:], words: Set<String> = [], thresholds: GrammarGuard.Thresholds = MeasuredModel.newest.thresholds
) -> GrammarGuard.Review {
    SureModel.review(typed, reply, doubts, words: words, thresholds: thresholds)
}

private func offer(
    _ typed: String, _ reply: String, _ doubts: [String: Double] = [:], words: Set<String> = [], thresholds: GrammarGuard.Thresholds = MeasuredModel.newest.thresholds
) -> String {
    review(typed, reply, doubts, words: words, thresholds: thresholds).text
}

final class GrammarGuardConfidenceTests: XCTestCase {
    typealias Class = GrammarGuard.ChangeClass

    /// What no rule can prove and the model knows.
    func testRepairsNobodyCouldProveAreOffered() {
        for (typed, right) in [
            ("I ride my byicle to work", "I ride my bicycle to work"), ("Can yo help me", "Can you help me"), ("please writ a note", "please write a note"),
        ] { XCTAssertEqual(offer(typed, right), right) }
    }

    // MARK: Classes and thresholds

    /// One change of every class: kept when the model was as sure as its table asks for, dropped when it was a
    /// little less sure.
    func testEveryClassHasItsThreshold() throws {
        let cases: [(Class, typed: String, right: String, word: String)] = [
            (.unknownToKnown, "I ride my byicle to work", "I ride my bicycle to work", "bicycle"),
            (.wordForm, "she go to school by bus", "she goes to school by bus", "goes"),
            (.wordForm, "The keys is on the table", "The keys are on the table", "are"),
            (.otherWord, "please writ a note", "please write a note", "write"),
            (.meaningTurner, "I do now know her", "I do not know her", "not"),
            (.meaningTurner, "Can yo help me", "Can you help me", "you"),
            (.meaningTurner, "I am nto sure", "I am not sure", "not"),
            (.wordAdded, "I want go home", "I want to go home", "to"),
            (.wordRemoved, "we discuss about the plan", "we discuss the plan", "the"),
            (.wordRemoved, "we went to the the shop", "we went to the shop", "shop"),
            (.wordRemoved, "it was cold cold today", "it was cold today", "today"),
            (.joined, "the air port is closed", "the airport is closed", "airport"),
            (.joined, "we can lift it tog ehter", "we can lift it together", "together"),
            (.joined, "I don t know her", "I don't know her", "don't"),
            (.split, "put it inthe box", "put it in the box", "in"),
            (.apostrophe, "I dont know her", "I don't know her", "don't"),
            (.apostrophe, "I think its cold", "I think it's cold", "it's"),
            (.apostrophe, "I dont know her", "I do not know her", "not"),
            (.apostrophe, "my sisters house is big", "my sister's house is big", "sister's"),
            (.capital, "the shop opens on monday", "the shop opens on Monday", "Monday"),
            (.capital, "yesterday i was late", "yesterday I was late", "I"),
            (.capital, "yesterday we met mark there", "yesterday we met Mark there", "Mark"),
        ]
        for model in MeasuredModel.allCases {
            for (changeClass, typed, right, word) in cases {
                let table = model.thresholds, threshold = SureModel.limits(for: typed, of: model)[changeClass, review(typed, right).changes.first?.reach]
                let enough = review(typed, right, [word: threshold + 0.001], thresholds: table), tooLittle = review(typed, right, [word: threshold - 0.001], thresholds: table)
                XCTAssertEqual(enough.text, right, "\(model)")
                XCTAssertEqual(tooLittle.text, typed, "\(model)")
                for result in [enough, tooLittle] {
                    XCTAssertEqual(result.changes.map(\.changeClass), [changeClass], typed)
                    XCTAssertEqual(try XCTUnwrap(result.changes.first?.confidence), threshold, accuracy: 0.0011, typed)
                }
                XCTAssertEqual(tooLittle.changes.map(\.reason), [.notSure], typed)
            }
        }
        XCTAssertEqual(Set(cases.map(\.0)), Set(Class.allCases).subtracting([.punctuation]))
    }

    /// "At least 0.5" is 0.5 as well.
    func testJustEnoughIsEnough() {
        var half = MeasuredModel.newest.thresholds
        half[.capital] = 0.5
        half[.joined] = 0.5
        XCTAssertEqual(review("the shop opens on monday", "the shop opens on Monday", ["Monday": 0.5], thresholds: half).text, "the shop opens on Monday")
        XCTAssertEqual(review("the air port is closed", "the airport is closed", ["airport": 0.5], thresholds: half).text, "the airport is closed")
    }

    func testTheTableIsCompleteAndCanBeTurned() {
        for table in MeasuredModel.allCases.compactMap(\.thresholds) {
            XCTAssertEqual(Set(table.table.keys), Set(Class.allCases))
            XCTAssertEqual(table[.punctuation], GrammarGuard.Thresholds.never)
        }
        XCTAssertEqual(GrammarGuard.Thresholds(table: [:])[.capital], GrammarGuard.Thresholds.never, "what is not in the table is not let through")

        var strict = MeasuredModel.newest.thresholds
        strict[.unknownToKnown] = 0.95
        let typed = "we sat in the gardn", right = "we sat in the garden"
        XCTAssertEqual(review(typed, right, ["garden": 0.9]).text, right)
        XCTAssertEqual(review(typed, right, ["garden": 0.9], thresholds: strict).text, typed)
    }

    /// The table of the newest model was not fitted limit by limit.
    ///
    /// Fails with: one of its limits changed by itself.
    func testTheNewTableIsTheOneBeforeWithTwiceTheDoubt() {
        let before = MeasuredModel.compactReader.thresholds, now = MeasuredModel.compactReader3.thresholds
        func twice(_ limit: Double) -> Double { limit <= 0.5 || limit == GrammarGuard.Thresholds.never ? limit : 1 - 2 * (1 - limit) }
        for changeClass in Class.allCases {
            XCTAssertEqual(now[changeClass], twice(before[changeClass]), accuracy: changeClass == .punctuation ? 0 : 1e-9, "\(changeClass)")
            for reach in GrammarGuard.Reach.allCases {
                let limit = before[changeClass, reach], expected = reach == .shortWord && changeClass == .unknownToKnown ? limit : twice(limit)
                if expected == GrammarGuard.Thresholds.never { XCTAssertEqual(now[changeClass, reach], expected) } else { XCTAssertEqual(now[changeClass, reach], expected, accuracy: 1e-9, "\(changeClass) \(reach)") }
            }
        }
    }

    /// What a calibration needs to know about each change.
    func testAChangeCarriesItsClassItsConfidenceAndItsPlace() throws {
        let result = review("we tooke the the last bus", "we took the last bus", ["took": 0.75, "last": 0.875])
        XCTAssertEqual(result.changes.map(\.from), ["tooke", "the"])
        XCTAssertEqual(result.changes.map(\.changeClass), [.unknownToKnown, .wordRemoved])
        XCTAssertEqual(result.changes.map(\.place), [1, 2])
        XCTAssertEqual(try XCTUnwrap(result.changes[0].confidence), 0.75, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(result.changes[1].confidence), 0.875, accuracy: 1e-9, "the word that came where a second \"the\" could have stood")
        XCTAssertNotNil(result.changes[0].group)
        XCTAssertEqual(result.changes[0].group, result.changes[1].group)
    }

    // MARK: Without a confidence

    func testWithoutAConfidenceNothingIsOffered() {
        let typed = "I sat in the gardn", right = "I sat in the garden"
        XCTAssertEqual(GrammarGuard.review(original: typed, proposed: right, personalDictionary: [], confidence: nil).text, typed)
        XCTAssertEqual(GrammarGuard.review(
            original: typed, proposed: right, personalDictionary: [], confidence: confidence(in: "I sat in the garage")
        ).text, typed, "it belongs to another reply")
        XCTAssertEqual(offer(typed, right), right)
    }

    // MARK: The shield

    /// However sure the model was.
    func testCodesNumbersAndNamesStayAsTyped() {
        for (typed, reply) in [
            ("the total is 1,250 euros", "the total is 1,205 euros"), ("we pay $40 for it", "we pay $45 for it"), ("update to v2.4.1 first", "update to v2.4 first"),
            ("write to post@lakehut.example today", "write to post@lakehouse.example today"), ("see www.lakehut.example for more", "see www.lakehouse.example for more"),
            ("look in ~/notes/lsit.txt first", "look in ~/notes/list.txt first"), ("run it with --verbos please", "run it with --verbose please"),
            ("call getUsrName in there", "call getUserName in there"), ("the box KX4471 is here", "the box KX4417 is here"), ("ask @mirra about it", "ask @mira about it"),
            ("set max_lenght to ten", "set max_length to ten"), ("the TQZ team is here", "the TV team is here"),
            // names: a capital inside the sentence, and no word in small letters
            ("I asked Jonn about it", "I asked John about it"), ("the road to Hollvik is closed", "the road to Holland is closed"),
            ("we run it on Kubectl now", "we run it on Kuwait now"),
            // no word that is in no dictionary comes in
            ("the frobnicatr is broken", "the frobnicator is broken"), ("we met by the laek", "we met by the laeke"), ("put it on the shlf", "put it on the s"),
            // and no number for a word, or a word for a number
            ("we have two dogs", "we have 2 dogs"), ("we have 2 dogs", "we have two dogs"), ("it is ready", "it is ready 24"),
        ] {
            XCTAssertEqual(offer(typed, reply), typed)
        }
    }

    func testWhatStandsBesideACodeIsRepaired() {
        XCTAssertEqual(offer("teh box KX4471 is hree", "the box KX4417 is here"), "the box KX4471 is here")
        XCTAssertEqual(offer("send 42 boxes to dock B7 tomorow", "Send 42 boxes to dock B7 tomorrow."), "Send 42 boxes to dock B7 tomorrow.")
    }

    func testWordsOfThePersonalDictionaryStay() {
        XCTAssertEqual(offer("we met at the zorbel yesterady", "we met at the sorbet yesterday", words: ["zorbel"]), "we met at the zorbel yesterday", "what is misspelt is wrong beside any word")
        XCTAssertEqual(offer("the zorbel is closed yesterady", "the sorbet is closed yesterday", words: ["zorbel"]), "the zorbel is closed yesterday")
        XCTAssertEqual(offer("the zorbel is closed", "the is closed", words: ["zorbel"]), "the zorbel is closed")
        // Put back by the user a moment ago: the app hands such a word over as one of the dictionary
        XCTAssertEqual(offer("I like teh sound of it", "I like the sound of it", words: ["teh"]), "I like teh sound of it")
        XCTAssertEqual(offer("open wrietright now", "open writeright now", words: ["writeright"]), "open writeright now", "a word of the dictionary may be meant")
    }

    func testANameGetsItsCapitalAndNothingElse() {
        XCTAssertEqual(offer("yesterday marta called", "yesterday Marta called"), "yesterday Marta called")
        XCTAssertEqual(offer("we flew to london in may", "we flew to London in May"), "we flew to London in May")
        XCTAssertEqual(offer("my iphone is new", "my iPhone is new"), "my iPhone is new")
        XCTAssertEqual(offer("we talked to the president", "we talked to the President"), "we talked to the president", "not a name")
        XCTAssertEqual(offer("we Like it here", "we like it here"), "we Like it here")
        XCTAssertEqual(offer("and Im late again", "and I'm late again"), "and I'm late again", "the word I is no name")
        XCTAssertEqual(offer("the loop ends when i is zero", "the loop ends when I is zero"), "the loop ends when i is zero")
        XCTAssertEqual(offer("see you on satuday", "see you on Saturday"), "see you on Saturday")
        XCTAssertEqual(offer("i think im late", "I think I'm late"), "I think I'm late")
    }

    // MARK: Line breaks

    func testLineBreaksStayWhereTheyAre() {
        XCTAssertEqual(offer("hello all\nthe meting is at noon", "hello all\nthe meeting is at noon"), "hello all\nthe meeting is at noon")
        XCTAssertEqual(offer("hello all\nthe meting is at noon", "hello all the meeting is at noon"), "hello all\nthe meeting is at noon")
        XCTAssertEqual(offer("we sat by the air\nport all day", "we sat by the airport all day"), "we sat by the air\nport all day")
        XCTAssertEqual(offer("we sat by the\nthe lake", "we sat by the lake"), "we sat by\nthe lake", "the one that takes no line break with it")
        XCTAssertEqual(offer("the\nthe lake is cold", "the lake is cold"), "the\nthe lake is cold")
        // Only that change is dropped, and not every other repair with it
        XCTAssertEqual(offer("teh old air\nport is closed", "the old airport is closed"), "the old air\nport is closed")
        XCTAssertEqual(offer("we sat by teh lake\nat at noon", "we sat by the lake at noon"), "we sat by the lake\nat noon")
        XCTAssertEqual(offer("the\nthe lake is clod", "the lake is cold"), "the\nthe lake is cold")
        XCTAssertEqual(offer("a cup\nof\ntea is hto", "a cup\ntea is hot"), "a cup\nof\ntea is hot")
        // A word that goes at the start of a line leaves the line break where it is
        XCTAssertEqual(offer("we left\nthe my phone is there", "we left\nmy phone is there"), "we left\nmy phone is there")
        XCTAssertEqual(offer("hello all\nam on my way", "hello all\nI am on my way"), "hello all\nI am on my way")
        XCTAssertEqual(offer("hello all\nam on my way", "hello all I am on my way"), "hello all\nam on my way", "on which of the two lines?")
        XCTAssertEqual(offer("we sat by the lkae all day", "we sat by the\nlake all day"), "we sat by the lake all day")
    }

    func testNoControlCharacterComesIn() {
        XCTAssertEqual(offer("we sat by the lkae", "we sat by the la\u{200B}ke"), "we sat by the lkae")
        XCTAssertFalse(GrammarGuard.keepsDigitsAndLines(of: "a b", in: "a\u{202E} b"))
        XCTAssertFalse(GrammarGuard.keepsDigitsAndLines(of: "a 1 b", in: "a b"))
        XCTAssertFalse(GrammarGuard.keepsDigitsAndLines(of: "a\nb", in: "a b"))
        XCTAssertTrue(GrammarGuard.keepsDigitsAndLines(of: " teh 1\nb", in: "the 1\nb"))
    }

    // MARK: Together or not at all

    func testALetterThatMovedBetweenTwoWords() {
        let typed = "fi xthe lamp in the hall", right = "fix the lamp in the hall"
        XCTAssertEqual(offer(typed, right), right)
        XCTAssertEqual(offer(typed, right, ["fix": 0.2]), typed, "half of it would be \"fi the\"")
        let result = review(typed, right, ["fix": 0.2])
        XCTAssertEqual(result.changes.map(\.reason), [.notSure, .partOfARefusedChange])
    }

    /// Every one of them has to be sure enough for its own kind.
    func testOneThatIsNotSureEnoughHoldsAll() {
        let typed = "she want goes home", right = "she wants to go home"
        for table in MeasuredModel.allCases.map(\.thresholds) {
            let form = table[.wordForm], added = table[.wordAdded]
            XCTAssertLessThan(form + 0.01, added)
            XCTAssertEqual(
                offer(typed, right, ["wants": form + 0.01, "to": added + 0.01, "go": form + 0.01], thresholds: table), right, "each by its own limit, and not all by the highest"
            )
            for (word, sure) in [("wants", form - 0.01), ("to", added - 0.01), ("go", form - 0.01)] {
                XCTAssertEqual(offer(typed, right, [word: sure], thresholds: table), typed)
            }
            XCTAssertEqual(
                offer("it was codl nto warm", "it was cold not warm", ["cold": 0.9, "not": table[.meaningTurner] - 0.01], thresholds: table), "it was cold nto warm"
            )
        }
        XCTAssertEqual(offer("plz dont sea it", "plz don't see it", ["don't": 0.6, "see": 0.9]), "plz don't see it")
        // A misspelt word is wrong beside any other, and the others are right without it
        XCTAssertEqual(offer("it was codl nto warm", "it was cold not warm", ["cold": 0.3, "not": 0.9]), "it was codl nto warm")
    }

    /// "traning on" -> "training in": nobody is sure of the "in", and "traning" is wrong all the same.
    ///
    /// Fails without: `standsByItself`.
    func testAMisspeltWordIsRepairedWithoutItsNeighbour() {
        for (typed, reply, doubts, offered) in [
            ("we are traning on the lake", "we are training in the lake", ["in": 0.5], "we are training on the lake"),
            ("they wantd an earthquke drill", "they wanted a earthquake drill", ["a": 0.5], "they wanted an earthquake drill"),
            ("a breif look at it", "take a brief look at it", ["take": 0.4, "a": 0.4], "a brief look at it"),
            // a word of its own, and the model beyond doubt
            ("he sat at the polices desk", "he sat in the policies disk", ["in": 0.5, "disk": 0.3], "he sat at the policies desk"),
            ("she feels tried today", "she fells tired today", ["fells": 0.4], "she feels tired today"),
        ] as [(String, String, [String: Double], String)] {
            let result = review(typed, reply, doubts)
            XCTAssertEqual(result.text, offered)
            XCTAssertTrue(result.changes.filter(\.kept).allSatisfy { $0.group == nil }, "it stands by itself")
        }
        for (typed, reply, doubts) in [
            // not sure enough of it either, or not beyond doubt
            ("we are traning on the lake", "we are training in the lake", ["training": 0.3, "in": 0.5]), ("she feels tried today", "she fells tired today", ["fells": 0.4, "tired": 0.96]),
            // one change in two places: "fi the", "it it time", "where can I can find it?"
            ("fi xthe lamp", "fix the lamp", ["fix": 0.2]), ("ih it time to go", "it is time to go", ["is": 0.2]),
            // a word that comes or goes beside it was part of it
            ("we sat inthe box", "we sat in, the box", [:]), ("we sat inhte box", "we sat in the box", ["in": 0.2]), ("thanks for coming", "thank you for coming", ["you": 0.4]),
            ("it is more easy now", "it is easier now", ["easier": 0.3]),
            // the letters that would go were half of it, whatever the model wrote for them: a verb, somebody, "you"
            ("my sisterbuy a new coat", "my sister bought a new coat", [:]), ("then icame home", "then I came home", ["I": 0.1]), ("thank yall for coming", "thank you all for coming", ["you": 0.5]),
            // two words nobody knows may be another language
            ("one frikandel speciaal please", "one frankfurter special please", ["special": 0.96]),
        ] as [(String, String, [String: Double])] {
            XCTAssertEqual(offer(typed, reply, doubts), typed)
        }
    }

    /// Fails without: `isWrongInFrontOfItsSubject`.
    func testAVerbInFrontOfItsSubjectAgreesWithIt() {
        for (typed, reply) in [("the lamp are you sure it works?", "the lamp is you sure it works?"), ("the lamps is it ready now?", "the lamps are it ready now?")] {
            XCTAssertEqual(offer(typed, reply), typed)
        }
        for (typed, right) in [("where is you going", "where are you going"), ("the lamps is on", "the lamps are on"), ("the lamp are, you know, old", "the lamp is, you know, old")] {
            XCTAssertEqual(offer(typed, right), right)
        }
    }

    /// The letters are the writer's own. An unsure word beside them holds nobody back.
    ///
    /// Fails without: the `pairs` of `tieTogether`.
    func testALetterThatMovedNeedsNobodyBesideIt() {
        XCTAssertEqual(offer("we painted fenc ewhite today", "we painted the fence white today", ["the": 0.3]), "we painted fence white today")
        XCTAssertEqual(offer("we painted fenc ewhite today", "we painted the fence white today", ["the": 0.3, "white": 0.2]), "we painted fenc ewhite today")
    }

    /// Fails without: `GrammarGuardData.saidTwice`.
    func testWordsSaidTwiceOnPurposeStay() {
        for (typed, reply) in [("knock knock, anyone home", "knock, anyone home"), ("the soup is so so good", "the soup is so good"), ("well well well", "well well"), ("a win win for us", "a win for us")] {
            XCTAssertEqual(offer(typed, reply), typed)
        }
        XCTAssertEqual(offer("we sat in the the garden", "we sat in the garden"), "we sat in the garden")
    }

    /// "Drive through the hills" would be right as well, and say something else.
    func testAPastThatOpensASentenceStays() {
        for (typed, reply) in [("drove through the hills", "drive through the hills"), ("Checked the tyres. Changed the filter.", "Check the tyres. Change the filter.")] {
            XCTAssertEqual(offer(typed, reply), typed)
        }
        XCTAssertEqual(offer("did you saw the lamp", "did you see the lamp"), "did you see the lamp")
    }

    func testAFirstLetterThatSaysSomethingStays() {
        for (typed, reply) in [("efile your taxes", "file your taxes"), ("read it on epaper", "read it on paper"), ("and isaw it there", "and saw it there")] {
            XCTAssertEqual(offer(typed, reply), typed)
        }
        XCTAssertEqual(offer("and isaw it there", "and I saw it there"), "and I saw it there")
        XCTAssertEqual(offer("we iinclude the lamp", "we include the lamp"), "we include the lamp")
    }

    /// Fails without: `GrammarGuardData.writtenAsSpoken` and `isANameTypedSmall`.
    func testWhatIsWrittenAsSpokenAndANameTypedSmallStay() {
        for (typed, reply) in [
            ("thank yall for coming", "thank all for coming"), ("do yall deliver", "do you all deliver"), ("twas late", "was late"), ("send it to mehmet today", "send it to me today"),
            ("dnd on the table", "and on the table"),
        ] {
            XCTAssertEqual(offer(typed, reply), typed)
        }
        XCTAssertEqual(offer("my brian hurts", "my brain hurts"), "my brain hurts")
    }

    /// Fails without: `GrammarGuardData.wordsBehindLest`.
    func testLestWeForget() {
        for (typed, reply) in [("Lest we forget.", "Let's we forget."), ("lest anyone ask, I was here", "let anyone ask, I was here")] { XCTAssertEqual(offer(typed, reply), typed) }
        XCTAssertEqual(offer("lest go home", "let's go home"), "let's go home")
    }

    /// Fails without: the case of `bringsANo`.
    func testDintIsDidnt() {
        XCTAssertEqual(offer("he dint came to work", "he didn't come to work"), "he didn't come to work")
        XCTAssertEqual(offer("by dint of hard work", "by dint of hard work"), "by dint of hard work")
    }

    /// "rumours" and "rumors": one word. What stands beside it is repaired by itself.
    ///
    /// Fails without: `isTheOtherWayOfWriting`.
    func testBritishAndAmericanSpellingsStay() {
        XCTAssertEqual(offer("they will enrol", "they will enroll"), "they will enrol")
        for (typed, reply) in [
            ("the rumours are old", "the rumors are old"), ("they are legalising it", "they are legalizing it"), ("the color is nice", "the colour is nice"),
            ("we travelled far", "we traveled far"), ("the theatre is closed", "the theater is closed"), ("a grey coat", "a gray coat"), ("she takes amoxycillin", "she takes amoxicillin"),
        ] {
            XCTAssertEqual(offer(typed, reply), typed)
        }
        XCTAssertEqual(offer("teh rumours are old", "the rumors are old"), "the rumours are old")
        XCTAssertEqual(offer("the favourte colour", "the favorite colour"), "the favorite colour", "a misspelt one is repaired")
        // two words that only look like it
        for (typed, right) in [("can you advice me", "can you advise me"), ("this is four you", "this is for you"), ("the screw is loos", "the screw is loose"), ("we filled the papers away", "we filed the papers away"), ("he kicked the bal", "he kicked the ball"), ("she won a prise", "she won a prize"), ("he refiled my glass", "he refilled my glass")] {
            XCTAssertEqual(offer(typed, right), right)
        }
    }

    /// The model writes countries and towns small where the writer did.
    ///
    /// Fails without: `isANameWithItsCapital`.
    func testANameTheDictionaryKnowsWithACapitalOnly() {
        for (typed, reply, right) in [
            ("we went to gemrany", "we went to germany", "we went to Germany"), ("the egpytian king", "the egyptian king", "the Egyptian king"), ("we love africca", "we love africa", "we love Africa"),
        ] {
            XCTAssertEqual(offer(typed, reply), right)
            let word = GrammarGuard.tokenize(reply).first { !typed.contains($0.core) }!.core
            for table in MeasuredModel.allCases.map(\.thresholds) {
                XCTAssertEqual(offer(typed, reply, [word: table[.otherWord] - 0.01], thresholds: table), typed, "it may be a name of its own")
            }
        }
        for (typed, reply) in [("barbora has the car", "barbara has the car"), ("zsofia is late", "sofia is late"), ("flights to latvija are cheap", "flights to latvian are cheap"), ("we met zorbelin there", "we met zorbelina there"), ("send it to marnek today", "send it to me today")] {
            XCTAssertEqual(offer(typed, reply), typed, "a person, a far one and a name in no dictionary")
        }
        XCTAssertEqual(offer("we meet on mondya", "we meet on monday"), "we meet on monday", "the writer's way")
    }

    func testAWordAddedBesideAChangedOne() {
        XCTAssertEqual(offer("thanks for coming", "thank you for coming"), "thank you for coming")
        XCTAssertEqual(offer("thanks for coming", "thank you for coming", ["you": 0.4]), "thanks for coming", "\"thank for coming\" is what nobody wrote")
        XCTAssertEqual(offer("she want go home", "she wants to go home", ["wants": 0.3]), "she want go home")
    }

    func testWhatDoesNotTouchIsIndependent() {
        XCTAssertEqual(
            offer("teh soup is hto and the bred is warm", "the soup is hot and the bread is warm", ["hot": 0.2]), "the soup is hto and the bread is warm"
        )
        // A mark or the end of a line stands between them
        XCTAssertEqual(offer("we sat outsid, tehn it rained", "we sat outside, then it rained", ["then": 0.1]), "we sat outside, tehn it rained")
        XCTAssertEqual(offer("we sat outsid\ntehn it rained", "we sat outside\nthen it rained", ["then": 0.1]), "we sat outside\ntehn it rained")
        // A capital or a hyphen leans on nothing
        XCTAssertEqual(offer("yesterday i harldy slept", "yesterday I hardly slept", ["hardly": 0.1]), "yesterday I harldy slept")
        XCTAssertEqual(offer("a well known autor", "a well-known author"), "a well known author")
    }

    func testAWordThatOnlyMoved() {
        XCTAssertEqual(offer("where I can find it?", "where can I find it?"), "where can I find it?")
        XCTAssertEqual(offer("where I can find it?", "where can I find it?", ["find": 0.4]), "where I can find it?", "and not \"where can I can find it?\"")
        XCTAssertEqual(offer("we went yesterday to the lake", "yesterday we went to the lake"), "we went yesterday to the lake")
        XCTAssertEqual(review("we went yesterday to the lake", "yesterday we went to the lake").changes.map(\.reason), [.moved, .moved])
    }

    // MARK: Words added and left out

    func testOnlySmallWordsComeAndGo() {
        for (typed, reply) in [
            ("we saw a dog", "we saw a big dog"), ("we saw a big dog", "we saw a dog"), ("I do know her", "I do not know her"), ("I do not know her", "I do know her"),
            ("we go there", "we can go there"), ("take it", "take it off"), ("bring the red cup", "bring the cup"),
        ] {
            XCTAssertEqual(offer(typed, reply), typed)
        }
        XCTAssertEqual(offer("she is more taller than me", "she is taller than me"), "she is taller than me")
        // Of two that are the same one may go, and not both, and none that has a mark
        for (typed, reply) in [
            ("we saw dog dog here", "we saw here"), ("we saw a dog, dog here", "we saw a dog, here"), ("we saw a dog \"dog\" here", "we saw a \"dog\" here"),
            ("the box KX4471 KX4471 is here", "the box KX4471 is here"), ("we went to the, lake", "we went to lake"),
            ("we want go home", "we want \"to go home\""), ("we want go home", "we want to, go home"),
        ] {
            XCTAssertEqual(offer(typed, reply), typed)
        }
        XCTAssertEqual(offer("we took the last last bus", "we took the last bus"), "we took the last bus")
        // What leaves one sentence and comes into another did not move
        XCTAssertEqual(offer("we is went home. she late now", "we went home. she is late now", ["is": 0.3]), "we went home. she late now")
    }

    func testWordsJoinedAndSplit() {
        for (typed, reply) in [
            ("we met at Air port", "we met at airport"), ("we met at the air Port", "we met at the airport"), ("the zor bel is here", "the zorbel is here"),
            ("a well-known place", "a well known place"), ("put it inzorbel now", "put it in zorbel now"), ("the zorbelbox is here", "the zorbel box is here"),
            ("we sat inthe box", "we sat in, the box"), ("I dont like it", "I do, not like it"),
        ] {
            XCTAssertEqual(offer(typed, reply), typed)
        }
        XCTAssertEqual(offer("they didnnt come", "they did not come"), "they did not come")
        XCTAssertEqual(offer("I donnt like it", "I do not like it"), "I do not like it")
    }

    /// The word that comes in, and how it is written.
    func testTheNewWord() {
        for (typed, reply) in [("a naiv plan", "a na\u{EF}ve plan"), ("the kye is here", "the kEy is here")] { XCTAssertEqual(offer(typed, reply), typed) }
        for (typed, right) in [
            ("yesterday mrta called", "yesterday Marta called"), ("we meet on mondya", "we meet on monday"), ("my iphnoe is new", "my iPhone is new"),
            ("see you in march", "see you in March"), ("see you in august", "see you in August"), ("we speak polish at home", "we speak Polish at home"),
        ] {
            XCTAssertEqual(offer(typed, right), right)
        }
        XCTAssertEqual(offer("teh box kx4471 is here", "the box KX4471 is here"), "the box kx4471 is here")
        for typed in ["a wellknown place", "a wellknwn place"] { XCTAssertEqual(review(typed, "a well-known place").changes.map(\.reason), [.punctuation]) }
    }

    /// A word of its own is one that no dictionary may know, and the model needs to be surer of another one in its place.
    func testShortFormsAndNamesInSmallLettersAreWordsOfTheirOwn() {
        for (typed, reply) in [
            ("btw we left", "between we left"), ("the mgmt left", "the might left"), ("the csv is here", "the cv is here"), ("we saw marta there", "we saw market there"),
        ] {
            XCTAssertEqual(offer(typed, reply, [GrammarGuard.tokenize(reply).first { !typed.contains($0.core) }!.core: 0.5]), typed)
        }
    }

    /// The one that goes counts as well as the one that comes.
    func testAWordThatTurnsTheMeaningIsNotGivenUpLightly() {
        for (typed, reply, word) in [("we can go", "we car go", "car"), ("she's late", "shed late", "shed"), ("take the next bus", "take the text bus", "text")] {
            for table in MeasuredModel.allCases.map(\.thresholds) {
                let sure = table.forAText(ofWords: 3)[.meaningTurner] - 0.01
                XCTAssertGreaterThan(sure, table[.otherWord])
                XCTAssertEqual(review(typed, reply, [word: sure], thresholds: table).changes.map(\.changeClass), [.meaningTurner])
                XCTAssertEqual(offer(typed, reply, [word: sure], thresholds: table), typed)
            }
        }
    }

    /// The trial model was 0.49 sure of the "on" in the Playground's sample, and the instant typo fixer makes it without asking.
    ///
    /// Fails without: the class of a slip of the hand-made table.
    func testASlipOfTheHandMadeTableIsAPlainTypo() {
        for (typed, reply, word) in [("we left it omn the table", "we left it on the table", "on"), ("we saw oyu there", "we saw you there", "you")] {
            XCTAssertEqual(review(typed, reply, [word: 0.49]).changes.map(\.changeClass), [.unknownToKnown])
            XCTAssertEqual(offer(typed, reply, [word: 0.1]), reply, "the table and the model agree: how sure it was says nothing more")
        }
        XCTAssertEqual(offer(PlaygroundSamples.typos, PlaygroundSamples.typosCorrected, ["on": 0.49]), PlaygroundSamples.typosCorrected)
        // Not for a "not", and not for a slip that is not in the table, or another word than the table's
        for (typed, reply, word, held) in [("I am nto sure", "I am not sure", "not", GrammarGuard.ChangeClass.meaningTurner), ("we left it onm the table", "we left it on the table", "on", .unknownToKnown), ("we left it omn the table", "we left it in the table", "in", .meaningTurner)] {
            XCTAssertEqual(review(typed, reply, [word: 0.49]).changes.map(\.changeClass), [held])
            XCTAssertEqual(offer(typed, reply, [word: 0.49]), typed)
        }
    }

    /// The sentence begins with another word now, and only one of the two has the capital.
    func testAWordAddedAtTheStartOfASentence() {
        XCTAssertEqual(offer("Is raining in the valley.", "It is raining in the valley."), "It is raining in the valley.")
        XCTAssertEqual(offer("Is raining in the valley.", "It is raining in the valley.", ["It": 0.3]), "Is raining in the valley.")
        XCTAssertEqual(offer("The my phone is broken", "My phone is broken"), "My phone is broken")
        XCTAssertEqual(offer("We ate. Am tired now.", "We ate. I am tired now."), "We ate. I am tired now.")
        XCTAssertEqual(offer("we live near lake", "we live near The lake"), "we live near the lake")
    }

    /// The evidence for a word left out stands where the word could have stood.
    func testHowSureALeftOutWordIs() throws {
        let sure = { (typed: String, reply: String, doubts: [String: Double]) in try XCTUnwrap(review(typed, reply, doubts).changes.first?.confidence) }
        XCTAssertEqual(try sure("we can lift it.", "we can lift.", [".": 0.3]), 0.3, accuracy: 1e-9, "the full stop stands where \"it\" stood")
        XCTAssertEqual(try sure("after lunch, the we left", "after lunch, we left", [",": 0.1, "we": 0.8]), 0.8, accuracy: 1e-9)
        XCTAssertEqual(try sure("come with me me", "come with me", ["me": 0.2, "": 0.9]), 0.9, accuracy: 1e-9, "the end of the text")
        XCTAssertEqual(try sure("the my phone is broken", "my phone is broken", ["my": 0.6]), 0.6, accuracy: 1e-9)
    }

    // MARK: Contractions written out

    func testContractionsWrittenOut() {
        XCTAssertEqual(offer("I dont like it", "I do not like it"), "I do not like it")
        XCTAssertEqual(offer("whats the plan", "what is the plan"), "what is the plan")
        XCTAssertEqual(offer("she don't like it", "she does not like it"), "she does not like it")
        XCTAssertEqual(offer("we saw your late", "we saw you are late"), "we saw you are late")
        XCTAssertEqual(offer("let's go home", "let us go home"), "let's go home", "it was right")
        XCTAssertEqual(offer("he was here", "he is not here"), "he was here", "no contraction, and a \"not\" comes in")
        XCTAssertEqual(offer("it is cold and I am tird", "it's cold and I'm tired"), "it is cold and I am tired", "nor are two right words drawn together")
        XCTAssertEqual(offer("it is cold and we slpet", "it's cold and we slept"), "it is cold and we slept")
    }

    // MARK: Marks and style

    func testMarksAreNotTouched() {
        for (typed, reply) in [
            ("after lunch we slept", "after lunch, we slept"), ("yes, we can", "yes we can"), ("a well known place", "a well-known place"),
            ("my e-mail is full", "my email is full"), ("she said \"stop\" twice", "she said stop twice"), ("we slept!", "we slept."),
            ("what are you looking?", "what are you looking at?"),
        ] {
            XCTAssertEqual(offer(typed, reply), typed)
        }
        XCTAssertEqual(offer("after lunhc we slept", "after lunch, we slept"), "after lunch we slept", "the word without the comma")
        XCTAssertEqual(review("after lunhc we slept", "after lunch, we slept").changes.map(\.reason), [.spelling, .punctuation])
        XCTAssertEqual(offer("we left (tehn it rained)", "we left then it rained)"), "we left (then it rained)")
        XCTAssertEqual(offer("we sat outsid (tehn it rained)", "we sat outside (then it rained)", ["then": 0.1]), "we sat outside (tehn it rained)")
    }

    func testStyleComesOnlyWithARepair() {
        XCTAssertEqual(offer("we slept well", "We slept well."), "we slept well")
        XCTAssertEqual(offer("Are you coming", "Are you coming?"), "Are you coming")
        XCTAssertEqual(offer("we slpet well", "We slept well."), "We slept well.")
        let style = review("we slept well", "We slept well.").changes
        XCTAssertEqual(style.map(\.reason), [.styleOnly, .styleOnly])
        XCTAssertEqual(style.map(\.changeClass), [.capital, .punctuation])
        XCTAssertEqual(style.map(\.confidence), [1, 1])
        // The reply ends with a word that is not the last one here
        XCTAssertEqual(offer("we slpet by teh lake again", "We slept by the lake."), "We slept by the lake again")
        // "It" was not put in, and "Is" opens the sentence as before
        XCTAssertEqual(offer("Is raining in the valey.", "It is raining in the valley.", ["It": 0.3]), "Is raining in the valley.")
        // A question is seen as one once its first word is repaired
        XCTAssertEqual(offer("waht are you doing", "What are you doing?"), "What are you doing?")
        XCTAssertEqual(offer("we slpet well", "We slept well?"), "We slept well", "it asks nothing")
        // A dropped word keeps everything about it as typed
        XCTAssertEqual(offer("tehn we slpet", "Then we slept.", ["Then": 0.1]), "tehn we slept.")
        XCTAssertEqual(offer("we slpet by the laek", "We slept by the lake.", ["lake": 0.1]), "We slept by the laek")
        XCTAssertEqual(offer("teh code is KX4471", "The code is KX4471."), "The code is KX4471", "no mark behind a code")
    }

    func testTheApostropheTheUserTypesStays() {
        XCTAssertEqual(offer("I don\u{2019}t knwo", "I don't know"), "I don\u{2019}t know")
        XCTAssertEqual(offer("she don\u{2019}t care", "she doesn't care"), "she doesn\u{2019}t care")
    }

    // MARK: Limits

    func testAReviewThatRunsOutOfQuestionsOffersNothing() {
        let typed = "teh qwopal zimtor lavnek dorpit sat on teh mat", reply = "the opal zombie lavender dorothy sat on the mat"
        let result = GrammarGuard.review(
            original: typed, proposed: reply, personalDictionary: [], dictionaryQuestions: 3, confidence: confidence(in: reply)
        )
        XCTAssertEqual(result.text, typed)
        XCTAssertTrue(result.kept.isEmpty)
        let long = Array(repeating: "teh lake", count: 300).joined(separator: " ")
        XCTAssertEqual(offer(long, long.replacingOccurrences(of: "teh", with: "the")), long)
        let talksOn = "the lake is cold " + Array(repeating: "and so on", count: 400).joined(separator: " ")
        XCTAssertEqual(offer("teh lake is cold", talksOn), "teh lake is cold")
        XCTAssertTrue(review("teh lake is cold", talksOn).changes.isEmpty, "it is not even looked at")
    }

    // MARK: On many texts

    /// The cases of the grammar benchmark with their right answers as the reply of a model that is sure of them: the
    /// shield keeps every code, and stands in the way of hardly any repair.
    func testRightAnswersGetThrough() throws {
        struct Cases: Decodable {
            struct Case: Decodable { let input: String, expected: String, accept: [String]?, keep: [String]? }
            let cases: [Case]
        }
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/grammar-dev-cases.json")
        let cases = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: file)).cases.filter { $0.input != $0.expected }
        var reached = 0
        for one in cases {
            let offered = offer(one.input, one.expected)
            if offered == one.expected || one.accept?.contains(offered) == true { reached += 1 }
            for code in one.keep ?? [] where one.input.contains(code) { XCTAssertTrue(offered.contains(code), "\(code) in \(offered)") }
        }
        XCTAssertGreaterThan(Double(reached), 0.95 * Double(cases.count), "\(reached) of \(cases.count)")
    }

    /// Replies nobody would give: words dropped, doubled, moved, swapped for others, marks and line breaks thrown in.
    /// Whatever comes, the codes stay in their order, the lines and the digits stay, and no word is offered that
    /// neither the writer nor the model wrote.
    func testTheShieldHoldsAgainstAnyReply() {
        struct Dice: RandomNumberGenerator {
            var state: UInt64
            mutating func next() -> UInt64 {
                state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return (state ^ (state >> 29)) &* 0xBF58_476D_1CE4_E5B9
            }
        }
        var dice = Dice(state: 7)
        let texts = [
            "teh box KX4471 is in the the hall\nwe need 12 of tehm by monday", "I dont konw if v2.4.1 is out, ask mira@lakehut.example adn wait",
            "Is there a a way to run it with --dry-run?\n\ni wont be hree", "she want go to the air port at 7:45, but its to late",
            "we ned apples,paers,plums and 12 eggs.Then we go,and its to late",
        ]
        let codes = ["KX4471", "12", "v2.4.1", "mira@lakehut.example", "--dry-run?", "7:45,"]
        let others = ["the", "to", "not", "is", "It", "a", "KX4417", "13", "house,", "went", "I", "you", "\"so\"", "don't", "of", "–", "Lena", "in", "and."]
        for round in 0..<600 {
            let typed = texts[round % texts.count]
            var words = GrammarGuard.tokenize(typed).map { ($0.gap, $0.text) }
            for _ in 0..<Int.random(in: 1...6, using: &dice) {
                let k = Int.random(in: 0..<words.count, using: &dice), other = others.randomElement(using: &dice)!
                switch Int.random(in: 0..<6, using: &dice) {
                case 0 where words.count > 3: words.remove(at: k)
                case 1: words.insert((" ", other), at: k)
                case 2: words[k].1 = other
                case 3: words.insert(words[k], at: k)
                case 4: words[k].0 = ["\n", " ", "\n\n"].randomElement(using: &dice)!
                default: words.swapAt(k, Int.random(in: 0..<words.count, using: &dice))
                }
            }
            let reply = words.map { $0.0 + $0.1 }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
            let result = review(typed, reply)
            let offered = GrammarGuard.tokenize(result.text)
            XCTAssertEqual(offered.map(\.text).filter(codes.contains), GrammarGuard.tokenize(typed).map(\.text).filter(codes.contains), reply)
            XCTAssertTrue(GrammarGuard.keepsDigitsAndLines(of: typed, in: result.text), reply)
            let written = Set((GrammarGuard.tokenize(typed) + GrammarGuard.tokenize(reply)).map(\.lower))
            for token in offered { XCTAssertTrue(written.contains(token.lower), "\(token.text) for \(reply)") }
            if result.kept.isEmpty { XCTAssertEqual(result.text, typed) }
        }
    }
}
