import XCTest
@testable import WriteRightCore

// GrammarProofreader.suggestion: the one function the app calls for a suggestion (EventTapController.proofreadText).
// Here a stub stands in for the model, so every branch runs without a server. The texts are
// made up; the codes in them are made up too.

/// A model that is sure of what the test tells it to answer, and notes what it was asked.
private final class StubModel: @unchecked Sendable {
    private let lock = NSLock()
    private var noted: [String] = []
    var requests: [String] { lock.withLock { noted } }

    private let reply: String?, finishReason: String?

    /// - Parameter reply: nil means it has no answer.
    init(reply: String?, finishReason: String? = "stop") {
        self.reply = reply
        self.finishReason = finishReason
    }

    func ask(_ text: String) -> GrammarProofreader.Answer? {
        lock.withLock { noted.append(text) }
        return reply.map { GrammarProofreader.Answer(content: $0, finishReason: finishReason, latencyMs: 7, pieces: SureModel.pieces(of: $0, [:])) }
    }
}

private func suggestion(
    for text: String, model: StubModel, dictionary: Set<String> = AppSettings.defaultPersonalDictionary
) async throws -> GrammarCheckResult? {
    try await GrammarProofreader.suggestion(for: text, model: .newest, personalDictionary: dictionary, ask: { model.ask($0) })
}

final class GrammarProofreaderTests: XCTestCase {
    func testTheModelGetsTheTextAsTypedWithoutTheSpacesAroundIt() async throws {
        let model = StubModel(reply: "the printer on the second floor is broken again")
        let result = try await suggestion(for: "  teh printer on the second floor is broken again  ", model: model)
        XCTAssertEqual(model.requests, ["teh printer on the second floor is broken again"])
        // What is offered is measured against what the user typed, trimmed
        XCTAssertEqual(result?.original, "teh printer on the second floor is broken again")
        XCTAssertEqual(result?.corrected, "the printer on the second floor is broken again")
        XCTAssertEqual(result?.latencyMs, 7)
    }

    // MARK: The reply goes through the check

    func testTheReplyGoesThroughTheCheck() async throws {
        // A digit lost in the code, a word invented, one real repair
        let model = StubModel(reply: "The parcel KX4471ZP9901238TU was certainly received at the depot.")
        let result = try await suggestion(for: "The parcel KX4471ZP99012385TU was recieved at the depot.", model: model)
        XCTAssertEqual(result?.corrected, "The parcel KX4471ZP99012385TU was received at the depot.")
        XCTAssertEqual(result?.original, "The parcel KX4471ZP99012385TU was recieved at the depot.")
    }

    func testNothingIsOfferedWhenTheCheckKeepsNothing() async throws {
        let model = StubModel(reply: "The invoice KX4471ZP9901238TU was sent to our accounts team last Tuesday.")
        let result = try await suggestion(for: "The invoice KX4471ZP99012385TU was sent to our accounts team last Tuesday.", model: model)
        XCTAssertNil(result)
        XCTAssertEqual(model.requests.count, 1)
    }

    func testThePersonalDictionaryReachesTheCheck() async throws {
        let result = try await suggestion(for: "open zentro notes and chek it", model: StubModel(reply: "open center notes and check it"), dictionary: ["zentro"])
        XCTAssertEqual(result?.corrected, "open zentro notes and check it")
    }

    // MARK: A reply that cannot be used

    func testWithoutAUsableReplyNothingIsOffered() async throws {
        for model in [
            StubModel(reply: nil),
            // Cut off at the token limit
            StubModel(reply: "the printer is broken", finishReason: "length"),
            // An answer, not a correction
            StubModel(reply: "Sure, here is how to fix a printer: switch it off and on again, then call the service desk."),
        ] {
            let result = try await suggestion(for: "teh printer is broken again", model: model)
            XCTAssertNil(result)
            XCTAssertEqual(model.requests.count, 1)
        }
    }

    func testAnErrorOfTheModelIsPassedOn() async {
        struct Down: Error {}
        do {
            _ = try await GrammarProofreader.suggestion(for: "this sentense would be sent", model: .newest, personalDictionary: [], ask: { _ in throw Down() })
            XCTFail("the error was swallowed")
        } catch {
            XCTAssertTrue(error is Down)
        }
    }

    // MARK: A text that is not sent at all

    func testATextWithNothingToProofreadIsNotSent() async throws {
        let long = Array(repeating: "the parcel is still at the depot", count: 58).joined(separator: " ")
        XCTAssertGreaterThan(GrammarGuard.tokenize(long).count, GrammarGuard.mostWordsOfAText)
        for text in ["KX4471ZP99012385TU", "+1 (415) 555-0132", "/usr/local/etc/nginx/sites-enabled/default.conf", "abc", long] {
            let model = StubModel(reply: text + ".")
            let result = try await suggestion(for: text, model: model)
            XCTAssertNil(result, "\(text.prefix(40))")
            XCTAssertTrue(model.requests.isEmpty, "\(text.prefix(40)) was sent to the model")
        }
    }

    /// Words of the personal dictionary are the user's own: a text made of nothing else is
    /// not a text to proofread.
    func testATextOfPersonalWordsOnlyIsNotSent() async throws {
        let model = StubModel(reply: "Zenith Karol.")
        let result = try await suggestion(for: "zentro kirel", model: model, dictionary: ["zentro", "kirel"])
        XCTAssertNil(result)
        XCTAssertTrue(model.requests.isEmpty)
    }

    // MARK: Where the check runs

    /// The check asks the spell checker and lines up long texts: it must not run on the actor
    /// that draws the interface.
    @MainActor
    func testTheCheckRunsOffTheCallersActor() async throws {
        final class Seen: @unchecked Sendable {
            let lock = NSLock()
            var onMain: [String: Bool] = [:]
            func note(_ name: String) { lock.withLock { onMain[name] = Thread.isMainThread } }
        }
        let seen = Seen(), check = GrammarProofreader.Gate.grammarGuard
        var gate = check
        gate.worthSending = { text, dictionary in
            seen.note("worthSending")
            return check.worthSending(text, dictionary)
        }
        gate.review = { original, proposal, dictionary, confidence, model in
            seen.note("review")
            return check.review(original, proposal, dictionary, confidence, model)
        }
        let model = StubModel(reply: "the printer is broken again")
        let result = try await GrammarProofreader.suggestion(for: "the printer is brokn again", model: .newest, personalDictionary: [], gate: gate) { text in
            seen.note("ask")
            return model.ask(text)
        }
        XCTAssertEqual(result?.corrected, "the printer is broken again")
        XCTAssertEqual(seen.onMain["ask"], true, "the request was not started from the caller's actor")
        XCTAssertEqual(seen.onMain["worthSending"], false, "the pre-check ran on the main actor")
        XCTAssertEqual(seen.onMain["review"], false, "the check ran on the main actor")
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
