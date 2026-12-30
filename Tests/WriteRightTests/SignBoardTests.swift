import XCTest
@testable import WriteRightCore

/// What is on screen over another app, and what each thing that happens does to it. The panels
/// of the app show what the board says, so these are the rules the app runs with: which key
/// takes the signs away, what scrolling does, when a suggestion may be shown, when Option-Tab
/// applies, what a click belongs to.
final class SignBoardTests: XCTestCase {
    private let field = CGRect(x: 300, y: 200, width: 600, height: 40)
    private let word = CGRect(x: 320, y: 212, width: 40, height: 16)
    private let badge = CGRect(x: 848, y: 246, width: 52, height: 26)
    private let card = CGRect(x: 320, y: 254, width: 390, height: 118)
    private let onTheWord = CGPoint(x: 330, y: 220)

    /// A suggestion with its underlines and its badge on screen.
    private func shown(at now: TimeInterval = 100, underlines: Bool = true, pointer: CGPoint? = nil) -> SignBoard {
        var board = SignBoard()
        XCTAssertEqual(board.suggestionArrives(at: now, buttonHeld: false), .show)
        XCTAssertEqual(board.signsPlaced(underlines: underlines, badge: badge, pointer: pointer ?? CGPoint(x: 10, y: 10)), [])
        return board
    }

    // MARK: - A suggestion arrives

    /// Stands on: `signsPlaced` opening no card and recording where the pointer lies. The
    /// pointer lies on the word that gets flagged, as it does after clicking into a box and
    /// typing: nothing opens until it really moves.
    func testASuggestionShowsItsSignsAndNoCard() {
        var board = shown(pointer: onTheWord)
        XCTAssertTrue(board.hasSuggestion)
        XCTAssertTrue(board.signsOnScreen)
        XCTAssertTrue(board.underlinesShown)
        XCTAssertEqual(board.badge, badge)
        XCTAssertNil(board.card)
        XCTAssertFalse(board.isSetAside)

        XCTAssertEqual(board.pointerMoved(to: onTheWord, over: word, buttonHeld: false, at: 100.1), .idle)
        XCTAssertEqual(board.pointerMoved(to: CGPoint(x: 331, y: 221), over: word, buttonHeld: false, at: 103), .idle)
        XCTAssertEqual(board.waitEnded(over: word, buttonHeld: false, at: 105), .idle)

        // A real movement onto the word, and a moment on it.
        XCTAssertEqual(board.pointerMoved(to: CGPoint(x: 345, y: 220), over: word, buttonHeld: false, at: 106), .wait(until: 106.2))
        XCTAssertEqual(board.waitEnded(over: word, buttonHeld: false, at: 106.21), .open(word))
    }

    /// Stands on: a suggestion nobody can see not being offered.
    func testWithNoPlaceForAnySignTheSuggestionIsForgotten() {
        var board = SignBoard()
        XCTAssertEqual(board.suggestionArrives(at: 100, buttonHeld: false), .show)
        XCTAssertEqual(board.signsPlaced(underlines: false, badge: nil, pointer: .zero), [.forgetSuggestion])
        XCTAssertFalse(board.hasSuggestion)
        XCTAssertFalse(board.takesOptionTab(at: 100.1))
        XCTAssertEqual(board.applyAsked(at: 100.1), .notMine)
    }

    /// Stands on: the signs of an earlier suggestion going when the next one arrives.
    func testANewSuggestionTakesTheOldSignsAway() {
        var board = shown()
        board.cardOpened(at: card)
        XCTAssertEqual(board.suggestionArrives(at: 105, buttonHeld: false), .show)
        XCTAssertFalse(board.signsOnScreen)
        XCTAssertNil(board.card)
        XCTAssertTrue(board.hasSuggestion)
    }

    // MARK: - Keys

    /// Stands on: `key(.changesText)`. Nothing of WriteRight lies over the text while it grows,
    /// wraps or shrinks; the suggestion itself is kept for the next check to bring back.
    func testAKeyThatChangesTheTextTakesEverySignOffTheScreen() {
        var board = shown()
        board.cardOpened(at: card)
        XCTAssertEqual(board.key(.changesText, at: 101), [])
        XCTAssertFalse(board.underlinesShown)
        XCTAssertNil(board.badge)
        XCTAssertNil(board.card)
        XCTAssertFalse(board.signsOnScreen)
        XCTAssertTrue(board.hasSuggestion)
        XCTAssertTrue(board.isSetAside)
    }

    /// Stands on: `key(.leavesText)`. An arrow, Escape or Option-Tab acts on what is shown.
    /// The card still stays shut for a moment after any key.
    func testAKeyThatLeavesTheTextAloneLeavesTheSignsAndHoldsTheCardBack() {
        var board = shown()
        XCTAssertEqual(board.key(.leavesText, at: 101), [])
        XCTAssertTrue(board.underlinesShown)
        XCTAssertEqual(board.badge, badge)
        XCTAssertFalse(board.isSetAside)

        XCTAssertEqual(board.pointerMoved(to: onTheWord, over: word, buttonHeld: false, at: 101.1), .wait(until: 101.6))
    }

    /// Stands on: a message close to the field going with the first key. One that stands far
    /// from the field is not in the way and is read to its end.
    func testAMessageCloseToTheFieldGoesWithTheNextKey() {
        var near = SignBoard()
        near.messageShown(at: CGRect(x: 690, y: 248, width: 210, height: 32), field: field)
        XCTAssertTrue(near.messageIsNearField)
        XCTAssertEqual(near.key(.leavesText, at: 100), [])
        XCTAssertNotNil(near.message)
        XCTAssertEqual(near.key(.changesText, at: 100.2), [])
        XCTAssertNil(near.message)

        var far = SignBoard()
        far.messageShown(at: CGRect(x: 1200, y: 800, width: 210, height: 32), field: field)
        XCTAssertFalse(far.messageIsNearField)
        XCTAssertEqual(far.key(.changesText, at: 100), [])
        XCTAssertNotNil(far.message)
    }

    /// "Will not change … again" comes up with a letter, and the next letter follows at once. It
    /// stays, near the field or not, until its time is up; the signs go as ever.
    ///
    /// Stands on: `messageOutlastsTyping` in `key(.changesText)`, and `messageGone` and the next
    /// message forgetting it.
    func testAMessageThatOutlastsTypingStaysWhenThePersonTypesOn() {
        for frame in [CGRect(x: 600, y: 248, width: 210, height: 32), CGRect(x: 600, y: 284, width: 210, height: 32)] {
            var board = shown()
            board.messageShown(at: frame, field: field, outlastsTyping: true)
            for tick in 0..<5 {
                XCTAssertEqual(board.key(.changesText, at: 101 + Double(tick) / 10), [])
                XCTAssertEqual(board.message, frame)
            }
            XCTAssertFalse(board.signsOnScreen)

            // The next message is an ordinary one again.
            board.messageShown(at: CGRect(x: 600, y: 248, width: 210, height: 32), field: field)
            _ = board.key(.changesText, at: 102)
            XCTAssertNil(board.message)
            board.messageShown(at: frame, field: field, outlastsTyping: true)
            board.messageGone()
            XCTAssertFalse(board.messageOutlastsTyping)
        }
    }

    /// Return ends the line in which the word was learned. A message like that stays; any other
    /// goes with Return, and so do the signs.
    ///
    /// Stands on: `lineEnded`.
    func testReturnTakesEverythingButAMessageThatOutlastsTyping() {
        let near = CGRect(x: 600, y: 248, width: 210, height: 32)
        var board = shown()
        board.messageShown(at: near, field: field, outlastsTyping: true)
        XCTAssertEqual(board.lineEnded(), [.forgetSuggestion])
        XCTAssertEqual(board.message, near)
        XCTAssertTrue(board.messageOutlastsTyping)
        XCTAssertTrue(board.watchesField, "it is still close to the field")
        XCTAssertFalse(board.hasSuggestion)
        XCTAssertFalse(board.signsOnScreen)

        board = shown()
        board.messageShown(at: near, field: field)
        XCTAssertEqual(board.lineEnded(), [.forgetSuggestion])
        XCTAssertNil(board.message)
    }

    /// A message that outlasts typing stands further off the field, and it is not taken away by
    /// anything that brings the field to it: Return pressed a few times, a turn of the wheel. So
    /// the field is watched wherever that message stands, and it moves when the field does.
    ///
    /// Stands on: `messageOutlastsTyping` in `messageMakesWay`.
    func testTheFieldIsWatchedForAsLongAsAMessageThatOutlastsTypingIsOnScreen() {
        let far = CGRect(x: 600, y: 300, width: 210, height: 32)
        var board = SignBoard()
        board.messageShown(at: far, field: field, outlastsTyping: true)
        XCTAssertFalse(board.messageIsNearField)
        XCTAssertTrue(board.watchesField)
        _ = board.key(.changesText, at: 100)
        XCTAssertEqual(board.lineEnded(), [])
        XCTAssertEqual(board.scrolled(at: 100.2), [])
        XCTAssertEqual(board.message, far)
        XCTAssertTrue(board.watchesField)
        XCTAssertEqual(board.fieldChanged(at: 100.4), [.placeMessageAgain])
        board.messageGone()
        XCTAssertFalse(board.watchesField)
        XCTAssertEqual(board.fieldChanged(at: 100.6), [])
    }

    /// How many characters the field holds changes with every letter. That matters to signs, which
    /// lie on the words, and to a message inside a field that fills the display. A message beside
    /// the field is placed again when the field itself comes closer, and not for every letter.
    ///
    /// Stands on: `watchesCharacters`.
    func testTheCharactersCountForSignsAndForAMessageInsideTheFieldOnly() {
        var board = SignBoard()
        XCTAssertFalse(board.watchesCharacters)
        for (frame, inside) in [
            (CGRect(x: 600, y: 300, width: 210, height: 32), false),
            (CGRect(x: 600, y: 248, width: 210, height: 32), false),
            (CGRect(x: 600, y: 204, width: 210, height: 32), true),
        ] {
            for outlasts in [true, false] {
                board.messageShown(at: frame, field: field, outlastsTyping: outlasts)
                XCTAssertEqual(board.watchesCharacters, inside, "\(frame), outlasts typing: \(outlasts)")
            }
        }
        board.messageShown(at: CGRect(x: 600, y: 248, width: 210, height: 32), field: nil, outlastsTyping: true)
        XCTAssertFalse(board.watchesCharacters, "the field is not known")
        board.messageGone()

        var withSigns = shown()
        withSigns.messageShown(at: CGRect(x: 600, y: 300, width: 210, height: 32), field: field, outlastsTyping: true)
        XCTAssertTrue(withSigns.watchesCharacters)
        _ = withSigns.key(.changesText, at: 101)
        XCTAssertTrue(withSigns.watchesField)
        XCTAssertFalse(withSigns.watchesCharacters, "only the message is left")
    }

    /// The check that follows a typing pause finds nothing, a third of a second after a word was
    /// learned. That takes a suggestion away and no message.
    ///
    /// Stands on: `suggestionGoes` keeping the message and what is known about it.
    func testACheckThatFindsNothingLeavesAMessageOnScreen() {
        let near = CGRect(x: 600, y: 248, width: 210, height: 32)
        for outlasts in [true, false] {
            var board = shown()
            board.messageShown(at: near, field: field, outlastsTyping: outlasts)
            XCTAssertEqual(board.suggestionGoes(), [.forgetSuggestion])
            XCTAssertFalse(board.hasSuggestion)
            XCTAssertFalse(board.signsOnScreen)
            XCTAssertEqual(board.message, near)
            XCTAssertTrue(board.messageIsNearField)
            XCTAssertEqual(board.messageOutlastsTyping, outlasts)
            // A click, a shortcut or another app takes it along with everything else.
            XCTAssertEqual(board.everythingGoes(), [])
            XCTAssertNil(board.message)
            XCTAssertFalse(board.messageOutlastsTyping)
        }
    }

    // MARK: - Scrolling

    /// Stands on: every turn asking for the next look again, also when nothing is on screen any
    /// more. In the first version only the first turn did, because the later ones found nothing
    /// visible: the signs came back 350 ms after the FIRST turn, in the middle of the scroll, at
    /// the places of that instant, and went again with the next turn.
    func testEveryTurnOfTheWheelPushesTheNextLookBack() {
        var board = shown()
        XCTAssertEqual(board.scrolled(at: 101), [.checkAgain])
        XCTAssertFalse(board.signsOnScreen)
        XCTAssertTrue(board.hasSuggestion)
        XCTAssertEqual(board.scrolled(at: 101.1), [.checkAgain])
        XCTAssertEqual(board.scrolled(at: 101.2), [.checkAgain])
        XCTAssertEqual(board.scrolled(at: 103.0), [.checkAgain])
    }

    /// Stands on: a turn of the wheel with no suggestion asking for nothing.
    func testScrollingWithoutASuggestionAsksForNothing() {
        var board = SignBoard()
        XCTAssertEqual(board.scrolled(at: 100), [])
        board.messageShown(at: CGRect(x: 1200, y: 800, width: 210, height: 32), field: field)
        XCTAssertEqual(board.scrolled(at: 100.1), [])
        XCTAssertNotNil(board.message)
    }

    /// Stands on: `restAfterScroll`. A check that was under way when the scrolling began read
    /// the field where it was before. Its answer is not shown while the text still moves.
    func testASuggestionThatArrivesWhileTheTextStillMovesIsNotShown() {
        var board = SignBoard()
        XCTAssertEqual(board.scrolled(at: 100), [])
        XCTAssertEqual(board.suggestionArrives(at: 100.2, buttonHeld: false), .later(checkAgain: true))
        XCTAssertTrue(board.hasSuggestion)
        XCTAssertFalse(board.signsOnScreen)
        XCTAssertTrue(board.isSetAside)
        // The scrolling goes on: the look is pushed back again.
        XCTAssertEqual(board.scrolled(at: 100.3), [.checkAgain])
        XCTAssertEqual(board.suggestionArrives(at: 100.5, buttonHeld: false), .later(checkAgain: true))
        // At rest.
        XCTAssertEqual(board.suggestionArrives(at: 100.7, buttonHeld: false), .show)
    }

    /// Stands on: `key(.scrollsText)`. Page Up, Page Down, Home and End move the text without a
    /// turn of the wheel.
    func testAKeyThatScrollsTheTextDoesWhatTheWheelDoes() {
        var board = shown()
        board.cardOpened(at: card)
        XCTAssertEqual(board.key(.scrollsText, at: 101), [.checkAgain])
        XCTAssertFalse(board.signsOnScreen)
        XCTAssertTrue(board.hasSuggestion)
    }

    // MARK: - A mouse button is held

    /// Stands on: `buttonHeld`. While the scroll bar or the window is dragged, or text is being
    /// selected, nothing is put on screen; the field is looked at again when the button is let
    /// go.
    func testNothingIsShownWhileAMouseButtonIsHeld() {
        var board = SignBoard()
        XCTAssertEqual(board.suggestionArrives(at: 100, buttonHeld: true), .later(checkAgain: false))
        XCTAssertFalse(board.signsOnScreen)
        XCTAssertTrue(board.hasSuggestion)
        XCTAssertEqual(board.buttonReleased(), [.checkAgain])
        XCTAssertEqual(board.buttonReleased(), [], "once")
        XCTAssertEqual(board.suggestionArrives(at: 100.6, buttonHeld: false), .show)
    }

    /// Stands on: a released button meaning nothing when no suggestion waited for it.
    func testAReleasedButtonAsksForNothingByItself() {
        var board = shown()
        XCTAssertEqual(board.buttonReleased(), [])
        var empty = SignBoard()
        XCTAssertEqual(empty.buttonReleased(), [])
    }

    /// Stands on: no card under a drag. Selecting text across a flagged word is not pointing
    /// at it.
    func testNoCardOpensWhileAButtonIsHeld() {
        var board = shown()
        XCTAssertEqual(board.pointerMoved(to: onTheWord, over: word, buttonHeld: true, at: 101), .idle)
        XCTAssertEqual(board.waitEnded(over: word, buttonHeld: true, at: 102), .idle)
    }

    // MARK: - The field changed while the check ran

    /// Stands on: `fieldChanged` of an arrival. The check read the field before it grew by a
    /// line (or before dictation went on): the rectangles of its words are those of before. Its
    /// answer is not shown; the field is checked again, and shown once it has come to rest.
    func testAnAnswerForAFieldThatHasChangedSinceIsNotShown() {
        var board = SignBoard()
        XCTAssertEqual(board.suggestionArrives(at: 100, buttonHeld: false, fieldChanged: true), .later(checkAgain: true))
        XCTAssertTrue(board.hasSuggestion)
        XCTAssertFalse(board.signsOnScreen)
        XCTAssertTrue(board.takesOptionTab(at: 100.2), "the next answer is awaited")
        XCTAssertEqual(board.suggestionArrives(at: 100.6, buttonHeld: false, fieldChanged: true), .later(checkAgain: true))
        XCTAssertEqual(board.suggestionArrives(at: 101.2, buttonHeld: false, fieldChanged: false), .show)
    }

    /// Stands on: `mostLooksAtAChangingField`. A field that never comes to rest is not checked
    /// for ever: after eight answers in a row the looking stops until the next key or click.
    func testAFieldThatNeverRestsIsNotCheckedForEver() {
        var board = SignBoard()
        for round in 0..<8 {
            XCTAssertEqual(
                board.suggestionArrives(at: 100 + Double(round) * 0.6, buttonHeld: false, fieldChanged: true),
                .later(checkAgain: true), "round \(round)"
            )
        }
        XCTAssertEqual(board.suggestionArrives(at: 105, buttonHeld: false, fieldChanged: true), .later(checkAgain: false))
        // A key starts the count anew.
        _ = board.key(.changesText, at: 106)
        XCTAssertEqual(board.suggestionArrives(at: 106.5, buttonHeld: false, fieldChanged: true), .later(checkAgain: true))
        // And so does an answer for a field at rest.
        for round in 0..<7 {
            XCTAssertEqual(
                board.suggestionArrives(at: 107 + Double(round) * 0.6, buttonHeld: false, fieldChanged: true),
                .later(checkAgain: true)
            )
        }
        XCTAssertEqual(board.suggestionArrives(at: 112, buttonHeld: false, fieldChanged: false), .show)
        for round in 0..<8 {
            XCTAssertEqual(
                board.suggestionArrives(at: 113 + Double(round) * 0.6, buttonHeld: false, fieldChanged: true),
                .later(checkAgain: true), "after a rest, round \(round)"
            )
        }
    }

    /// Stands on: Option-Tab not waiting for a field to rest. Applying needs no places on
    /// screen, and the text is compared again before anything is replaced.
    func testOptionTabIsAppliedAlsoWhenTheFieldMoved() {
        var board = shown(at: 100)
        _ = board.key(.changesText, at: 101)
        XCTAssertEqual(board.applyAsked(at: 101.2), .applyWhenBack)
        XCTAssertEqual(board.suggestionArrives(at: 101.8, buttonHeld: false, fieldChanged: true), .apply)
    }

    // MARK: - The window, the Space, the field

    /// Stands on: `surroundingsChanged`. The window was dragged or resized, another Space or
    /// full-screen window came to the front, a display was unplugged: the signs and a message
    /// would stay behind over whatever lies there now. Every notice pushes the next look back.
    func testWhenTheWindowOrTheSpaceChangesEverythingGoesAndTheFieldIsLookedAtAgain() {
        var board = shown()
        board.cardOpened(at: card)
        board.messageShown(at: CGRect(x: 1200, y: 800, width: 210, height: 32), field: field)
        XCTAssertEqual(board.surroundingsChanged(at: 101), [.checkAgain])
        XCTAssertFalse(board.signsOnScreen)
        XCTAssertNil(board.card)
        XCTAssertNil(board.message)
        XCTAssertTrue(board.hasSuggestion)
        XCTAssertEqual(board.surroundingsChanged(at: 101.1), [.checkAgain])
    }

    /// Stands on: a message going on a change of Space also when there is no suggestion.
    func testAMessageAloneGoesWhenTheSpaceChanges() {
        var board = SignBoard()
        board.messageShown(at: CGRect(x: 1200, y: 800, width: 210, height: 32), field: field)
        XCTAssertEqual(board.surroundingsChanged(at: 100), [])
        XCTAssertNil(board.message)
    }

    /// Stands on: `fieldChanged`. A chat box grows by a line of 20 points without a key press
    /// (dictation, text another app puts in): the badge 6 points above it would be 14 points
    /// deep in the box, a message 8 points above it 12 points.
    func testWhenTheFieldGrowsWithoutAKeyTheSignsGoAndAMessageMoves() {
        var board = shown()
        board.messageShown(at: CGRect(x: 600, y: 248, width: 210, height: 32), field: field)
        XCTAssertTrue(board.watchesField)
        XCTAssertEqual(board.fieldChanged(at: 101), [.placeMessageAgain, .checkAgain])
        XCTAssertFalse(board.signsOnScreen)
        XCTAssertTrue(board.hasSuggestion)
        XCTAssertNotNil(board.message, "placed again by the caller, not taken away")
    }

    /// Stands on: `watchesField`. The field is kept an eye on only while something stands on it
    /// or close to it.
    func testTheFieldIsWatchedOnlyWhileSomethingStandsOnItOrCloseToIt() {
        var board = SignBoard()
        XCTAssertFalse(board.watchesField)
        board.messageShown(at: CGRect(x: 1200, y: 800, width: 210, height: 32), field: field)
        XCTAssertFalse(board.watchesField, "a message far from the field")
        XCTAssertEqual(board.fieldChanged(at: 100), [])
        board.messageShown(at: CGRect(x: 600, y: 248, width: 210, height: 32), field: field)
        XCTAssertTrue(board.watchesField)
        XCTAssertEqual(board.fieldChanged(at: 100.5), [.placeMessageAgain])
        board.messageGone()
        XCTAssertFalse(board.watchesField)

        var withSigns = shown()
        XCTAssertTrue(withSigns.watchesField)
        _ = withSigns.key(.changesText, at: 101)
        XCTAssertFalse(withSigns.watchesField, "set aside: the keys tell of every change")
    }

    /// Stands on: `everythingGoes` taking the message too. It used to stay for its one to eight
    /// seconds after a click into another field, Tab, or a switch to another app, and could
    /// then lie on the field typed in next.
    func testWhenEverythingGoesAMessageGoesToo() {
        var board = shown()
        board.messageShown(at: CGRect(x: 600, y: 248, width: 210, height: 32), field: field)
        XCTAssertEqual(board.everythingGoes(), [.forgetSuggestion])
        XCTAssertNil(board.message)
        XCTAssertFalse(board.hasSuggestion)
        XCTAssertFalse(board.signsOnScreen)

        var onlyAMessage = SignBoard()
        onlyAMessage.messageShown(at: CGRect(x: 600, y: 248, width: 210, height: 32), field: field)
        XCTAssertEqual(onlyAMessage.everythingGoes(), [])
        XCTAssertNil(onlyAMessage.message)
    }

    // MARK: - Option-Tab

    /// Stands on: `applyAsked` with a sign on screen. Underlines alone are a sign.
    func testOptionTabAppliesWhatIsOnScreen() {
        var board = shown()
        XCTAssertTrue(board.takesOptionTab(at: 100.5))
        XCTAssertEqual(board.applyAsked(at: 100.5), .applyNow)

        var underlinesOnly = SignBoard()
        _ = underlinesOnly.suggestionArrives(at: 100, buttonHeld: false)
        _ = underlinesOnly.signsPlaced(underlines: true, badge: nil, pointer: .zero)
        XCTAssertTrue(underlinesOnly.takesOptionTab(at: 100.5))
        XCTAssertEqual(underlinesOnly.applyAsked(at: 100.5), .applyNow)
    }

    /// Stands on: Option-Tab without a suggestion belonging to the app in front.
    func testOptionTabWithoutASuggestionIsNotTaken() {
        var board = SignBoard()
        XCTAssertFalse(board.takesOptionTab(at: 100))
        XCTAssertEqual(board.applyAsked(at: 100), .notMine)
    }

    /// The reviewer's case: he sees the underline, types on for more than 1.5 s, finishes the
    /// sentence and presses Option-Tab before the signs are back. In the first version the key
    /// reached the app as a typed tab. Now it is taken, and the suggestion that the check brings
    /// back for the finished sentence is applied.
    func testOptionTabAfterTypingOnIsTakenAndAppliesWhatTheCheckBringsBack() {
        var board = shown(at: 100)
        for step in 0...10 {
            XCTAssertEqual(board.key(.changesText, at: 100.5 + Double(step) * 0.25), [])
        }
        // The last key was at 103.0.
        XCTAssertTrue(board.takesOptionTab(at: 103.4))
        XCTAssertEqual(board.key(.leavesText, at: 103.4), [])
        XCTAssertEqual(board.applyAsked(at: 103.4), .applyWhenBack, "nothing that is out of sight is applied")
        XCTAssertFalse(board.signsOnScreen)

        XCTAssertEqual(board.suggestionArrives(at: 104.1, buttonHeld: false), .apply)
        XCTAssertTrue(board.takesOptionTab(at: 104.1))
        XCTAssertEqual(board.applyAsked(at: 104.1), .applyNow)
        XCTAssertEqual(board.everythingGoes(), [.forgetSuggestion])
        XCTAssertFalse(board.takesOptionTab(at: 104.2))
    }

    /// Stands on: a suggestion that comes back without Option-Tab having been pressed being
    /// shown, not applied.
    func testWithoutOptionTabTheSuggestionThatComesBackIsOnlyShown() {
        var board = shown(at: 100)
        _ = board.key(.changesText, at: 101)
        XCTAssertEqual(board.suggestionArrives(at: 101.9, buttonHeld: false), .show)
    }

    /// Stands on: a further key taking Option-Tab back. What it was pressed for is no longer
    /// the text.
    func testTypingOnAfterOptionTabAppliesNothing() {
        var board = shown(at: 100)
        _ = board.key(.changesText, at: 101)
        XCTAssertEqual(board.applyAsked(at: 101.3), .applyWhenBack)
        _ = board.key(.changesText, at: 101.6)
        XCTAssertEqual(board.suggestionArrives(at: 102.4, buttonHeld: false), .show)
    }

    /// Stands on: the check finding nothing. Option-Tab was taken, and nothing is applied.
    func testWhenTheCheckFindsNothingOptionTabAppliesNothing() {
        var board = shown(at: 100)
        _ = board.key(.changesText, at: 101)
        XCTAssertEqual(board.applyAsked(at: 101.3), .applyWhenBack)
        XCTAssertEqual(board.everythingGoes(), [.forgetSuggestion])
        XCTAssertFalse(board.takesOptionTab(at: 101.5))
        XCTAssertEqual(board.applyAsked(at: 101.5), .notMine)
        // A suggestion for something else, later: shown, not applied.
        XCTAssertEqual(board.suggestionArrives(at: 102, buttonHeld: false), .show)
    }

    /// Stands on: the patience (`TypingGap.limit`). Long after the last key no check is under
    /// way any more: the key belongs to the app, and an answer that comes late is shown, not
    /// applied.
    func testLongAfterTheLastKeyOptionTabBelongsToTheAppAgain() {
        var board = shown(at: 100)
        _ = board.key(.changesText, at: 101)
        XCTAssertTrue(board.takesOptionTab(at: 104.9))
        XCTAssertFalse(board.takesOptionTab(at: 105.1))
        XCTAssertEqual(board.applyAsked(at: 105.1), .notMine)

        var late = shown(at: 200)
        _ = late.key(.changesText, at: 201)
        XCTAssertEqual(late.applyAsked(at: 201.2), .applyWhenBack)
        XCTAssertEqual(late.suggestionArrives(at: 205.5, buttonHeld: false), .show)
    }

    /// Stands on: scrolling also setting the signs aside, with Option-Tab held for their return.
    func testOptionTabWhileTheSignsAreAwayForScrollingWaitsForThem() {
        var board = shown(at: 100)
        XCTAssertEqual(board.scrolled(at: 101), [.checkAgain])
        XCTAssertTrue(board.takesOptionTab(at: 101.2))
        XCTAssertEqual(board.applyAsked(at: 101.2), .applyWhenBack)
    }

    /// Stands on: a suggestion that was set aside long ago and never came back being dropped at
    /// the next turn of the wheel, instead of asking for looks for ever.
    func testASuggestionThatNeverCameBackIsDropped() {
        var board = shown(at: 100)
        _ = board.key(.changesText, at: 101)
        board.messageShown(at: CGRect(x: 1200, y: 800, width: 210, height: 32), field: field)
        XCTAssertEqual(board.scrolled(at: 120), [.forgetSuggestion])
        XCTAssertFalse(board.hasSuggestion)
        XCTAssertNotNil(board.message, "the message is not what was dropped")
    }

    // MARK: - The badge moves, the card, clicks

    /// Stands on: `badgeMoved`. A second look took the badge away: with underlines the
    /// suggestion stays, without them nothing is left of it.
    func testABadgeTakenAwayLeavesTheUnderlinesOrNothing() {
        var board = shown()
        let other = badge.offsetBy(dx: -60, dy: 0)
        XCTAssertEqual(board.badgeMoved(to: other), [])
        XCTAssertEqual(board.badge, other)
        XCTAssertEqual(board.badgeMoved(to: nil), [])
        XCTAssertTrue(board.hasSuggestion)
        XCTAssertTrue(board.signsOnScreen)

        var noUnderlines = shown(underlines: false)
        XCTAssertEqual(noUnderlines.badgeMoved(to: nil), [.forgetSuggestion])
        XCTAssertFalse(noUnderlines.hasSuggestion)
    }

    /// Stands on: a second look that ends after the signs stepped aside putting nothing back.
    func testASecondLookThatEndsAfterAKeyPutsNoBadgeBack() {
        var board = shown()
        _ = board.key(.changesText, at: 101)
        XCTAssertEqual(board.badgeMoved(to: badge), [])
        XCTAssertNil(board.badge)
    }

    /// Stands on: `ownsClick` going by what is seen. The panel around the badge has 6 points of
    /// transparent room for its shadow; a click there is a click into the app, which takes the
    /// signs away and has the field looked at again.
    func testAClickBelongsToWriteRightOnlyOnTheBadgeOrTheCardThemselves() {
        var board = shown()
        XCTAssertTrue(board.ownsClick(at: CGPoint(x: badge.midX, y: badge.midY)))
        XCTAssertFalse(board.ownsClick(at: CGPoint(x: badge.minX - 3, y: badge.midY)), "the room for the shadow")
        XCTAssertFalse(board.ownsClick(at: CGPoint(x: card.midX, y: card.midY)), "no card is open")
        board.cardOpened(at: card)
        XCTAssertTrue(board.ownsClick(at: CGPoint(x: card.midX, y: card.midY)))
        XCTAssertFalse(board.ownsClick(at: CGPoint(x: card.minX - 4, y: card.midY)))
        _ = board.key(.changesText, at: 101)
        XCTAssertFalse(board.ownsClick(at: CGPoint(x: badge.midX, y: badge.midY)), "nothing is there any more")
    }

    /// Stands on: `others`. The app in front knows nothing of WriteRight's own pieces, so no
    /// look at its window finds them: the card and a message are told where the badge is, the
    /// badge and the card where a message is.
    func testEachPieceIsToldWhereTheOthersAre() {
        var board = shown()
        let message = CGRect(x: 600, y: 248, width: 210, height: 32)
        board.messageShown(at: message, field: field)
        XCTAssertEqual(board.others(than: .card), [badge, message])
        XCTAssertEqual(board.others(than: .message), [badge])
        XCTAssertEqual(board.others(than: .badge), [message])
        XCTAssertEqual(SignBoard().others(than: .card), [])
    }

    /// Stands on: `cardClosed`. After the card was closed the pointer has to move again.
    func testAfterTheCardClosedThePointerHasToMoveAgain() {
        var board = shown()
        _ = board.pointerMoved(to: onTheWord, over: word, buttonHeld: false, at: 101)
        board.cardOpened(at: card)
        XCTAssertTrue(board.signsOnScreen)
        board.cardClosed(pointer: onTheWord)
        XCTAssertNil(board.card)
        XCTAssertEqual(board.pointerMoved(to: onTheWord, over: word, buttonHeld: false, at: 105), .idle)
    }

    /// Stands on: `suggestionInOwnWindow`. In the Playground nothing floats but the card.
    func testASuggestionInThePlaygroundShowsOnlyItsCard() {
        var board = shown()
        board.suggestionInOwnWindow()
        XCTAssertTrue(board.hasSuggestion)
        XCTAssertFalse(board.signsOnScreen)
        XCTAssertFalse(board.watchesField)
        board.cardOpened(at: card)
        XCTAssertTrue(board.signsOnScreen)
        XCTAssertEqual(board.others(than: .card), [])
    }
}

/// Noticing that the field is no longer what it was when the signs were placed.
final class FieldWatchTests: XCTestCase {
    private let box = CGRect(x: 300, y: 200, width: 600, height: 40)

    /// Stands on: `hasChanged`. A chat box that grows by a line, moves with its page, or gets
    /// text without a key press.
    func testAFieldThatGrewMovedOrGotMoreTextHasChanged() {
        let watch = FieldWatch(frame: box, characters: 42)
        XCTAssertFalse(watch.hasChanged(frame: box, characters: 42))
        XCTAssertTrue(watch.hasChanged(frame: CGRect(x: 300, y: 200, width: 600, height: 60), characters: 42), "a line more")
        XCTAssertTrue(watch.hasChanged(frame: box.offsetBy(dx: 0, dy: 35), characters: 42), "scrolled with its page")
        XCTAssertTrue(watch.hasChanged(frame: box, characters: 58), "dictation")
        XCTAssertTrue(watch.hasChanged(frame: box, characters: 0), "sent")
    }

    /// Stands on: `moved`. The part of the field on screen before the check and after it. A
    /// field scrolled out of sight has an empty rectangle both times: no change, or it would be
    /// checked again for ever.
    func testWhetherTheVisiblePartOfAFieldMoved() {
        XCTAssertFalse(FieldWatch.moved(from: box, to: box))
        XCTAssertFalse(FieldWatch.moved(from: box, to: box.offsetBy(dx: 0.3, dy: 0)))
        XCTAssertTrue(FieldWatch.moved(from: box, to: CGRect(x: 300, y: 200, width: 600, height: 60)))
        XCTAssertFalse(FieldWatch.moved(from: nil, to: nil))
        XCTAssertFalse(FieldWatch.moved(from: .null, to: .null))
        XCTAssertFalse(FieldWatch.moved(from: nil, to: .null))
        XCTAssertTrue(FieldWatch.moved(from: box, to: .null), "scrolled out of sight")
        XCTAssertTrue(FieldWatch.moved(from: nil, to: box))
    }

    /// Stands on: the tolerance. Frames from other apps come in fractions.
    func testLessThanAPointIsNoChange() {
        let watch = FieldWatch(frame: box, characters: nil)
        XCTAssertFalse(watch.hasChanged(frame: box.offsetBy(dx: 0.4, dy: -0.5), characters: nil))
        XCTAssertFalse(watch.hasChanged(frame: CGRect(x: 300, y: 200, width: 600.6, height: 40.3), characters: 7))
        XCTAssertTrue(watch.hasChanged(frame: box.offsetBy(dx: 0, dy: 1.5), characters: nil))
    }

    /// Stands on: a reading that failed saying nothing. Otherwise an app that stops answering
    /// would make the signs flicker.
    func testAReadingThatFailedIsNoChange() {
        let watch = FieldWatch(frame: box, characters: 42)
        XCTAssertFalse(watch.hasChanged(frame: nil, characters: nil))
        XCTAssertFalse(watch.hasChanged(frame: nil, characters: 42))
        XCTAssertFalse(watch.hasChanged(frame: .null, characters: 42))
        XCTAssertTrue(watch.hasChanged(frame: nil, characters: 43))

        let nothingKnown = FieldWatch(frame: nil, characters: nil)
        XCTAssertFalse(nothingKnown.hasChanged(frame: box, characters: 42))
    }
}
