import XCTest
@testable import WriteRightCore

/// A space that is missing behind a mark (GrammarGuardMissingSpace.swift), and two words that only seem to be one with a mark in it.
final class GrammarGuardMissingSpaceTests: XCTestCase {
    private func review(_ typed: String, _ reply: String, _ doubts: [String: Double] = [:], words: Set<String> = []) -> GrammarGuard.Review {
        SureModel.review(typed, reply, doubts, words: words)
    }

    private func offer(_ typed: String, _ reply: String, _ doubts: [String: Double] = [:], words: Set<String> = []) -> String {
        review(typed, reply, doubts, words: words).text
    }

    /// What a model would write that puts a space behind every mark between two letters or digits.
    private func spacedEverywhere(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?<=[\p{L}\p{N}])([,.;:?!]+)(?=[\p{L}\p{N}])"#, with: "$1 ", options: .regularExpression)
    }

    func testTheSpaceBehindAMark() {
        for (typed, right) in [
            ("we need apples,pears and a melon", "we need apples, pears and a melon"),
            ("we need apples,pears,plums and a melon", "we need apples, pears, plums and a melon"),
            ("you can pick one:red or blue", "you can pick one: red or blue"),
            ("the shop is closed.We can go home", "the shop is closed. We can go home"),
            ("the shop is closed.I'm at home now", "the shop is closed. I'm at home now"),
            ("is the shop closed?I think it is", "is the shop closed? I think it is"),
            ("is that what you mean?or is it the other one", "is that what you mean? or is it the other one"),
            ("that was so good!we have to go there again", "that was so good! we have to go there again"),
            ("the red one is too small;take the other one", "the red one is too small; take the other one"),
            ("please look at this letter:Dear neighbours, the lift is broken", "please look at this letter: Dear neighbours, the lift is broken"),
            ("please put these words in order:The cat is on the roof", "please put these words in order: The cat is on the roof"),
            ("she said \"we need apples,pears and a melon\" twice", "she said \"we need apples, pears and a melon\" twice"),
            ("make it shorter,and send it to me", "make it shorter, and send it to me"),
            // A whole sentence in front of it and another one behind it
            ("this is how the whole garden looks.Describe the flowers by the gate", "this is how the whole garden looks. Describe the flowers by the gate"),
            ("here is what we have so far.Give me one more of these", "here is what we have so far. Give me one more of these"),
            ("we are done with the first one.Thank you for all of it", "we are done with the first one. Thank you for all of it"),
            // A small word with a capital that a sentence goes on behind
            ("the shop is closed.Is it open on Monday", "the shop is closed. Is it open on Monday"),
            ("the shop is closed.In the end we went home", "the shop is closed. In the end we went home"),
            ("there is no more to do.As can be seen here, it is done", "there is no more to do. As can be seen here, it is done"),
            // A word that names a field as well, with a sentence behind it
            ("please read this status:The shop is closed", "please read this status: The shop is closed"),
            ("i said so,i am sure", "I said so, I am sure"),
        ] {
            XCTAssertEqual(offer(typed, right), right)
        }
    }

    /// Each of these stays, although the model puts a space there and is certain of it.
    func testWhatAMarkBelongsTo() {
        let things = [
            // Addresses and files
            "example.com", "www.example.org", "shop.example.com", "https://example.com/a,b", "dana@example.com", "notes.txt", "report.final.docx", "setup.Exe", "example.Net",
            "Example.In",
            // Code
            "io.Copy", "context.Background", "foo.bar", "promise.then", "user.name", "f(x,y)", "(width,height)", "'name,age'", "\"name,age\"", "`name,age`", "fooBar,bazQux", "a::b", "std::move", "START,END", "x,y",
            "a.b", "errors.Is", "user.Has", "strings.To", "config.In", "red!important", "image:latest", "name:john", "label:bug", "from:Alice", "host:port", "key=a,b", "{red,green}", "src/a,b",
            // Fields with a value, and the subject of a letter
            "label:Work", "env:Production", "status:Open", "Module:Authority", "Re:Lunch", "Fwd:Lunch",
            // Ratios and scores in words
            "one:many", "two:one", "one:one", "one:nil",
            // Substances
            "alpha,beta-unsaturated", "cis,trans", "ortho,para-directing",
            // Numbers, times and versions
            "1,200", "3.14", "10:30", "2:1", "v2.1", "2.0.Beta", "3,and", "B12,zinc", "24.Dec",
            // Short forms and signs
            "e.g.this", "i.e.the", "a.m.we", "p.m.The", "U.S.The", "Ph.D", "a.k.a", ":D", "xD:D", "ok:P", "so..yes", "wait...what", "what?!no", "no,,yes",
            // A mark in the place of a letter, or hit beside one
            "can;t", "it;s", "they;re", "nam,ing", "to,gether", "ho,use", "you,re", "they,ve", "we,ll", "you.re", "wo,an", "to,orrow", "rea;ly",
            // A title
            "Night;Door",
        ]
        for thing in things {
            for typed in ["we looked at \(thing) for a while and it is good", "I do not know what you mean with \(thing)", "\(thing) is what they have there"] {
                let reply = spacedEverywhere(typed)
                XCTAssertEqual(offer(typed, reply), typed, reply)
            }
        }
    }

    /// The same two words, in a line that is no sentence.
    func testTheLineHasToBeASentence() {
        for typed in [
            // Commands
            "git add apples,pears and this", "git log the apples,pears", "sort the apples,pears --key this", "echo this is for apples,pears and the rest", "sudo cat the apples,pears",
            "cat this apples,pears | sort", "kubectl get pods,services of the team", "ls /this/that and the apples,pears", "$ open the apples,pears and this",
            "./run the apples,pears with this", "do this first; then open the apples,pears and go", "cut the apples,pears > this", "run `tar apples,pears` with this", "can you run git log apples,pears and tell me what it is",
            // Code
            "for key,value in the list of this", "for apples,pears in the basket:", "import apples,pears with this", "from the basket import apples,pears",
            "select apples,pears from the basket", "while apples,pears is not the same:",
            // Rows of a table
            "Press,1984,used for the cards,sold,it was in the back of the house", "green chair,2019,comes with the table,sold,it is in the back",
            // A search, a field for tags, a list
            "apples,pears", "red apples,pears", "apples,pears,plums", "fruit basket apples,pears", "apples,pears,plums,melons recipe",
        ] {
            XCTAssertEqual(offer(typed, spacedEverywhere(typed)), typed)
        }
        // No sentence ends there
        for typed in [
            "is queue.Queue the one you mean when you say that", "we looked at it. In queue.Queue the last one is missing", "here is what we have in queue.Queue and so on",
            "is that what you know?this.Test the other one",
            "this is what we have in Queue.Open the other one", "this is what we have in qwert.Open the other one", "this is what we have in queue.Qwert the other one",
            "what is the state of this ticket:Open", "what is the state of this ticket:Open\nand of the next one",
        ] { XCTAssertEqual(offer(typed, spacedEverywhere(typed)), typed) }
        // Each line by itself
        XCTAssertEqual(
            offer("name,age\nwe need apples,pears and a melon\ncolour,size", "name, age\nwe need apples, pears and a melon\ncolour, size"),
            "name,age\nwe need apples, pears and a melon\ncolour,size"
        )
    }

    func testWordsThatNobodyMayTouch() {
        XCTAssertEqual(offer("the password is apples,pears and it is new", "the password is apples, pears and it is new"), "the password is apples,pears and it is new")
        XCTAssertEqual(offer("the new one is at apples,pears now", "the new one is at apples, pears now", words: ["apples,pears"]), "the new one is at apples,pears now")
    }

    /// "rt;i?": the i is a sign there. It is the word I only in front of another word.
    func testAnIByItself() {
        XCTAssertEqual(offer("what do you write for rt;i?", "what do you write for rt; i?"), "what do you write for rt;i?")
    }

    /// Fails without the limit: the dictionary is asked about every word of the list, and then nothing is offered for the rest of the text either.
    func testALongListLeavesTheRestOfTheTextAlone() {
        let data = GrammarGuardData.self
        let words = data.notANoun.union(data.plainVerbs).union(data.wordsASentenceOpensWith).filter { $0.count > 2 && !$0.contains("'") }.sorted()
        XCTAssertGreaterThan(words.count, 120)
        let list = words.joined(separator: ","), spaced = words.joined(separator: ", ")
        XCTAssertEqual(offer("we nede all of \(list) and more of it", "we need all of \(spaced) and more of it"), "we need all of \(list) and more of it")
    }

    func testTheModelHasToPutItThereAndBeSure() {
        let typed = "we need apples,pears,plums and a melon", right = "we need apples, pears, plums and a melon"
        XCTAssertEqual(offer(typed, right, ["pears": 0.51]), right)
        XCTAssertEqual(offer(typed, right, ["pears": 0.49]), typed)
        XCTAssertEqual(offer(typed, right, ["plums": 0.49]), typed, "all of them or none")
        XCTAssertEqual(offer(typed, right, [",": 0.49]), typed, "nor was it sure of the mark")
        for other in ["we need apples, pears,plums and a melon", "we need apples. Pears. Plums and a melon", "we need apples pears plums and a melon"] {
            XCTAssertEqual(offer(typed, other), typed, "not at every mark, or not with the same marks")
        }
        // The rest is put right without it
        XCTAssertEqual(offer("we nede apples,pears and a melon", "we need apples,pears and a melon"), "we need apples,pears and a melon")
        XCTAssertEqual(offer("we nede apples,pears and a melon", "we need apples, pears and a melon", ["pears": 0.2]), "we need apples,pears and a melon")
    }

    func testEachOfTheTwoWordsIsJudgedLikeEveryOther() {
        XCTAssertEqual(offer("mind my expresion,please, it is new", "mind my expression, please, it is new"), "mind my expression, please, it is new")
        XCTAssertEqual(offer("we need aples,pears and a melon", "we need apples, pears and a melon"), "we need apples, pears and a melon")
        XCTAssertEqual(offer("we need aples,pears and a melon", "we need apples, pears and a melon", ["apples": 0.1]), "we need aples, pears and a melon")
        XCTAssertEqual(offer("we need aples,paers and a melon", "we need apples, pears and a melon"), "we need aples,paers and a melon", "one of the two has to be a word")
        // Two changes that lean on two different words beside it are not one change of this word
        XCTAssertEqual(offer("i think she have went,him have went too", "I think she has gone, he has gone too"), "I think she have went,him have went too")
        // A name keeps its spelling, and a word is not turned round
        XCTAssertEqual(offer("we asked Hollvik,and he is late", "we asked Hollow, and he is late"), "we asked Hollvik, and he is late")
        XCTAssertEqual(offer("we can go,but he is late", "we can't go, but he is late"), "we can go, but he is late")
        XCTAssertEqual(offer("we go there on monday,tuesday and then we rest", "we go there on Monday, Tuesday and then we rest"), "we go there on Monday, Tuesday and then we rest")
        // A word behind it that is drawn into it: then it is no change of this word alone, and the space stays away
        XCTAssertFalse(review("we need apples,pe ars and a melon", "we need apples, pears and a melon").kept.contains { $0.reason == .missingSpace })
        XCTAssertEqual(offer("we know the risks,hazar- ds and more", "we know the risks, hazards and more"), "we know the risks,hazar- ds and more")
        XCTAssertEqual(offer("we need apples,pea rs and a melon", "we need apples, pears and a melon"), "we need apples,pea rs and a melon")
    }

    func testItIsToldAsOneChangeOfTheWordThatWasTyped() throws {
        let typed = "teh shop has aples,pears and plums,but it is clsoed", right = "The shop has apples, pears and plums, but it is closed."
        let result = review(typed, right, ["pears": 0.9, "apples": 0.8])
        XCTAssertEqual(result.text, right)
        let kept = result.kept.filter { ![.sentenceCapital, .endMark].contains($0.reason) }
        XCTAssertEqual(kept.map(\.place), [0, 3, 5, 8])
        XCTAssertEqual(kept.map(\.from), ["teh", "aples,pears", "plums,but", "clsoed"])
        XCTAssertEqual(kept.map(\.to), ["the", "apples, pears", "plums, but", "closed"])
        XCTAssertEqual(kept.map(\.reason), [.spelling, .missingSpace, .missingSpace, .spelling])
        XCTAssertEqual(kept.map(\.changeClass), [.unknownToKnown, .split, .split, .unknownToKnown])
        XCTAssertEqual(try XCTUnwrap(kept[1].confidence), 0.8, accuracy: 0.001, "the least sure of all that happened to it")
        XCTAssertTrue(result.changes.allSatisfy { $0.place.map { $0 < 9 } ?? true })

        // The capital and the mark of the sentence are told by themselves, also where they come to such a word
        let ends = review("aples,pears are good.we need more apples,pears", "Apples, pears are good. We need more apples, pears.")
        XCTAssertEqual(ends.text, "Apples, pears are good.we need more apples, pears.")
        XCTAssertEqual(ends.kept.map(\.to), ["apples, pears", "Apples", "apples, pears", "pears."])
        XCTAssertEqual(ends.kept.map(\.reason), [.missingSpace, .sentenceCapital, .missingSpace, .endMark])

        // The pieces that may go in by themselves are made from them
        let pieces = SentencePiece.pieces(of: GrammarCheckResult(original: typed, corrected: result.text, latencyMs: 1, changes: result.changes))
        XCTAssertEqual(pieces.map(\.typed), ["teh", "aples,pears", "plums,but", "clsoed"])
        XCTAssertEqual(pieces.map(\.meant), ["the", "apples, pears", "plums, but", "closed"])
        XCTAssertEqual(SentencePiece.text(typed, with: pieces), "the shop has apples, pears and plums, but it is closed")

        // With more than a slip in it, it is as hard to be sure of as that
        let form = review("she need,and wants the melon", "she needs, and wants the melon").kept
        XCTAssertEqual(form.map(\.to), ["needs, and"])
        XCTAssertEqual(form.map(\.changeClass), [.wordForm])
    }

    /// It is offered, and hardly ever goes in without being asked: for that the model has to be as sure as of one word written as two.
    func testByItselfItNeedsACertainModel() throws {
        let typed = "we need apples,pears and a melon", right = "we need apples, pears and a melon"
        func goesIn(_ sure: Double, _ fixes: SureFixes) throws -> Bool {
            let result = review(typed, right, ["pears": sure])
            let piece = try XCTUnwrap(SentencePiece.pieces(of: GrammarCheckResult(original: typed, corrected: result.text, latencyMs: 1, changes: result.changes)).first)
            return [.betweenWords, .beforeReturn].contains { fixes.allow(piece, at: $0) }
        }
        for model in MeasuredModel.allCases {
            let two = try XCTUnwrap(model.sureFixes.limits[.split])
            XCTAssertGreaterThanOrEqual(two.later, 0.99, "\(model)")
            XCTAssertFalse(try goesIn(min(two.later, two.oneBehind, two.beforeReturn) - 0.001, model.sureFixes), "\(model)")
            XCTAssertTrue(try goesIn(max(two.later, two.oneBehind, two.beforeReturn) + 0.001, model.sureFixes), "\(model)")
        }
    }

    // MARK: Marks that stand by themselves

    /// "updtae ?" was taken for two words that are one, and a mark is never left out with a word.
    func testAMarkWithASpaceInFrontIsNoHalfOfAWord() {
        for (typed, reply, right) in [
            ("is there an updtae ?", "is there an update?", "is there an update ?"), ("we have no ansver !", "we have no answer!", "we have no answer !"),
            ("is there an updtae ?", "is there an update ?", "is there an update ?"), ("we met the nieghbour , and then left", "we met the neighbour, and then left", "we met the neighbour , and then left"),
        ] {
            XCTAssertEqual(offer(typed, reply), right)
        }
        XCTAssertEqual(offer("is there an update ?", "is there an update?"), "is there an update ?", "where the mark goes is for the writer to say")
        XCTAssertEqual(offer("is there an updtae ?", "is there an update?", ["update": 0.1]), "is there an updtae ?")
    }

    /// The other piece of a broken word hangs on a mark and stays there, so its letters would stand in the text twice: "dinner,qu question".
    func testNoLettersComeTwice() {
        for (typed, reply) in [
            ("we had dinner,qu estion is what comes", "we had dinner, question is what comes"), ("we had dinner.qu estion is what comes", "we had dinner. question is what comes"),
            ("see apples/pe ars and a melon", "see apples/pears and a melon"), ("it is at 5,to morrow at the latest", "it is at 5, tomorrow at the latest"),
            ("we like it,be cause it is new", "we like it, because it is new"), ("we had dinner,q uestoin is what comes", "we had dinner, question is what comes"),
            // In front of the mark as well
            ("the probl em,and the rest of it", "the problem, and the rest of it"), ("you are coming toda y,aren't you", "you are coming today, aren't you"),
            ("we name the sources with in-text notes", "we name the sources within in-text notes"),
        ] {
            XCTAssertEqual(offer(typed, reply), typed)
        }
        // Without the mark it is put together
        XCTAssertEqual(offer("we had dinner, qu estion is what comes", "we had dinner, question is what comes"), "we had dinner, question is what comes")
        XCTAssertEqual(offer("the probl em, and the rest of it", "the problem, and the rest of it"), "the problem, and the rest of it")
        // A slip beside a code is put right as before, and so is another form in front of one
        XCTAssertEqual(offer("we read it/them agian and again", "we read it/them again and again"), "we read it/them again and again")
        XCTAssertEqual(offer("it takes the two and calculate T(n) for them", "it takes the two and calculates T(n) for them"), "it takes the two and calculates T(n) for them")
    }

    func testAWordThatWasBrokenAtTheEndOfALine() {
        XCTAssertEqual(offer("these are the main haz- ards at work", "these are the main hazards at work"), "these are the main hazards at work")
        XCTAssertEqual(offer("what are the main fac- tors?", "what are the main factors?"), "what are the main factors?")
        for (typed, reply) in [
            ("the work is all. ready for you", "the work is already for you"), ("we go on- line with it", "we go online with it"), ("the pre- and post-war years", "the preand post-war years"),
            ("these are the main haz. ards at work", "these are the main hazards at work"), ("these are the main haz -ards at work", "these are the main hazards at work"),
            ("the zor- bel is here", "the zorbel is here"),
        ] {
            XCTAssertEqual(offer(typed, reply), typed)
        }
    }
}
