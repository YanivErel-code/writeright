import Foundation

/// What WriteRight has on screen over another app, and what each thing that happens does to it.
///
/// The panels of the app show what this says and nothing else: they are put on screen and taken
/// off it from the state kept here. That keeps the decisions where they can be tested without a
/// screen: which key takes the signs away, what scrolling does, when a suggestion may be shown,
/// when Option-Tab applies, what a click belongs to.
///
/// Frames are those of the pieces as they are seen, without the transparent margin for their
/// shadow. Time comes in from the caller.
public struct SignBoard: Equatable, Sendable {
    public enum Piece: Equatable, Sendable {
        case badge, card, message
    }

    /// Something the caller has to do besides showing what the board says.
    public enum Action: Equatable, Sendable {
        /// Have the field looked at again once things have come to rest. The caller waits a
        /// moment first, and every further request pushes that look back.
        case checkAgain
        /// The suggestion is gone: stop watching its window and its field.
        case forgetSuggestion
        /// Work out the place of the message again: the field it stands beside has changed.
        case placeMessageAgain
    }

    // MARK: - What is on screen

    /// There is a suggestion: its signs are on screen, or set aside for the moment.
    public private(set) var hasSuggestion = false
    public private(set) var underlinesShown = false
    /// The badge. Nil when there is none.
    public private(set) var badge: CGRect?
    public private(set) var card: CGRect?
    public private(set) var message: CGRect?
    /// How far the message stands from the field: 0 inside it, nil when the field is not known.
    private var messageGap: CGFloat?
    /// The message stays while the person types on (see `messageShown`).
    public private(set) var messageOutlastsTyping = false
    /// The signs were taken off the screen, and the next look at the field is awaited.
    public private(set) var isSetAside = false

    private var gap = TypingGap()
    private var applyWhenBack = false
    private var appliesOnArrival = false
    private var waitsForRelease = false
    private var restlessUntil: TimeInterval = -.infinity
    private var changedInARow = 0
    private var hover = HoverIntent()

    /// For how long after a turn of the wheel the text counts as still moving.
    public static let restAfterScroll: TimeInterval = 0.3
    /// A chat box grows by about 20 points for each line.
    public static let reachOfAGrowingField: CGFloat = 44
    /// How many answers in a row are put off because the field changed in the meantime.
    public static let mostLooksAtAChangingField = 8

    public init() {}

    /// True while a suggestion is shown: by underlines, the badge or its card.
    public var signsOnScreen: Bool {
        underlinesShown || badge != nil || card != nil
    }

    /// The message stands so close to the field that a field growing by a line or two reaches it.
    public var messageIsNearField: Bool {
        messageGap.map { $0 < Self.reachOfAGrowingField } ?? false
    }

    /// The message is placed again when the field moves or grows. One further off needs that too
    /// when it outlasts typing: Return pressed a few times, or a turn of the wheel, brings the
    /// field to it, and neither takes it off the screen.
    private var messageMakesWay: Bool {
        message != nil && (messageIsNearField || messageOutlastsTyping)
    }

    /// True while the field has to be kept an eye on: something of WriteRight stands on it or
    /// so that the field can reach it, and would be in the way then.
    public var watchesField: Bool {
        signsOnScreen || messageMakesWay
    }

    /// Whether the number of characters in the field counts as well, and not only where the field
    /// is and how large. It does for signs, which lie on the words, and for a message inside the
    /// field. Any other message has to keep off the field, not off its text; if every letter
    /// counted, it would be placed again all the time while somebody types.
    public var watchesCharacters: Bool {
        signsOnScreen || (message != nil && messageGap == 0)
    }

    /// The other pieces on screen, which a piece that is being placed keeps off. The app in
    /// front knows nothing of them, so no look at its window finds them.
    public func others(than piece: Piece) -> [CGRect] {
        var frames: [CGRect] = []
        if piece != .badge, let badge { frames.append(badge) }
        if piece != .message, let message { frames.append(message) }
        return frames
    }

    /// True for a click on the badge or the card themselves: it is WriteRight's own, and the
    /// signs stay. A click on the transparent margin around them is a click into the app.
    public func ownsClick(at point: CGPoint) -> Bool {
        card?.contains(point) == true || badge?.contains(point) == true
    }

    // MARK: - A check has answered

    public enum Arrival: Equatable, Sendable {
        /// Place its signs, then call `signsPlaced`.
        case show
        /// Option-Tab was pressed while the earlier suggestion was away for typing: this is the
        /// one it was pressed for. Apply it.
        case apply
        /// Not now: the text is being scrolled, a mouse button is held (a selection, a drag of
        /// the scroll bar or of the window), or the field is not what it was when the check
        /// read it. The suggestion is kept, off the screen.
        /// `checkAgain`: ask for a new look at the field at once; false when the look is asked
        /// for once the button is released, and for a field that does not come to rest.
        case later(checkAgain: Bool)
    }

    /// - Parameter fieldChanged: the field has moved, changed its size or got other text since
    ///   it was last looked at: the check read it as it was before, and the places of its words
    ///   are those of before. Its answer is shown once the field is the same at two looks in a
    ///   row.
    public mutating func suggestionArrives(at now: TimeInterval, buttonHeld: Bool, fieldChanged: Bool = false) -> Arrival {
        let applyIt = applyWhenBack && gap.isOpen(at: now)
        applyWhenBack = false
        appliesOnArrival = false
        waitsForRelease = false
        clearSigns()
        hasSuggestion = true
        if applyIt {
            isSetAside = false
            changedInARow = 0
            gap.close()
            appliesOnArrival = true
            return .apply
        }
        if buttonHeld || fieldChanged || now < restlessUntil {
            isSetAside = true
            gap.signsSteppedAside(at: now)
            waitsForRelease = buttonHeld
            changedInARow = fieldChanged ? changedInARow + 1 : 0
            // A field that changes all the time is not looked at for ever.
            return .later(checkAgain: !buttonHeld && changedInARow <= Self.mostLooksAtAChangingField)
        }
        changedInARow = 0
        return .show
    }

    /// The signs of the suggestion that arrived have been worked out. The card is not among
    /// them: it opens only when somebody points at a flagged word or the badge.
    /// - Parameters:
    ///   - badge: nil when there is no place for it.
    ///   - pointer: where the pointer lies now. From there it has to move before a card opens.
    public mutating func signsPlaced(underlines: Bool, badge: CGRect?, pointer: CGPoint) -> [Action] {
        underlinesShown = underlines
        self.badge = badge
        card = nil
        isSetAside = false
        appliesOnArrival = false
        gap.close()
        guard underlines || badge != nil else {
            // No place for any sign. A suggestion nobody can see is not offered.
            hasSuggestion = false
            return [.forgetSuggestion]
        }
        hasSuggestion = true
        hover.pointerRests(at: pointer)
        return []
    }

    /// A second look moved the badge, or took it away (nil).
    public mutating func badgeMoved(to frame: CGRect?) -> [Action] {
        guard hasSuggestion, !isSetAside else { return [] }
        badge = frame
        if !signsOnScreen {
            hasSuggestion = false
            return [.forgetSuggestion]
        }
        return []
    }

    /// A suggestion of the Playground, WriteRight's own window. Nothing of it floats over
    /// another app; only its card is shown through this board.
    public mutating func suggestionInOwnWindow() {
        clearSigns()
        hasSuggestion = true
        isSetAside = false
        applyWhenBack = false
        appliesOnArrival = false
        waitsForRelease = false
        gap.close()
    }

    // MARK: - Keys

    /// A key was pressed in the app in front. The card stays shut for a moment after any key. A
    /// key that changes the text takes the underlines, the badge and the card off the screen, so
    /// that nothing lies over the text while it grows, wraps or shrinks, and a message that
    /// stands close to the field with them. A key that scrolls the text does what the wheel does.
    public mutating func key(_ effect: TypedKey.Effect, at now: TimeInterval) -> [Action] {
        hover.keyPressed(at: now)
        switch effect {
        case .leavesText:
            return []
        case .changesText:
            // Whatever Option-Tab was pressed for a moment ago is no longer the text.
            applyWhenBack = false
            changedInARow = 0
            setAside(at: now)
            if messageIsNearField, !messageOutlastsTyping {
                messageGone()
            }
            return []
        case .scrollsText:
            return stir(at: now)
        }
    }

    /// Takes the underlines, the badge and the card off the screen and keeps the suggestion.
    public mutating func signsStepAside(at now: TimeInterval) {
        setAside(at: now)
    }

    // MARK: - The text or its window moves

    /// The wheel was turned. Everything that lies on the text is at the wrong place now, and
    /// the field itself may have moved with its page. Every turn pushes the next look at the
    /// field back, so that it happens once the text has come to rest; a suggestion that arrives
    /// while it still moves is not shown.
    public mutating func scrolled(at now: TimeInterval) -> [Action] {
        restlessUntil = now + Self.restAfterScroll
        return stir(at: now)
    }

    /// The window was moved or resized, another Space came to the front, or the displays
    /// changed. A message goes too: its place was beside a field that is elsewhere now.
    public mutating func surroundingsChanged(at now: TimeInterval) -> [Action] {
        messageGone()
        return stir(at: now)
    }

    /// The field is no longer where it was, or holds another amount of text, without a key
    /// having been pressed: dictation, a paste by another app, a correction that added a line.
    public mutating func fieldChanged(at now: TimeInterval) -> [Action] {
        var actions: [Action] = []
        if messageMakesWay {
            actions.append(.placeMessageAgain)
        }
        if hasSuggestion, signsOnScreen {
            setAside(at: now)
            actions.append(.checkAgain)
        }
        return actions
    }

    /// The mouse button that held a suggestion back was released.
    public mutating func buttonReleased() -> [Action] {
        guard waitsForRelease else { return [] }
        waitsForRelease = false
        return hasSuggestion ? [.checkAgain] : []
    }

    /// Return was pressed. Everything goes, as for Tab or a click, but a message that outlasts
    /// typing stays: somebody who finishes a line has not looked at it yet.
    public mutating func lineEnded() -> [Action] {
        messageOutlastsTyping ? suggestionGoes() : everythingGoes()
    }

    /// The suggestion and its signs go and a message stays: the check that follows a typing pause
    /// found nothing to correct. That says nothing about the message, which may have come up a
    /// moment before.
    public mutating func suggestionGoes() -> [Action] {
        let kept = (message, messageGap, messageOutlastsTyping)
        let actions = everythingGoes()
        (message, messageGap, messageOutlastsTyping) = kept
        return actions
    }

    /// Everything goes, a message included: another app came to the front, a click into the
    /// app, a shortcut, Return or Tab, or the suggestion was applied or dismissed.
    public mutating func everythingGoes() -> [Action] {
        let hadSuggestion = hasSuggestion
        clearSigns()
        messageGone()
        hasSuggestion = false
        isSetAside = false
        applyWhenBack = false
        appliesOnArrival = false
        waitsForRelease = false
        changedInARow = 0
        gap.close()
        return hadSuggestion ? [.forgetSuggestion] : []
    }

    // MARK: - Option-Tab

    public enum ApplyAnswer: Equatable, Sendable {
        /// The suggestion is on screen: apply it.
        case applyNow
        /// Its signs are away because of typing or scrolling: the key is taken, and what the
        /// next check brings back is applied. Nothing that is out of sight is applied.
        case applyWhenBack
        /// There is nothing to apply. The key belongs to the app in front.
        case notMine
    }

    /// True while Option-Tab is WriteRight's key and must not reach the app in front: a
    /// suggestion is on screen, or it is away and the next check's answer is still awaited.
    public func takesOptionTab(at now: TimeInterval) -> Bool {
        guard hasSuggestion else { return false }
        return signsOnScreen || appliesOnArrival || (isSetAside && gap.isOpen(at: now))
    }

    /// Option-Tab was pressed, or the card's Apply.
    public mutating func applyAsked(at now: TimeInterval) -> ApplyAnswer {
        guard hasSuggestion else { return .notMine }
        if signsOnScreen || appliesOnArrival { return .applyNow }
        if isSetAside, gap.isOpen(at: now) {
            applyWhenBack = true
            return .applyWhenBack
        }
        return .notMine
    }

    // MARK: - The card and the pointer

    public mutating func cardOpened(at frame: CGRect) {
        card = frame
    }

    /// The card was closed with a key, by the app, or because the pointer left it. From where
    /// the pointer lies now it has to move again before the card comes back.
    public mutating func cardClosed(pointer: CGPoint) {
        guard card != nil else { return }
        card = nil
        hover.pointerRests(at: pointer)
    }

    public mutating func pointerRests(at point: CGPoint) {
        hover.pointerRests(at: point)
    }

    /// The pointer moved while no card is open. `target` is the flagged word or the badge under
    /// it. With a button held down, text is being selected or something is dragged: that is not
    /// pointing at a word, and no card opens under it.
    public mutating func pointerMoved(
        to point: CGPoint,
        over target: CGRect?,
        buttonHeld: Bool,
        at now: TimeInterval
    ) -> HoverIntent.Decision {
        hover.pointerMoved(to: point, over: buttonHeld ? nil : target, at: now)
    }

    /// The time given with `.wait` has come.
    public mutating func waitEnded(over target: CGRect?, buttonHeld: Bool, at now: TimeInterval) -> HoverIntent.Decision {
        hover.waitEnded(over: buttonHeld ? nil : target, at: now)
    }

    // MARK: - Messages

    /// A message is on screen. `field` is what it stands beside (see `OverlayPlacement.textArea`).
    /// - Parameter outlastsTyping: for a message that comes up in the middle of typing ("Will not
    ///   change … again"). The next key follows within a moment, and a message that went with it
    ///   would be read by nobody. For that it is placed further off the field
    ///   (`OverlayPlacement.toastWhileTyping`), so that a field growing by a line or two does not
    ///   reach it. The field is watched all the same, and the message moves out of its way.
    public mutating func messageShown(at frame: CGRect, field: CGRect?, outlastsTyping: Bool = false) {
        message = frame
        messageOutlastsTyping = outlastsTyping
        messageGap = field.map { OverlayPlacement.distance(frame, $0) }
    }

    public mutating func messageGone() {
        message = nil
        messageGap = nil
        messageOutlastsTyping = false
    }

    // MARK: - Inside

    private mutating func clearSigns() {
        underlinesShown = false
        badge = nil
        card = nil
    }

    private mutating func setAside(at now: TimeInterval) {
        guard hasSuggestion else { return }
        if signsOnScreen || isSetAside {
            isSetAside = true
            // Measured from the last key: every further one starts the wait anew.
            gap.signsSteppedAside(at: now)
        }
        clearSigns()
    }

    /// The text moved under the signs, or the window did: they go, and the field is looked at
    /// again once things rest. A suggestion that was set aside long ago and never came back is
    /// dropped instead.
    private mutating func stir(at now: TimeInterval) -> [Action] {
        guard hasSuggestion else { return [] }
        if isSetAside, !gap.isOpen(at: now) {
            return suggestionGoes()
        }
        setAside(at: now)
        return [.checkAgain]
    }
}

/// Notices that the field somebody types in is no longer what it was when the signs were placed:
/// it has moved, changed its size, or holds another number of characters. Looked at a few times
/// a second while `SignBoard.watchesField` says so. Only the frame and the count are read, never
/// the text.
public struct FieldWatch: Equatable, Sendable {
    public let frame: CGRect?
    public let characters: Int?

    public init(frame: CGRect?, characters: Int?) {
        self.frame = OverlayScene.usable(frame, least: 1)
        self.characters = characters
    }

    /// A reading that failed says nothing, and changes nothing.
    public func hasChanged(frame now: CGRect?, characters count: Int?) -> Bool {
        if let frame, let now = OverlayScene.usable(now, least: 1), !Self.isSame(frame, now) {
            return true
        }
        if let characters, let count, characters != count {
            return true
        }
        return false
    }

    /// True when the part of a field that is on screen is no longer where or what it was. Not
    /// known both times is no change; known once and not the other time is one.
    public static func moved(from before: CGRect?, to now: CGRect?) -> Bool {
        switch (OverlayScene.usable(before, least: 1), OverlayScene.usable(now, least: 1)) {
        case (nil, nil):
            return false
        case let (before?, now?):
            return !isSame(before, now)
        default:
            return true
        }
    }

    /// Frames from other apps come in fractions and wobble by less than a point.
    public static func isSame(_ first: CGRect, _ second: CGRect) -> Bool {
        abs(first.minX - second.minX) < 1 && abs(first.minY - second.minY) < 1
            && abs(first.width - second.width) < 1 && abs(first.height - second.height) < 1
    }
}
