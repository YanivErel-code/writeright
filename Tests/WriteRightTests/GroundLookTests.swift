import XCTest
@testable import WriteRightCore

/// A made-up window that answers the questions of a look: what is at a point, what kind of thing
/// it is, where the characters of its text field are. No app is asked anything.
private final class MadeUpWindow: GroundQuestions {
    struct Thing {
        let id: Int
        let frame: CGRect
        let role: String?
    }

    /// The ground first, what lies on it after it. The last thing at a point is what is hit.
    var things: [Thing] = []
    /// The boxes of the characters in the field.
    var characters: [CGRect] = []
    /// What the field says when asked which character is at a point. Nil: the nearest one.
    var characterReply: GroundReply<NSRange>?
    /// What the field says when asked where a character is. Nil: its box.
    var boundsReply: GroundReply<CGRect>?
    var children: Int? = 0
    /// False: no answer to "what is at this point".
    var answers = true
    /// Like a browser: asked about a point, it answers at once with the thing it answered last,
    /// when the point lies within that. It works out the true answer afterwards, and gives it
    /// when the same point is asked again a moment later.
    var guessesFirst = false
    private var lastAnswer: Thing?
    private var workingOn: (point: CGPoint, since: TimeInterval)?

    var now: TimeInterval = 1000
    var secondsPerQuestion: TimeInterval = 0.001
    private(set) var questions = 0
    private(set) var longestWait: TimeInterval = 0

    private func spend(_ seconds: TimeInterval) {
        questions += 1
        longestWait = max(longestWait, seconds)
        now += min(seconds, secondsPerQuestion)
    }

    func element(at point: CGPoint, within seconds: TimeInterval) -> Int? {
        spend(seconds)
        guard answers, let truth = things.last(where: { $0.frame.contains(point) }) else { return nil }
        var answer = truth
        if guessesFirst {
            if let workingOn, workingOn.point == point, now - workingOn.since >= 0.010 {
                // Asked again after a moment: the true answer.
            } else {
                if let lastAnswer, lastAnswer.frame.contains(point) {
                    answer = lastAnswer
                }
                workingOn = (point, now)
            }
        }
        lastAnswer = answer
        return answer.id
    }

    func isSame(_ first: Int, _ second: Int) -> Bool { first == second }

    func role(of element: Int, within seconds: TimeInterval) -> String? {
        spend(seconds)
        return things.first { $0.id == element }?.role
    }

    func character(at point: CGPoint, in field: Int, within seconds: TimeInterval) -> GroundReply<NSRange> {
        spend(seconds)
        if let characterReply { return characterReply }
        guard !characters.isEmpty else { return .nothingThere }
        let nearest = characters.indices.min {
            OverlayPlacement.distance(characters[$0], CGRect(origin: point, size: .zero))
                < OverlayPlacement.distance(characters[$1], CGRect(origin: point, size: .zero))
        }
        return .answer(NSRange(location: nearest ?? 0, length: 1))
    }

    func bounds(of range: NSRange, in field: Int, within seconds: TimeInterval) -> GroundReply<CGRect> {
        spend(seconds)
        if let boundsReply { return boundsReply }
        guard characters.indices.contains(range.location) else { return .nothingThere }
        return .answer(characters[range.location])
    }

    func childCount(of field: Int, within seconds: TimeInterval) -> Int? {
        spend(seconds)
        return children
    }
}

/// The look at another app's window: what it calls free, and what it does when it is not told.
/// These are the rules the app runs with; in the app only the asking itself is different.
final class GroundLookTests: XCTestCase {
    private let window = CGRect(x: 100, y: 100, width: 900, height: 600)
    private let field = CGRect(x: 120, y: 120, width: 860, height: 400)
    private let fieldId = 2

    /// A window with a text field in its lower part and a bar above it.
    private func madeUp() -> MadeUpWindow {
        let made = MadeUpWindow()
        made.things = [
            .init(id: 1, frame: window, role: "AXWindow"),
            .init(id: fieldId, frame: field, role: "AXTextArea"),
        ]
        return made
    }

    private func look(_ made: MadeUpWindow, limit: TimeInterval = 0.040) -> GroundLook<MadeUpWindow> {
        GroundLook(asker: made, focused: fieldId, field: field, window: window, limit: limit, clock: { made.now })
    }

    /// In a terminal it is known what is written near the line. There the field is not asked where its letters are, which it
    /// answers for the empty end of a row as well, but something else on top of it still counts.
    /// Fails without: `written` in the look.
    func testWhereItIsKnownWhatIsWrittenTheFieldIsNotAskedForItsLetters() {
        let made = madeUp()
        let row = CGRect(x: field.minX, y: 300, width: field.width, height: 14)
        made.characters = [row] // what a terminal says of the sign that ends an empty row
        let written = WrittenGround(area: row.insetBy(dx: 0, dy: -28), ink: [CGRect(x: row.minX, y: row.minY, width: 200, height: 14)])
        func look() -> GroundLook<MadeUpWindow> {
            GroundLook(asker: made, focused: fieldId, field: nil, window: window, written: written, clock: { made.now })
        }
        let place = CGRect(x: row.minX + 300, y: row.midY - 13, width: 52, height: 26)
        XCTAssertEqual(look().occupancy(place), .free)
        XCTAssertEqual(look().occupancy(place.offsetBy(dx: -150, dy: 0)), .text, "on the words")
        XCTAssertEqual(look().occupancy(CGRect(x: row.minX + 300, y: 400, width: 52, height: 26)), .free, "elsewhere the field is asked")
        XCTAssertEqual(
            GroundLook(asker: made, focused: fieldId, field: nil, window: window, clock: { made.now }).occupancy(place), .text
        )
        made.things.append(.init(id: 9, frame: place.insetBy(dx: 10, dy: 0), role: "AXScrollBar"))
        XCTAssertEqual(look().occupancy(place), .content)
    }

    private let aboveTheField = CGRect(x: 900, y: 540, width: 52, height: 26)

    // MARK: - What is free

    /// Stands on: the roles. Ground is free, a button is not.
    func testWindowGroundIsFreeAndAButtonOnItIsNot() {
        let made = madeUp()
        XCTAssertEqual(look(made).occupancy(aboveTheField), .free)

        made.things.append(.init(id: 7, frame: aboveTheField.insetBy(dx: -4, dy: -4), role: "AXButton"))
        XCTAssertEqual(look(made).occupancy(aboveTheField), .content)
    }

    /// Stands on: the grid of points. The first version looked at the middle and at four points
    /// halfway to the corners. A label that reached 13 points in from the side of a badge place,
    /// or lay along the upper 6 points of a message place, was not seen: on a real chat window a
    /// message place called free had text at 5 of 64 points.
    func testSomethingThatReachesInFromTheSideIsSeen() {
        let badge = aboveTheField
        let message = CGRect(x: 700, y: 540, width: 210, height: 32)
        let reachingIn: [(CGRect, CGRect)] = [
            (badge, CGRect(x: badge.minX - 30, y: badge.minY, width: 43, height: 26)),           // from the left, 13 pt
            (badge, CGRect(x: badge.maxX - 13, y: badge.minY, width: 43, height: 26)),           // from the right
            (badge, CGRect(x: badge.minX, y: badge.maxY - 6, width: 52, height: 20)),            // from above, 6 pt
            (badge, CGRect(x: badge.maxX - 4, y: badge.minY - 20, width: 30, height: 24)),       // one corner
            (message, CGRect(x: message.minX - 40, y: message.minY, width: 90, height: 32)),     // 50 pt of a message
            (message, CGRect(x: message.minX + 60, y: message.maxY - 6, width: 60, height: 20)), // a label along its top
        ]
        for (place, label) in reachingIn {
            let made = madeUp()
            made.things.append(.init(id: 9, frame: label, role: "AXStaticText"))
            XCTAssertEqual(look(made).occupancy(place), .content, "\(label) under \(place)")
        }
    }

    /// Stands on: the field being free only where it holds no character. Most apps answer with
    /// the nearest character however far away it is.
    func testInsideTheFieldAPlaceIsFreeOnlyWhereNoCharacterIs() {
        let made = madeUp()
        made.characters = (0..<40).map { CGRect(x: 130 + CGFloat($0) * 8, y: 490, width: 8, height: 16) }
        let onTheLine = CGRect(x: 200, y: 484, width: 52, height: 26)
        let farBelow = CGRect(x: 200, y: 200, width: 52, height: 26)
        XCTAssertEqual(look(made).occupancy(onTheLine), .text)
        XCTAssertEqual(look(made).occupancy(farBelow), .free)
    }

    // MARK: - Not known is not free

    /// Stands on: only "there is nothing" counting as free. A terminal answers the question for
    /// the end of its prompt line with a plain failure (-25200); the first version took every
    /// failure but one for "no text here".
    func testAFailureToSayWhereACharacterIsDoesNotMakeThePlaceFree() {
        let place = CGRect(x: 200, y: 200, width: 52, height: 26)
        for code: Int32 in [-25200, -25204, -25202, -25211] {
            let made = madeUp()
            made.characters = [CGRect(x: 130, y: 490, width: 8, height: 16)]
            made.boundsReply = .failure(code: code)
            XCTAssertEqual(look(made).occupancy(place), .text, "error \(code)")
        }
        for code: Int32 in [-25212, -25201] {
            let made = madeUp()
            made.characters = [CGRect(x: 130, y: 490, width: 8, height: 16)]
            made.boundsReply = .failure(code: code)
            XCTAssertEqual(look(made).occupancy(place), .free, "error \(code) says there is no such character")
        }
    }

    /// Stands on: `GroundReply.failure`. The numbers are those of the system's Accessibility
    /// errors.
    func testWhichErrorsSayThereIsNothing() {
        func kind(_ code: Int32) -> String {
            switch GroundReply<CGRect>.failure(code: code) {
            case .answer: return "answer"
            case .nothingThere: return "nothing there"
            case .notSupported: return "not supported"
            case .noAnswer: return "no answer"
            }
        }
        XCTAssertEqual(kind(-25212), "nothing there")  // no value
        XCTAssertEqual(kind(-25201), "nothing there")  // illegal argument: a range past the end
        XCTAssertEqual(kind(-25205), "not supported")  // attribute unsupported
        XCTAssertEqual(kind(-25213), "not supported")  // parameterized attribute unsupported
        XCTAssertEqual(kind(-25200), "no answer")      // failure
        XCTAssertEqual(kind(-25204), "no answer")      // cannot complete: no answer in time
        XCTAssertEqual(kind(-25202), "no answer")      // invalid element
        XCTAssertEqual(kind(-1), "no answer")
    }

    /// Stands on: points outside the window counting as taken. The first version skipped them,
    /// so a place wholly outside the window was free without a single question, on top of
    /// whatever other app lies there.
    func testAPlaceOutsideTheWindowIsNotFreeAndNobodyIsAsked() {
        let made = madeUp()
        let outside = CGRect(x: 1010, y: 300, width: 52, height: 26)
        let asked = look(made)
        XCTAssertEqual(asked.occupancy(outside), .content)
        XCTAssertEqual(made.questions, 0)

        let halfOutside = CGRect(x: 980, y: 540, width: 52, height: 26)
        XCTAssertEqual(look(made).occupancy(halfOutside), .content)
    }

    /// Stands on: no answer counting as taken, and inside the field as text.
    func testAnAppThatDoesNotAnswerLeavesNothingFree() {
        let made = madeUp()
        made.answers = false
        XCTAssertEqual(look(made).occupancy(aboveTheField), .content)
        XCTAssertEqual(look(made).occupancy(CGRect(x: 200, y: 200, width: 52, height: 26)), .text)
    }

    /// Stands on: a field that does not say which character is where. One that is made of
    /// elements answers "what is at this point" with the run of text there, so answering with
    /// itself means there is none. One without elements tells nothing: not free.
    func testAFieldThatCannotSayWhereItsCharactersAre() {
        let place = CGRect(x: 200, y: 200, width: 52, height: 26)
        let webBox = madeUp()
        webBox.characterReply = .notSupported
        webBox.children = 3
        XCTAssertEqual(look(webBox).occupancy(place), .free)

        let plain = madeUp()
        plain.characterReply = .notSupported
        plain.children = 0
        XCTAssertEqual(look(plain).occupancy(place), .text)

        let silent = madeUp()
        silent.characterReply = .noAnswer
        silent.children = 3
        XCTAssertEqual(look(silent).occupancy(place), .text)

        let unknownChildren = madeUp()
        unknownChildren.characterReply = .notSupported
        unknownChildren.children = nil
        XCTAssertEqual(look(unknownChildren).occupancy(place), .text)
    }

    // MARK: - The time limit

    /// Stands on: the budget. The look runs on the thread that passes on every key press: with
    /// an app that answers slowly it stops after about 40 ms, no question waits longer than
    /// 15 ms, and what was not asked is not free.
    func testWhenTheTimeIsUsedUpNothingMoreIsAskedAndNothingIsFree() {
        let made = madeUp()
        made.secondsPerQuestion = 0.015
        let asked = look(made)
        let started = made.now
        XCTAssertEqual(asked.occupancy(aboveTheField), .content)
        XCTAssertTrue(asked.ranOutOfTime)
        XCTAssertLessThanOrEqual(made.questions, 4)
        XCTAssertLessThanOrEqual(made.longestWait, 0.015)
        XCTAssertLessThanOrEqual(made.now - started, 0.056)

        // Every further place: taken, without a question.
        let before = made.questions
        XCTAssertEqual(asked.occupancy(CGRect(x: 600, y: 540, width: 52, height: 26)), .content)
        XCTAssertEqual(made.questions, before)
    }

    /// Stands on: the memo. A thing that was asked about once is not asked for its kind again,
    /// and a point is not asked about twice.
    func testNothingIsAskedTwice() {
        let made = madeUp()
        let asked = look(made)
        XCTAssertEqual(asked.occupancy(aboveTheField), .free)
        // Nine points on the same ground: nine times "what is here", once "what kind is it".
        XCTAssertEqual(made.questions, 10)
        XCTAssertEqual(asked.occupancy(aboveTheField), .free)
        XCTAssertEqual(made.questions, 10)
    }

    // MARK: - The second look

    /// Stands on: `lookAgainSlowly`. An app built on a browser engine answers a row of quick
    /// questions with guesses: measured on a chat app, a button and a checkbox lay at two of the
    /// points of a title-bar place that the quick look called free. Asked twice with a pause in
    /// between, it tells the truth.
    func testASecondSlowLookFindsWhatAGuessHid() async {
        let made = madeUp()
        made.guessesFirst = true
        made.things.append(.init(id: 7, frame: CGRect(x: 930, y: 540, width: 40, height: 26), role: "AXButton"))

        XCTAssertEqual(look(made).occupancy(aboveTheField), .free, "the quick look is taken in")

        let slow = look(made, limit: 0.120)
        var pauses = 0
        let found = await slow.lookAgainSlowly(aboveTheField) {
            pauses += 1
            made.now += 0.012
        }
        XCTAssertEqual(found, .content)
        XCTAssertGreaterThan(pauses, 0)
    }

    /// Stands on: the pauses not counting towards the limit, and on a free place staying free.
    func testThePausesOfASlowLookDoNotUseUpItsTime() async {
        let made = madeUp()
        let slow = look(made, limit: 0.040)
        let found = await slow.lookAgainSlowly(aboveTheField) {
            made.now += 0.012
        }
        XCTAssertEqual(found, .free)
        XCTAssertFalse(slow.ranOutOfTime)
        XCTAssertLessThan(slow.secondsSpent, 0.040)
    }

    /// Stands on: a second look that got no answer saying nothing, instead of "free" or "taken".
    func testASecondLookThatGetsNoAnswerSaysNothing() async {
        let silent = madeUp()
        silent.answers = false
        let nothing = await look(silent).lookAgainSlowly(aboveTheField) {}
        XCTAssertNil(nothing)

        let slowApp = madeUp()
        slowApp.secondsPerQuestion = 0.015
        let outOfTime = await look(slowApp).lookAgainSlowly(aboveTheField) {}
        XCTAssertNil(outOfTime)
    }

    /// Stands on: the second look treating the outside of the window like the first.
    func testASecondLookOutsideTheWindowIsNotFree() async {
        let made = madeUp()
        let found = await look(made).lookAgainSlowly(CGRect(x: 1010, y: 300, width: 52, height: 26)) {}
        XCTAssertEqual(found, .content)
        XCTAssertEqual(made.questions, 0)
    }

    // MARK: - What the placement is told

    /// Stands on: `OverlayGround.answers`. Without Accessibility there is nobody to ask, and a
    /// place nobody was asked about is not free: a badge then goes nowhere when underlines mark
    /// the mistake.
    func testWithoutAWayToLookNoPlaceIsFree() {
        let ask = OverlayGround.answers(ruledOut: [], look: nil)
        XCTAssertEqual(ask(aboveTheField, .isItFree), .content)
        XCTAssertEqual(ask(aboveTheField, .holdsText), .content)

        let scene = OverlayScene(field: CGRect(x: 300, y: 300, width: 400, height: 60), flagged: [], caret: nil,
                                 window: window, screen: CGRect(x: 0, y: 0, width: 1440, height: 900))
        XCTAssertNil(OverlayPlacement.badge(size: CGSize(width: 52, height: 26), scene: scene, underlinesShown: true, occupancy: ask))
    }

    /// Stands on: what a slow look found being kept over what a quick look says afterwards.
    func testWhatASlowLookRuledOutStaysRuledOut() {
        let taken = CGRect(x: 900, y: 540, width: 52, height: 26)
        let ask = OverlayGround.answers(
            ruledOut: [PlaceTrial.RuledOut(frame: taken, found: .content)],
            look: { _, _ in .free }
        )
        XCTAssertEqual(ask(taken, .isItFree), .content)
        XCTAssertEqual(ask(taken.offsetBy(dx: -60, dy: 0), .isItFree), .free)
    }

    /// Stands on: `processToAsk`. A web page and a message editor live in a helper process,
    /// which owns the element that is typed in and knows nothing of the window around it: asked
    /// what lies at a point of the window it says nothing, or the wrong thing. The app is asked.
    func testTheAppInFrontIsAskedAboutItsWindowNotAHelperProcess() {
        let app = "com.example.browser"
        XCTAssertEqual(
            OverlayGround.processToAsk(frontmost: (bundleId: app, pid: 500), app: app, running: [500, 777], ownerOfElement: 612),
            500
        )
        // Another app came to the front in the meantime: the app the field was read in.
        XCTAssertEqual(
            OverlayGround.processToAsk(frontmost: (bundleId: "com.example.other", pid: 90), app: app, running: [500], ownerOfElement: 612),
            500
        )
        // The app cannot be found: the owner of the element, as a last resort.
        XCTAssertEqual(OverlayGround.processToAsk(frontmost: nil, app: app, running: [], ownerOfElement: 612), 612)
        XCTAssertEqual(OverlayGround.processToAsk(frontmost: (bundleId: nil, pid: 90), app: "", running: [], ownerOfElement: 612), 612)
        XCTAssertNil(OverlayGround.processToAsk(frontmost: nil, app: "", running: [], ownerOfElement: nil))
        XCTAssertNil(OverlayGround.processToAsk(frontmost: nil, app: app, running: [0], ownerOfElement: 0))
    }
}

/// What becomes of a piece after the second look at its place.
final class PlaceTrialTests: XCTestCase {
    private let first = CGRect(x: 900, y: 540, width: 52, height: 26)
    private let second = CGRect(x: 840, y: 540, width: 52, height: 26)
    private let third = CGRect(x: 780, y: 540, width: 52, height: 26)

    /// Stands on: a place being kept only when both looks agree.
    func testAPlaceBothLooksCallFreeStays() {
        var trial = PlaceTrial()
        XCTAssertEqual(trial.secondLook(at: first, calledFree: true, found: .free, mustBeShown: false), .stays)
        XCTAssertTrue(trial.ruledOut.isEmpty)
        XCTAssertEqual(trial.movesLeft, 2)
    }

    /// Stands on: the end of the moves. The first version gave the third place no second look,
    /// so in an app that guesses the badge could end on a button. Now a badge that cannot be
    /// confirmed goes when underlines mark the mistake anyway.
    func testABadgeThatFindsNoConfirmedPlaceGoesWhenUnderlinesAreShown() {
        var trial = PlaceTrial()
        XCTAssertEqual(trial.secondLook(at: first, calledFree: true, found: .content, mustBeShown: false), .movesOn)
        XCTAssertEqual(trial.secondLook(at: second, calledFree: true, found: .content, mustBeShown: false), .movesOn)
        XCTAssertEqual(trial.secondLook(at: third, calledFree: true, found: .content, mustBeShown: false), .goes)
        XCTAssertEqual(trial.ruledOut.map(\.frame), [first, second, third])
        XCTAssertEqual(trial.ruledOut.map(\.found), [.content, .content, .content])
    }

    /// Stands on: `mustBeShown`. Without underlines the badge is the only sign there is: it
    /// stays on a button, but never on text.
    func testTheOnlySignStaysUnlessItWouldLieOnText() {
        var onAButton = PlaceTrial(moves: 0)
        XCTAssertEqual(onAButton.secondLook(at: first, calledFree: true, found: .content, mustBeShown: true), .stays)
        var onText = PlaceTrial(moves: 0)
        XCTAssertEqual(onText.secondLook(at: first, calledFree: true, found: .text, mustBeShown: true), .goes)
    }

    /// Stands on: `calledFree`. A place that was taken although something lies there (the only
    /// sign had to go somewhere) is held to one thing only: no text under it.
    func testAPlaceTakenAlthoughSomethingLiesThereOnlyMustHoldNoText() {
        var trial = PlaceTrial()
        XCTAssertEqual(trial.secondLook(at: first, calledFree: false, found: .content, mustBeShown: true), .stays)
        XCTAssertEqual(trial.secondLook(at: first, calledFree: false, found: .text, mustBeShown: true), .movesOn)
    }

    /// Stands on: a second look without an answer changing nothing.
    func testASecondLookWithoutAnAnswerKeepsThePlace() {
        var trial = PlaceTrial()
        XCTAssertEqual(trial.secondLook(at: first, calledFree: true, found: nil, mustBeShown: false), .stays)
        XCTAssertEqual(trial.movesLeft, 2)
        XCTAssertTrue(trial.ruledOut.isEmpty)
    }

    /// The whole path a badge takes in an app that guesses: the quick look passes the first
    /// title-bar place, the slow look finds the button on it, and the next placement leaves that
    /// place out.
    func testABadgeMovesOffAPlaceTheSecondLookFoundTaken() {
        let window = CGRect(x: 100, y: 100, width: 900, height: 600)
        let field = CGRect(x: 100, y: 100, width: 900, height: 566)
        let scene = OverlayScene(field: field, flagged: [], caret: nil, window: window,
                                 screen: CGRect(x: 0, y: 0, width: 1440, height: 900))
        let size = CGSize(width: 52, height: 26)
        var trial = PlaceTrial()
        let quick: (CGRect, Scrutiny) -> Occupancy = { _, _ in .free }

        let given = OverlayPlacement.badge(size: size, scene: scene, underlinesShown: true,
                                           occupancy: OverlayGround.answers(ruledOut: trial.ruledOut, look: quick))
        guard let given else { return XCTFail("no place") }
        XCTAssertEqual(trial.secondLook(at: given.frame, calledFree: given.isClear, found: .content, mustBeShown: false), .movesOn)

        let next = OverlayPlacement.badge(size: size, scene: scene, underlinesShown: true,
                                          occupancy: OverlayGround.answers(ruledOut: trial.ruledOut, look: quick))
        XCTAssertNotNil(next)
        XCTAssertNotEqual(next?.frame, given.frame)
        XCTAssertFalse(next?.frame.intersects(field) ?? true)
    }
}
