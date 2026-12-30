import XCTest
@testable import WriteRightCore

// GrammarProofreader.suggestion: the one function the app calls for a suggestion, whichever
// engine answers (EventTapController.proofreadText, AppleFoundationGrammarEngine.proofread).
// Here a stub stands in for the model, so every branch runs without a server. The texts are
// made up; the codes in them are made up too.

/// A model that answers what the test tells it to, and notes what it was asked.
private final class StubModel: @unchecked Sendable {
    struct Request: Equatable {
        let text: String
        let withExamples: Bool
    }

    private let lock = NSLock()
    private var noted: [Request] = []
    var requests: [Request] {
        lock.lock()
        defer { lock.unlock() }
        return noted
    }

    /// What the model answers for the text it is sent; nil means it has no answer.
    let answer: @Sendable (String) -> GrammarProofreader.Answer?

    init(answer: @escaping @Sendable (String) -> GrammarProofreader.Answer?) {
        self.answer = answer
    }

    convenience init(reply: String?, finishReason: String? = "stop") {
        self.init { _ in reply.map { GrammarProofreader.Answer(content: $0, finishReason: finishReason, latencyMs: 7) } }
    }

    func ask(_ text: String, withExamples: Bool) -> GrammarProofreader.Answer? {
        lock.lock()
        noted.append(Request(text: text, withExamples: withExamples))
        lock.unlock()
        return answer(text)
    }
}

private let everyEngine: [GrammarProofreader.Engine] = [.appleIntelligence, .bundledModel, .otherModel(.strict)]

/// The app's own typo fixer, as the app calls it.
private func suggestion(
    for text: String,
    engine: GrammarProofreader.Engine,
    model: StubModel,
    dictionary: Set<String> = AppSettings.defaultPersonalDictionary
) async throws -> GrammarCheckResult? {
    let corrector = FastTypoCorrector()
    return try await GrammarProofreader.suggestion(
        for: text,
        engine: engine,
        personalDictionary: dictionary,
        typoFixer: { GrammarProofreader.typoFixed($0, by: corrector, personalDictionary: dictionary) },
        ask: { sent, withExamples in model.ask(sent, withExamples: withExamples) }
    )
}

final class GrammarProofreaderTests: XCTestCase {
    // MARK: What each engine is asked

    func testTheBundledModelAndAppleIntelligenceGetTheTypoFixersTextWithoutExamples() async throws {
        for engine in [GrammarProofreader.Engine.bundledModel, .appleIntelligence] {
            let model = StubModel(reply: "The printer on the second floor is broken again.")
            let result = try await suggestion(for: "  teh printer on the second floor is broken again  ", engine: engine, model: model)
            // The typo fixer went first: the model saw "The", not "teh"
            XCTAssertEqual(model.requests, [.init(text: "The printer on the second floor is broken again", withExamples: false)], "\(engine)")
            // What is offered is measured against what the user typed, trimmed
            XCTAssertEqual(result?.original, "teh printer on the second floor is broken again", "\(engine)")
            XCTAssertEqual(result?.corrected, "The printer on the second floor is broken again.", "\(engine)")
            XCTAssertEqual(result?.latencyMs, 7, "\(engine)")
        }
    }

    func testAnyOtherModelGetsTheTextAsTypedWithExamples() async throws {
        let model = StubModel(reply: "The printer on the second floor is broken again.")
        let result = try await suggestion(for: "teh printer on the second floor is broken again", engine: .otherModel(.strict), model: model)
        XCTAssertEqual(model.requests, [.init(text: "teh printer on the second floor is broken again", withExamples: true)])
        XCTAssertEqual(result?.corrected, "The printer on the second floor is broken again.")
    }

    // MARK: The reply goes through the check, whichever engine gave it

    func testEveryEnginesReplyGoesThroughTheCheck() async throws {
        for engine in everyEngine {
            // A digit lost in the code, a word invented, one real repair
            let model = StubModel(reply: "The parcel KX4471ZP9901238TU was certainly received at the depot.")
            let result = try await suggestion(for: "The parcel KX4471ZP99012385TU was recieved at the depot.", engine: engine, model: model)
            XCTAssertEqual(result?.corrected, "The parcel KX4471ZP99012385TU was received at the depot.", "\(engine)")
            XCTAssertEqual(result?.original, "The parcel KX4471ZP99012385TU was recieved at the depot.", "\(engine)")
        }
    }

    func testNothingIsOfferedWhenTheCheckKeepsNothing() async throws {
        for engine in everyEngine {
            let model = StubModel(reply: "The invoice was received by our accounts team last Tuesday.")
            let result = try await suggestion(for: "The invoice was sent to our accounts team last Tuesday.", engine: engine, model: model)
            XCTAssertNil(result, "\(engine)")
            XCTAssertEqual(model.requests.count, 1, "\(engine)")
        }
    }

    func testThePersonalDictionaryReachesTheCheck() async throws {
        for engine in everyEngine {
            let model = StubModel(reply: "Open center notes and check it.")
            let result = try await suggestion(
                for: "open zentro notes and chek it", engine: engine, model: model, dictionary: ["zentro"]
            )
            XCTAssertEqual(result?.corrected, "Open zentro notes and check it.", "\(engine)")
        }
    }

    func testTheLatitudeOfTheEngineReachesTheCheck() async throws {
        // A correctly spelt word made a word one slip away: only from a model that is trusted
        // to read the sentence
        let text = "What dose the ticket cost?"
        let reply = "What does the ticket cost?"
        let wide = try await suggestion(for: text, engine: .otherModel(.wide), model: StubModel(reply: reply))
        XCTAssertEqual(wide?.corrected, reply)
        for engine in everyEngine {
            let strict = try await suggestion(for: text, engine: engine, model: StubModel(reply: reply))
            XCTAssertNil(strict, "\(engine)")
        }
    }

    // MARK: A reply that cannot be used

    func testWithoutAUsableReplyTheTypoFixersOwnRepairsAreOfferedAfterTheCheck() async throws {
        let text = "teh printer is broken again"
        let unusable: [StubModel] = [
            StubModel(reply: nil),
            // Cut off at the token limit
            StubModel(reply: "The printer is broken", finishReason: "length"),
            // An answer, not a correction
            StubModel(reply: "Sure, here is how to fix a printer: switch it off and on again, then call the service desk."),
        ]
        for model in unusable {
            for engine in [GrammarProofreader.Engine.bundledModel, .appleIntelligence] {
                let result = try await suggestion(for: text, engine: engine, model: model)
                // ("teh" -> "the" is the repair; the capital comes along with it)
                XCTAssertEqual(result?.corrected, "The printer is broken again", "\(engine)")
                XCTAssertEqual(result?.original, text, "\(engine)")
            }
            // Another model has no typo fixer in front of it: nothing to offer
            let other = try await suggestion(for: text, engine: .otherModel(.strict), model: model)
            XCTAssertNil(other)
        }
    }

    func testAnErrorOfTheEngineIsPassedOn() async {
        struct Down: Error {}
        for engine in everyEngine {
            do {
                _ = try await GrammarProofreader.suggestion(
                    for: "this sentense would be sent",
                    engine: engine,
                    personalDictionary: [],
                    typoFixer: { $0 },
                    ask: { _, _ in throw Down() }
                )
                XCTFail("\(engine): the error was swallowed")
            } catch {
                XCTAssertTrue(error is Down, "\(engine)")
            }
        }
    }

    // MARK: A text that is not sent at all

    func testATextWithNothingToProofreadIsNotSentByAnyEngine() async throws {
        let long = Array(repeating: "the parcel is still at the depot", count: 58).joined(separator: " ")
        XCTAssertGreaterThan(GrammarGuard.tokenize(long).count, GrammarGuard.mostWordsOfAText)
        let notSent = [
            "KX4471ZP99012385TU",
            "+1 (415) 555-0132",
            "/usr/local/etc/nginx/sites-enabled/default.conf",
            "deadbeef",
            "buildbox",
            "abc",
            long,
        ]
        for engine in everyEngine {
            for text in notSent {
                let model = StubModel(reply: text + ".")
                let result = try await suggestion(for: text, engine: engine, model: model)
                XCTAssertNil(result, "\(engine): \(text.prefix(40))")
                XCTAssertTrue(model.requests.isEmpty, "\(engine): \(text.prefix(40)) was sent to the model")
            }
        }
    }

    /// Words of the personal dictionary are the user's own: a text made of nothing else is
    /// not a text to proofread.
    func testATextOfPersonalWordsOnlyIsNotSent() async throws {
        for engine in everyEngine {
            let model = StubModel(reply: "Zenith Karol.")
            let result = try await suggestion(for: "zentro kirel", engine: engine, model: model, dictionary: ["zentro", "kirel"])
            XCTAssertNil(result, "\(engine)")
            XCTAssertTrue(model.requests.isEmpty, "\(engine)")
        }
    }

    // MARK: Where the check runs

    /// The check asks the spell checker and lines up long texts: it must not run on the actor
    /// that draws the interface. The typo fixer belongs to that actor and stays on it.
    @MainActor
    func testTheCheckRunsOffTheCallersActorAndTheTypoFixerOnIt() async throws {
        final class Seen: @unchecked Sendable {
            let lock = NSLock()
            var onMain: [String: Bool] = [:]
            func note(_ name: String) {
                lock.lock()
                onMain[name] = Thread.isMainThread
                lock.unlock()
            }
        }
        let seen = Seen()
        let gate = GrammarProofreader.Gate(
            worthSending: { text, dictionary in
                seen.note("worthSending")
                return GrammarProofreader.Gate.grammarGuard.worthSending(text, dictionary)
            },
            offer: { original, proposal, dictionary, latitude, fixes in
                seen.note("offer")
                return GrammarProofreader.Gate.grammarGuard.offer(original, proposal, dictionary, latitude, fixes)
            }
        )
        let result = try await GrammarProofreader.suggestion(
            for: "the printer is brokn again",
            engine: .bundledModel,
            personalDictionary: [],
            gate: gate,
            typoFixer: { text in
                seen.note("typoFixer")
                return text
            },
            ask: { _, _ in
                seen.note("ask")
                return GrammarProofreader.Answer(content: "The printer is broken again.", finishReason: "stop", latencyMs: 1)
            }
        )
        XCTAssertEqual(result?.corrected, "The printer is broken again.")
        XCTAssertEqual(seen.onMain["typoFixer"], true, "the typo fixer left the caller's actor")
        XCTAssertEqual(seen.onMain["ask"], true, "the request was not started from the caller's actor")
        XCTAssertEqual(seen.onMain["worthSending"], false, "the pre-check ran on the main actor")
        XCTAssertEqual(seen.onMain["offer"], false, "the check ran on the main actor")
    }

    // MARK: Which engine, which latitude

    func testTheEngineForALocalModelFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("writeright-engine-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func file(_ name: String, bytes: UInt64) throws -> String {
            let url = folder.appendingPathComponent(name)
            XCTAssertTrue(FileManager.default.createFile(atPath: url.path, contents: nil))
            let handle = try FileHandle(forWritingTo: url)
            // (a file with a hole: no space is taken on the disk)
            try handle.truncate(atOffset: bytes)
            try handle.close()
            return url.path
        }
        let small = try file("some-small-model.gguf", bytes: 4096)
        let large = try file("some-larger-model.gguf", bytes: GrammarGuard.Latitude.bytesOfALargerModel)
        let bundled = try file("writeright-gemma3-270m-gec-Q4_K_M.gguf", bytes: GrammarGuard.Latitude.bytesOfALargerModel)

        XCTAssertEqual(GrammarProofreader.Engine.localModel(served: small, chosen: small), .otherModel(.strict))
        XCTAssertEqual(GrammarProofreader.Engine.localModel(served: large, chosen: large), .otherModel(.wide))
        // The bundled model is asked in its own way and checked strictly, whatever its size
        XCTAssertEqual(GrammarProofreader.Engine.localModel(served: bundled, chosen: small), .bundledModel)
        XCTAssertEqual(GrammarProofreader.Engine.localModel(served: small, chosen: bundled), .bundledModel)
        XCTAssertEqual(GrammarGuard.Latitude.forModel(atPath: bundled), .strict)
        // A file that is not there is a model nothing is known about
        XCTAssertEqual(GrammarProofreader.Engine.localModel(served: folder.appendingPathComponent("gone.gguf").path, chosen: ""), .otherModel(.strict))

        XCTAssertTrue(GrammarProofreader.Engine.bundledModel.typoFixerGoesFirst)
        XCTAssertTrue(GrammarProofreader.Engine.appleIntelligence.typoFixerGoesFirst)
        XCTAssertFalse(GrammarProofreader.Engine.otherModel(.wide).typoFixerGoesFirst)
        XCTAssertFalse(GrammarProofreader.Engine.bundledModel.asksWithExamples)
        XCTAssertTrue(GrammarProofreader.Engine.otherModel(.strict).asksWithExamples)
        XCTAssertEqual(GrammarProofreader.Engine.appleIntelligence.latitude, .strict)
    }

    func testAReplyCutOffOrNotACorrectionIsNotUsable() {
        func usable(_ content: String, _ finish: String?, sent: String) -> String? {
            GrammarProofreader.usableText(of: .init(content: content, finishReason: finish, latencyMs: 1), sent: sent)
        }
        let sent = "this is a much longer text that was typed"
        XCTAssertEqual(usable("This is a much longer text that was typed.", "stop", sent: sent), "This is a much longer text that was typed.")
        XCTAssertNil(usable("This is a much longer text", "length", sent: sent))
        XCTAssertNil(usable(sent, "stop", sent: sent))
        XCTAssertNil(usable("Ok.", "stop", sent: sent))
    }
}
