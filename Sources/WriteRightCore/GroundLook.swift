import Foundation

/// What the app in front said to one question.
public enum GroundReply<Value> {
    case answer(Value)
    /// The app says there is no such thing: no value, or a place past the end of the text.
    case nothingThere
    /// The app does not know this kind of question.
    case notSupported
    /// No answer in time, or an error that says nothing. Not known is never taken for "free".
    case noAnswer

    /// The reply an Accessibility error stands for, by its number (`AXError`). Only two errors
    /// say "there is nothing": no value (-25212) and an argument out of range (-25201). A plain
    /// failure (-25200), which a terminal gives for the end of its prompt line, says nothing.
    public static func failure(code: Int32) -> GroundReply {
        switch code {
        case -25212, -25201:
            return .nothingThere
        case -25205, -25206, -25208, -25213:
            return .notSupported
        default:
            return .noAnswer
        }
    }
}

/// The questions a look asks of the app in front. The app answers them through Accessibility,
/// the tests with made-up windows. Points and rectangles are in AppKit screen coordinates.
///
/// None of the questions asks for what an element contains: where it is, what kind it is, how
/// many parts it has, and where a character sits.
public protocol GroundQuestions {
    associatedtype Element

    /// The innermost element at a point. Nil when the app did not answer.
    func element(at point: CGPoint, within seconds: TimeInterval) -> Element?
    func isSame(_ first: Element, _ second: Element) -> Bool
    /// The kind of an element (its role). Nil when the app did not answer.
    func role(of element: Element, within seconds: TimeInterval) -> String?
    /// Which character of a text field is at, or nearest to, a point: its place in the text.
    func character(at point: CGPoint, in field: Element, within seconds: TimeInterval) -> GroundReply<NSRange>
    /// Where characters of a text field are on screen.
    func bounds(of characters: NSRange, in field: Element, within seconds: TimeInterval) -> GroundReply<CGRect>
    /// How many elements a text field is made of. Nil when the app did not answer.
    func childCount(of field: Element, within seconds: TimeInterval) -> Int?
}

/// Answers "what lies under this place?" for the window that is typed in, by asking its app
/// which element is at a number of points of the place and what kind of element it is.
///
/// It is bounded: one look may spend about 40 ms asking in total, one question at most 15 ms.
/// When the time is used up, every further place counts as occupied. What is not known is never
/// free: a point the app does not answer for, and a point outside the window, where another app
/// or the desktop lies and nobody was asked.
///
/// A row of quick questions is not always answered truly (see `lookAgainSlowly`), so a place
/// that was chosen is looked at a second time, slowly.
public final class GroundLook<Asker: GroundQuestions> {
    /// One point that was looked at. Kept only when a trace is asked for.
    public struct Seen {
        public let point: CGPoint
        /// The role of the element there, or why there is none.
        public let found: String
        public let answer: Occupancy
    }

    private let asker: Asker
    private let focused: Asker.Element?
    private let field: CGRect?
    private let window: CGRect?
    private let written: WrittenGround?
    private let budget: ProbeBudget
    private let clock: () -> TimeInterval
    private var answersByElement: [(element: Asker.Element, role: String?, answer: Occupancy)] = []
    private var answersByPoint: [(point: CGPoint, answer: Occupancy)] = []
    private var fieldHasChildren: Bool?
    /// Time let pass between the questions of a slow look. It does not count towards the budget.
    private var pausedFor: TimeInterval = 0
    private var unanswered = 0

    public private(set) var questions = 0
    public private(set) var ranOutOfTime = false
    private let keepsTrace: Bool
    public private(set) var trace: [Seen] = []

    /// - Parameters:
    ///   - focused: the element that is typed in; only compared with, never asked.
    ///   - field: the part of it that is on screen.
    ///   - window: its window. Points outside it are not asked about and count as taken.
    ///   - written: what is known to be written in a part of the field (a terminal). There the
    ///     field is not asked where its characters are; only whether something else lies on it.
    ///   - limit: how long this look may spend asking.
    ///   - clock: the time now, in seconds.
    public init(
        asker: Asker,
        focused: Asker.Element?,
        field: CGRect?,
        window: CGRect?,
        written: WrittenGround? = nil,
        limit: TimeInterval = 0.040,
        clock: @escaping () -> TimeInterval,
        keepsTrace: Bool = false
    ) {
        self.asker = asker
        self.focused = focused
        self.field = field
        self.window = window
        self.written = written
        self.clock = clock
        self.budget = ProbeBudget(startedAt: clock(), limit: limit)
        self.keepsTrace = keepsTrace
    }

    /// The time spent asking, without the pauses of a slow look.
    public var secondsSpent: TimeInterval { clock() - pausedFor - budget.startedAt }

    /// - Parameter scrutiny: `.isItFree` stops at the first point with something under it, which
    ///   is all it takes to pass a place over; `.holdsText` looks at every point.
    public func occupancy(_ frame: CGRect, _ scrutiny: Scrutiny = .holdsText) -> Occupancy {
        var answers: [Occupancy] = []
        for point in OverlayGround.samplePoints(in: frame) {
            let answer: Occupancy
            if let known = answersByPoint.first(where: { $0.point == point }) {
                answer = known.answer
            } else {
                answer = look(at: point)
                answersByPoint.append((point, answer))
            }
            answers.append(answer)
            if answer == .text { break }
            if scrutiny == .isItFree, answer != .free { break }
        }
        return OverlayGround.worst(answers)
    }

    /// Looks at a place once more, slowly, and gives the answer that can be trusted.
    ///
    /// A browser, and an app that is built like one, answers "what is at this point" at once
    /// with a guess: often the last thing it was asked about, when the point lies within that.
    /// It works out the true answer afterwards and gives it when the same point is asked again.
    /// A row of quick questions can therefore call a place free that has a button on it. Here
    /// every point is asked, left alone for a moment and asked again, and the second answer
    /// counts.
    ///
    /// The pauses hold nothing up: other work runs in between, and they do not count towards
    /// the time limit. The look runs where its caller runs.
    /// - Parameter pause: lets a moment pass (about 12 ms).
    /// - Returns: nil when there is no answer to go by: the task was cancelled, the app did not
    ///   answer, or the time was used up.
    public func lookAgainSlowly(
        _ frame: CGRect,
        isolation: isolated (any Actor)? = #isolation,
        pause: () async -> Void
    ) async -> Occupancy? {
        let unansweredBefore = unanswered
        var answers: [Occupancy] = []
        for point in OverlayGround.samplePoints(in: frame) {
            if isOutsideTheWindow(point) {
                answers.append(notKnown(at: point, "outside the window"))
                break
            }
            startLooking(at: point)
            let began = clock()
            await pause()
            pausedFor += clock() - began
            if Task.isCancelled { return nil }
            let answer = look(at: point)
            if ranOutOfTime || unanswered != unansweredBefore { return nil }
            answers.append(answer)
            if answer != .free { break }
        }
        return OverlayGround.worst(answers)
    }

    private func isOutsideTheWindow(_ point: CGPoint) -> Bool {
        guard let window else { return false }
        return !window.contains(point)
    }

    /// The time the next question may take. Nil when the budget is used up.
    private func timeForAQuestion() -> TimeInterval? {
        let now = clock() - pausedFor
        guard !budget.isSpent(at: now) else {
            ranOutOfTime = true
            return nil
        }
        questions += 1
        return budget.callTimeout(at: now)
    }

    private func notKnown(at point: CGPoint, _ why: String) -> Occupancy {
        let answer = OverlayGround.occupancy(role: nil, insideField: field?.contains(point) ?? false)
        if keepsTrace { trace.append(Seen(point: point, found: why, answer: answer)) }
        return answer
    }

    /// Asks what is at the point and drops the answer: being asked makes the app work it out.
    private func startLooking(at point: CGPoint) {
        guard let time = timeForAQuestion() else { return }
        _ = asker.element(at: point, within: time)
    }

    private func look(at point: CGPoint) -> Occupancy {
        // Outside the window lies another app or the desktop. Nobody was asked what is there,
        // so it is not free.
        if isOutsideTheWindow(point) { return notKnown(at: point, "outside the window") }
        guard let time = timeForAQuestion() else { return notKnown(at: point, "out of time") }
        guard let hit = asker.element(at: point, within: time) else {
            unanswered += 1
            return notKnown(at: point, "no answer")
        }

        if let focused, asker.isSame(hit, focused) {
            // The field itself: free only where it holds no character.
            let answer: Occupancy = written?.isWritten(at: point) ?? characterLies(at: point, in: hit) ? .text : .free
            if keepsTrace { trace.append(Seen(point: point, found: "the field", answer: answer)) }
            return answer
        }

        if let known = answersByElement.first(where: { asker.isSame($0.element, hit) }) {
            if keepsTrace { trace.append(Seen(point: point, found: known.role ?? "no role", answer: known.answer)) }
            return known.answer
        }
        guard let time = timeForAQuestion() else { return notKnown(at: point, "out of time") }
        let role = asker.role(of: hit, within: time)
        let answer = OverlayGround.occupancy(role: role, insideField: field?.contains(point) ?? false)
        answersByElement.append((hit, role, answer))
        if keepsTrace { trace.append(Seen(point: point, found: role ?? "no role", answer: answer)) }
        return answer
    }

    /// True when a character of the field lies at the point, and whenever that cannot be found
    /// out.
    private func characterLies(at point: CGPoint, in fieldElement: Asker.Element) -> Bool {
        guard let time = timeForAQuestion() else { return true }
        switch asker.character(at: point, in: fieldElement, within: time) {
        case .answer(let range):
            guard range.location >= 0, range.location != NSNotFound else { return true }
            // Most apps answer with the nearest character even when the point is far from it:
            // ask where that character is and see whether the point is on it.
            guard let time = timeForAQuestion() else { return true }
            let character = NSRange(location: range.location, length: max(1, range.length))
            switch asker.bounds(of: character, in: fieldElement, within: time) {
            case .answer(let bounds):
                // A rectangle without height is no answer: not known.
                guard bounds.height >= 1 else { return true }
                return bounds.insetBy(dx: -3, dy: -2).contains(point)
            case .nothingThere:
                // The app says there is no such character: the point is behind the last one.
                return false
            case .notSupported, .noAnswer:
                // Any other failure says nothing about the point.
                return true
            }
        case .noAnswer:
            return true
        case .nothingThere, .notSupported:
            // The field does not say which character is where. A field that is made of elements
            // (a text box in a web page) answers the question "what is at this point" with the
            // run of text there; that it answered with itself means the point is on none of them.
            if fieldHasChildren == nil {
                guard let time = timeForAQuestion() else { return true }
                fieldHasChildren = (asker.childCount(of: fieldElement, within: time) ?? 0) > 0
            }
            return fieldHasChildren != true
        }
    }
}

public extension OverlayGround {
    /// What is said about a place: what a slower look found there earlier, else what the look
    /// says now. Without a way to look, no place is known to be free.
    static func answers(
        ruledOut: [PlaceTrial.RuledOut],
        look: ((CGRect, Scrutiny) -> Occupancy)?
    ) -> (CGRect, Scrutiny) -> Occupancy {
        { frame, scrutiny in
            if let known = ruledOut.first(where: { $0.frame == frame }) {
                return known.found
            }
            return look?(frame, scrutiny) ?? .content
        }
    }

    /// Which process is asked about the window. The app in front owns it. The element that is
    /// typed in can belong to a helper process (a web page, a message editor that is one) which
    /// knows nothing of the window around it; it is asked only when the app cannot be found.
    ///
    /// - Parameters:
    ///   - frontmost: the app in front now.
    ///   - app: the bundle identifier of the app the field was read in.
    ///   - running: the processes with that identifier.
    ///   - ownerOfElement: the process the focused element belongs to.
    static func processToAsk(
        frontmost: (bundleId: String?, pid: Int32)?,
        app: String,
        running: [Int32],
        ownerOfElement: Int32?
    ) -> Int32? {
        if let frontmost, !app.isEmpty, frontmost.bundleId == app, frontmost.pid > 0 {
            return frontmost.pid
        }
        if let first = running.first(where: { $0 > 0 }) {
            return first
        }
        if let ownerOfElement, ownerOfElement > 0 {
            return ownerOfElement
        }
        return nil
    }
}

/// What becomes of a piece once the place it was given has been looked at a second time.
///
/// A quick look can call a place free that is not (see `GroundLook.lookAgainSlowly`). A place is
/// kept only when both looks agree. Otherwise the piece moves on to the next place, a few times
/// at most; after that a badge that only repeats what underlines already say goes, and a sign
/// that has to be shown stays unless it would lie on text.
public struct PlaceTrial: Equatable, Sendable {
    public struct RuledOut: Equatable, Sendable {
        public let frame: CGRect
        public let found: Occupancy
    }

    public enum Verdict: Equatable, Sendable {
        /// Both looks agree, or the second gave no answer to go by.
        case stays
        /// The place is taken: place the piece again, leaving out what was ruled out.
        case movesOn
        /// No place could be confirmed: take the piece off the screen.
        case goes
    }

    public private(set) var movesLeft: Int
    /// Places a slow look found taken although a quick look had passed them.
    public private(set) var ruledOut: [RuledOut] = []

    public init(moves: Int = 2) {
        movesLeft = moves
    }

    /// - Parameters:
    ///   - calledFree: the place was taken as free ground. False for a place taken although
    ///     something lies there, because a sign had to be shown: that one only must hold no text.
    ///   - found: what the slow look found. Nil when it gave no answer.
    ///   - mustBeShown: there is no other sign on screen (no underlines), or it is a message.
    public mutating func secondLook(at frame: CGRect, calledFree: Bool, found: Occupancy?, mustBeShown: Bool) -> Verdict {
        guard let found else { return .stays }
        let stillDoes = calledFree ? found == .free : found != .text
        if stillDoes { return .stays }
        ruledOut.append(RuledOut(frame: frame, found: found))
        if movesLeft > 0 {
            movesLeft -= 1
            return .movesOn
        }
        return mustBeShown && found != .text ? .stays : .goes
    }
}
