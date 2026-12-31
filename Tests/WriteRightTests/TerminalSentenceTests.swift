import XCTest
@testable import WriteRightCore

/// A terminal is as often a chat with a coding assistant as a shell. These tests pin down where a
/// line counts as a sentence (and is corrected) and where it stays a command (and is left alone).
final class TerminalSentenceTests: XCTestCase {
    private func reason(_ line: String, edited: Bool = false) -> KeystrokeBuffer.CommandGuardReason? {
        var buffer = KeystrokeBuffer(appBundleId: "com.apple.Terminal")
        if edited { buffer.invalidateLine() }
        buffer.append(line)
        return buffer.commandGuardReason(guardEnabled: true)
    }

    func testSentencesThatStartWithACommandWordAreSentences() {
        // Typed word for word into a coding assistant in Terminal; all were skipped as commands.
        for line in [
            "go publish when ready",
            "go buld it and publish",
            "make it shorter please",
            "open the settings and turn it off",
            "find out why it fails",
            "kill the server and start it again",
            "for the next release add this",
            "while you are at it",
            "done with this",
            "cat is not the right word",
            "swift build fails with this error",
            "git push fails with this error",
            "docker is not running",
            "npm install does not work and i do not know why"
        ] {
            XCTAssertNil(reason(line), line)
        }
    }

    func testRealCommandsStayCommands() {
        for line in [
            "go build", "go run main.go", "go test ./...", "go mod tidy", "go get -u all",
            "make", "make install", "make -j8", "make clean all",
            "open README.md", "open -a Safari", "open .",
            "find . -name foo", "kill 1234", "kill -9 1234", "top", "tail -f log.txt",
            "git status", "git push origin main", "git checkout fixs", "git commit -m wip",
            "docker run the_image", "npm run build", "python script.py", "ssh dev@host",
            "for i in 1 2 3", "for f in a b c", "while true", "export PATH", "source venv",
            "cd teh", "ls", "brew install wget", "cargo build", "echo hello",
            "grep the recieve"
        ] {
            XCTAssertNotNil(reason(line), line)
        }
    }

    func testEvidenceGrowsWithTheLine() {
        // The second word of a line that starts with a command word is still held back...
        XCTAssertEqual(reason("go buld"), .commandWord)
        // ...and the line turns into a sentence once it has an ordinary sentence word.
        XCTAssertNil(reason("go buld it"))
        // A tool name asks for more than an everyday word does.
        XCTAssertEqual(reason("git push this"), .commandWord)
        XCTAssertNil(reason("git push this to main"))
    }

    func testSlashCommandsPathsAndVariablesAreNeverSentences() {
        for line in [
            "/model and the rest of it is what we want",
            "./run.sh with the usual settings please",
            "~/notes is where it should be",
            "$HOME is not what you think it is"
        ] {
            XCTAssertEqual(reason(line), .commandSyntax, line)
        }
    }

    func testSyntaxNeedsStrongerProofOfASentence() {
        // One or two sentence words do not outweigh a flag or a path.
        XCTAssertEqual(reason("run it with --verbose"), .commandSyntax)
        XCTAssertEqual(reason("grep -r the src"), .commandWord)
        // A pipe settles it whatever else the line holds.
        XCTAssertEqual(reason("cat notes.txt | wc"), .commandSyntax)
        // A real sentence that mentions a flag or a file is still a sentence.
        XCTAssertNil(reason("please run the tests with --verbose and tell me what fails"))
        XCTAssertNil(reason("read /tmp/notes.txt and tell me what it is about"))
        // Shell keywords and single letters are not proof: this is a loop, not prose.
        XCTAssertNotNil(reason("for i in a b c; do echo $i; done"))
    }

    func testAnEditedLineNeedsAFewWordsBeforeItCountsAsASentence() {
        // After an arrow key, a paste or a shortcut the words typed may sit inside a recalled
        // command, and the first of them may be the tail of a word that was already there.
        XCTAssertEqual(reason("", edited: true), .editedLine)
        XCTAssertEqual(reason("fix teh bug", edited: true), .editedLine)
        XCTAssertEqual(reason("and the rest", edited: true), .editedLine, "three words are too few")
        XCTAssertEqual(reason("alpha beta gamma delta", edited: true), .editedLine, "no sentence words")
        XCTAssertNil(reason("and then fix the other bug", edited: true))
        XCTAssertNil(reason("this is what i pasted above", edited: true))
        // With a flag or a path in it, two sentence words are not enough; three are.
        XCTAssertEqual(reason("it is -x again", edited: true), .editedLine)
        XCTAssertNil(reason("it is the -x flag", edited: true))
    }

    func testTheGuardCanBeSwitchedOffAndOnlyAppliesToTerminals() {
        var buffer = KeystrokeBuffer(appBundleId: "com.apple.Terminal")
        buffer.append("git status")
        XCTAssertNil(buffer.commandGuardReason(guardEnabled: false))
        var notes = KeystrokeBuffer(appBundleId: "com.apple.Notes")
        notes.append("git status")
        XCTAssertNil(notes.commandGuardReason(guardEnabled: true))
    }

    func testSentenceWordsAreCountedOncePunctuationAside() {
        XCTAssertEqual(KeystrokeBuffer.proseWordCount(in: ["The", "the", "THE"]), 1)
        XCTAssertEqual(KeystrokeBuffer.proseWordCount(in: ["\"this", "that,", "(and)"]), 3)
        XCTAssertEqual(KeystrokeBuffer.proseWordCount(in: ["don\u{2019}t", "it's"]), 2)
        // Words that commands take as arguments, shell keywords and single letters do not count.
        XCTAssertEqual(KeystrokeBuffer.proseWordCount(in: ["in", "do", "if", "then", "up", "now", "all", "on", "a", "i"]), 0)
        XCTAssertEqual(KeystrokeBuffer.proseWordCount(in: ["this/that", "the_file", "to=1"]), 0)
    }

    // MARK: - Is the terminal showing what was typed?

    func testShortWordsCountOnlyTogetherAndAsWholeWords() {
        // "ok i" used to be unverifiable (no word of three letters), so a lone "i" after a short
        // word was never capitalised in a terminal.
        XCTAssertTrue(KeystrokeBuffer.isTypedTextEchoed("ok i", inVisibleTail: "> ok i"))
        XCTAssertTrue(KeystrokeBuffer.isTypedTextEchoed("so do i", inVisibleTail: "│ > so do i     │"))
        // By chance inside other words: "took it" holds the letters "ok i".
        XCTAssertFalse(KeystrokeBuffer.isTypedTextEchoed("ok i", inVisibleTail: "Password: (took it from the vault)"))
        XCTAssertFalse(KeystrokeBuffer.isTypedTextEchoed("ok i", inVisibleTail: "ok if you say so"))
        XCTAssertFalse(KeystrokeBuffer.isTypedTextEchoed("ok i", inVisibleTail: "Password:"))
        // One short word alone proves nothing, as before.
        XCTAssertFalse(KeystrokeBuffer.isTypedTextEchoed("i", inVisibleTail: "> i"))
        XCTAssertFalse(KeystrokeBuffer.isTypedTextEchoed("ab", inVisibleTail: "ab"))
        // Longer words are still looked up one by one (a terminal wraps lines between them).
        XCTAssertTrue(KeystrokeBuffer.isTypedTextEchoed("please fix this", inVisibleTail: "> please fix\nthis"))
        XCTAssertFalse(KeystrokeBuffer.isTypedTextEchoed("please fix this", inVisibleTail: "> please fix"))
    }

    // MARK: - "Was there something to fix?"

    func testShortCodeTokensAreNotCheckedAsWords() {
        // All of these are on screen exactly as typed, and none may count: the fix such a tail
        // gets is a lone "i" turned into "I", which breaks the code.
        for (typed, screen) in [
            ("if (( i", "$ if (( i"),
            ("x = i", ">>> x = i"),
            ("n += i", ">>> n += i"),
            ("if i", ">>> if i"),
            ("j in i", ">>> for j in i"),
            ("a or i", ">>> a or i"),
            ("x is i", ">>> x is i"),
            ("cd i", "$ cd i"),
            ("x i", "> f x i")
        ] {
            XCTAssertFalse(KeystrokeBuffer.isTypedTextEchoed(typed, inVisibleTail: screen), typed)
        }
    }

    func testACommandAfterAnOperatorIsNeverASentence() {
        // Sentence words in the first half used to switch the guard off for the second half:
        // "... && npm i" became "... && npm I".
        for line in [
            "git commit -m \"this is the fix\" && npm i",
            "git commit -m this is the fix && npm i",
            "echo \"this is the list\" && for i in a b c; do echo $i; done",
            "mycli --message \"this is the fix\" && npm i",
            "make it and this or that | tee the log",
            "cat the file with this name > out.txt",
            "go get the thing with this; ls",
            "why is this not the one || true"
        ] {
            XCTAssertEqual(reason(line), .commandSyntax, line)
        }
        // On an edited line too.
        XCTAssertEqual(reason("this is the list of them && npm i", edited: true), .commandSyntax)
    }

    func testWordsInsideQuotesAreNotProofOfASentence() {
        // SQL, commit messages and one-line scripts are full of "from", "where", "is", "not".
        for line in [
            "sqlite3 app.db \"select * from items where note = 'DO NOT SHIP'\"",
            "sqlite3 app.db \"select * from items where note = 'DO NOT",
            "psql -c \"select the name from users where it is not null\"",
            "git commit -m \"fix the thing when it is broken\"",
            "git commit -m 'fix the thing when it is broken'",
            "python -c \"print(the, this, that)\" and",
            "echo \"this is not",
            "ssh host 'cat the log and this'"
        ] {
            XCTAssertNotNil(reason(line), line)
        }
        // The words outside the quotes still count.
        XCTAssertNil(reason("git commit says \"nothing to commit\" when i run it with this"))
        // A quoted query typed after Tab completion: the buffer starts inside the command.
        XCTAssertNotNil(reason("\"select * from items where it is not null\"", edited: true))

        XCTAssertEqual(KeystrokeBuffer.tokensOutsideQuotes(["say", "\"this", "is\"", "the", "'one'", "don't"]), ["say", "the", "don't"])
        XCTAssertEqual(KeystrokeBuffer.tokensOutsideQuotes(["a", "'b", "c',", "d"]), ["a", "d"])
        XCTAssertEqual(KeystrokeBuffer.tokensOutsideQuotes(["a", "\"b", "c", "d"]), ["a"])
        XCTAssertEqual(KeystrokeBuffer.tokensOutsideQuotes(["--message=\"this", "is\"", "it"]), ["it"])
    }

    func testAnEditedLineRemembersThatItBeganAsACommand() {
        // "./dep" + Tab: the shell completes the path and the buffer forgets it.
        var buffer = KeystrokeBuffer(appBundleId: "com.apple.Terminal")
        buffer.append("./dep")
        buffer.invalidateLine()
        buffer.append("this is the last one i ")
        XCTAssertEqual(buffer.commandGuardReason(guardEnabled: true), .commandSyntax)
        // The same for a pipe typed before the Tab.
        buffer.submitLine()
        buffer.append("cat notes | grep ")
        buffer.invalidateLine()
        buffer.append("this is the one with that")
        XCTAssertEqual(buffer.commandGuardReason(guardEnabled: true), .commandSyntax)
        // Return ends it.
        buffer.submitLine()
        buffer.append("this is the last one")
        XCTAssertNil(buffer.commandGuardReason(guardEnabled: true))
        // An edited line that did not begin as a command still becomes a sentence.
        buffer.submitLine()
        buffer.append("please fi")
        buffer.invalidateLine()
        buffer.append("this is the last one")
        XCTAssertNil(buffer.commandGuardReason(guardEnabled: true))
    }

    func testNothingIsAssumedAboutALineWriteRightDidNotSeeBegin() {
        // WriteRight starts (after an update, say) while a terminal is in front.
        var buffer = KeystrokeBuffer(appBundleId: "com.apple.Terminal")
        XCTAssertFalse(buffer.mayPromptForSecret)
        buffer.startUnknownLine()
        // The prompt may be asking for a password, and the line may be the middle of a command.
        XCTAssertTrue(buffer.mayPromptForSecret)
        buffer.append("tets old-logs")
        XCTAssertEqual(buffer.commandGuardReason(guardEnabled: true), .editedLine)
        // The first Return ends both.
        buffer.submitLine()
        XCTAssertFalse(buffer.mayPromptForSecret)
        buffer.append("please fix this")
        XCTAssertNil(buffer.commandGuardReason(guardEnabled: true))
        // Ctrl+C ends them as well.
        buffer.startUnknownLine()
        buffer.startFreshLine()
        XCTAssertFalse(buffer.mayPromptForSecret)
        // Outside a terminal there is nothing to be careful about.
        var notes = KeystrokeBuffer(appBundleId: "com.apple.Notes")
        notes.startUnknownLine()
        XCTAssertFalse(notes.mayPromptForSecret)
        XCTAssertFalse(notes.lineTainted)
    }

    func testAskingWhetherAFixExistsChangesNothing() {
        let corrector = FastTypoCorrector()
        // Put the corrector into an accidental-Caps-Lock streak.
        _ = corrector.correctTrailingSpan(in: "WHA", allowFieldStartCapitalization: true)
        _ = corrector.correctTrailingSpan(in: "What IS", allowFieldStartCapitalization: true)
        let streak = corrector.capsLockStreakActive

        XCTAssertTrue(corrector.wouldCorrectTrailingSpan(in: "this is teh", allowFieldStartCapitalization: false))
        XCTAssertFalse(corrector.wouldCorrectTrailingSpan(in: "this is the", allowFieldStartCapitalization: false))
        XCTAssertFalse(corrector.wouldCorrectTrailingSpan(in: "", allowFieldStartCapitalization: false))
        XCTAssertEqual(corrector.capsLockStreakActive, streak, "asking must not end or start a streak")
    }

    // MARK: - The "not corrected" list

    func testSkipsOfTheSameKindAreCountedOnOneRow() {
        var log = SkipLog()
        let start = Date(timeIntervalSince1970: 1_000_000)
        log.note(.commandLine, appName: "Terminal", at: start)
        log.note(.commandLine, appName: "Terminal", at: start.addingTimeInterval(20))
        log.note(.commandLine, appName: "Terminal", at: start.addingTimeInterval(40))
        XCTAssertEqual(log.records.count, 1)
        XCTAssertEqual(log.records[0].count, 3)
        XCTAssertEqual(log.records[0].firstSeen, start)
        XCTAssertEqual(log.records[0].lastSeen, start.addingTimeInterval(40))

        // Another reason, another app, or a long gap starts a new row, newest first.
        log.note(.notOnScreen, appName: "Terminal", at: start.addingTimeInterval(50))
        log.note(.notOnScreen, appName: "iTerm2", at: start.addingTimeInterval(60))
        log.note(.notOnScreen, appName: "iTerm2", at: start.addingTimeInterval(60 + SkipLog.mergeWindow + 1))
        XCTAssertEqual(log.records.map(\.reason), [.notOnScreen, .notOnScreen, .notOnScreen, .commandLine])
        XCTAssertEqual(log.records.map(\.appName), ["iTerm2", "iTerm2", "Terminal", "Terminal"])
        XCTAssertEqual(log.records.map(\.count), [1, 1, 1, 3])

        log.clear()
        XCTAssertTrue(log.records.isEmpty)
    }

    func testTheSkipListIsBounded() {
        var log = SkipLog()
        let start = Date(timeIntervalSince1970: 2_000_000)
        for index in 0..<(SkipLog.capacity + 25) {
            log.note(.codeEditor, appName: "App \(index)", at: start.addingTimeInterval(Double(index)))
        }
        XCTAssertEqual(log.records.count, SkipLog.capacity)
        XCTAssertEqual(log.records.first?.appName, "App \(SkipLog.capacity + 24)")
    }

    func testEveryReasonExplainsItself() {
        for reason in SkipReason.allCases {
            XCTAssertFalse(reason.title.isEmpty)
            XCTAssertGreaterThan(reason.explanation.count, 40, reason.rawValue)
        }
    }

    // MARK: - A test copy keeps to itself

    func testOnlyASubIdentifierGetsItsOwnFolder() {
        XCTAssertEqual(AppSettings.appSupportFolderName(bundleIdentifier: "com.yaniverel.writeright"), "WriteRight")
        XCTAssertEqual(AppSettings.appSupportFolderName(bundleIdentifier: nil), "WriteRight")
        XCTAssertEqual(AppSettings.appSupportFolderName(bundleIdentifier: "com.apple.dt.xctest.tool"), "WriteRight")
        XCTAssertEqual(AppSettings.appSupportFolderName(bundleIdentifier: "com.yaniverel.writerightx"), "WriteRight")
        XCTAssertEqual(
            AppSettings.appSupportFolderName(bundleIdentifier: "com.yaniverel.writeright.updatetest"),
            "WriteRight-updatetest"
        )
        // Nothing that could leave the folder.
        XCTAssertEqual(
            AppSettings.appSupportFolderName(bundleIdentifier: "com.yaniverel.writeright.a/../b c"),
            "WriteRight-a..bc"
        )
        XCTAssertEqual(AppSettings.appSupportFolderName(bundleIdentifier: "com.yaniverel.writeright./"), "WriteRight")
    }

    // MARK: The first word after a click or a switch of apps

    /// "once", with a click after the "o": only "nce" was seen, and was corrected to "nice" ("onice").
    func testTheRestOfAWordIsNotTakenForAWord() {
        var buffer = KeystrokeBuffer(appBundleId: "com.apple.Terminal")
        buffer.append("we go there o")
        buffer.startSomewhere(appBundleId: "com.apple.Terminal")
        buffer.append("nce")
        XCTAssertTrue(buffer.trailingWordMayBeCut)
        XCTAssertFalse(buffer.trailingWordStandsAlone(inVisibleTail: "% we go there once"))
        XCTAssertTrue(buffer.trailingWordStandsAlone(inVisibleTail: "% we go there nce"), "a word of its own, as the terminal shows it")
        XCTAssertFalse(buffer.trailingWordStandsAlone(inVisibleTail: nil), "a terminal that cannot be read")
        buffer.append(" tme")
        XCTAssertFalse(buffer.trailingWordMayBeCut, "this word was seen from its first letter on")
    }

    func testAFreshLineBeginsWithAWholeWord() {
        for begin: (inout KeystrokeBuffer) -> Void in [{ $0.submitLine() }, { $0.startFreshLine() }] {
            var buffer = KeystrokeBuffer()
            buffer.startSomewhere(appBundleId: "com.apple.Terminal")
            begin(&buffer)
            buffer.append("tme")
            XCTAssertFalse(buffer.trailingWordMayBeCut)
        }
        var elsewhere = KeystrokeBuffer()
        elsewhere.startSomewhere(appBundleId: "com.example.app")
        elsewhere.append("tme")
        XCTAssertFalse(elsewhere.trailingWordMayBeCut, "outside terminals the text before the cursor is read back")
    }
}
