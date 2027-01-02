import XCTest
@testable import WriteRightCore

/// The first word of a message, which macOS gives a capital: a slip is put right, and a name stays.
final class FirstWordTests: XCTestCase {
    /// Gives the replies a test wrote down, for a sentence as it was typed.
    private final class ScriptedReader: ReplyReading {
        var isReady = true, serverStart = "1"
        var secondLook: SecondLook.Limits? = SecondLook.Limits(none: 0.5, some: 0.6, much: 0.9, split: 0.8)
        var replies: [String: String] = [:]
        var probability = 0.99
        private(set) var asked: [String] = []

        func reply(to word: SecondLook.Word, deadline: DispatchTime) -> SecondLook.Reply? {
            asked.append(word.sentence)
            guard let text = replies[word.sentence] else { return nil }
            let words = text.split(separator: " "), isSplit = words.count > 2 && words[0] + words[1] == word.typed
            let end = words[isSplit ? 1 : 0].endIndex
            return SecondLook.Reply(pieces: [.init(text: String(text[..<end]), logprob: log(probability)), .init(text: String(text[end...]), logprob: log(0.2))], isWhole: true)
        }
    }

    private func typist(app: String = "com.apple.MobileSMS", _ replies: [String: String]?) throws -> (Typist, ScriptedReader) {
        let name = "writeright-first-\(UUID().uuidString)", defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        let typist = Typist(settings: AppSettings(defaults: defaults), app: app), reader = ScriptedReader()
        typist.corrector.wordJudge = ScriptedJudge(confirm: { _, _, _ in .notSure }) { _, _ in .notSure }
        if let replies {
            reader.replies = replies
            typist.secondLook = SecondLook(reader: reader, pauseAfterFailure: 0)
        }
        return (typist, reader)
    }

    /// Fails without: a first word with a capital in `mayBeASlip`, and the capital that what is meant gets back.
    func testASlipIsPutRightWhenTheNextWordIsThere() throws {
        for app in ["com.apple.MobileSMS", "com.apple.Terminal"] {
            let (typist, reader) = try typist(app: app, ["Openning this": "Opening this", "Hapy birthday": "Happy birthday"])
            typist.settings.smartTerminalCommandGuard = false
            typist.type("Openning ")
            XCTAssertEqual(typist.field, "Openning ", "it waits for the word behind it")
            typist.type("this ")
            XCTAssertEqual(typist.field, "Opening this ")
            typist.type("now")
            typist.pressReturn(sendsTheMessage: true)
            XCTAssertEqual(typist.lastLine, "Opening this now")
            XCTAssertEqual(reader.asked, ["Openning this"])
            typist.type("Hapy birthday ")
            XCTAssertEqual(typist.field, "Happy birthday ")
        }
    }

    /// On a Mac set to several languages the spell checker takes "Openning" by itself for a word of another one. "Openning this" is English.
    ///
    /// Fails without: the words behind it in `isMisspelt`.
    func testTheWordsBehindItTellTheLanguage() {
        let fixer = FastTypoCorrector()
        XCTAssertTrue(fixer.isMisspelt("Openning", endOf: "Openning", behind: " this"))
        XCTAssertFalse(fixer.isMisspelt("Danke", endOf: "Danke", behind: " dir"))
        XCTAssertTrue(fixer.mayBeASlip("Openning", endOf: "Openning", behind: " this", personalDictionary: []))
    }

    /// Behind a full stop, a question mark, an exclamation mark and a line break. Fails without: each of them in `opensASentence`.
    func testTheFirstWordOfEverySentence() throws {
        for front in ["That was it. ", "Was that it? ", "That was it! ", "That was it\n"] {
            let (typist, _) = try typist(["Openning this": "Opening this"])
            typist.field = front
            typist.click(caretAfter: front)
            typist.type("Openning this ")
            XCTAssertEqual(typist.field, front + "Opening this ")
        }
    }

    /// With a capital inside a sentence it is a name, and so it is behind an initial or a short form. Fails without: `opensASentence`.
    func testInsideASentenceACapitalMakesAName() throws {
        let replies = ["Openning this": "Opening this", "We met Openning this": " Opening this", "met Openning this": " opening this"]
        for front in ["We met ", "We met Capt. ", "We met E. ", "It was 10 a.m. "] {
            let (typist, reader) = try typist(replies)
            typist.type(front + "Openning this ")
            XCTAssertEqual(typist.field, front + "Openning this ")
            XCTAssertEqual(reader.asked, [], front)
        }
        let fixer = FastTypoCorrector()
        XCTAssertEqual(fixer.firstWordByItsLetters("Temprature", endOf: "Temprature", personalDictionary: []), "Temperature")
        for text in ["we took the Temprature", "E. Temprature", "Capt. Temprature"] { XCTAssertNil(fixer.firstWordByItsLetters("Temprature", endOf: text, personalDictionary: []), text) }
    }

    /// The model leaves a name, or makes another one of it, or a word it is not sure of.
    ///
    /// Fails without: `isKnown` for what it wrote, and the higher limit for a first word whose letters say little (`sureOfAFirstWord`).
    func testANameStays() throws {
        let (typist, reader) = try typist(["Saskia is": "Saskia is", "Jonn is": "John is", "Chag sameach": "Change sameach", "Zzaskia is": "Zzaskia is"])
        reader.probability = 0.95
        for name in ["Saskia is", "Jonn is", "Chag sameach", "Bulgogi tonight", "Priya is", "Brex is"] {
            typist.type(name + " ")
            XCTAssertEqual(typist.field, name + " ")
            typist.pressReturn(sendsTheMessage: true)
        }
        XCTAssertFalse(reader.asked.contains("Priya is"), "the dictionary knows her")
        XCTAssertFalse(reader.asked.contains("Brex is"))
        reader.probability = 0.99
        reader.replies["Hapy new"] = "Happy new"
        typist.type("Hapy new ")
        XCTAssertEqual(typist.field, "Happy new ")
    }

    /// The letters alone would be enough here. But what stands behind the word says more, so it waits for that.
    ///
    /// Fails without: `isLookedAtAgain` in `lettersSettleAFirstWord`.
    func testItWaitsForTheWordBehindIt() throws {
        let (typist, reader) = try typist(["Temprature is": "Temperature is"])
        typist.type("Temprature ")
        XCTAssertEqual(typist.field, "Temprature ")
        XCTAssertEqual(reader.asked, [])
        typist.type("is ")
        XCTAssertEqual(typist.field, "Temperature is ")
        XCTAssertEqual(reader.asked, ["Temprature is"])
    }

    /// "Young husband called me" is no "Younghusband called me": a surname is often made of two words. With a capital in front
    /// the model has to be surer of that than of "alot" inside a sentence.
    ///
    /// Fails without: `sureThatAFirstWordIsTwo`.
    func testANameIsNotTakenApart() throws {
        let (typist, reader) = try typist(["Younghusband called": "Young husband called", "Thankyou for": "Thank you for"])
        reader.probability = 0.94
        for text in ["Younghusband called ", "Thankyou for "] {
            typist.type(text)
            XCTAssertEqual(typist.field, text)
            typist.pressReturn(sendsTheMessage: true)
        }
        XCTAssertEqual(reader.asked, ["Younghusband called", "Thankyou for"])
        reader.probability = 0.96
        typist.type("Thankyou for ")
        XCTAssertEqual(typist.field, "Thank you for ")
    }

    /// "Thanks for the help. Persson" and Return: what was sent was "Person". A name stands there as often as a slip, in front of a mark
    /// too, and nothing behind it tells which it is. So it stays, whatever its letters say.
    ///
    /// Fails without: the space in `lettersSettleAFirstWord`.
    func testANameStaysInFrontOfReturnAndOfAMark() throws {
        let fixer = FastTypoCorrector(), fronts = ["Thanks for the help. ", "It was fine. ", "That was it! "]
        for (word, other) in [("Persson", "Person"), ("Temprature", "Temperature")] {
            XCTAssertEqual(fixer.firstWordByItsLetters(word, endOf: fronts[0] + word, personalDictionary: []), other, "its letters alone say so")
            for front in fronts {
                for replies in [nil, [:]] as [[String: String]?] {
                    let (typist, _) = try typist(replies)
                    typist.type(front + word)
                    typist.pressReturn(sendsTheMessage: true)
                    XCTAssertEqual(typist.lastLine, front + word)
                    for behind in [", can you call me", ": ten of them", "; ten of them", "? Yes ", ". Yes ", "! Yes "] {
                        typist.type(front + word + behind)
                        XCTAssertEqual(typist.field, front + word + behind)
                        typist.pressReturn(sendsTheMessage: true)
                    }
                }
            }
        }
    }

    /// Without a model there is no second look. Then the letters have to settle it.
    ///
    /// Fails without: `firstWordByItsLetters`, and the letters that may leave no doubt.
    func testWhereNothingIsLookedAtAgain() throws {
        let (alone, _) = try self.typist(nil)
        alone.type("Temprature ")
        XCTAssertEqual(alone.field, "Temperature ")
        // One slip, and a name or a word of another language all the same: "Aching", "Person", "Road"
        for name in ["Achieng", "Perdon", "Roald"] {
            let (typist, _) = try self.typist(nil)
            typist.type(name + " ")
            XCTAssertEqual(typist.field, name + " ")
        }
    }

    /// Delete puts it back as it was typed, and it is left alone from then on.
    func testDeletePutsItBack() throws {
        let (typist, _) = try typist(["Openning this": "Opening this"])
        typist.type("Openning this ")
        typist.delete()
        XCTAssertEqual(typist.field, "Openning this ")
        typist.type("now ")
        XCTAssertEqual(typist.field, "Openning this now ")
        XCTAssertEqual(typist.learned, ["openning"])
        typist.pressReturn(sendsTheMessage: true)
        typist.type("Openning this ")
        XCTAssertEqual(typist.field, "Openning this ")
    }

    /// Words of the person's own, of a tool and of British spelling. Fails without: the small letters in `mayBeASlip`.
    func testWordsThatAreNoSlips() throws {
        let (typist, reader) = try typist([:])
        typist.settings.addPersonalWord("compny")
        for word in ["Compny", "Kubectl", "Colour", "Organise", "Website", "COMPNIES", "ComPnies", "Compnie's", "Yeahh"] {
            typist.type("\(word) is there ")
            XCTAssertEqual(typist.field, "\(word) is there ")
            typist.pressReturn(sendsTheMessage: true)
        }
        XCTAssertEqual(reader.asked, [])
    }

    /// The app's own part, which a test cannot load. Fails without: each of these lines in the app's code.
    func testTheAppSaysWhenAWordIsLookedAtAgain() throws {
        let app = try RepositoryFiles.code(of: "Sources/WriteRight/EventTapController.swift")
        XCTAssertTrue(app.contains("before: last.marks.isEmpty ? delimiter : String(last.marks.prefix(1)), isLookedAtAgain: looksAgain"))
        XCTAssertTrue(app.contains("var looksAgain: Bool { secondLook?.isReady == true }"))
        XCTAssertEqual(app.components(separatedBy: "lettersSettleAFirstWord: lettersSettleAFirstWord").count, 3)
        let playground = try RepositoryFiles.code(of: "Sources/WriteRight/PlaygroundTab.swift")
        XCTAssertTrue(playground.contains("FastTypoCorrector.lettersSettleAFirstWord(before: String(lastChar), isLookedAtAgain: controller.looksAgain)"))
    }
}
