import Carbon.HIToolbox
import CryptoKit
import XCTest
@testable import WriteRightCore

/// Tests for the safety rules: what may be deleted, what may be sent to the model, what the model
/// may return, and which server and model file the app accepts.
final class LaunchHardeningTests: XCTestCase {

    // MARK: - Replacing text typed into a terminal or an unreadable field

    func testTailReplacementOnlyTouchesTheSuggestedSentence() throws {
        let plan = try XCTUnwrap(KeystrokeBuffer.tailReplacementPlan(
            buffer: "First sentence is fine. teh second one ",
            original: "teh second one",
            corrected: "The second one"
        ))
        XCTAssertEqual(plan.newBufferText, "First sentence is fine. The second one ")
        XCTAssertEqual(plan.backspaces, "teh second one ".count, "Only the suggested sentence may be deleted")
        XCTAssertEqual(plan.suffixToInsert, "The second one ", "The space the user typed is kept")

        // The suggestion is no longer what the buffer ends with: nothing may be deleted
        XCTAssertNil(KeystrokeBuffer.tailReplacementPlan(
            buffer: "something else was typed since",
            original: "teh second one",
            corrected: "The second one"
        ))
        // Same length and a word boundary in the right place, but different text
        XCTAssertNil(KeystrokeBuffer.tailReplacementPlan(buffer: "hello wrld", original: "word", corrected: "world"))
        // A match in the middle of a longer word is not the suggested text
        XCTAssertNil(KeystrokeBuffer.tailReplacementPlan(buffer: "xteh", original: "teh", corrected: "the"))
        XCTAssertNil(KeystrokeBuffer.tailReplacementPlan(buffer: "", original: "teh", corrected: "the"))
    }

    // MARK: - Secrets typed at a terminal prompt

    func testTypedTextMustBeEchoedByTheTerminal() {
        XCTAssertTrue(KeystrokeBuffer.isTypedTextEchoed(
            "fix teh login bug",
            inVisibleTail: "user@host project % fix teh login bug"
        ))
        // A password prompt shows nothing of what is typed
        XCTAssertFalse(KeystrokeBuffer.isTypedTextEchoed(
            "correct horse battery",
            inVisibleTail: "user@host project % sudo -v\nPassword:"
        ))
        XCTAssertFalse(KeystrokeBuffer.isTypedTextEchoed("hunter2secret", inVisibleTail: ""))
        // One word of a passphrase being on screen already proves nothing
        XCTAssertFalse(KeystrokeBuffer.isTypedTextEchoed(
            "my password is long",
            inVisibleTail: "user@host project % sudo -v\n[sudo] password for user:"
        ))
        // A long prompt wrapped by the terminal is still recognised
        XCTAssertTrue(KeystrokeBuffer.isTypedTextEchoed(
            "please fix the login bug today",
            inVisibleTail: "> please fix the login\n  bug today"
        ))
        // Too little to prove anything
        XCTAssertFalse(KeystrokeBuffer.isTypedTextEchoed("ab", inVisibleTail: "ab"))
    }

    func testCommandsThatAskForPasswordsAreRemembered() {
        var buffer = KeystrokeBuffer(appBundleId: "com.apple.Terminal")
        buffer.append("sudo -v")
        buffer.submitLine()
        XCTAssertTrue(buffer.mayPromptForSecret)
        XCTAssertEqual(buffer.text, "")

        buffer.append("echo hello")
        buffer.submitLine()
        XCTAssertFalse(buffer.mayPromptForSecret)

        buffer.append("/usr/bin/ssh host")
        buffer.submitLine()
        XCTAssertTrue(buffer.mayPromptForSecret, "The command is recognised by name, with or without a path")
    }

    // MARK: - Terminal lines this app did not see in full

    func testTerminalLineChangedByHistoryOrCompletionIsTreatedAsACommand() {
        var buffer = KeystrokeBuffer(appBundleId: "com.apple.Terminal")
        buffer.append("fix teh bug")
        XCTAssertFalse(buffer.isShellCommandLine(guardEnabled: true))

        // Up-arrow recalled `git commit -m "..."`, then the user types more words
        buffer.invalidateLine()
        buffer.append("fix teh bug")
        XCTAssertTrue(buffer.lineTainted)
        XCTAssertTrue(buffer.isShellCommandLine(guardEnabled: true), "First word in the buffer is not the first word of the line")

        // A mouse click in the same app does not make the line known again
        buffer.reset(appBundleId: "com.apple.Terminal")
        buffer.append("fix teh bug")
        XCTAssertTrue(buffer.isShellCommandLine(guardEnabled: true))

        // Return does
        buffer.submitLine()
        buffer.append("fix teh bug")
        XCTAssertFalse(buffer.isShellCommandLine(guardEnabled: true))

        buffer.invalidateLine()
        buffer.startFreshLine() // Ctrl+C / Ctrl+U
        buffer.append("fix teh bug")
        XCTAssertFalse(buffer.isShellCommandLine(guardEnabled: true))

        buffer.invalidateLine()
        buffer.reset(appBundleId: "com.apple.Notes")
        XCTAssertFalse(buffer.lineTainted)
    }

    func testShellSyntaxMarksALineAsACommand() {
        for line in ["grep -r foo", "cat notes.txt | wc", "FOO=1 run it", "open ~/Documents", "say $HOME", "run tests && deploy"] {
            XCTAssertTrue(KeystrokeBuffer.containsShellSyntax(line), line)
        }
        for line in ["fix the login bug please", "and/or we could do this", "is it done - or not", "what about v2.1"] {
            XCTAssertFalse(KeystrokeBuffer.containsShellSyntax(line), line)
        }
        for line in ["for i in 1 2 3", "vault login", "while true", "node server"] {
            var buffer = KeystrokeBuffer(appBundleId: "com.apple.Terminal")
            buffer.append(line)
            XCTAssertTrue(buffer.isShellCommandLine(guardEnabled: true), line)
        }
    }

    func testTrailingToken() {
        var buffer = KeystrokeBuffer()
        XCTAssertNil(buffer.trailingToken)
        buffer.append("see i.e")
        XCTAssertEqual(buffer.trailingToken, "i.e")
        buffer.append(" ")
        XCTAssertNil(buffer.trailingToken)
    }

    // MARK: - Words the live fixer must leave alone

    func testCapitalisedWordsOutsideTheCuratedTableAreNeverChanged() {
        let corrector = FastTypoCorrector()
        let names = [
            "Okafor", "Okta", "Grafana", "Vercel", "Figma", "Jira", "Kafka", "Nvidia", "Supabase",
            "Pydantic", "Anthropic", "Mistral", "Hetzner", "Tailscale", "Marek", "Sanjay", "Nowak"
        ]
        for name in names {
            XCTAssertNil(
                corrector.correctWord(name, inSentence: "I spoke to \(name)", personalDictionary: []),
                "\(name) was typed with a capital letter and must not become another word"
            )
        }
        // The curated table still applies to a capitalised slip
        XCTAssertEqual(corrector.correctWord("Teh", inSentence: "Teh", personalDictionary: []), "The")
    }

    func testLowercaseIStaysWhenTheUserUndidIt() {
        let corrector = FastTypoCorrector()
        XCTAssertEqual(corrector.correctWord("i", personalDictionary: []), "I")
        XCTAssertNil(corrector.correctWord("i", personalDictionary: ["i"]))
        corrector.ignoreForSession("i")
        XCTAssertNil(corrector.correctWord("i", personalDictionary: []))
    }

    func testSecondEvaluationStartsFromTheSameCapsLockState() throws {
        let corrector = FastTypoCorrector()
        let before = corrector.capsLockStreakActive
        let first = try XCTUnwrap(corrector.correctTrailingSpan(
            in: "ARE YOU",
            allowFieldStartCapitalization: true,
            personalDictionary: []
        ))
        XCTAssertTrue(corrector.capsLockStreakActive)
        let second = try XCTUnwrap(corrector.correctTrailingSpan(
            in: "ARE YOU",
            allowFieldStartCapitalization: true,
            personalDictionary: [],
            resumingCapsLockStreak: before
        ))
        XCTAssertEqual(first.original, second.original)
        XCTAssertEqual(first.replacement, second.replacement)
        XCTAssertEqual(second.replacement, "Are you")
    }

    // MARK: - What the model may return

    func testSanitizerRejectsUnrelatedTruncatedAndMultiLineReplies() {
        // Same length, different text: an answer or invented sentence, not a correction
        XCTAssertNil(LocalGrammarLLM.sanitizeModelOutput(
            "The weather in Paris is lovely during the spring months",
            original: "can you check why my mac is only getting ninety watts"
        ))
        // A reply that stops early is the user's text with the end missing
        XCTAssertNil(LocalGrammarLLM.sanitizeModelOutput(
            "I think we should move the meeting to",
            original: "i think we shoud move the meeting to friday becuase john is away on thursday"
        ))
        // A line break would be typed into the user's document or shell as Return
        XCTAssertNil(LocalGrammarLLM.sanitizeModelOutput(
            "please run the tests again\nrm -rf ~",
            original: "please run the tests agian"
        ))
        // Invisible characters
        XCTAssertNil(LocalGrammarLLM.sanitizeModelOutput(
            "please run the tests again\u{202E}",
            original: "please run the tests agian"
        ))
    }

    func testSanitizerStillAcceptsHeavilyMisspelledInput() {
        let cases = [
            ("is tej auto update owrks now?", "Does the auto-update work now?"),
            ("can oyu check why my mac only geting 90w on magsapce?", "Can you check why my Mac is only getting 90W on MagSafe?"),
            ("what is my defualt moel ad can i change it?", "What is my default model, and can I change it?"),
            ("i think we shoud move the meeting to friday becuase john is away on thursday",
             "I think we should move the meeting to Friday because John is away on Thursday."),
            ("teh cat", "The cat")
        ]
        for (original, corrected) in cases {
            XCTAssertEqual(LocalGrammarLLM.sanitizeModelOutput(corrected, original: original), corrected, original)
        }
        // A multi-line original may keep its line breaks
        XCTAssertEqual(
            LocalGrammarLLM.sanitizeModelOutput("First line is here.\nSecond line is here.", original: "first line is here.\nsecond line is heer."),
            "First line is here.\nSecond line is here."
        )
    }

    // MARK: - The model file the app accepts

    func testDownloadIsPinnedToOneReleaseAndChecksum() {
        let spec = ModelDownloader.largerModel
        XCTAssertFalse(spec.url.absoluteString.contains("/latest/"), "That address moves with every version")
        XCTAssertTrue(spec.url.absoluteString.hasSuffix("/releases/download/model-1b-1/" + spec.filename))
        XCTAssertEqual(spec.url.scheme, "https")
        XCTAssertEqual(spec.sha256.count, 64)
        XCTAssertGreaterThan(spec.sizeBytes, 100_000_000)
    }

    /// The file that is downloaded and the one that is packed into WriteRight.dmg are the ones the
    /// check knows: with any other file the app would work, but less well, and nobody would notice.
    func testTheShippedModelsAreTheMeasuredOnes() throws {
        let spec = ModelDownloader.largerModel
        XCTAssertEqual(spec.sha256, MeasuredModel.wholeFile[.larger])
        XCTAssertTrue(MeasuredModel.marks[.larger, default: []].contains { $0.bytes == spec.sizeBytes })

        // The script has no name and no checksum of its own (LargerModelPlanTests runs it), and stops before it builds
        // anything when none is entered
        let script = try RepositoryFiles.text(of: "scripts/package_dmg.sh")
        XCTAssertNil(script.range(of: "writeright-qwen3"))
        let check = try XCTUnwrap(script.range(of: "BUNDLE_MODEL_SHA256=\"$(\"${ROOT_DIR}/scripts/enter_model.sh\" --checksum)\" || exit 1"))
        for later in ["security find-identity", "swift build", "rm -rf"] {
            XCTAssertLessThan(check.lowerBound, try XCTUnwrap(script.range(of: later), later).lowerBound, later)
        }
        XCTAssertNil(script.range(of: "[0-9a-f]{64}", options: .regularExpression))
    }

    /// A folder with both: the larger one trained for WriteRight goes before Google's own.
    func testTheModelsHaveTheirOwnNames() {
        XCTAssertEqual(AppSettings.displayName(forModelPath: "/m/" + ModelDownloader.largerModel.filename), "WriteRight Gemma 3 1B (769 MB)")
        XCTAssertEqual(AppSettings.displayName(forModelPath: "/m/gemma-3-1b-it-Q4_K_M.gguf"), "Gemma 3 1B (769 MB)")
    }

    func testDownloadedFileMustMatchSizeAndChecksum() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("writeright-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let contents = Data("GGUF".utf8) + Data((0..<5000).map { UInt8($0 % 251) })
        let path = directory.appendingPathComponent("model.gguf").path
        try contents.write(to: URL(fileURLWithPath: path))
        let digest = SHA256.hash(data: contents).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(ModelDownloader.sha256Hex(ofFileAtPath: path), digest)

        func spec(size: Int64, sha: String) -> DownloadableModelSpec {
            DownloadableModelSpec(
                id: "t", displayName: "t", filename: "model.gguf",
                url: URL(string: "https://example.invalid/model.gguf")!,
                approxSizeMB: 1, sizeBytes: size, sha256: sha
            )
        }
        XCTAssertNil(ModelDownloader.verificationFailure(ofFileAtPath: path, against: spec(size: Int64(contents.count), sha: digest)))
        XCTAssertNil(ModelDownloader.verificationFailure(ofFileAtPath: path, against: spec(size: Int64(contents.count), sha: digest.uppercased())))
        XCTAssertNotNil(ModelDownloader.verificationFailure(ofFileAtPath: path, against: spec(size: Int64(contents.count) + 1, sha: digest)))

        // Same size, valid header, different bytes: only the checksum can tell
        var tampered = contents
        tampered[tampered.count - 1] ^= 0xFF
        try tampered.write(to: URL(fileURLWithPath: path))
        XCTAssertNotNil(ModelDownloader.verificationFailure(ofFileAtPath: path, against: spec(size: Int64(contents.count), sha: digest)))

        try Data("<html>Not Found</html>".utf8).write(to: URL(fileURLWithPath: path))
        XCTAssertNotNil(ModelDownloader.verificationFailure(ofFileAtPath: path, against: spec(size: 22, sha: digest)))
    }

    // MARK: - The server the app talks to

    func testEachServerStartGetsItsOwnKey() {
        let first = LlamaServerManager.makeAPIKey()
        let second = LlamaServerManager.makeAPIKey()
        XCTAssertEqual(first.count, 64)
        XCTAssertTrue(first.allSatisfy { $0.isHexDigit })
        XCTAssertNotEqual(first, second)
    }

    func testPortHeldByAnotherProcessIsNeverChosenAndListenerIsIdentified() throws {
        // Something else is already listening on the preferred port
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        XCTAssertGreaterThanOrEqual(fd, 0)
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        XCTAssertEqual(bound, 0)
        XCTAssertEqual(listen(fd, 1), 0)
        var actual = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &actual) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
        }
        let takenPort = Int(UInt16(bigEndian: actual.sin_port))
        XCTAssertGreaterThan(takenPort, 0)

        let chosen = try XCTUnwrap(LlamaServerManager.availableLoopbackPort(preferred: takenPort))
        XCTAssertNotEqual(chosen, takenPort, "A port another process holds must not be used")

        // The listener on a port is identified by process, not by what it answers
        XCTAssertTrue(LlamaServerManager.processIsListening(pid: getpid(), port: takenPort))
        XCTAssertFalse(LlamaServerManager.processIsListening(pid: getpid(), port: chosen))
        XCTAssertFalse(LlamaServerManager.processIsListening(pid: 1, port: takenPort))
        XCTAssertEqual(LlamaServerManager.parentPid(ofPid: getpid()), getppid())
        XCTAssertNotNil(LlamaServerManager.executablePath(ofPid: getpid()))
    }

    @MainActor
    func testNothingIsServedBeforeAServerOfOurOwnIsRunning() async {
        let manager = LlamaServerManager(
            port: AppSettings.defaultServerPort + 2,
            modelPath: "/nonexistent/model.gguf",
            binaryPath: "/nonexistent/llama-server",
            stateDirectory: NSTemporaryDirectory() + "writeright-tests-\(UUID().uuidString)"
        )
        XCTAssertFalse(manager.isServing)
        XCTAssertEqual(manager.apiKey, "")
        await manager.ensureRunning()
        XCTAssertFalse(manager.isServing)
        XCTAssertFalse(manager.state.isReady, "A missing runtime is a failure, never a reason to use another server")
    }

    // MARK: - Shortcut keys on other keyboard layouts

    private func layout(_ identifier: String) throws -> TISInputSource {
        let filter = [kTISPropertyInputSourceID as String: identifier] as CFDictionary
        let list = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource]
        return try XCTUnwrap(list?.first, "Keyboard layout \(identifier) is not available")
    }

    func testShortcutKeysFollowTheKeyboardLayout() throws {
        let us = try layout("com.apple.keylayout.US")
        XCTAssertEqual(KeyboardLayoutKeyCodes.keyCode(forCommandShortcut: "a", usKeyCode: 0, layout: us), 0)
        XCTAssertEqual(KeyboardLayoutKeyCodes.keyCode(forCommandShortcut: "c", usKeyCode: 8, layout: us), 8)
        XCTAssertEqual(KeyboardLayoutKeyCodes.keyCode(forCommandShortcut: "v", usKeyCode: 9, layout: us), 9)

        // AZERTY: the key at the US "A" position is Q. A fixed-code Cmd+A would be Cmd+Q.
        let french = try layout("com.apple.keylayout.French")
        XCTAssertEqual(KeyboardLayoutKeyCodes.keyCode(forCommandShortcut: "a", usKeyCode: 0, layout: french), 12)
        XCTAssertEqual(KeyboardLayoutKeyCodes.keyCode(forCommandShortcut: "v", usKeyCode: 9, layout: french), 9)

        // Dvorak: V and C are elsewhere
        let dvorak = try layout("com.apple.keylayout.Dvorak")
        XCTAssertEqual(KeyboardLayoutKeyCodes.keyCode(forCommandShortcut: "v", usKeyCode: 9, layout: dvorak), 47)
        XCTAssertEqual(KeyboardLayoutKeyCodes.keyCode(forCommandShortcut: "c", usKeyCode: 8, layout: dvorak), 34)

        // Hebrew produces Latin letters only with Command held, at the US positions
        let hebrew = try layout("com.apple.keylayout.Hebrew")
        XCTAssertEqual(KeyboardLayoutKeyCodes.keyCode(forCommandShortcut: "v", usKeyCode: 9, layout: hebrew), 9)
        XCTAssertEqual(KeyboardLayoutKeyCodes.keyCode(forCommandShortcut: "a", usKeyCode: 0, layout: hebrew), 0)
    }

    // MARK: - Where WriteRight starts out paused

    @MainActor
    func testSensitiveAppsStartPausedAndTheUsersChoiceIsKept() throws {
        let defaults = try TestDefaults.make(self)

        let settings = AppSettings(defaults: defaults)
        for bundleId in [
            "com.1password.1password", "com.apple.ScreenSharing", "com.microsoft.rdc.macos",
            "com.parallels.desktop.console", "com.vmware.fusion", "com.utmapp.UTM",
            "org.virtualbox.app.VirtualBoxVM", "com.apple.iphonesimulator"
        ] {
            XCTAssertTrue(settings.isAppIgnored(bundleId), bundleId)
        }
        XCTAssertFalse(settings.isAppIgnored("com.apple.Notes"))
        XCTAssertFalse(settings.autoCorrectInCodeEditors)
        XCTAssertTrue(AppSettings.isCodeEditor("com.microsoft.VSCode"))
        XCTAssertTrue(AppSettings.isCodeEditor("com.jetbrains.intellij"))
        XCTAssertFalse(AppSettings.isCodeEditor("com.apple.mail"))

        // The user switches one back on: that choice survives the next launch
        settings.toggleIgnoredApp("com.utmapp.UTM")
        XCTAssertFalse(settings.isAppIgnored("com.utmapp.UTM"))
        let relaunched = AppSettings(defaults: defaults)
        XCTAssertFalse(relaunched.isAppIgnored("com.utmapp.UTM"))
        XCTAssertTrue(relaunched.isAppIgnored("com.1password.1password"))
    }

    func testProtectedWordIsNotDoubledWhenTheModelKeptIt() {
        // The model inserted "the" and capitalised the product name: nothing to restore
        XCTAssertEqual(
            LocalGrammarLLM.puttingBackProtectedWords(
                original: "open claude code",
                corrected: "Open the Claude code.",
                protectedWords: ["claude"]
            ),
            "Open the Claude code."
        )
        // The model replaced the protected word with another one: the original comes back
        XCTAssertEqual(
            LocalGrammarLLM.puttingBackProtectedWords(
                original: "i use ollama daily",
                corrected: "I use llama daily.",
                protectedWords: ["ollama"]
            ),
            "I use ollama daily."
        )
        // What the app offers after its check of every change (GrammarGuard): the invented "the"
        // and the capital on the user's own word are dropped, and nothing is left to offer...
        XCTAssertEqual(
            LocalGrammarLLM.restoreProtectedWords(
                original: "open claude code",
                corrected: "Open the Claude code.",
                protectedWords: ["claude"]
            ),
            "open claude code"
        )
        // ...while a repair ("i" -> "I") is offered, with the user's word as typed
        XCTAssertEqual(
            LocalGrammarLLM.restoreProtectedWords(
                original: "i use ollama daily",
                corrected: "I use llama daily.",
                protectedWords: ["ollama"]
            ),
            "I use ollama daily."
        )
    }

    func testSelectionKeepsItsOuterWhitespace() {
        XCTAssertEqual(
            TextEditMath.reattachingOuterWhitespace(of: "i has a apple\n", to: "I have an apple."),
            "I have an apple.\n"
        )
        XCTAssertEqual(
            TextEditMath.reattachingOuterWhitespace(of: "  teh end ", to: "The end."),
            "  The end. "
        )
        XCTAssertEqual(TextEditMath.reattachingOuterWhitespace(of: "no edges", to: "No edges."), "No edges.")
        XCTAssertEqual(TextEditMath.reattachingOuterWhitespace(of: " \n", to: "x"), "x")
    }

    func testCaretFollowsAChangeInFrontOfIt() {
        // "i dont |" -> "I don't |": the caret stays behind the space that was just typed
        XCTAssertEqual(TextEditMath.caretAfterTextChange(old: "i dont ", new: "I don't ", caret: 7), 8)
        // A change behind the caret leaves it alone
        XCTAssertEqual(TextEditMath.caretAfterTextChange(old: "hello wrld", new: "hello world", caret: 2), 2)
        // Shorter text in front of the caret
        XCTAssertEqual(TextEditMath.caretAfterTextChange(old: "thhe cat ", new: "the cat ", caret: 9), 8)
        // Never outside the new text
        XCTAssertEqual(TextEditMath.caretAfterTextChange(old: "abcdef", new: "ab", caret: 6), 2)
        XCTAssertEqual(TextEditMath.caretAfterTextChange(old: "same", new: "same", caret: 99), 4)
    }

    func testRealWordsAndAcronymsAreNotInTheTypoTable() {
        let corrector = FastTypoCorrector()
        for word in ["voce", "instal", "mac"] {
            XCTAssertNil(corrector.correctWord(word, personalDictionary: []), word)
        }
        for acronym in ["HSA", "NAD", "ONT", "MAC"] {
            XCTAssertNil(
                corrector.correctTrailingSpan(in: "my \(acronym)", allowFieldStartCapitalization: false),
                acronym
            )
        }
    }
}
