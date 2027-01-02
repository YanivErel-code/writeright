import XCTest
@testable import WriteRightCore

/// Two parts of the app have something to say about the same key: which of them acts, and that neither spoils what the other relies on.
/// All sentences are made up.
final class TwoAtOnceTests: XCTestCase {
    /// Makes of a word what a test wrote down, whatever stands around it, and writes the word behind it as it was typed.
    private final class Reader: ReplyReading {
        var isReady = true, serverStart = "1"
        var secondLook: SecondLook.Limits? = SecondLook.Limits(none: 0.5, some: 0.5, much: 0.5, split: 0.5)
        var makes: [String: String] = [:]
        private(set) var asked: [String] = []

        func reply(to word: SecondLook.Word, deadline: DispatchTime) -> SecondLook.Reply? {
            asked.append(word.sentence)
            let text = (word.front.isEmpty ? "" : " ") + (makes[word.typed] ?? word.typed) + word.behind
            return SecondLook.Reply(pieces: [.init(text: text, logprob: -0.01)], isWhole: true)
        }
    }

    private let terminal = "com.apple.Terminal"

    /// - Parameter sure: what the instant fixer makes of a word. It leaves every other one.
    private func typist(app: String = "com.example.chat", sure: [String: String] = [:], makes: [String: String] = [:]) throws -> (Typist, Reader) {
        let name = "writeright-two-\(UUID().uuidString)", defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        let typist = Typist(settings: AppSettings(defaults: defaults), app: app), reader = Reader()
        typist.corrector.wordJudge = ScriptedJudge(confirm: { word, _, typed in sure[typed] == word ? .sure(word) : .notSure }) { words, _ in
            words.first { sure.values.contains($0) }.map { .sure($0) } ?? .notSure
        }
        reader.makes = makes
        typist.secondLook = SecondLook(reader: reader, pauseAfterFailure: 0)
        return (typist, reader)
    }

    // MARK: A mark behind the last word, and a second look at the one in front (in a terminal)

    /// The model is asked about the words and not about the mark, and the mark is typed anew with them, at Space and at Return.
    ///
    /// Fails without: the marks in the fix that `secondLook` makes.
    func testTheWordInFrontOfOneWithAMark() throws {
        for mark in ["?", ".", ",", "!"] {
            let (typist, reader) = try typist(app: terminal, makes: ["compnies": "companies"])
            typist.type("have you met the compnies there\(mark) ")
            XCTAssertEqual(typist.field, "have you met the companies there\(mark) ")
            XCTAssertEqual(typist.buffer.text, typist.field)
            XCTAssertEqual(reader.asked, ["have you met the compnies there"])
            XCTAssertEqual(typist.lastKeys?.back, "compnies there\(mark)")
            typist.delete()
            XCTAssertEqual(typist.field, "have you met the compnies there\(mark) ")
            typist.type("x")
            XCTAssertEqual(typist.field, "have you met the compnies there\(mark) x")

            let (sent, _) = try self.typist(app: terminal, makes: ["compnies": "companies"])
            sent.type("have you met the compnies there\(mark)")
            sent.pressReturn(sendsTheMessage: true)
            XCTAssertEqual(sent.lastLine, "have you met the companies there\(mark)")
        }
    }

    /// An editor in the terminal began a new line in front of the last word, and further up the same words stand in one piece without the mark.
    ///
    /// Fails without: the marks in what `standsInOnePiece` looks for.
    func testTheMarkBelongsToWhatTheTerminalShowsInOnePiece() throws {
        let line = "have you met the compnies there? "
        let (typist, reader) = try typist(app: terminal, makes: ["compnies": "companies"])
        typist.screen = { "we met the compnies there today\n> " + $0.replacingOccurrences(of: "compnies there", with: "compnies\n    there") }
        typist.type(line)
        XCTAssertEqual(typist.field, line)
        XCTAssertEqual(reader.asked, [])
    }

    /// Both words were changed, the one with the mark first. It keeps its place when the one in front of it changes its length.
    ///
    /// Fails without: the fix told to `wordInFrontChanged` without its marks.
    func testTheWordWithTheMarkKeepsItsPlace() throws {
        // (few enough keys for a second look in a terminal)
        let (typist, _) = try typist(app: terminal, sure: ["therre": "there"], makes: ["thos": "those"])
        typist.type("have you met thos therre so? g")
        XCTAssertEqual(typist.fixes, ["therre>there", "thos>those"])
        XCTAssertEqual(typist.field, "have you met those there so? g")
        typist.delete("there so? g".count)
        typist.type("therre so? yes ")
        XCTAssertEqual(typist.field, "have you met those therre so? Yes ")
    }

    // MARK: A fix of the sentence by itself, and what the person put back

    /// - Parameter makes: what the check of the sentence makes of a word, whatever stands around it.
    private func sentences(_ makes: [String: String], sure: Double = 0.999) -> (String) -> GrammarCheckResult? {
        { text in
            SentenceByItselfTests.answer(text, text.split(separator: " ", omittingEmptySubsequences: false).map { makes[String($0)] ?? String($0) }.joined(separator: " "), sure: sure)
        }
    }

    /// Fails without: `cameBack` in `SentenceByItself.fix`.
    func testAWordPutBackStaysInTheSentenceToo() throws {
        for app in ["com.example.chat", terminal] {
            // Taken back with Delete, or typed again in its place
            for isTypedAgain in [false, true] {
                let (typist, _) = try typist(app: app, sure: ["therre": "there"])
                typist.sentences = sentences(["therre": "there", "it": "is"])
                typist.type("So the key was therre ")
                XCTAssertEqual(typist.field, "So the key was there ")
                if isTypedAgain {
                    typist.type("a")
                    typist.delete("re a".count)
                    typist.type("rre ")
                } else {
                    typist.delete()
                }
                typist.type("but it not on the hook ")
                XCTAssertEqual(typist.field, "So the key was therre but is not on the hook ", "\(app) \(isTypedAgain)")
                typist.pressReturn()
                XCTAssertEqual(typist.lastLine, "So the key was therre but is not on the hook ")
            }
        }
    }

    /// Fails without: `remember` in `noteSentenceFix` and in `noteSentenceUndo`.
    func testWhatWasPutBackInTheSentenceStaysForTheFixOfAWordToo() throws {
        for isTypedAgain in [false, true] {
            let (typist, _) = try typist(makes: ["compnies": "companies"])
            typist.sentences = sentences(["compnies": "companies"])
            typist.secondLook = nil
            typist.type("So we met compnies ")
            XCTAssertEqual(typist.fixes, ["compnies>companies"])
            if isTypedAgain {
                typist.type("a")
                typist.delete("anies a".count)
                typist.type("nies ")
            } else {
                typist.delete()
            }
            let reader = Reader()
            reader.makes = ["compnies": "companies"]
            typist.secondLook = SecondLook(reader: reader, pauseAfterFailure: 0)
            typist.type("there and here ")
            typist.pressReturn()
            XCTAssertEqual(typist.lastLine, "So we met compnies there and here ", "\(isTypedAgain)")
        }
    }

    /// A word the person put back is not changed again on that line by any other kind of fix, neither while typing nor at Return.
    private enum Way: CaseIterable { case delete, deleteAndAMark, typedAgain }

    /// The last word behind "the" was just changed.
    private func putBack(_ word: String, by way: Way, in typist: Typist) {
        switch way {
        case .delete: typist.delete()
        case .deleteAndAMark:
            typist.delete(2)
            typist.type(".")
        case .typedAgain:
            typist.type("a")
            while !typist.field.hasSuffix(" the ") { typist.delete() }
            typist.type(word + " ")
        }
    }

    /// The instant fixer changed it, and the sentence has the same to say: at Return, a word later, and after it was typed again.
    ///
    /// Fails without: `cameBack` in `SentenceByItself.fix`.
    func testAWordPutBackIsLeftByTheSentence() throws {
        for (word, meant) in [("compny", "company"), ("recieve", "receive")] {
            for app in ["com.example.chat", terminal] {
                // (a full stop closes the word for the instant fixer once more everywhere but in a terminal)
                // (and a slip of its own list that is typed again it changes itself once more, until it was clearly put back)
                for way in Way.allCases where way == .delete || way == .deleteAndAMark && app == terminal || way == .typedAgain && word == "compny" {
                    for rest in ["", "today", "one and the other"] where way != .deleteAndAMark || rest.isEmpty {
                        let (typist, _) = try typist(app: app, sure: [word: meant], makes: [word: meant])
                        typist.limits = MeasuredModel.newest.sureFixes
                        typist.sentences = sentences([word: meant, word + ".": meant + "."], sure: 0.9999)
                        typist.type("We met at the \(word) ")
                        XCTAssertEqual(typist.fixes, ["\(word)>\(meant)"])
                        putBack(word, by: way, in: typist)
                        typist.type(rest)
                        typist.pressReturn(sendsTheMessage: true)
                        XCTAssertEqual(typist.lastLine, "We met at the \(word)" + (way == .deleteAndAMark ? "." : " " + rest), "\(app) \(way) \(rest)")
                        XCTAssertEqual(typist.fixes.count, 1)
                    }
                }
            }
        }
    }

    /// However long ago on the line that was, and also when a later fix came too late to be made.
    ///
    /// Fails without: `keep` in `noteUndo` and in `review`, and `butNotWhatWasPutBack`.
    func testAWordPutBackStaysUntilTheLineEnds() throws {
        for way in [Way.delete, .typedAgain] {
            for waits in [true, false] {
                let (typist, _) = try typist(sure: ["compny": "company", "therre": "there"])
                typist.limits = MeasuredModel.newest.sureFixes
                typist.type("We met at the compny ")
                putBack("compny", by: way, in: typist)
                if waits {
                    typist.wait(RejectionMemory.lifetime + 1)
                } else {
                    typist.nextFixComesTooLate = true
                    typist.type("and therre ")
                }
                typist.sentences = sentences(["compny": "company"], sure: 0.9999)
                typist.type("so late ")
                typist.pressReturn(sendsTheMessage: true)
                XCTAssertEqual(typist.fixes, ["compny>company"], "\(way) \(waits)")
                // It is the word of that line
                typist.type("And the other compny was late ")
                XCTAssertEqual(typist.fixes.last, "compny>company")
                XCTAssertEqual(typist.field, "And the other company was late ")
            }
        }
    }

    /// In front of Return the instant fixer and the second look leave it as well.
    ///
    /// Fails without: `cameBack` in `wordCameBack`.
    func testAWordPutBackLongAgoStaysAtReturn() throws {
        for app in ["com.example.chat", terminal] {
            for rest in ["", "there"] {
                let (typist, _) = try typist(app: app, sure: ["compny": "company"])
                typist.type("We met at the compny ")
                typist.delete()
                typist.wait(RejectionMemory.lifetime + 1)
                if rest.isEmpty { typist.delete() }
                let reader = Reader()
                reader.makes = ["compny": "company"]
                typist.secondLook = SecondLook(reader: reader, pauseAfterFailure: 0)
                typist.type(rest)
                typist.pressReturn(sendsTheMessage: true)
                XCTAssertEqual(typist.lastLine, "We met at the compny" + (rest.isEmpty ? "" : " " + rest), app)
            }
        }
    }

    /// What Delete took back from the sentence stays for the second look on the whole line, and behind the same word for the instant fixer too,
    /// until WriteRight quits.
    ///
    /// Fails without: `cameBack` in `decideEarlier`, both `keep` in `noteSentenceUndo`, `isLeftInTheSentence` in `decide`, and `keep` in
    /// `noteSentenceFix` for the one that is typed again.
    func testWhatWasPutBackInTheSentenceIsLeftByTheOthers() throws {
        for app in ["com.example.chat", terminal] {
            for isTypedAgain in [false, true] {
                let (typist, reader) = try typist(app: app, makes: ["compnies": "companies"])
                reader.isReady = false
                typist.pace = .together(beforeReturn: 0)
                let all = sentences(["compnies": "companies"])
                typist.sentences = { $0.hasSuffix("compnies") ? nil : all($0) }
                typist.type("So we met compnies there ")
                XCTAssertEqual(typist.fixes, ["compnies>companies"])
                if isTypedAgain {
                    typist.wait(RejectionMemory.lifetime + 1)
                    typist.delete("anies there ".count)
                    typist.type("nies there ")
                } else {
                    typist.delete()
                    typist.wait(RejectionMemory.lifetime + 1)
                }
                reader.isReady = true
                typist.type("are ")
                XCTAssertEqual(typist.field, "So we met compnies there are ", "\(app) \(isTypedAgain)")
                if !isTypedAgain { typist.type("other compnies so ") }
                typist.pressReturn(sendsTheMessage: true)
                XCTAssertEqual(typist.fixes.count, 1, "\(app) \(isTypedAgain)")
            }
        }
        let (typist, _) = try typist(sure: ["therre": "there"])
        typist.settings.liveTypoAutoCorrect = false
        typist.sentences = sentences(["therre": "there"])
        typist.type("So the key was therre ")
        typist.delete()
        typist.pressReturn(sendsTheMessage: true)
        typist.settings.liveTypoAutoCorrect = true
        typist.type("And it was therre so it is therre ")
        XCTAssertEqual(typist.field, "And it was therre so it is there ")
    }

    /// A line with the same slip, typed a second time after the first was sent, is a new one.
    func testTheNextLineIsANewOne() throws {
        let (typist, _) = try typist()
        typist.sentences = sentences(["it": "is"])
        for _ in 0..<2 {
            typist.type("So the key it not here ")
            typist.pressReturn()
            XCTAssertEqual(typist.lastLine, "So the key is not here ")
        }
    }

    /// The sentence changes two words in front of one that was fixed and put back. It is known in its new place, and after Delete in its old one.
    ///
    /// Fails without: `wordInFrontChanged` in `noteSentenceFix`, `wordInFrontCameBack` in `noteSentenceUndo`.
    func testThePlacesOfTheWordsBehindGoAlong() throws {
        for isTakenBack in [false, true] {
            let (typist, _) = try typist(sure: ["therre": "there"])
            typist.type("So them keys it now therre ")
            typist.sentences = sentences(["them": "the", "it": "are"])
            typist.type("or ")
            XCTAssertEqual(typist.field, "So the keys are now there or ")
            if isTakenBack { typist.delete() } else { typist.wait(5) }
            typist.sentences = nil
            typist.delete("re or ".count)
            typist.type("rre ok ")
            XCTAssertEqual(typist.field, isTakenBack ? "So them keys it now therre ok " : "So the keys are now therre ok ")
        }
    }

    // MARK: A program in a terminal that takes the keys at once, and one that takes one at a time

    /// Fails without: `pace` in `SentenceByItself.isShortEnough` and in `WordLearner.secondLook`.
    func testWhatFitsIntoTheTime() throws {
        for (pace, goesIn) in [(KeyPace.together(beforeReturn: 0), true), (.oneByOne(inPieces: true), true), (.oneByOne(inPieces: false), false)] {
            let (typist, _) = try typist(app: terminal)
            typist.pace = pace
            typist.type("So the key it not hanging")
            typist.sentences = sentences(["it": "is"])
            typist.type(" ")
            XCTAssertEqual(typist.fixes, goesIn ? ["it>is"] : [], "\(pace)")

            let (another, _) = try self.typist(app: terminal, makes: ["compnies": "companies"])
            another.pace = pace
            another.type("we met the compnies everywhere ")
            XCTAssertEqual(another.fixes, goesIn ? ["compnies>companies"] : [], "\(pace)")
        }
    }

    // MARK: The same word at the same moment

    /// The word fix and the second look come first. What the sentence says to the same word is then an answer about an older text.
    func testTheWordComesFirst() throws {
        for app in ["com.example.chat", terminal] {
            let (typist, _) = try typist(app: app, makes: ["compnies": "companies"])
            typist.pace = .together(beforeReturn: 0)
            typist.lettersUntilTheAnswer = 2
            typist.type("So it met compnies")
            typist.sentences = sentences(["compnies": "companions", "it": "is"])
            typist.type(" ")
            XCTAssertEqual(typist.fixes, [], "the answer is not there yet")
            typist.type("here ")
            XCTAssertEqual(typist.fixes, ["compnies>companies"], "one change for a key")
            typist.type("now ")
            XCTAssertEqual(typist.field, "So is met companies here now ", app)
            XCTAssertEqual(typist.buffer.text, typist.field)
        }
    }

    /// Return with all three waiting: the last word, the one in front of it, and what is certain in the sentence.
    func testReturnWithAllThree() throws {
        for (app, mark) in [("com.example.chat", ""), (terminal, ""), (terminal, "?")] {
            // The last word is fixed: nothing looks at the one in front again, and the sentence goes in with it
            let (typist, _) = try typist(app: app, sure: ["therre": "there"], makes: ["thos": "those"])
            typist.pace = .together(beforeReturn: 0)
            typist.sentences = sentences(["it": "is"])
            typist.limits = SureFixes(limits: [.meaningTurner: .init(2, 2, 2, beforeReturn: 0.9)])
            typist.type("So it met thos therre\(mark)")
            typist.pressReturn(sendsTheMessage: true)
            XCTAssertEqual(typist.lastLine, "So is met thos there\(mark)", app)

            let (another, _) = try self.typist(app: app, makes: ["thos": "those"])
            another.pace = .together(beforeReturn: 0)
            another.sentences = sentences(["it": "is"])
            another.limits = typist.limits
            another.type("So it met thos there\(mark)")
            another.pressReturn(sendsTheMessage: true)
            XCTAssertEqual(another.lastLine, "So is met those there\(mark)", app)
            XCTAssertEqual(another.buffer.text, "")
        }
    }

    /// In an app that was made for the iPad Return waits until the keys are in the text. So what goes in with it takes at most 40 of them, and
    /// where the sentence takes more, the last word is still put right.
    ///
    /// Fails without: `.appForIPad` in `CorrectionKeys.typingTime`.
    func testReturnWaitsForNoLongFixInAnAppForTheIPad() throws {
        for (line, short, long) in [
            ("So the key it over therre", "So the key is over there", "So the key is over there"),
            ("So the key it not on the hook over therre", "So the key it not on the hook over there", "So the key is not on the hook over there"),
        ] {
            for isMadeForIPad in [true, false] {
                let (typist, _) = try typist(sure: ["therre": "there"])
                typist.isMadeForIPad = isMadeForIPad
                typist.sentences = sentences(["it": "is"])
                typist.limits = SureFixes(limits: [.meaningTurner: .init(2, 2, 2, beforeReturn: 0.9)])
                typist.type(line)
                typist.pressReturn(sendsTheMessage: true)
                XCTAssertEqual(typist.lastLine, isMadeForIPad ? short : long)
            }
        }
    }

    /// A fix types what stands behind it again, and in Messages a mention is more than its letters. So in front of one the sentence stays an
    /// offer there, and behind it it is put right as ever. (The second look at a word goes back over no mention in any app.)
    ///
    /// Fails without: "@" in `isTypedSoonEnough`.
    func testAMentionIsNotTypedAgainInAnAppForTheIPad() throws {
        for (typed, forIPad, elsewhere) in [
            ("So the key it @sam not there ", "So the key it @sam not there ", "So the key is @sam not there "),
            ("So @sam the key it not there ", "So @sam the key is not there ", "So @sam the key is not there "),
            ("We met the compnies @sam there ", "We met the compnies @sam there ", "We met the compnies @sam there "),
            ("Hey @sam we met the compnies there ", "Hey @sam we met the companies there ", "Hey @sam we met the companies there "),
        ] {
            for isMadeForIPad in [true, false] {
                let (typist, _) = try typist(makes: ["compnies": "companies"])
                typist.isMadeForIPad = isMadeForIPad
                typist.sentences = sentences(["it": "is"])
                typist.limits = SureFixes(limits: [.meaningTurner: .init(2, 0.9, 0.9, beforeReturn: 0.9)])
                typist.type(typed)
                XCTAssertEqual(typist.field, isMadeForIPad ? forIPad : elsewhere)
            }
        }
    }

    // MARK: A space that was hit too early or too late

    /// Each half looks like a slip of its own. "ont he" became "not he", which turned the sentence round, and "fo rthe" became "fo the".
    ///
    /// Fails without: each condition of `SlippedSpace`.
    func testWhichLettersBelongToTheWordBeside() {
        for (front, word) in [("fo", "rthe"), ("on", "eof"), ("whe", "nto"), ("fo", "rkids"), ("i", "nthe"), ("the", "yare")] {
            XCTAssertTrue(SlippedSpace.lacksItsFirstLetter(in: front, word), "\(front) \(word)")
        }
        for (front, word) in [
            ("to", "othe"), ("i", "tthe"), ("do", "nto"), ("i", "tink"), ("a", "nwe"), ("hi", "ther"), ("the", "compnies"), ("", "rthe"), ("qz", "rthe"), ("fo", "rqz"), ("(fo", "rthe"),
        ] {
            XCTAssertFalse(SlippedSpace.lacksItsFirstLetter(in: front, word), "\(front) \(word)")
        }
        for (word, behind) in [("ont", "he shelf"), ("ist", "he"), ("ofa", "n hour")] { XCTAssertTrue(SlippedSpace.hasALetterOfTheNext(word, behind: behind), word) }
        for (word, behind) in [("ont", "worry"), ("ont", ""), ("ont", "the shelf"), ("compt", "he"), ("allt", "hese")] { XCTAssertFalse(SlippedSpace.hasALetterOfTheNext(word, behind: behind), word) }
        for (word, mayHave) in [("ont", true), ("ist", true), ("thatt", false), ("compt", false), ("onr", false), ("at", false)] {
            XCTAssertEqual(SlippedSpace.mayHaveALetterOfTheNext(word), mayHave, word)
        }
    }

    /// Fails without: `SlippedSpace` in `correctWord` and in `wordsLeft`, and with "ont" in the built-in list.
    func testASlippedSpaceIsNotHalfMended() throws {
        for app in ["com.example.chat", terminal] {
            for (typed, half, meant) in [
                ("We put the book ont he shelf ", ["ont": "not", "on": "on"], "We put the book on the shelf "),
                ("We did it fo rthe kids ", ["rthe": "the"], "We did it for the kids "), ("It was on eof those days ", ["eof": "of"], "It was one of those days "),
            ] {
                let words = typed.split(separator: " ").map(String.init), right = meant.split(separator: " ").map(String.init)
                let (left, reader) = try typist(app: app, sure: half, makes: half)
                left.type(typed)
                XCTAssertEqual(left.field, typed)
                XCTAssertFalse(reader.asked.contains { half.keys.contains(where: $0.hasSuffix) }, "the second look asks about neither half: \(reader.asked)")
                let (typist, _) = try typist(app: app, sure: half, makes: half)
                typist.sentences = sentences(Dictionary(uniqueKeysWithValues: zip(words, right).filter { $0 != $1 }))
                typist.limits = MeasuredModel.newest.sureFixes
                typist.type(typed)
                XCTAssertEqual(typist.field, meant)
            }
        }
    }

    /// Put back, it stays so in that place and is put right in another sentence.
    ///
    /// Fails without: the first word alone in `RejectionMemory.words(of:in:)`.
    func testASlippedSpacePutBackStaysInItsPlaceOnly() throws {
        for app in ["com.example.chat", terminal] {
            let (typist, _) = try typist(app: app)
            typist.sentences = sentences(["ar": "are", "eon": "on"])
            typist.limits = MeasuredModel.newest.sureFixes
            typist.type("Now the lights ar eon here ")
            XCTAssertEqual(typist.field, "Now the lights are on here ")
            typist.delete()
            XCTAssertEqual(typist.field, "Now the lights ar eon here ")
            typist.type("and there ")
            typist.pressReturn(sendsTheMessage: true)
            XCTAssertEqual(typist.lastLine, "Now the lights ar eon here and there ")
            typist.type("Now the fans ar eon here ")
            XCTAssertEqual(typist.field, "Now the fans are on here ")
            typist.pressReturn(sendsTheMessage: true)
            typist.type("But the lights ar eon here ")
            XCTAssertEqual(typist.field, "But the lights ar eon here ")
        }
    }

    /// Where no letter of the next word is in it, it is put right a word later. And "nto" is "not" at once, unless the "n" belongs in front.
    func testOntAndNtoAreStillPutRight() throws {
        let (typist, _) = try typist(makes: ["ont": "not"])
        typist.type("Please do ont ")
        XCTAssertEqual(typist.field, "Please do ont ")
        typist.type("worry ")
        XCTAssertEqual(typist.field, "Please do not worry ")
        let (both, _) = try self.typist(sure: ["hese": "these"], makes: ["allt": "all"])
        both.type("We took allt hese books ")
        XCTAssertEqual(both.field, "We took all these books ")
        typist.type("and do nto ")
        XCTAssertEqual(typist.field, "Please do not worry and do not ")
        typist.type("ask whe nto ")
        XCTAssertEqual(typist.field, "Please do not worry and do not ask whe nto ")
    }

    // MARK: A line that was emptied

    /// Command-A and Delete in a field, Control-U or Control-C in a terminal: what is typed then is a line like any other. Where something is
    /// left in front of the caret, or comes there, the line stays one that was changed.
    ///
    /// Fails without: `isAllTyped`, and `anotherTextBegins` behind those two keys.
    func testAnEmptiedLineIsANewOne() throws {
        let typed = "So the key it not there ", meant = "So the key is not there "
        for (left, field) in [("", meant), ("We waited. ", "We waited. " + typed), ("so ", "so " + typed)] {
            let (typist, _) = try typist()
            typist.sentences = sentences(["it": "is"])
            typist.limits = SureFixes(limits: [.meaningTurner: .init(2, 0.9, 0.9, beforeReturn: 0.9)])
            typist.type("We waited for the bus ")
            typist.shortcut(keyCode: 0, fieldAfter: left)
            typist.type(typed)
            XCTAssertEqual(typist.field, field)
        }
        for (key, field) in [(Int64(32), meant), (8, meant), (13, typed)] {
            let (typist, _) = try typist(app: terminal)
            typist.sentences = sentences(["it": "is"])
            typist.limits = SureFixes(limits: [.meaningTurner: .init(2, 0.9, 0.9, beforeReturn: 0.9)])
            typist.type("We waited for the bus ")
            typist.keyDown(keyCode: key, typed: "u", control: true)
            typist.field = ""
            typist.type(typed)
            XCTAssertEqual(typist.field, field, "key \(key)")
        }
        let app = try RepositoryFiles.code(of: "Sources/WriteRight/EventTapController.swift")
        for line in [
            "if emptiesTheLine { anotherTextBegins() }", "let emptiesTheLine = buffer.isTerminalApp && hasCtrl && !hasCmd && (keyCode == 8 || keyCode == 32)",
            "if lineWasEdited, sureFixes != nil, fieldWasEmptied(before: typed) { anotherTextBegins() }",
            "let front = sentenceCheck.lookAtAWord({ textToFix() }), front.isWhole", "return SentenceByItself.isAllTyped(front.text, typed: buffer.text, key: key)",
        ] { XCTAssertTrue(app.contains(line), line) }
        XCTAssertTrue(SentenceByItself.isAllTyped("the key", typed: "the key ", key: " "))
        XCTAssertTrue(SentenceByItself.isAllTyped("the\u{00A0}key ", typed: "the key ", key: " "))
        XCTAssertFalse(SentenceByItself.isAllTyped("x the key", typed: "the key ", key: " "))
    }

    // MARK: What the debug log says of it

    private func box(_ typist: Typist, app: String = "com.example.chat") throws -> DebugLogBox {
        let box = try DebugLogBox(self, isSeen: false)
        box.app.id = app
        typist.debug = box.log
        return box
    }

    /// Fails without: `byItself` and `wordStays` in `noteSentenceFix`, `onLeft`, and `putBack` at Delete.
    func testTheLogTellsWhatTheSentenceDid() throws {
        let (typist, _) = try typist(sure: ["therre": "there"])
        let box = try box(typist)
        typist.sentences = sentences(["it": "is"])
        typist.type("So the key it ")
        typist.delete()
        typist.type("not here or therre")
        typist.pressReturn()
        XCTAssertEqual(try box.told("word", "fix", "by itself", "put back", fields: ["kind", "done", "by", "from", "to", "why"]), [
            "by itself, fixed, -, it, is, -",
            "put back, -, -, is, it, -",
            "by itself, left, -, it, is, put back here before",
            "word, fixed, -, -, there, -",
            "fix, -, the typo fixer, therre, there, -",
        ])
    }

    /// Fails without: each of the reasons in `SentenceByItself.fix` and `tellsWhatStays`.
    func testTheLogTellsWhyAPieceOfTheSentenceStays() throws {
        func why(app: String = "com.example.chat", _ prepare: (Typist) -> Void = { _ in }, _ text: String = "So the key it not here ") throws -> [String] {
            let (typist, _) = try typist(app: app)
            typist.sentences = sentences(["it": "is"])
            let box = try box(typist, app: app)
            prepare(typist)
            typist.type(text)
            XCTAssertEqual(typist.fixes, [])
            return try box.told("by itself", fields: ["from", "to", "done", "why"])
        }
        XCTAssertEqual(try why({ $0.limits = SureFixes(limits: [:]) }), ["it, is, left, this kind of change is only offered"], "once, and not for every word")
        XCTAssertEqual(try why({ $0.limits = SureFixes(limits: [.meaningTurner: .init(2, 2, 2, beforeReturn: 2)]) }), ["it, is, left, this kind of change is only offered"])
        let only = { (needed: Double) in SureFixes(limits: [.meaningTurner: .init(2, needed, needed, beforeReturn: needed)]) }
        XCTAssertEqual(try why({ $0.limits = only(0.9995) }), ["it, is, left, to go in by itself, which needs more than an offer, the model has to be sure to 0.9995"])
        XCTAssertEqual(try why({ typist in
            typist.sentences = self.sentences(["it": "is"], sure: 0.96)
            typist.limits = only(0.975)
        }), ["it, is, left, to go in by itself, which needs more than an offer, the model has to be sure to 0.975"])
        XCTAssertEqual(try why({ typist in
            typist.sentences = self.sentences(["lou": "you"])
            typist.limits = SureFixes(limits: Dictionary(uniqueKeysWithValues: GrammarGuard.ChangeClass.allCases.map { ($0, .init(2, 0.9, 0.9, beforeReturn: 0.9)) }))
        }, "So we told lou about the trip "), ["lou, you, left, it may take a name for another word"])
        XCTAssertEqual(try why(app: terminal, { typist in
            let all = typist.sentences
            typist.sentences = { $0.hasSuffix("hanging") ? all?($0) : nil }
        }, "So the key it not hanging "), ["it, is, left, too far back to change it, too many keys for a terminal, or a mention in between"])
        XCTAssertEqual(try why({ $0.click(caretAfter: "So the key it ") }, "not here or there "), ["it, is, left, not all of it was typed here just now"])
    }

    /// Nothing was changed in a command, and the log says that it was one: once, and no word of it. It may have a password in it.
    ///
    /// Fails without: `left` for a word that is held back where no fix was due.
    func testTheLogTellsOfACommand() throws {
        let (typist, _) = try typist(app: terminal)
        let box = try box(typist, app: terminal)
        typist.type("git comit -m wip ")
        typist.debug?.wordStays()
        XCTAssertEqual(try box.told("word", fields: ["word", "done", "why"]), ["-, left, Looked like a command"])
        for word in ["git", "comit", "wip"] { XCTAssertFalse(box.text.contains(word), word) }
        XCTAssertTrue(try RepositoryFiles.code(of: "Sources/WriteRight/EventTapController.swift").contains("if let heldBack, inTerminal { debug.left(heldBack) }"))
    }

    /// The gate of the terminal is content, and the log wants to see the line in one piece: then it says what was done and no word of it.
    ///
    /// Fails without: `terminalShows` in the look at a terminal.
    func testTheLogSaysNothingOfWordsItDidNotSee() throws {
        let (typist, _) = try typist(app: terminal)
        typist.sentences = sentences(["it": "is"])
        let box = try box(typist, app: terminal)
        typist.screen = { "$ " + $0.split(separator: " ").reversed().joined(separator: " / ") }
        typist.type("So the key it not here ")
        XCTAssertEqual(typist.fixes, ["it>is"])
        XCTAssertEqual(try box.told("by itself", fields: ["done", "from", "to"]), ["fixed, -, -"])
        for word in ["key", "here"] { XCTAssertFalse(box.text.contains(word), word) }
    }

    /// Fails without: `looksAgain` in front of `standsInOnePiece`, and its reason.
    func testTheLogTellsOfAWordWithAMarkAndOfOneTheTerminalBroke() throws {
        let (typist, _) = try typist(app: terminal, sure: ["befroe": "before"], makes: ["compnies": "companies"])
        let box = try box(typist, app: terminal)
        typist.type("did we do this befroe? ")
        XCTAssertEqual(try box.told("word", "fix", fields: ["kind", "word", "from", "to", "endedBy"]), ["word, befroe, -, before, Space", "fix, -, befroe?, before?, -"])
        typist.screen = { $0.replacingOccurrences(of: "compnies there", with: "compnies\n    there") }
        typist.type("we met the compnies there ")
        XCTAssertEqual(try box.told("second look", fields: ["word", "done", "why"]), ["compnies, left, the terminal does not show it in one piece with the words behind it"])
    }

    /// The answer that is asked for while somebody types on is the one a check after the pause finds: what the model wrote stands in the line
    /// of the first. At Return, whether it came in time.
    ///
    /// Fails without: `askedAhead`, `askedAtReturn`, `around` and `returnGoesOn`.
    @MainActor func testTheLogHasTheAnswersThatWereAskedForAhead() async throws {
        let box = try DebugLogBox(self), text = "So the key it not here"
        @Sendable func reply(_ text: String, after seconds: Double = 0) async throws -> GrammarCheckResult? {
            try await GrammarProofreader.suggestion(for: text, model: .newest, personalDictionary: [], ask: { sent in
                try await Task.sleep(for: .seconds(seconds))
                let reply = sent.replacingOccurrences(of: " it ", with: " is ")
                return .init(content: reply, finishReason: "stop", latencyMs: 1, pieces: [.init(text: reply, logprob: -0.0001)])
            })
        }
        let found = try await box.log.askedAhead(text, typed: text) { try await reply(text) }
        XCTAssertEqual(found?.corrected, "So the key is not here")
        _ = try await box.log.askedAhead("So the key is not here", typed: "So the key is not here") { try await reply("So the key is not here") }
        let byItself = SentenceByItself(), log = box.log
        byItself.askBeforeReturn(about: text, before: .now() + 20, debug: { log.askedAtReturn(text, typed: text) }) { try await reply($0) }
        byItself.askBeforeReturn(about: text + " now", before: .now() + 0.1, debug: { log.askedAtReturn(text + " now", typed: text) }) { try await reply($0, after: 5) }
        XCTAssertEqual(try box.told("check", fields: ["text", "reply", "done"]), [
            "So the key it not here, So the key is not here, offered", "So the key it not here, So the key is not here, offered",
            "So the key it not here now, -, no answer in the time that Return waits",
        ])
    }
}
