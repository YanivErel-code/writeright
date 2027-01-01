import XCTest
@testable import WriteRightCore

final class WriteRightTests: XCTestCase {
    func testAppAttributionString() {
        XCTAssertEqual(AppSettings.appAttribution, "Designed and built by Yaniv Erel")
    }

    func testFastTypoCorrectorFixesRealWorldSlips() {
        let corrector = FastTypoCorrector()
        let cases: [(String, String, String)] = [
            ("omn", "i want an app omn", "on"),
            ("grammer", "that will check my grammer", "grammar"),
            ("coreect", "and coreect", "correct"),
            ("oyu", "can oyu", "you"),
            ("tetst", "to tetst", "test"),
            ("defualt", "what is my defualt", "default"),
            ("moel", "what is my default moel", "model"),
            ("tej", "is tej", "the"),
            ("owrks", "auto update owrks", "works"),
            ("backgournd", "still picks up backgournd", "background"),
            ("magsapce", "i switched to magsapce", "MagSafe"),
            ("geting", "why it is only geting", "getting"),
            ("i", "i", "I"),
            ("Oyu", "Oyu", "You"),
            ("Defualt", "Defualt", "Default"),
            ("undderstand", "yes I undderstand", "understand"),
            ("underssad", "yes I underssad", "understand"),
            ("france", "the capital of france", "France"),
            ("waulity", "check waulity again", "quality"),
            ("avalible", "model avalible", "available")
        ]

        for (word, context, expected) in cases {
            let actual = corrector.correctWord(word, inSentence: context)
            XCTAssertEqual(actual, expected, "Expected '\(word)' in '\(context)' to become '\(expected)', got '\(actual ?? "nil")'")
        }
    }

    func testFastTypoCorrectorPreservesCLICodeAndHebrew() {
        let corrector = FastTypoCorrector()
        let untouched = [
            "git", "status", "agy", "--model", "/compact",
            "dev@mac-studio.local", "90w", "camelCase",
            "WriteRight", "iPad", "macOS", "SSH", "GGUF",
            "config.toml", "snake_case", "https://example.com",
            "שלום", "בדיקה", "writeright", "ollama", "codex"
        ]

        for token in untouched {
            let actual = corrector.correctWord(token, inSentence: token)
            XCTAssertNil(actual, "Token '\(token)' should not be auto-corrected, got '\(actual ?? "")'")
        }
    }

    func testSessionIgnoreStopsReCorrectingWord() {
        let corrector = FastTypoCorrector()
        XCTAssertEqual(corrector.correctWord("coreect"), "correct")
        corrector.ignoreForSession("coreect")
        XCTAssertNil(corrector.correctWord("coreect"))
    }

    func testCapsLockAndSentenceStartCapitalization() {
        let corrector = FastTypoCorrector()

        // 1. Accidental Caps Lock prefix + lowercase sentence start after '?'
        let s1 = "ARE YOU DONE OR are you keeping working like a asked? and why it didn't correct the capital?"
        let fixed1 = corrector.applyLiveCorrectionsToSentence(s1)
        XCTAssertEqual(
            fixed1,
            "Are you done or are you keeping working like a asked? And why it didn't correct the capital?"
        )

        // 2. All-caps typo sentence ("WHA IS THIS?" -> "What is this?")
        XCTAssertEqual(corrector.applyLiveCorrectionsToSentence("WHA IS THIS?"), "What is this?")

        // 3. Inverted Caps Lock ("tHIS" -> "This") while preserving Apple brands ("iOS", "macOS")
        XCTAssertEqual(corrector.applyLiveCorrectionsToSentence("tHIS works on iOS and macOS."), "This works on iOS and macOS.")

        // 4. Preserve intentional single emphasized word and real acronyms
        let s4 = "Do NOT touch SSH or GGUF on US servers."
        XCTAssertEqual(corrector.applyLiveCorrectionsToSentence(s4), s4)

        // 5. Live typing simulation: field-start cap + "? and " + 2-word Caps-Lock streak
        let live = FastTypoCorrector()
        let hello = live.correctTrailingSpan(in: "hello", allowFieldStartCapitalization: true)
        XCTAssertEqual(hello?.replacement, "Hello")

        // Terminal skips field-start cap on word 1 (so unknown CLI commands aren't capitalized),
        // but DOES capitalize after "? " in natural English
        XCTAssertNil(live.correctTrailingSpan(in: "hello", allowFieldStartCapitalization: false))
        let afterQ = live.correctTrailingSpan(in: "are you done? and", allowFieldStartCapitalization: false)
        XCTAssertEqual(afterQ?.replacement, "And")

        // Live Caps-Lock streak: "ARE " waits, "YOU " fixes "ARE YOU" -> "Are you", then "DONE " -> "done", "OR " -> "or"
        live.resetCapsLockStreak()
        XCTAssertNil(live.correctTrailingSpan(in: "ARE", allowFieldStartCapitalization: false))
        let pair = live.correctTrailingSpan(in: "ARE YOU", allowFieldStartCapitalization: false)
        XCTAssertEqual(pair?.oldLength, 7)
        XCTAssertEqual(pair?.replacement, "Are you")
        let done = live.correctTrailingSpan(in: "Are you DONE", allowFieldStartCapitalization: false)
        XCTAssertEqual(done?.replacement, "done")
        let orFix = live.correctTrailingSpan(in: "Are you done OR", allowFieldStartCapitalization: false)
        XCTAssertEqual(orFix?.replacement, "or")

        // 6. Space-shift "o tpackge" -> "to package" & protected dictionary word restoration ("agy")
        XCTAssertEqual(
            corrector.applyLiveCorrectionsToSentence("i want o tpackge it "),
            "I want to package it "
        )
        XCTAssertEqual(
            LocalGrammarLLM.puttingBackProtectedWords(
                original: "run agy --model neon or use /compact before pushing to origin/main",
                corrected: "Run away --model neon or use /compact before pushing to origin/main.",
                protectedWords: AppSettings.defaultPersonalDictionary
            ),
            "Run agy --model neon or use /compact before pushing to origin/main."
        )
        // What the app offers for that reply: the command is as it was typed, and a capital and a
        // full stop that come without any repair are not a suggestion.
        XCTAssertEqual(
            LocalGrammarLLM.restoreProtectedWords(
                original: "run agy --model neon or use /compact before pushing to origin/main",
                corrected: "Run away --model neon or use /compact before pushing to origin/main.",
                protectedWords: AppSettings.defaultPersonalDictionary
            ),
            "run agy --model neon or use /compact before pushing to origin/main"
        )
    }

    func testKeystrokeBufferTerminalGuardAndMinimalSuffix() {
        var termBuf = KeystrokeBuffer(appBundleId: "com.apple.Terminal")

        // Shell commands and slash commands are guarded in Terminal
        for cmd in ["git status", "agy --model neon", "/compact", "./scripts/install.sh", "ssh dev@mac-studio.local"] {
            termBuf.reset(appBundleId: "com.apple.Terminal")
            termBuf.append(cmd)
            XCTAssertTrue(termBuf.isShellCommandLine(guardEnabled: true), "Expected '\(cmd)' to be detected as shell/slash command")
        }

        // Natural English sentences typed inside agy/codex in Terminal are NOT guarded
        for prompt in [
            "i want an app omn my mac that will check my grammer",
            "what is my defualt moel ad can i change it?",
            "can oyu check the logs"
        ] {
            termBuf.reset(appBundleId: "com.apple.Terminal")
            termBuf.append(prompt)
            XCTAssertFalse(termBuf.isShellCommandLine(guardEnabled: true), "Natural English prompt '\(prompt)' should NOT be guarded")
        }

        // Backspace tracking
        termBuf.reset(appBundleId: "com.apple.Terminal")
        termBuf.append("helo")
        termBuf.handleBackspace()
        XCTAssertEqual(termBuf.text, "hel")

        // Minimal suffix replacement (common prefix includes "te" of "tetst"/"test")
        let original = "I want an app on my Mac to tetst it"
        let target = "I want an app on my Mac to test it?"
        let (backspaces, suffix) = KeystrokeBuffer.minimalSuffixReplacement(
            from: original,
            to: target
        )
        XCTAssertEqual(backspaces, 6) // "tst it"
        XCTAssertEqual(suffix, "st it?")
        XCTAssertEqual(String(original.dropLast(backspaces)) + suffix, target)
    }

    func testWordDiffReconstructsOriginalAndCorrected() {
        let orig = "what is my default model ad can i change it?"
        let corr = "What is my default model, and can I change it?"
        let segments = WordDiff.diff(original: orig, corrected: corr)

        let rebuiltOrig = segments.filter { $0.kind != .added }.map(\.text).joined()
        let rebuiltCorr = segments.filter { $0.kind != .removed }.map(\.text).joined()

        XCTAssertEqual(rebuiltOrig, orig)
        XCTAssertEqual(rebuiltCorr, corr)
        XCTAssertTrue(segments.contains(where: { $0.kind == .removed }))
        XCTAssertTrue(segments.contains(where: { $0.kind == .added }))
    }

    func testLocalGrammarLLMSanitizerRejectsAnswersAndStripsTags() {
        let orig = "can oyu build it for me?"

        // Strips thought blocks and tags
        let raw = "<|thought|>Fix typo<|/thought|><text_to_proofread>Can you build it for me?</text_to_proofread>"
        XCTAssertEqual(LocalGrammarLLM.sanitizeModelOutput(raw, original: orig), "Can you build it for me?")

        // Rejects conversational answering instead of proofreading
        let answer = "Sure, I can build it for you right away!"
        XCTAssertNil(LocalGrammarLLM.sanitizeModelOutput(answer, original: orig))

        // Rejects identical output
        XCTAssertNil(LocalGrammarLLM.sanitizeModelOutput(orig, original: orig))

        // Allows adding a comma after "yes"/"no"/"sure" when the original already started with that word!
        XCTAssertEqual(
            LocalGrammarLLM.sanitizeModelOutput("Yes, I understand.", original: "yes I undderstand"),
            "Yes, I understand."
        )
        XCTAssertEqual(
            LocalGrammarLLM.sanitizeModelOutput("No, I don't think so.", original: "no i dont think so"),
            "No, I don't think so."
        )
        // Still rejects unprompted "Yes, ..." answers when the user asked a question not starting with "yes"
        XCTAssertNil(LocalGrammarLLM.sanitizeModelOutput("Yes, I can help with that!", original: "can oyu build it for me?"))
    }

    func testWordDiffIssueSpansAndActiveSentenceExtraction() {
        let orig = "hi, jgio do I change my setting?"
        let corr = "Hi, how do I change my settings?"
        let spans = WordDiff.issueSpans(original: orig, corrected: corr)
        let nsOrig = orig as NSString

        let matchedOriginals = spans.map { nsOrig.substring(with: $0.rangeInSentence) }
        XCTAssertEqual(matchedOriginals, ["hi", "jgio", "setting?"])
        XCTAssertEqual(spans.map(\.replacementText), ["Hi", "how", "settings?"])

        // Single-line active sentence
        let single = WordDiff.extractActiveSentence(from: "  hi, jgio do I change my setting?  ", caretUTF16Location: 10)
        XCTAssertEqual(single?.sentence, "hi, jgio do I change my setting?")
        XCTAssertEqual(single?.range, NSRange(location: 2, length: 32))

        // Multi-paragraph email: caret on line 1 vs line 2 vs nil
        let email = "hi, jgio do I change my setting?\nThanks,\nAlex"
        let line1 = WordDiff.extractActiveSentence(from: email, caretUTF16Location: 8)
        XCTAssertEqual(line1?.sentence, "hi, jgio do I change my setting?")
        XCTAssertEqual((email as NSString).substring(with: line1!.range), "hi, jgio do I change my setting?")

        let lineLast = WordDiff.extractActiveSentence(from: email, caretUTF16Location: nil)
        XCTAssertEqual(lineLast?.sentence, "Alex")
    }

    func testHoverGeometryContainsTriggerCardAndBridge() {
        let trigger = CGRect(x: 100, y: 500, width: 45, height: 18)
        let cardBelow = CGRect(x: 94, y: 344, width: 390, height: 150) // maxY = 494, 6pt gap below trigger

        // Inside trigger
        XCTAssertTrue(HoverGeometry.contains(mouse: NSPoint(x: 115, y: 508), triggerRect: trigger, cardFrame: cardBelow))
        // Inside card
        XCTAssertTrue(HoverGeometry.contains(mouse: NSPoint(x: 200, y: 420), triggerRect: trigger, cardFrame: cardBelow))
        // Inside vertical bridge corridor between trigger and card
        XCTAssertTrue(HoverGeometry.contains(mouse: NSPoint(x: 120, y: 497), triggerRect: trigger, cardFrame: cardBelow))
        // Far away outside
        XCTAssertFalse(HoverGeometry.contains(mouse: NSPoint(x: 700, y: 200), triggerRect: trigger, cardFrame: cardBelow))
    }

    /// Live tests need a local llama-server binary and a GGUF model, and their assertions depend on
    /// model quality, so they are opt-in: `WRITERIGHT_LIVE_TESTS=1 swift test`.
    private func requireLiveTestsEnabled() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["WRITERIGHT_LIVE_TESTS"] == "1",
            "Live model tests are opt-in: run WRITERIGHT_LIVE_TESTS=1 swift test"
        )
    }

    /// The app's own way from a text to a suggestion, the check of the reply included, with the model in
    /// `WRITERIGHT_LIVE_MODEL` (`WRITERIGHT_LIVE_AS` says which one it is) on a port of its own (`LiveModelServer`).
    func testLiveLocalModelGrammarProofreading() async throws {
        let server = try await LiveModelServer.start(for: self, asksAboutWords: false)
        let port = server.endpoint.port, key = server.endpoint.apiKey
        XCTAssertEqual(key.count, 64, "Each server start must get its own random API key")

        // The server must refuse callers that do not present this launch's key
        for path in ["v1/chat/completions", "v1/completions", "apply-template"] {
            var anonymous = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/\(path)")!)
            anonymous.httpMethod = "POST"
            anonymous.setValue("application/json", forHTTPHeaderField: "Content-Type")
            anonymous.httpBody = Data(#"{"messages":[{"role":"user","content":"hi"}],"prompt":"hi","max_tokens":1}"#.utf8)
            let (_, anonymousResponse) = try await URLSession.shared.data(for: anonymous)
            XCTAssertEqual((anonymousResponse as? HTTPURLResponse)?.statusCode, 401, "Unauthenticated requests must be rejected: \(path)")
        }

        let model = LiveModelServer.measuredModel(), path = LiveModelServer.modelPath()
        let engine = GrammarProofreader.Engine.localModel(served: path, chosen: path, measured: model)
        let corrector = FastTypoCorrector(), llm = GivableReply()
        func proofread(_ sentence: String) async throws -> String {
            let result = try await GrammarProofreader.suggestion(
                for: sentence, engine: engine, personalDictionary: AppSettings.defaultPersonalDictionary,
                typoFixer: {
                    GrammarProofreader.typoFixed($0, by: corrector, personalDictionary: AppSettings.defaultPersonalDictionary)
                },
                ask: { sent, withExamples in
                    try await llm.reply(to: sent, port: port, apiKey: key, includeFewShot: withExamples, plainly: engine.asksPlainly)
                }
            )
            print("LIVE LLM \(result?.latencyMs ?? 0) ms: \(sentence) -> \(result?.corrected ?? "nothing")")
            return result?.corrected ?? sentence
        }
        let isReader = model?.isReader == true

        // A question is repaired, and not answered
        let question = try await proofread("what is my defualt moel ad can i change it?")
        XCTAssertTrue(question.lowercased().contains("my default"), question)
        XCTAssertTrue(question.hasSuffix("?"), question)
        // ("mode" fits as well as "model")
        if !isReader { XCTAssertTrue(question.lowercased().contains("default model"), question) }

        // (The check takes "tej" for a name.)
        let update = try await proofread("is tej auto update owrks now?")
        XCTAssertTrue(update.lowercased().contains("update work"), update)
        XCTAssertTrue(update.hasSuffix("?"), update)

        // A hand that lay beside the keys: "how", and never the name "Jgio"
        let setting = try await proofread("hi, jgio do I change my setting?")
        XCTAssertEqual(setting.lowercased(), "hi, how do i change my setting?")

        // "undressed" is the closer word, and never the right one. (The compact reader wavers between "understand" and "understood",
        // and may leave it.)
        let help = try await proofread("yes I underssad can you help?")
        XCTAssertTrue(help.contains("understand") || model == .compactReader && help.contains("underssad"), help)
        XCTAssertTrue(help.hasSuffix("?"), help)

        // The samples of the Playground end in what they are there to show
        for (sample, corrected) in [
            (PlaygroundSamples.grammar, PlaygroundSamples.grammarCorrected), (PlaygroundSamples.typos, PlaygroundSamples.typosCorrected),
        ] {
            let shown = try await proofread(sample)
            XCTAssertEqual(shown, corrected)
        }

        // Every paragraph of a text is read, and not only the first
        if isReader {
            let letter = try await proofread("Hello Nora,\n\nThe boat was late agian.\n\nWe waited on the bridge for an hour.\n\nShe have two dogs.")
            XCTAssertEqual(letter, "Hello Nora,\n\nThe boat was late again.\n\nWe waited on the bridge for an hour.\n\nShe has two dogs.")
        }
        await server.stop()
    }

    func testAppleFoundationModelsLiveProbeAndProofread() async throws {
        try requireLiveTestsEnabled()
        let ready = await AppleFoundationGrammarEngine.probeAvailability()
        guard ready else {
            print("Apple Intelligence unavailable on this Mac: \(AppleFoundationGrammarEngine.availabilityDescription)")
            return
        }
        XCTAssertTrue(AppleFoundationGrammarEngine.isAvailable)
        XCTAssertTrue(AppleFoundationGrammarEngine.availabilityDescription.hasPrefix("Available (0 MB built-in"))

        let engine = AppleFoundationGrammarEngine()
        let res = try await engine.proofread("hi, jgio do I change my setting?")
        XCTAssertNotNil(res, "Apple Intelligence should proofread QWERTY slip sentence")
        if let res {
            let low = res.corrected.lowercased()
            XCTAssertTrue(low.contains("how"), "Apple Intelligence should fix 'jgio' -> 'how', got: \(res.corrected)")
            XCTAssertTrue(res.corrected.hasPrefix("Hi,"), "Should capitalize 'Hi,', got: \(res.corrected)")
            print("APPLE INTELLIGENCE LIVE (\(res.latencyMs)ms): \(res.corrected)")
        }
    }
}
