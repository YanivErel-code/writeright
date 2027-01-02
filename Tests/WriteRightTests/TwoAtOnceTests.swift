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
}
