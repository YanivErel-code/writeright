import Foundation

/// Notices that the line in a terminal is no longer where its signs were put: more output came, a program drew its box anew,
/// the text was scrolled. No key, click or turn of the wheel tells of those.
///
/// As long as the text on screen is the same and the line begins where it began, nothing has moved, and that takes four
/// questions. Only when one of the two is different is everything found again. The text itself is not kept for that, only a
/// number made from it.
public struct TypedLineWatch {
    public enum Verdict: Equatable, Sendable {
        case same
        /// Something is different. A program may be in the middle of drawing its box anew, so look again right away.
        case lookAgain
        /// The signs are at the wrong place now: the line has moved, or a line they kept off has come to rest. With the line as
        /// it is found now, nil when it is not.
        case moved(TypedLinePlace?)
    }

    private let line: String
    private let flagged: [NSRange]
    private var place: TypedLinePlace
    private let waitsForRest: Bool
    private var seen: (text: Int, start: Int, frame: CGRect)?
    /// How many looks in a row a terminal that is busy has left without an answer. The signs stay for this many.
    private var unanswered = 0
    static let mostUnanswered = 3
    /// How many looks in a row have found something different, and how many are not yet enough to believe it.
    private var doubts = 0
    static let mostDoubts = 2

    /// - Parameter waitsForRest: the line moves again and again and the badge is in the title bar until it stays where it is.
    public init(line: String, flagged: [NSRange], place: TypedLinePlace, waitsForRest: Bool = false) {
        self.line = line
        self.flagged = flagged
        self.place = place
        self.waitsForRest = waitsForRest
    }

    /// - Parameters:
    ///   - badge: where the badge is now.
    ///   - unrest: is told of every move, and says when the line has come to rest.
    public mutating func look<Asker: TerminalQuestions>(
        with asker: Asker, badge: CGRect?, unrest: inout TypedLineUnrest, clock: @escaping () -> TimeInterval
    ) -> Verdict {
        let verdict = compare(with: asker, badge: badge, clock: clock)
        if case .moved(let now) = verdict {
            doubts += 1
            guard doubts > Self.mostDoubts else { return .lookAgain }
            doubts = 0
            unrest.moved(at: clock())
            guard waitsForRest else { return verdict }
            seen = nil
            if let now { place = now }
            return .same
        }
        doubts = 0
        return waitsForRest && !unrest.keepsSignsAway(at: clock()) ? .moved(place) : .same
    }

    private mutating func compare<Asker: TerminalQuestions>(with asker: Asker, badge: CGRect?, clock: @escaping () -> TimeInterval) -> Verdict {
        let look = TypedLineLook(asker: asker, clock: clock)
        guard let text = look.read() else { return unsure(or: .moved(nil)) }
        var hasher = Hasher()
        hasher.combine(text.text)
        hasher.combine(text.start)
        hasher.combine(text.cursor)
        let number = hasher.finalize()
        if let seen, seen.text == number, let frame = look.frame(ofLetterAt: seen.start), FieldWatch.isSame(frame, seen.frame) {
            unanswered = 0
            return .same
        }
        let now = look.find(line, flagged: flagged, in: text)
        guard place.stillHolds(now, badge: badge) else {
            // A line found in the same place, or not at all, while an answer is missing: nothing is known about it.
            let isElsewhere = now.map { !place.stillHolds($0, badge: nil) } ?? false
            return look.isAnswered || isElsewhere ? .moved(now) : unsure(or: .moved(now))
        }
        unanswered = 0
        seen = nil
        if let start = now?.start, let frame = look.frame(ofLetterAt: start) {
            seen = (number, start, frame)
        }
        return .same
    }

    private mutating func unsure(or verdict: Verdict) -> Verdict {
        unanswered += 1
        return unanswered > Self.mostUnanswered ? verdict : .same
    }
}

/// Tells a line that moves once in a while from one that output pushes on and on. Signs that follow the second kind would flash
/// for as long as the output runs, so they keep off it until it has come to rest.
///
/// The moves are counted over time, however often the signs were shown in between. The rest asked for is as long as the widest
/// gap between two moves that were too many, so that output at an even pace never looks like rest.
public struct TypedLineUnrest: Equatable, Sendable {
    public static let tooManyMoves = 2
    public static let within: TimeInterval = 5
    public static let rest: TimeInterval = 5

    private var moves: [TimeInterval] = []

    public init() {}

    public mutating func moved(at now: TimeInterval) {
        moves = moves.filter { now - $0 < Self.within } + [now]
    }

    public func keepsSignsAway(at now: TimeInterval) -> Bool {
        guard moves.count >= Self.tooManyMoves, let last = moves.last else { return false }
        return now - last < Self.rest
    }
}
