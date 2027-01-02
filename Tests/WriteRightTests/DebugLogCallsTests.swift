import XCTest
@testable import WriteRightCore

/// What the debug log is told is tested with a typist in its place (`DebugLogSessionTests`). That the app tells it, a test cannot run: this
/// holds the app's code to the calls, like `OverlayCallsTests`.
final class DebugLogCallsTests: XCTestCase {
    private func hold(_ path: String, from start: String, to end: String, _ lines: [String], file: StaticString = #filePath, line: UInt = #line) throws {
        let part = try XCTUnwrap(RepositoryFiles.part(of: RepositoryFiles.code(of: path), from: start, to: end), "no longer there: \(start)", file: file, line: line)
        for code in lines { XCTAssertTrue(part.contains(code), "the debug log is not told of it: \(code)", file: file, line: line) }
    }

    private let app = "Sources/WriteRight/EventTapController.swift", panels = "Sources/WriteRight/FloatingPillPanel.swift"

    /// Fails without: each of these lines in the app's code.
    func testTheKeyListenerSaysWhatItDoes() throws {
        try hold(app, from: "public init(settings: AppSettings", to: "appObserver =", ["tellDebugLogWhereItIs()"])
        try hold(app, from: "private func noteSkip(", to: "DispatchQueue.main", ["debug.left(reason)"])
        try hold(app, from: "Self.statusLog.notice(\n            \"typing is hidden by", to: "private func bindExternalPillCallbacks()", ["debug.left(.secureInput)"])
        try hold(app, from: "public func refreshAccessibilityAndTap()", to: "private func tellListenerWhetherPaused()", ["debug.timePasses()"])
        // Behind the ways out for WriteRight itself, paused apps and secure keyboard entry
        try hold(app, from: "if IsSecureEventInputEnabled() {", to: "learner.noteKeyDown(", ["return .pass", "debug.keyPressed(at: event.timestamp)"])
        try hold(app, from: "let (fix, noteIt) = fixBeforeReturn(in: activeBundleId)", to: "return .pass", ["debug.wordStays()\n            lineEnded()"])
        try hold(app, from: "private func returnInIPadApp(", to: "private func lineEnded()", ["noteIt()", "debug.wordStays()\n        lineEnded()"])
        try hold(app, from: "private func show(_ result", to: "TerminalScreen.place(", ["DebugCheck.doesNotShow(because: .picture)\n            return floatingPill.hideSuggestion()"])
        try hold(app, from: "if keyCode == 51 {", to: "learner.noteUndo(", ["debug.putBack(last.correctedWord, last.originalWord)"])
        try hold(app, from: "switch liveCorrection(afterDelimiter: typed", to: "private func noteLiveFix(", ["debug.wordStays()\n            lastAutoCorrection = nil\n            buffer.append(typed)"])
        try hold(app, from: "private func noteLiveFix(", to: "recordCorrection(", ["if kind == .liveTypo { debug.fixed(span) }"])
        try hold(app, from: "private func acceptSuggestion()", to: "applySuggestionNow()", ["debug.suggestionIsTaken(by: .optionTab)"])
        try hold(app, from: "private func liveCorrection(", to: "LiveCorrectionSteps.run(", ["debug.word(typedText, endedBy: delimiter, fixer: corrector)"])
        try hold(app, from: "private func correctionBeforeReturn(", to: "LiveCorrectionSteps.run(", [#"debug.word(typedText, endedBy: "\r", fixer: corrector)"#])
        try hold(app, from: "private func correctionBeforeReturn(", to: "private func mayTakeASecondLook", ["allowed.offersAList ? debug.returnMayChoose(behind: allowed.text) :"])
        try hold(app, from: "private func applySuggestionNow()", to: "private func suggestionWasBrokenOff", ["debug.applied(suggestion.original, suggestion.corrected, outcome)"])
        try hold(app, from: "private func runImmediateFix(", to: "self.recordCorrection(", [
            "self.debug.askedFor(text, {", "self.debug.applied(suggestion.original, suggestion.corrected, outcome, by: .askedFor)",
        ])
    }

    /// The fixes of a sentence that go in by themselves. Fails without: each of these lines in the app's code.
    func testTheSentenceByItselfSaysWhatItDoes() throws {
        try hold(app, from: "public init(settings: AppSettings", to: "appObserver =", ["byItself.onLeft = { [debug] in debug.byItself($0, $1, leftBecause: $2) }"])
        try hold(app, from: "private func noteSentenceFix(", to: "noteLiveFix(", ["debug.wordStays()\n        for step in fix.steps { debug.byItself(step.word, step.meant) }"])
        try hold(app, from: "private func askAboutTheSentence(", to: "private func putTheSentenceRight(", ["self?.debug.askedAhead(text, typed: asked) {"])
        try hold(app, from: "private func putTheSentenceRight(", to: "keyTap.whileKeysWait", ["byItself.tellsWhatStays(limits)\n        guard byItself.hasAFix(limits)"])
        try hold(app, from: "private func sentenceFixBeforeReturn(", to: "func giveUpCheck()", ["debug: { [debug, buffer] in debug.askedAtReturn(sentence, typed: buffer.text) }"])
    }

    /// Every look at a terminal or a field says whether what was typed stands on screen: nothing is written that does not (`DebugLog.hides`).
    ///
    /// Fails without: each of these lines, in front of what is made of the look.
    func testEveryLookSaysWhetherTheTextIsOnScreen() throws {
        try hold(app, from: "private func terminalDisplaysTypedLine(", to: "return KeystrokeBuffer.isTypedTextEchoed", [
            "terminalDisplaysTypedLine(typed, onScreen: AccessibilityContext.focusedElementTextTail(maxUTF16Length: 6000))", "debug.terminalShows(onScreen, typed: typed)",
        ])
        try hold(app, from: "private func editableFieldGate(", to: "return .open(", ["debug.fieldShows(textBeforeCaret)"])
        try hold(app, from: "private func textToFix(", to: "private func askAboutTheSentence(", ["debug.fieldShows(text)\n        return (text, caret.reachesFieldStart)"])
        try hold(app, from: "private func lookAtField(", to: "private func show(_ result", [
            "range = extracted.range\n            debug.fieldShows(draft)\n        } else {", "debug.fieldShows(nil)\n            DebugCheck.looks(at: .onScreen)\n            if context.isTerminalApp {",
        ])
        try hold(app, from: "private func runImmediateFix(", to: "self.debug.askedFor(", [
            "if !isBufferReplacement || !context.isTerminalApp { debug.fieldShows(isBufferReplacement ? nil : text) }",
        ])
    }

    /// Fails without: each of these lines. Every reason stands right in front of the look it is about.
    func testTheCheckOfASentenceSaysWhyItEnds() throws {
        try hold(app, from: "public func inspectFocusedField(", to: "sentenceCheck.begin(", [
            "debug.checksNeed(permission: isAccessibilityGranted, isEnabled: settings.isEnabled, suggestions: settings.floatingGrammarPill, model: llamaManager.state.isReady)\n        guard isAccessibilityGranted",
            "sentenceCheck.debug = debug.check(typed: typed)",
        ])
        try hold(app, from: "private func lookAtField(", to: "private func show(_ result", [
            "DebugCheck.looks(at: .app)\n        guard !front.isEmpty", "DebugCheck.looks(at: .switches)\n        guard isAccessibilityGranted",
            "DebugCheck.looks(at: .secureField)\n        guard !context.isSecureField", "DebugCheck.looks(at: .commandLine)\n            guard !buffer.isShellCommandLine",
            "DebugCheck.looks(at: .typedSince)\n            guard buffer.text == typed", "DebugCheck.looks(at: .onScreen)\n            if context.isTerminalApp {",
            "DebugCheck.looks(at: .dismissed)\n        guard draft.count >= 4",
        ])
    }

    /// Fails without: each of these lines.
    func testTheSignsSayWhenTheyComeAndGo() throws {
        try hold(panels, from: "private func render() {", to: "private func show(", ["DebugLog.shared.onScreen(board.signsOnScreen, card: board.card != nil, message: model.statusToast)"])
        try hold(panels, from: "func presentSuggestion(", to: "private func badgePlace(", [
            "DebugLog.shared.signsWait()", "DebugLog.shared.signs(underlines: drawable.spans.count, badge: place)",
        ])
        try hold(panels, from: "private func confirmBadge(", to: "self.board.badgeMoved(", ["DebugLog.shared.badgeMoves(to: again)"])
    }

    /// Off by default is tested with the log. Here: the switch, what it says, and the way to switch it off from the menu.
    ///
    /// Fails without: each of these lines.
    func testTheSwitchIsInSettingsAndInTheMenu() throws {
        try hold("Sources/WriteRight/SettingsTab.swift", from: "var body: some View {", to: ".formStyle(", ["aboutSection\n            DebugLogSection(log: .shared)\n        }"])
        try hold("Sources/WriteRight/WriteRightApp.swift", from: "func menuWillOpen(", to: "Enable WriteRight", ["menu.addDebugLogLine()"])
        try hold("Sources/WriteRight/WriteRightApp.swift", from: "func applicationWillTerminate(", to: "}", ["DebugLog.shared.willQuit()"])
        let views = "Sources/WriteRight/DebugLogViews.swift"
        try hold(views, from: "struct DebugLogSection", to: "extension NSMenu", [
            "$0 ? log.switchOn() : log.switchOff()", "log.says(", "log.problem", "activateFileViewerSelecting([log.url])", "log.deleteFile()",
            "Writes what you type in sentences WriteRight checks, and what it did, to a file on this Mac. Nothing is sent anywhere. Turn it on only to find out why something was or was not fixed.",
        ])
        try hold(views, from: "func addDebugLogLine()", to: "addItem(item)", ["guard DebugLog.shared.isOn else { return }", "#selector(DebugLogSwitch.switchOff)"])
        try hold(views, from: "debug.place =", to: "debug.about =", [
            "!self.settings.isEnabled || self.settings.isAppIgnored(self.frontmostBundleId) || IsSecureEventInputEnabled()", "isLeftAlone: isLeftAlone",
        ])
    }

    /// Fails with: the key of the model server anywhere near the log.
    func testTheKeyOfTheServerIsNotForTheLog() throws {
        for name in ["WriteRight/DebugLogViews", "WriteRightCore/DebugLog", "WriteRightCore/DebugHidden", "WriteRightCore/DebugCheck", "WriteRightCore/DebugWord", "WriteRightCore/DebugLine"] {
            let code = try RepositoryFiles.code(of: "Sources/\(name).swift")
            for word in ["apiKey", "serverKey", "serverStart", "port"] { XCTAssertNil(code.range(of: "\\b\(word)\\b", options: .regularExpression), "\(word) in \(name)") }
        }
    }

    /// README, SECURITY.md and the first window say that nothing typed is written to disk. This is the other exception.
    ///
    /// Fails without: each of these sentences.
    func testThePapersSayWhatItWrites() throws {
        let readme = try RepositoryFiles.text(of: "README.md")
        let privacy = try XCTUnwrap(RepositoryFiles.part(of: readme, from: "## Privacy & safety", to: "## Build, Test"))
        for sentence in [
            "the **debug log**, which is off unless you switch it on yourself", "`~/Library/Logs/WriteRight/debug.jsonl`", "switches itself off after seven days",
            "never written to disk as long as the debug log is off", "not written anywhere unless the debug log is on",
            "deleted seven days after it was switched off", "only where they are known to stand on your screen", "about 10 MB at most", "left out of Time Machine", "scripts/read_debug_log.py",
        ] { XCTAssertTrue(privacy.contains(sentence), "README.md has to say: \(sentence)") }
        let security = try RepositoryFiles.text(of: "SECURITY.md")
        for sentence in ["with two exceptions: a word", "the debug log, which is off unless the user switches it on", "text is written only where it is known to stand on screen", "The key of the model server is not in it"] {
            XCTAssertTrue(security.contains(sentence), "SECURITY.md has to say: \(sentence)")
        }
        try hold("Sources/WriteRight/HistoryTab.swift", from: "struct HistoryTab", to: "struct FixRow", ["appear here. \" + DebugLog.shared.whereFixesAre", "footer(DebugLog.shared.whereFixesAre)"])
        XCTAssertTrue(PermissionGuide.never[0].contains("the debug log, which is off unless you switch it on"))
        let changes = try XCTUnwrap(RepositoryFiles.part(of: RepositoryFiles.text(of: "CHANGELOG.md"), from: "\n## 1.3.9\n", to: "\n## 1.3.8\n"))
        for sentence in ["debug log", "off unless you switch it on"] { XCTAssertTrue(changes.contains(sentence), "CHANGELOG.md has to say: \(sentence)") }
    }
}
