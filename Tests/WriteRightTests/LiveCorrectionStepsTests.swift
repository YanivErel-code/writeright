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

    private let server = LlamaNextWordScorer.Endpoint(port: 18999, apiKey: "key-of-this-start", asking: .inReply)
    private var address: LlamaNextWordScorer.Endpoint { server }

    @MainActor
    func testNobodyIsAskedWhileGrammarSuggestionsAreOff() {
        let access = WordJudgeAccess()
        XCTAssertEqual(access.endpoint(suggestionsOn: true, server: server), address)
        // Switched off: typing sends nothing to the model, as before the fixer learned to ask
        XCTAssertNil(access.endpoint(suggestionsOn: false, server: server))
        // No running server of the app's own with the measured model
        XCTAssertNil(access.endpoint(suggestionsOn: true, server: nil))
    }

    @MainActor
    func testSentenceOnItsWayToTheModelMayBeAskedAbout() throws {
        // A sentence the user asked to have proofread goes to the model in any case, so its
        // words may be asked about while it is cleaned up, whatever the switch says.
        let access = WordJudgeAccess()
        let inside = access.whileCleaningForProofread { access.endpoint(suggestionsOn: false, server: server) }
        XCTAssertEqual(inside, address)
        XCTAssertNil(access.endpoint(suggestionsOn: false, server: server), "only for that sentence")

        struct Stopped: Error {}
        XCTAssertThrowsError(try access.whileCleaningForProofread { throw Stopped() })
        XCTAssertEqual(access.cleaningForProofread, 0)
        XCTAssertNil(access.endpoint(suggestionsOn: false, server: server))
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
            XCTAssertNil(access.whileCleaningForProofread { access.endpoint(suggestionsOn: true, server: server) })
            return access.endpoint(suggestionsOn: true, server: server)
        }
        XCTAssertEqual(during, .some(nil))
        XCTAssertEqual(access.endpoint(suggestionsOn: true, server: server), address)

        // A proofread that fails is over all the same
        struct Failed: Error {}
        do {
            try await access.whileProofreading { throw Failed() }
            XCTFail("should have thrown")
        } catch {}
        XCTAssertEqual(access.proofreadsInFlight, 0)
        XCTAssertEqual(access.endpoint(suggestionsOn: true, server: server), address)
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
        func serving(_ ready: Bool, apple: Bool, running: Bool) -> Bool {
            LlamaServerManager.isServing(ready: ready, usingAppleIntelligence: apple, ownProcessRunning: running)
        }
        XCTAssertTrue(serving(true, apple: false, running: true))
        XCTAssertFalse(serving(false, apple: false, running: true))
        XCTAssertFalse(serving(true, apple: false, running: false))
        // Apple Intelligence chosen as the engine: no sentence goes to the local server, and so
        // no question of the typo fixer either
        XCTAssertFalse(serving(true, apple: true, running: true))
        let measured = "/models/writeright-gemma3-270m-gec-Q4_K_M.gguf"
        XCTAssertNil(LlamaServerManager.wordJudgeEndpoint(
            isServing: serving(true, apple: true, running: true), port: 18999, apiKey: "k", modelPath: measured
        ))
        XCTAssertNotNil(LlamaServerManager.wordJudgeEndpoint(
            isServing: serving(true, apple: false, running: true), port: 18999, apiKey: "k", modelPath: measured
        ))
    }

    /// Stands in for llama-server: takes the same arguments, listens on the port it is given and
    /// answers the health check. It loads no model and never sees a sentence.
    private static let standInServer = """
    #!/usr/bin/perl
    use strict;
    use IO::Socket::INET;
    my $port = 0;
    for my $i (0 .. $#ARGV - 1) { $port = $ARGV[$i + 1] if $ARGV[$i] eq '--port'; }
    my $server = IO::Socket::INET->new(LocalAddr => '127.0.0.1', LocalPort => $port, Listen => 5, ReuseAddr => 1) or exit 3;
    while (my $client = $server->accept) {
        while (defined(my $line = <$client>)) { last if $line =~ /^\\r?\\n$/; }
        my $body = '{"status":"ok"}';
        print $client "HTTP/1.1 200 OK\\r\\nContent-Type: application/json\\r\\nContent-Length: " . length($body) . "\\r\\nConnection: close\\r\\n\\r\\n" . $body;
        close $client;
    }

    """

    func testRunningServerIsAskedOnlyWithTheMeasuredModel() async throws {
        let perl = "/usr/bin/perl"
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: perl), "The stand-in server needs \(perl)")
        let folder = TestStateFolder(named: "writeright-judge-server-test")
        defer { folder.remove() }
        let files = FileManager.default
        try files.createDirectory(atPath: folder.path, withIntermediateDirectories: true)
        let binary = (folder.path as NSString).appendingPathComponent("stand-in-server")
        try Self.standInServer.write(toFile: binary, atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: binary)
        // Only the names matter: the stand-in server does not open them
        let measured = (folder.path as NSString).appendingPathComponent("writeright-gemma3-270m-gec-Q4_K_M.gguf")
        let other = (folder.path as NSString).appendingPathComponent("gemma-3-1b-it-Q4_K_M.gguf")
        for path in [measured, other] {
            XCTAssertTrue(files.createFile(atPath: path, contents: Data("not a model".utf8)))
        }
        // A port the system picks: never the app's own
        let port = try XCTUnwrap(LlamaServerManager.availableLoopbackPort(preferred: 0))
        let manager = await MainActor.run {
            LlamaServerManager(
                port: port,
                modelPath: other,
                binaryPath: binary,
                stateDirectory: (folder.path as NSString).appendingPathComponent("state")
            )
        }
        addTeardownBlock {
            await MainActor.run { manager.stop() }
        }

        // Serving, with a model the confidence rule was never measured on: sentences are
        // proofread there, and the typo fixer has nobody to ask
        await manager.ensureRunning()
        var (status, serving, address) = await MainActor.run {
            (manager.state.statusText, manager.isServing, manager.wordJudgeEndpoint)
        }
        try XCTSkipUnless(serving, "The stand-in server did not start: \(status)")
        XCTAssertNil(address)

        // The same server manager with the measured model
        await manager.restart(modelPath: measured)
        (status, serving, address) = await MainActor.run {
            (manager.state.statusText, manager.isServing, manager.wordJudgeEndpoint)
        }
        XCTAssertTrue(serving, status)
        let (runningPort, key) = await MainActor.run { (manager.port, manager.apiKey) }
        XCTAssertEqual(address?.port, runningPort)
        XCTAssertEqual(address?.apiKey, key)
        XCTAssertEqual(key.count, 64)

        // Stopped: nobody to ask again
        await MainActor.run { manager.stop() }
        address = await MainActor.run { manager.wordJudgeEndpoint }
        XCTAssertNil(address)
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
