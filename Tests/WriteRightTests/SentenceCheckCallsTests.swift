import XCTest
@testable import WriteRightCore

/// The rules of a sentence check are in WriteRightCore and tested there. What the app adds is when it
/// starts and gives up a check, what it reads, and what it hands over, and a test cannot load the app.
/// This holds its code to that, like `OverlayCallsTests`: each line below is one that could be lost in a
/// merge while everything else still passes.
final class SentenceCheckCallsTests: XCTestCase {
    private static let app = "Sources/WriteRight/EventTapController.swift"

    /// - Parameter lines: each has to stand in the part of the file from `start` up to `end`.
    private func hold(
        _ path: String = app, from start: String, to end: String, _ lines: [(code: String, otherwise: String)],
        file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let code = try RepositoryFiles.code(of: path)
        let part = try XCTUnwrap(RepositoryFiles.part(of: code, from: start, to: end), "no longer there: \(start)", file: file, line: line)
        for (code, otherwise) in lines {
            XCTAssertTrue(part.contains(code), "\(otherwise). Missing: \(code)", file: file, line: line)
        }
    }

    /// README: what is kept of the texts goes when checking is switched off, when the permission is
    /// taken away, and with what the answers hold under.
    ///
    /// Fails without: each of the lines below.
    func testWhatIsKeptGoesWhenCheckingEnds() throws {
        try hold(from: "public init(settings: AppSettings", to: "globalScrollMonitor =", [
            ("""
                    pauseObserver = settings.$isEnabled.combineLatest(settings.$ignoredApps, settings.$floatingGrammarPill)
                        .receive(on: DispatchQueue.main)
            """, "switching off is noticed only by the timer"),
            (".sink { [weak self] _, _, _ in self?.tellListenerWhetherPaused() }", "switching off is noticed only by the timer"),
            ("""
                    answersObserver = settings.$personalDictionary.map { _ in () }
                        .merge(with: llamaManager.$state.removeDuplicates().map { _ in () })
                        .receive(on: DispatchQueue.main)
                        .sink { [weak self] in self?.forgetAnswers() }
            """, "answers of another model or another dictionary stay until the next question"),
        ])
        try hold(from: "private func tellListenerWhetherPaused() {", to: "private var hiddenTypingWatch", [
            ("""
                    if !mayKeepAnswers {
                        giveUpCheck()
                        forgetAnswers()
                    }
            """, "texts stay after checking was switched off"),
        ])
        // The timer, which is also what notices that the permission is gone
        try hold(from: "public func refreshAccessibilityAndTap() {", to: "private func tellListenerWhetherPaused() {", [
            ("isAccessibilityGranted = trusted", "nothing is noticed about the permission"),
            ("\n        tellListenerWhetherPaused()\n", "texts stay when the permission is gone"),
        ])
        try hold(from: "private var mayKeepAnswers: Bool {", to: "}", [
            ("isAccessibilityGranted && settings.isEnabled && settings.floatingGrammarPill", "texts are kept while nothing is checked"),
        ])
        try hold(from: "private func forgetAnswers() {", to: "}", [
            ("answers.forget()", "checked texts stay"),
            ("rememberingJudge?.forget()", "answers about words stay"),
            ("corrector.forgetLastSentence()", "the last text the typo fixer went through stays"),
        ])
        try hold(from: "public func stop() {", to: "}", [
            ("giveUpCheck()", "a check goes on after the end"),
            ("forgetAnswers()", "texts stay after the end"),
        ])
    }

    /// Fails without: each of the lines below.
    func testAnAnswerIsKeptUnderWhatItHoldsFor() throws {
        try hold(from: "public func proofreadText(", to: "private func answerConditions(", [
            ("if isTypingCheck { try await judgeAccess.untilFreeForATypingCheck() }", "the fixer finds the model busy with a Fix Now"),
            ("defer { if !mayKeepAnswers { forgetAnswers() } }", "a text that was checked while checking was switched off stays"),
            ("let conditions = try answerConditions(leavingAlone: leavingAlone)", "an answer holds for whatever comes"),
            ("return try await answers.answer(\n            to: text,\n            under: conditions,", "nothing is remembered, or for whatever comes"),
            (
                "mayKeep: { mayKeepAnswers && conditions == (try? answerConditions(leavingAlone: leavingAlone)) },",
                "an answer is kept after what it holds for is gone"
            ),
            ("find: { try await newAnswer(to: text, under: conditions, isTypingCheck: isTypingCheck) }", "asked for something else"),
        ])
        try hold(from: "private func answerConditions(", to: "private func newAnswer(", [
            ("guard withApple || llamaManager.isServing else { throw ModelNotRunning() }", "text goes to a server the app does not run"),
            ("""
                        engine: withApple
                            ? .appleIntelligence
                            : .localModel(served: llamaManager.modelPath, chosen: settings.modelPath, measured: llamaManager.measuredModel),
                        serverKey: withApple ? "" : llamaManager.apiKey,
                        personalDictionary: settings.personalDictionary.union(leavingAlone),
                        ignoredWords: corrector.sessionIgnoredWords
            """, "an old answer comes back after a change"),
        ])
        try hold(from: "private func newAnswer(", to: "func giveUpCheck() {", [
            ("let hasWordJudge = llamaManager.wordJudgeEndpoint != nil", "without a judge nothing is ever kept"),
            ("""
                            let before = corrector.wordsWithoutAnswer
                            defer { if hasWordJudge, corrector.wordsWithoutAnswer != before { mayGetBetter = true } }
            """, "an answer made without the model comes back when the model is free again"),
            ("return (result, mayGetBetter)", "an answer made without the model comes back when the model is free again"),
            ("judgeAccess.whileProofreading(isTypingCheck: isTypingCheck)", "the typo fixer finds the model busy with a check that a key gave up"),
            ("try await localModel.reply(", "a check that was given up goes on"),
            ("plainly: conditions.engine.asksPlainly\n", "a model is asked in a way it was not trained for"),
        ])
    }

    /// Fails without: each of the lines below.
    func testWhatEndsACheckAndWhatStartsTheNext() throws {
        try hold(from: "private func handleAppSwitch(", to: "private func handleScrollEvent()", [
            ("giveUpCheck()\n        floatingPill.hideAll()\n        wakeAccessibilityIfChecking(app)", "the check of another app goes on"),
        ])
        try hold(from: "func mouseWentDown() {", to: "func decide(on event", [
            ("giveUpCheck()\n        floatingPill.hideAll()\n        if settings.isEnabled", "the check goes on after a click"),
        ])
        try hold(from: "private func lineEnded() {", to: "floatingPill.lineEnded()", [
            ("lastAutoCorrection = nil\n        giveUpCheck()\n", "signs come up for a line that was sent"),
        ])
        try hold(from: "if keyCode == 48 {", to: "if keyCode == 51 {", [
            ("lastAutoCorrection = nil\n            giveUpCheck()\n", "signs come up for a field that was left"),
        ])
        try hold(from: "guard let typed = KeyTap.typedText(of: event) else {", to: "return .pass", [
            ("inspectFocusedField(.insideWord, preferAXField: !buffer.isTerminalApp)", "no check after an accent"),
        ])
        try hold(from: "if Self.delimiterSet.contains(typed) {", to: "private func acceptSuggestion()", [
            ("inspectFocusedField(pace(afterTyping: typed).later(by: typingTime), preferAXField: !inTerminal)", "looked at while the app still types"),
            ("inspectFocusedField(pace(afterTyping: typed), preferAXField: !buffer.isTerminalApp)", "slow at the end of a sentence"),
            ("inspectFocusedField(.insideWord, preferAXField: !buffer.isTerminalApp)", "no check inside a word"),
        ])
        try hold(from: "sentenceCheck.begin(", to: "showNothing:", [
            ("self?.lookAtField(preferAXField: preferAXField, typed: typed, toShow: toShow) ?? .leaveAlone", "read in another way"),
            (
                "try await self?.proofreadText(sentence, leavingAlone: justPutBack, isTypingCheck: true)",
                "the typo fixer finds the model busy with a check that a key gave up"
            ),
        ])
        try hold("Sources/WriteRight/PlaygroundTab.swift", from: "private func handleTextChanged(", to: "if settings.liveTypoAutoCorrect", [
            ("session.debounceTask?.cancel()\n        controller.giveUpCheck()", "the typo fixer finds the model busy in the Playground"),
        ])
    }

    /// README: no typing times are taken while a password field has the keys or an app is paused.
    ///
    /// Fails without: each of the ways out, and with a time taken in front of them.
    func testNoTypingTimesWherePasswordsAreTyped() throws {
        let waysOut = (from: "func decide(on event: CGEvent", to: "learner.noteKeyDown(event, buffer: buffer")
        try hold(from: waysOut.from, to: waysOut.to, [
            ("guard settings.isEnabled else {\n            return .pass\n        }", "times are taken while WriteRight is switched off"),
            ("if settings.isAppIgnored(activeBundleId) {\n            return .pass\n        }", "times are taken in a paused app"),
            ("if IsSecureEventInputEnabled() {", "times are taken in a password field"),
            ("noteStandingSkip(.secureInput)\n            return .pass\n        }", "times are taken in a password field"),
        ])
        let code = try RepositoryFiles.code(of: Self.app)
        let front = try XCTUnwrap(RepositoryFiles.part(of: code, from: waysOut.from, to: waysOut.to))
        XCTAssertFalse(front.contains("rhythm"), "a time is taken before it is known whether it may be")
        XCTAssertEqual(code.components(separatedBy: "rhythm.keyPressed(").count, 2, "times are taken in one place only")
    }

    /// The signs wait as long as this writer needs from one word to the next. `WritingRhythm` holds the times.
    ///
    /// Fails without: each of the lines below.
    func testTheRhythmIsThatOfThePerson() throws {
        // Behind the ways out for secure input, paused apps and WriteRight itself: no time is taken there.
        try hold(from: "learner.noteKeyDown(event, buffer: buffer", to: "if mayAct && keyCode == 49", [
            ("""
                        giveUpCheck()
                        rhythm.keyPressed(isSpace: keyCode == 49, at: WritingRhythm.time(ofEvent: event.timestamp))
                    } else {
                        rhythm.interrupted()
                    }
            """, "the signs come at the same time for everybody, or a shortcut counts as writing"),
        ])
        try hold(from: "func mouseWentDown() {", to: "floatingPill.containsScreenPoint", [
            ("rhythm.interrupted()", "a click counts as writing"),
        ])
        try hold(from: "noteLiveFix(span, delimiter: typed, in: activeBundleId)", to: "return .pass", [
            ("rhythm.interrupted()\n", "the time WriteRight takes to type a correction counts as the writer's"),
        ])
        try hold(from: "func pace(afterTyping typed: String) -> CheckPace {", to: "}", [
            (".after(typed: typed, quietTime: rhythm.quietTime)", "the signs come at the same time for everybody"),
        ])
        try hold("Sources/WriteRight/PlaygroundTab.swift", from: "private func runGrammarCheck(", to: "session.debounceTask = Task", [
            ("controller.pace(afterTyping: session.text.suffix(1).description)", "the Playground has another time"),
        ])
    }

    /// What may be sent to the model: the text of the field, or the keys that were typed where they
    /// are known to stand on screen.
    ///
    /// Fails without: each of the lines below.
    func testWhatALookAtTheFieldLeavesAlone() throws {
        try hold(from: "private func lookAtField(", to: "private func show(_ result", [
            ("captureFocusedContext(readsPlaces: toShow)", "no underlines, or all places read between two keys"),
            (
                "guard !buffer.isShellCommandLine(guardEnabled: settings.smartTerminalCommandGuard) else { return .leaveAlone }",
                "a command line is sent"
            ),
            ("guard buffer.text == typed, buffer.appBundleId == front else { return .leaveAlone }", "older keys, or those of another app, are sent"),
            ("""
                        if context.isTerminalApp {
                            guard terminalDisplaysTypedLine(typed) else { return .leaveAlone }
                        } else {
                            guard AccessibilityContext.isEditableTextElement(role: context.elementRole, element: context.element) else {
                                return .leaveAlone
                            }
                        }
            """, "a password typed in a terminal or on a remote screen is sent"),
            ("guard !dismissedOriginals.contains(draft) else { return .leaveAlone }", "a dismissed suggestion comes back"),
        ])
        // For a look ahead the app in front is asked for nothing but the text.
        try hold("Sources/WriteRight/AccessibilityContext.swift", from: "public static func captureFocusedContext(", to: "return FocusedContext(\n            appBundleId: bundleId,\n            appName: appName,\n            isSecureField: isSecure", [
            ("let windowFrame = readsPlaces ? ", "the window is read between two keys"),
            ("if readsText, readsPlaces {", "the selection is read between two keys"),
            ("if readsPlaces, AXUIElementIsAttributeSettable(element, kAXValueAttribute", "more than the text is read between two keys"),
            ("if readsPlaces, AXUIElementIsAttributeSettable(element, kAXSelectedTextAttribute", "more than the text is read between two keys"),
            ("if readsPlaces, !isTerminal {", "the places are read between two keys"),
        ])
    }
}
