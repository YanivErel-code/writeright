import XCTest
@testable import WriteRightCore

// How a measured model is recognised, how it is asked and how its answer is checked. No model is
// needed: the files are small ones made here.

final class MeasuredModelTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("measured-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    /// A file of `count` bytes that differ from place to place.
    private func contents(_ count: Int, seed: UInt8 = 7) -> Data {
        Data((0..<count).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 >> 8) ^ seed })
    }

    private func write(_ data: Data, _ name: String) throws -> String {
        let url = folder.appendingPathComponent(name)
        try data.write(to: url)
        return url.path
    }

    private func mark(_ path: String) throws -> MeasuredModel.Mark {
        let bytes = try XCTUnwrap(ModelDownloader.fileSize(atPath: path))
        return MeasuredModel.Mark(bytes: bytes, samples: try XCTUnwrap(MeasuredModel.sampleChecksum(ofFileAtPath: path, bytes: bytes)))
    }

    // MARK: Recognised by what is in the file

    func testTheFileCountsAndNotItsName() throws {
        let data = contents(9_000_000)
        let measured = try write(data, "a.gguf"), copy = try write(data, "some other name.gguf")
        var other = data
        other[4_500_000] ^= 1
        other[8_999_999] ^= 1
        let sameSize = try write(other, "writeright-gemma3-1b-gec-Q4_K_M.gguf")
        let longer = try write(data + Data([0]), "longer.gguf")
        let marks = [MeasuredModel.larger: [try mark(measured)]]

        XCTAssertEqual(MeasuredModel.recognise(atPath: measured, among: marks), .larger)
        XCTAssertEqual(MeasuredModel.recognise(atPath: copy, among: marks), .larger)
        XCTAssertNil(MeasuredModel.recognise(atPath: sameSize, among: marks), "the size and the name alone are not enough")
        XCTAssertNil(MeasuredModel.recognise(atPath: longer, among: marks))
        XCTAssertNil(MeasuredModel.recognise(atPath: folder.appendingPathComponent("gone.gguf").path, among: marks))
        XCTAssertNil(MeasuredModel.recognise(atPath: folder.path, among: marks), "a folder")
        XCTAssertNil(MeasuredModel.recognise(atPath: measured), "a file of this test is no model of ours")
    }

    /// The first and the last bytes and pieces all over the file are looked at.
    func testAChangeAtTheStartInTheMiddleOrAtTheEndIsSeen() throws {
        let data = contents(MeasuredModel.sampleCount * MeasuredModel.sampleBytes * 2)
        let marks = [MeasuredModel.small: [try mark(try write(data, "a.gguf"))]]
        let step = (data.count - MeasuredModel.sampleBytes) / (MeasuredModel.sampleCount - 1)
        for place in [0, step * 20 + 5, step * 40 + 5, data.count - 1] {
            var changed = data
            changed[place] ^= 1
            XCTAssertNil(MeasuredModel.recognise(atPath: try write(changed, "\(place).gguf"), among: marks), "byte \(place)")
        }
    }

    /// The answer is remembered for a file, and not for a path: an update puts another file there.
    func testAFileThatIsReplacedIsReadAgain() throws {
        let data = contents(500_000)
        let path = try write(data, "model.gguf")
        let marks = [MeasuredModel.small: [try mark(path)]]
        XCTAssertEqual(MeasuredModel.recognise(atPath: path, among: marks), .small)
        try FileManager.default.removeItem(atPath: path)
        _ = try write(contents(500_000, seed: 9), "model.gguf")
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 5)], ofItemAtPath: path)
        XCTAssertNil(MeasuredModel.recognise(atPath: path, among: marks))
    }

    /// Each of the two signs of a new file is enough: the date of one written over, the number of one
    /// that was copied there with its old date.
    func testANewDateOrANewFileIsReadAgain() throws {
        let data = contents(500_000), old = Date(timeIntervalSince1970: 1_700_000_000)
        let path = try write(data, "model.gguf")
        let setDate = { (date: Date) in try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: path) }
        try setDate(old)
        let marks = [MeasuredModel.small: [try mark(path)]]
        XCTAssertEqual(MeasuredModel.recognise(atPath: path, among: marks), .small)
        // Written over in place, with a later date
        let handle = try XCTUnwrap(FileHandle(forWritingAtPath: path))
        try handle.write(contentsOf: contents(500_000, seed: 9))
        try handle.close()
        try setDate(old.addingTimeInterval(1))
        XCTAssertNil(MeasuredModel.recognise(atPath: path, among: marks))
        // Another file with the date of the first one
        let copy = try write(contents(500_000, seed: 11), "copy.gguf")
        _ = try FileManager.default.replaceItemAt(URL(fileURLWithPath: path), withItemAt: URL(fileURLWithPath: copy))
        try setDate(old)
        XCTAssertNil(MeasuredModel.recognise(atPath: path, among: marks))
    }

    func testALinkIsTheFileItLeadsTo() throws {
        let path = try write(contents(500_000), "model.gguf"), link = folder.appendingPathComponent("link.gguf").path
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: path)
        XCTAssertEqual(MeasuredModel.recognise(atPath: link, among: [.larger: [try mark(path)]]), .larger)
    }

    func testEveryModelHasItsOwnMark() {
        // (The readers may have none yet: see ReaderModelTests)
        for model in [MeasuredModel.larger, .small] { XCTAssertEqual(MeasuredModel.marks[model]?.isEmpty, false, "\(model)") }
        let all = MeasuredModel.allCases.flatMap { MeasuredModel.marks[$0] ?? [] }
        XCTAssertEqual(Set(all.map(\.samples)).count, all.count)
        XCTAssertTrue(all.allSatisfy { $0.samples.count == 64 && $0.samples.allSatisfy(\.isHexDigit) && $0.bytes > 100_000_000 })
    }

    /// The file the server runs decides, also when it has the name of the bundled model: that name
    /// was given to more than one.
    func testTheServedFileDecidesTheWay() {
        let path = "/models/writeright-gemma3-270m-gec-Q4_K_M.gguf"
        let way = { (served: String, measured: MeasuredModel?) in
            GrammarProofreader.Engine.localModel(served: served, chosen: path, measured: measured)
        }
        XCTAssertEqual(way(path, .small), .measuredModel(.small))
        XCTAssertEqual(way("/models/any.gguf", .larger), .measuredModel(.larger))
        XCTAssertEqual(way(path, nil), .bundledModel, "an older file with that name is checked as before")
        XCTAssertEqual(GrammarProofreader.Engine.localModel(served: "/nowhere/model.gguf", chosen: path), .bundledModel)
    }

    /// The models that may be asked about single words are those that come or came with the app, each
    /// in its own way: under any name, and not the larger one of the earlier ones under one of theirs.
    func testTheWordJudgeIsAskedInItsOwnWayWhateverItsName() {
        let way = { (name: String, measured: MeasuredModel?) in
            LlamaServerManager.wordJudgeEndpoint(isServing: true, port: 1, apiKey: "k", modelPath: "/models/" + name, measured: measured)?.asking
        }
        let small = "writeright-gemma3-270m-gec-Q4_K_M.gguf", reader = "writeright-qwen3-0.6b-gec-Q4_K_M.gguf"
        let largeReader = "writeright-qwen3-1.7b-gec-Q4_K_M.gguf"
        XCTAssertEqual(way("mine.gguf", .small), .plain)
        XCTAssertEqual(way("mine.gguf", .reader), .inReply)
        XCTAssertEqual(way(small, .reader), .inReply)
        XCTAssertEqual(way(reader, .largeReader), .inReplyOfTheLargeReader)
        XCTAssertNil(way(small, .larger))
        XCTAssertNil(way(reader, .larger))
        XCTAssertEqual(way(small, nil), .plain, "the version that came with the app before")
        XCTAssertEqual(way(reader, nil), .inReply)
        XCTAssertEqual(way(largeReader, nil), .inReplyOfTheLargeReader)
        XCTAssertEqual(way("mine.gguf", .compactReader), .inReplyOfTheCompactReader)
        XCTAssertEqual(way("writeright-qwen3-0.6b-v2.gguf", nil), .inReplyOfTheCompactReader)
        // All are asked in the same way; how far ahead a word has to be is for each to say
        for asking in [WordAsking.inReplyOfTheLargeReader, .inReplyOfTheCompactReader] { XCTAssertEqual(asking.opening, WordAsking.inReply.opening) }
        XCTAssertNil(way("mine.gguf", nil))
    }

    func testAFileIsCalledAfterItsModel() {
        for model in MeasuredModel.allCases {
            let named = MeasuredModel.allCases.filter { $0.isNamed(in: "/models/" + model.fileName + "-Q4_K_M.gguf") }
            XCTAssertEqual(named, [model])
            XCTAssertFalse(model.isNamed(in: "/" + model.fileName + "/other.gguf"), "the folder does not count")
        }
        XCTAssertTrue(MeasuredModel.larger.isNamed(in: ModelDownloader.largerModel.filename))
    }

    // MARK: How it is asked

    func testAMeasuredModelHasItsOwnWay() {
        typealias Engine = GrammarProofreader.Engine
        XCTAssertFalse(Engine.measuredModel(.larger).typoFixerGoesFirst)
        XCTAssertTrue(Engine.measuredModel(.small).typoFixerGoesFirst)
        XCTAssertFalse(Engine.measuredModel(.larger).asksWithExamples)
        XCTAssertFalse(Engine.measuredModel(.small).asksWithExamples)
        XCTAssertEqual(Engine.measuredModel(.larger).latitude, .measuredLarger)
        XCTAssertEqual(Engine.measuredModel(.small).latitude, .measuredSmall)
        // and nobody else's changed
        for engine in [Engine.appleIntelligence, .bundledModel, .otherModel(.strict), .otherModel(.wide)] {
            XCTAssertFalse(engine.leavesRunTogetherWordsToTheModel)
            XCTAssertFalse(engine.asksTheTypoFixerAboutShortWords)
            XCTAssertTrue(engine.latitude.kinds.isEmpty)
        }
    }

    /// What goes to the model for `text`, what is offered for `reply`, and how often the typo fixer
    /// was asked.
    private func run(
        _ text: String, _ engine: GrammarProofreader.Engine, fixer: @escaping (String) -> String, reply: String?
    ) async throws -> (sent: String?, offered: String?, fixerCalls: Int) {
        var sent: String?, calls = 0
        let result = try await GrammarProofreader.suggestion(
            for: text, engine: engine, personalDictionary: [],
            typoFixer: { calls += 1; return fixer($0) },
            ask: { asked, withExamples in
                sent = asked
                XCTAssertFalse(withExamples)
                return reply.map { GrammarProofreader.Answer(content: $0, finishReason: "stop", latencyMs: 1) }
            }
        )
        return (sent, result?.corrected, calls)
    }

    func testTheLargerModelGetsTheTextAsTyped() async throws {
        let typed = "She will wodk in the gardn."
        let answer = try await run(typed, .measuredModel(.larger), fixer: { _ in "She will woke in the garden." }, reply: "She will work in the garden.")
        XCTAssertEqual(answer.sent, typed)
        XCTAssertEqual(answer.offered, "She will work in the garden.")
        XCTAssertEqual(answer.fixerCalls, 0, "the typo fixer has no say, and does not keep the main thread busy")
    }

    /// Without an answer of the larger model nothing is offered: the typo fixer's own guess is as
    /// often wrong as right where that model saw no slip.
    func testTheTypoFixerDoesNotStandInForTheLargerModel() async throws {
        let none = try await run("She sat in the gardn.", .measuredModel(.larger), fixer: { _ in "She sat in the garden." }, reply: nil)
        XCTAssertNil(none.offered)
        let missed = try await run("She sat in the gardn.", .measuredModel(.larger), fixer: { _ in "She sat in the garden." }, reply: "She sat in the gardn.")
        XCTAssertNil(missed.offered)
        let small = try await run("She sat in the gardn.", .measuredModel(.small), fixer: { _ in "She sat in the garden." }, reply: nil)
        XCTAssertEqual(small.offered, "She sat in the garden.")
    }

    func testTheTypoFixerIsASecondOpinionOnShortWords() async throws {
        let typed = "The door wqs open.", right = "The door was open."
        let agreed = try await run(typed, .measuredModel(.larger), fixer: { _ in right }, reply: right)
        XCTAssertEqual(agreed.offered, right)
        XCTAssertEqual(agreed.fixerCalls, 1)
        let alone = try await run(typed, .measuredModel(.larger), fixer: { $0 }, reply: right)
        XCTAssertNil(alone.offered)
    }

    /// The typo fixer runs where the keys are read: it is asked about a few sentences, never a long text.
    func testTheTypoFixerIsAskedAboutTheSentencesThatMatter() async throws {
        let quiet = "The lamp is on the table."
        let typed = [quiet, "The door wqs open.", quiet, "He said it wqs late!"].joined(separator: " ")
        var asked: [String] = []
        let answer = try await run(
            typed, .measuredModel(.larger), fixer: { asked.append($0); return $0.replacingOccurrences(of: "wqs", with: "was") },
            reply: typed.replacingOccurrences(of: "wqs", with: "was")
        )
        XCTAssertEqual(answer.offered, typed.replacingOccurrences(of: "wqs", with: "was"))
        XCTAssertEqual(asked, ["The door wqs open.", "He said it wqs late!"])

        let sentences = { (count: Int) in Array(repeating: "The door wqs open.", count: count).joined(separator: "\n") }
        XCTAssertEqual(GrammarProofreader.sentencesWithAChangedShortWord(from: sentences(30), to: "The door was open.").count, 4)
        let endless = "The door wqs open " + String(repeating: "and shut again ", count: 40)
        XCTAssertEqual(GrammarProofreader.sentencesWithAChangedShortWord(from: endless, to: "The door was open and shut again"), [])
    }

    /// "oftea" is "of tea"; the typo fixer makes "often" of it, and the small model would never see it.
    func testTheSmallModelSeesRunTogetherWordsAsTyped() async throws {
        let answer = try await run(
            "I had a cup oftea in the gardn.", .measuredModel(.small), fixer: { _ in "I had a cup often in the garden." },
            reply: "I had a cup of tea in the garden."
        )
        XCTAssertEqual(answer.sent, "I had a cup oftea in the garden.")
        XCTAssertEqual(answer.offered, "I had a cup of tea in the garden.")
        XCTAssertTrue(GrammarGuard.mayBeTwoWords("noone"))
        XCTAssertFalse(GrammarGuard.mayBeTwoWords("gardn"))
        XCTAssertFalse(GrammarGuard.mayBeTwoWords("often"), "a word")
        XCTAssertFalse(GrammarGuard.mayBeTwoWords("dogbark"), "no small word in it")
        XCTAssertEqual(GrammarGuard.leavingRunTogetherWords(of: "a  cup oftea,\nplease", in: "a  cup often,\nplease"), "a  cup oftea,\nplease")
        XCTAssertEqual(GrammarGuard.leavingRunTogetherWords(of: "a cup oftea", in: "a big cup often"), "a big cup often", "not word for word")
    }
}
