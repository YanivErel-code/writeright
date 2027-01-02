import XCTest
@testable import WriteRightCore

/// The rules for what is on screen are in WriteRightCore and tested there. The app's part is to
/// call them, and a test cannot load the app. This holds its code to the calls: when one of them
/// is lost, in a merge for instance, everything else still passes, and this fails.
final class OverlayCallsTests: XCTestCase {
    /// Fails without: `floatingPill.keyPressed` in the key listener. It is what clears the view on
    /// Space, punctuation and Forward Delete, and what takes a message away that stands close to
    /// the field. Every key has to get there: before any of them is acted on, and after the check
    /// for secure input, which lets no key through.
    func testEveryKeyIsShownToTheBoard() throws {
        let listener = try RepositoryFiles.code(of: "Sources/WriteRight/EventTapController.swift")
        let beforeAnyKeyIsHandled = try XCTUnwrap(RepositoryFiles.part(
            of: listener,
            from: "noteStandingSkip(.secureInput)",
            to: "if mayAct && keyCode == 49 && hasAlt && hasShift"
        ))
        XCTAssertTrue(beforeAnyKeyIsHandled.contains("""
                    let effect = TypedKey.effect(keyCode: keyCode, command: hasCmd, control: hasCtrl, option: hasAlt, shift: hasShift)
                    floatingPill.keyPressed(effect)
            """), "the key listener no longer tells the board of every key")

        let panels = try RepositoryFiles.code(of: "Sources/WriteRight/FloatingPillPanel.swift")
        let keyPressed = try XCTUnwrap(RepositoryFiles.part(of: panels, from: "func keyPressed(", to: "func scrolled("))
        XCTAssertTrue(keyPressed.contains("let actions = board.key(effect, at: Self.now)"))
        XCTAssertTrue(keyPressed.contains("render()"))
        XCTAssertTrue(keyPressed.contains("carryOut(actions)"))
    }

    /// The message about a learned word is one that outlasts typing. It has a placement rule of
    /// its own, it is left out where it could only lie on the text being written, and the field is
    /// watched as long as it is on screen, also after it was placed again.
    ///
    /// Fails without: each of the calls below in the app's code.
    func testAMessageThatOutlastsTypingIsPlacedAndWatchedAsOne() throws {
        let panels = try RepositoryFiles.code(of: "Sources/WriteRight/FloatingPillPanel.swift")
        func part(_ start: String, to end: String, file: StaticString = #filePath, line: UInt = #line) throws -> String {
            try XCTUnwrap(RepositoryFiles.part(of: panels, from: start, to: end), "no longer there: \(start)", file: file, line: line)
        }

        // Which rule it gets, and what happens when that rule has no place for it.
        let shown = try part("public func showToast(", to: "private func placeToast(")
        XCTAssertTrue(shown.contains("outlastsTyping: outlastsTyping"))
        let placed = try part("private func placeToast(", to: "private func confirmToast(")
        XCTAssertTrue(placed.contains("""
                    guard let place = placer.message(
                        size: body,
                        outlastsTyping: outlastsTyping,
            """))
        XCTAssertTrue(placed.contains("""
                    ) else {
                        hideToast()
                        return
                    }
            """), "a message that has no place stays on screen where it was")
        let placer = try RepositoryFiles.code(of: "Sources/WriteRight/OverlayProbe.swift")
        let rule = try XCTUnwrap(RepositoryFiles.part(of: placer, from: "func message(", to: "func card("))
        XCTAssertTrue(rule.contains("OverlayPlacement.message("))
        XCTAssertTrue(rule.contains("outlastsTyping: outlastsTyping,"))

        // The board knows it as one, and the field is watched when the board says so.
        let onScreen = try part("board.messageShown(", to: "private func confirmToast(")
        XCTAssertTrue(onScreen.contains("outlastsTyping: outlastsTyping"))
        XCTAssertTrue(onScreen.contains("""
                    if board.watchesField, !board.signsOnScreen {
                        watchField(of: placer.surroundings)
                    }
            """), "nothing watches the field beside a message")

        // Placed again, because the field came to it or a second look found something there, it
        // stays what it is.
        let again = try part("case .placeMessageAgain:", to: "func presentSuggestion(")
        XCTAssertTrue(again.contains("outlastsTyping: board.messageOutlastsTyping"))
        let secondLook = try part("private func confirmToast(", to: "func handleMouseMoved(")
        XCTAssertTrue(secondLook.contains("outlastsTyping: self.board.messageOutlastsTyping"))

        // For a message alone the letters typed are not counted: it would be placed again all the
        // time while somebody types.
        let render = try part("private func render() {", to: "private func show(")
        XCTAssertTrue(render.contains("fieldWatcher.countsCharacters = board.watchesCharacters"))
        let watcher = try RepositoryFiles.code(of: "Sources/WriteRight/FieldReading.swift")
        XCTAssertTrue(watcher.contains("let characters = countsCharacters ? reference.characterCount() : nil"))
    }
}

/// The same for a terminal: the order of the steps there is what keeps a password prompt out of it.
final class TerminalSignsCallsTests: XCTestCase {
    /// What is read of a terminal, and how often, is what README and SECURITY.md tell people. A change of the numbers has to be told.
    func testTheDocumentsSayWhatIsReadInATerminal() throws {
        XCTAssertEqual(TypedLineLook<MadeUpTerminal>.longestText, 6000)
        XCTAssertEqual(TypedLineUnrest.tooManyMoves, 2)
        XCTAssertEqual([TypedLineUnrest.within, TypedLineUnrest.rest], [5, 5])
        let screen = try RepositoryFiles.code(of: "Sources/WriteRight/TerminalScreen.swift")
        XCTAssertTrue(screen.contains("static let pace: TimeInterval = 0.35"))
        XCTAssertTrue(screen.contains("static let slowPace: TimeInterval = 1\n"))
        XCTAssertTrue(screen.contains("> 60 ? Self.slowPace : Self.pace"))

        let security = try RepositoryFiles.text(of: "SECURITY.md"), readme = try RepositoryFiles.text(of: "README.md")
        for (name, text) in [("SECURITY.md", security), ("README.md", readme)] {
            for part in ["at most 6,000 characters", "about three times a second", "once a second after a minute", "not only your line"] {
                XCTAssertTrue(text.contains(part), "\(name): \(part)")
            }
        }
        XCTAssertTrue(security.contains("reads none of their text for that, and each question has a time limit. **A terminal is the exception:**"))
        XCTAssertTrue(readme.contains("never their text (a terminal is the exception, see below)"))
        XCTAssertTrue(readme.contains("twice within five seconds") && readme.contains("still for five seconds"))
    }

    /// Fails without: the check that the terminal shows the typed line standing in front of everything that looks for the line.
    func testTheLineIsOnlyLookedForOnceItWasSeenOnScreen() throws {
        let app = try RepositoryFiles.code(of: "Sources/WriteRight/EventTapController.swift")
        let look = try XCTUnwrap(RepositoryFiles.part(of: app, from: "private func lookAtField(", to: "private func show("))
        let seen = try XCTUnwrap(look.range(of: "guard terminalDisplaysTypedLine(typed) else { return .leaveAlone }"))
        let found = try XCTUnwrap(look.range(of: "return .sentence("))
        XCTAssertLessThan(seen.lowerBound, found.lowerBound)
        XCTAssertFalse(look.contains("TerminalScreen"))

        // `show` is only handed what `lookAtField` has passed, in the same turn.
        XCTAssertEqual(app.components(separatedBy: "TerminalScreen").count, 2, "the line is looked for in one place only")
        XCTAssertEqual(app.components(separatedBy: "show(result, for: ").count, 2, "and it is called from the check only")
        let show = try XCTUnwrap(RepositoryFiles.part(of: app, from: "private func show(", to: "floatingPill.presentSuggestion("))
        XCTAssertTrue(show.contains("if context.isTerminalApp {"))
        XCTAssertTrue(show.contains("around.line = TerminalScreen.place(of: result.original, flagged: spans.map(\\.rangeInSentence), in: around)"))

        let screen = try RepositoryFiles.code(of: "Sources/WriteRight/TerminalScreen.swift")
        XCTAssertTrue(screen.contains("guard AXIsProcessTrusted(), !IsSecureEventInputEnabled(),"))
    }

    /// Fails without: each of the calls that take the signs off the terminal's text when it moves, and that keep red off the words.
    func testTheSignsInATerminalAreWatchedAndStop() throws {
        let panels = try RepositoryFiles.code(of: "Sources/WriteRight/FloatingPillPanel.swift")
        let shown = try XCTUnwrap(RepositoryFiles.part(of: panels, from: "func presentSuggestion(", to: "private func badgePlace("))
        XCTAssertTrue(shown.contains("lineWatcher.watch("))
        XCTAssertTrue(shown.contains("self?.fieldChanged(to: FieldWatch(frame: now?.frame, characters: nil))"))
        XCTAssertTrue(shown.contains("tinted: surroundings.line == nil"))
        // A line that moves again and again: no sign beside it, and the watcher waits for it to rest.
        XCTAssertTrue(shown.contains("abs(was.maxY - line.frame.maxY) >= 1 { lineWatcher.lineMoved() }"))
        XCTAssertTrue(shown.contains("let keepsOffTheLine = line != nil && lineWatcher.lineIsRestless"))
        XCTAssertTrue(shown.contains("if keepsOffTheLine {\n            surroundings.line = nil\n            fieldChanged = false\n        }"))
        XCTAssertTrue(shown.contains("spans: keepsOffTheLine ? [] : spanRects,"))
        XCTAssertTrue(shown.contains("waitsForRest: keepsOffTheLine,"))
        let screen = try RepositoryFiles.code(of: "Sources/WriteRight/TerminalScreen.swift")
        XCTAssertTrue(screen.contains("if verdict == .lookAgain { return schedule(after: Self.secondLook) }"))
        let render = try XCTUnwrap(RepositoryFiles.part(of: panels, from: "private func render() {", to: "private func show("))
        XCTAssertTrue(render.contains("""
                    if !board.signsOnScreen {
                        lineWatcher.stop()
                    }
            """), "the terminal would be asked for ever")
        XCTAssertTrue(render.contains("tinted: underlines.tinted"))

        let probe = try RepositoryFiles.code(of: "Sources/WriteRight/OverlayProbe.swift")
        XCTAssertTrue(probe.contains("line: surroundings.line"))
        XCTAssertTrue(probe.contains("written: surroundings.line?.written,"))
    }
}
