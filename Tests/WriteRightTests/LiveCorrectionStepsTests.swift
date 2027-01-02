import Foundation
import XCTest
@testable import WriteRightCore

/// The word that was just typed: in which order the key handler decides about it, and when the
/// local model may be asked.
final class LiveCorrectionStepsTests: XCTestCase {
    private enum Reason: Equatable {
        case codeEditor, notOnScreen
    }

    private typealias Outcome = LiveCorrectionSteps.Outcome<String, Reason>

    /// What the keyboard record holds, and what the text field really shows.
    private let typed = "after the war they finally signed the peece"
    private let onScreen = "All we ever wanted was the peece"

    /// The steps as the key handler runs them, on a real fixer whose judge is watched.
    private final class Run {
        let probe = JudgeProbe(ScriptedJudge { _, _ in .sure("peace") })
        let fixer = FastTypoCorrector()
        var steps: [String] = []

        init() {
            fixer.wordJudge = probe
        }

        func outcome(
            of typed: String,
            heldBackHere: Reason? = nil,
            gate: LiveCorrectionSteps.Gate<String, Reason>
        ) -> Outcome {
            LiveCorrectionSteps.run(
                heldBackHere: heldBackHere,
                wouldFix: {
                    steps.append("would fix")
                    return fixer.wouldCorrectTrailingSpan(in: typed, allowFieldStartCapitalization: false)
                },
                firstLook: {
                    steps.append("first look")
                    return fixer.mayCorrectTrailingSpan(in: typed, allowFieldStartCapitalization: false)
                },
                gate: {
                    steps.append("gate")
                    return gate
                },
                decide: { text in
                    steps.append("decide")
                    fixer.resetCapsLockStreak()
                    return fixer.correctTrailingSpan(in: text, allowFieldStartCapitalization: false)?.replacement
                }
            )
        }
    }

    func testTextThatMayNotBeCorrectedNeverReachesTheModel() {
        // A terminal line that is not on screen (it may be a password), or a field that cannot
        // be read: the sentence must not be shown to the model, and nothing is decided.
        let run = Run()
        XCTAssertEqual(run.outcome(of: typed, gate: .closed(.notOnScreen)), .heldBack(.notOnScreen))
        XCTAssertEqual(run.steps, ["first look", "gate"])
        XCTAssertTrue(run.probe.all.isEmpty, "asked about: \(run.probe.all.map(\.textBefore))")
    }

    func testDecisionIsMadeOnTheTextTheGateHandsOver() {
        // The keyboard record can be stale; what is corrected, and what the model is shown, is
        // the text read back from the field.
        let run = Run()
        XCTAssertEqual(run.outcome(of: typed, gate: .open(onScreen)), .fix("peace"))
        XCTAssertEqual(run.steps, ["first look", "gate", "decide"])
        XCTAssertEqual(run.probe.all.map(\.textBefore), ["All we ever wanted was the"])
    }

    func testWordThatNeedsNothingAsksNobody() {
        let run = Run()
        XCTAssertEqual(run.outcome(of: "after the war they finally signed the peace", gate: .open(onScreen)), .nothingToFix)
        XCTAssertEqual(run.steps, ["first look"], "no other app is queried for a word that needs no fix")
        XCTAssertTrue(run.probe.all.isEmpty)
    }

    func testPlaceWhereWordsAreLeftAloneIsOnlyReported() {
        let run = Run()
        XCTAssertEqual(run.outcome(of: typed, heldBackHere: .codeEditor, gate: .open(onScreen)), .heldBack(.codeEditor))
        XCTAssertEqual(run.steps, ["would fix"])
        XCTAssertTrue(run.probe.all.isEmpty)
        // Nothing to report for a word that needs no fix
        let quiet = Run()
        XCTAssertEqual(
            quiet.outcome(of: "after the war they finally signed the peace", heldBackHere: .codeEditor, gate: .open(onScreen)),
            .nothingToFix
        )
        XCTAssertEqual(quiet.steps, ["would fix"])
    }

    func testDecisionThatChangesNothingIsNothingToFix() {
        let unsure = Run()
        unsure.fixer.wordJudge = ScriptedJudge { _, _ in .notSure }
        XCTAssertEqual(unsure.outcome(of: typed, gate: .open(typed)), .nothingToFix)
        XCTAssertEqual(unsure.steps, ["first look", "gate", "decide"])
    }

    // MARK: - When the model may be asked

    private let server = LlamaNextWordScorer.Endpoint(port: 18999, apiKey: "key-of-this-start", asking: MeasuredModel.newest.wordAsking)

    @MainActor
    func testNobodyIsAskedWhileGrammarSuggestionsAreOff() {
        let access = WordJudgeAccess()
        XCTAssertEqual(access.endpoint(suggestionsOn: true, server: server), self.server)
        // Switched off: typing sends nothing to the model, as before the fixer learned to ask
        XCTAssertNil(access.endpoint(suggestionsOn: false, server: server))
        // No running server of the app's own with the measured model
        XCTAssertNil(access.endpoint(suggestionsOn: true, server: nil))
    }

    @MainActor
    func testNobodyIsAskedWhileTheServerProofreads() async {
        // The server handles one request at a time: a question now would only wait for nothing
        let access = WordJudgeAccess()
        let server = self.server
        let during: LlamaNextWordScorer.Endpoint?? = await access.whileProofreading {
            await access.whileProofreading {
                XCTAssertEqual(access.proofreadsInFlight, 2)
            }
            XCTAssertEqual(access.proofreadsInFlight, 1)
            return access.endpoint(suggestionsOn: true, server: server)
        }
        XCTAssertEqual(during, .some(nil))
        XCTAssertEqual(access.endpoint(suggestionsOn: true, server: server), self.server)

        // A proofread that fails is over all the same
        struct Failed: Error {}
        do {
            try await access.whileProofreading { throw Failed() }
            XCTFail("should have thrown")
        } catch {}
        XCTAssertEqual(access.proofreadsInFlight, 0)
        XCTAssertEqual(access.endpoint(suggestionsOn: true, server: server), self.server)
    }

    @MainActor
    func testScorerHasNobodyToAskOffTheMainThreadOrWhileSwitchedOff() {
        let access = WordJudgeAccess()
        let server = self.server
        var suggestionsOn = true
        let read: @MainActor () -> LlamaNextWordScorer.Endpoint? = {
            access.endpoint(suggestionsOn: suggestionsOn, server: server)
        }
        // The way the app wires it up
        let scorer = LlamaNextWordScorer(endpoint: { WordJudgeAccess.onMainThread(read) })
        XCTAssertTrue(scorer.isReady)

        final class OtherThread: @unchecked Sendable {
            let scorer: LlamaNextWordScorer
            var ready: Bool?
            init(_ scorer: LlamaNextWordScorer) { self.scorer = scorer }
        }
        let elsewhere = OtherThread(scorer)
        let done = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            elsewhere.ready = elsewhere.scorer.isReady
            done.signal()
        }
        done.wait()
        XCTAssertEqual(elsewhere.ready, false, "all the state it reads belongs to the main thread")

        suggestionsOn = false
        XCTAssertFalse(scorer.isReady)
        // With nobody to ask, the judge does not wait and nothing is sent
        let judge = ModelWordJudge(scorer: scorer)
        let start = Date()
        XCTAssertEqual(judge.choose(among: ["piece", "peace"], after: "she gave me the biggest", insteadOf: "peece"), .unavailable)
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.02)
    }

    // MARK: - The app's own server

    func testServingRule() {
        XCTAssertTrue(LlamaServerManager.isServing(ready: true, ownProcessRunning: true))
        XCTAssertFalse(LlamaServerManager.isServing(ready: false, ownProcessRunning: true))
        XCTAssertFalse(LlamaServerManager.isServing(ready: true, ownProcessRunning: false))
    }

    func testStateFolderOfATestIsChosenByTheEnvironmentAndRemoved() throws {
        let parent = (NSTemporaryDirectory() as NSString).appendingPathComponent("writeright-state-parent-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(atPath: parent) }
        let chosen = TestStateFolder(named: "writeright-live-test", environment: [TestStateFolder.environmentKey: parent])
        XCTAssertEqual((chosen.path as NSString).deletingLastPathComponent, parent)
        XCTAssertTrue((chosen.path as NSString).lastPathComponent.hasPrefix("writeright-live-test-"))
        // Without the variable: the system's folder for temporary files
        let standard = TestStateFolder(named: "writeright-live-test", environment: [:])
        XCTAssertTrue(standard.path.hasPrefix(NSTemporaryDirectory()))
        XCTAssertEqual(TestStateFolder(named: "x", environment: [TestStateFolder.environmentKey: ""]).path.hasPrefix(NSTemporaryDirectory()), true)

        // A server manager makes the folder when it starts a server; afterwards nothing is left
        try FileManager.default.createDirectory(atPath: chosen.path, withIntermediateDirectories: true)
        try "1\n".write(toFile: (chosen.path as NSString).appendingPathComponent("llama-server.pid"), atomically: true, encoding: .utf8)
        chosen.remove()
        XCTAssertFalse(FileManager.default.fileExists(atPath: chosen.path))
    }
}
