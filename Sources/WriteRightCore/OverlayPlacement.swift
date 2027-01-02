import Foundation

/// What lies under a place on screen where a piece of WriteRight could go.
public enum Occupancy: Equatable, Sendable {
    /// Window ground: nothing would be hidden.
    case free
    /// A button, a label, a picture, a line of a message: covered only when one sign has to be
    /// shown and no free place is left.
    case content
    /// Text that can be edited, and every character of the field being typed in. Never covered.
    case text
}

/// How closely a place has to be looked at. Looking means asking another app, which takes time.
public enum Scrutiny: Equatable, Sendable {
    /// Is it free? The first thing found under it settles that.
    case isItFree
    /// Does it hold text? Every part of it has to be looked at.
    case holdsText
}

/// The rectangles a placement is worked out from, in AppKit screen coordinates: origin at the
/// bottom left of the main display, y upwards, negative values on a display to the left or below.
public struct OverlayScene: Equatable, Sendable {
    /// The part of the focused text field that is on screen. Nil when the app does not tell it
    /// (a terminal, for one).
    public let field: CGRect?
    /// The flagged words, the ones that get a red underline.
    public let flagged: [CGRect]
    public let caret: CGRect?
    /// The window the field is in.
    public let window: CGRect?
    /// The usable part of the display the field is on: without the menu bar and the Dock.
    public let screen: CGRect
    /// The line that is typed in a terminal, when it was found in what the terminal shows.
    public let line: TypedLinePlace?

    public init(
        field: CGRect?,
        flagged: [CGRect] = [],
        caret: CGRect? = nil,
        window: CGRect? = nil,
        screen: CGRect,
        line: TypedLinePlace? = nil
    ) {
        self.field = Self.usable(field, least: 10)
        self.flagged = flagged.compactMap { Self.usable($0, least: 1) }
        self.caret = Self.usable(caret, least: 0)
        self.window = Self.usable(window, least: 40)
        self.screen = screen.standardized
        self.line = line
    }

    /// Other apps decide what their frames are. One that is empty, endless or not a number is
    /// treated as not known.
    public static func usable(_ rect: CGRect?, least: CGFloat) -> CGRect? {
        guard let rect, !rect.isNull, !rect.isInfinite else { return nil }
        let r = rect.standardized
        guard r.origin.x.isFinite, r.origin.y.isFinite, r.width.isFinite, r.height.isFinite,
              r.width >= least, r.height >= least
        else { return nil }
        return r
    }
}

/// The pieces that float over another app, and the transparent margin each has around it for its
/// soft shadow. A piece keeps at least this distance from the text field, so that not even its
/// shadow lies on it; the panels of the app are built with the same numbers.
public enum OverlayPieces {
    public static let badgeShadowRoom: CGFloat = 6
    public static let messageShadowRoom: CGFloat = 8
    public static let cardShadowRoom: CGFloat = 8
}

/// Decides where the pieces that float over another app go: the badge, the short messages and the
/// suggestion card.
///
/// The rule: none of them covers the text field that is being typed in. The badge hugs the field
/// from outside or stands in the window's title strip, and is never inside the field: when no
/// such place can be had, there is no badge. A window whose field is not known (a terminal) is
/// all text field below its title strip. Only the badge goes there, and only where it is known
/// what is written around the line that is typed (`candidatesByTheLine`).
///
/// Two exceptions, both asked for by the person at that moment. The card, opened by pointing,
/// goes outside the field too, and into a field too large to go around only next to the flagged
/// line, on the side that holds less text. A message that answers a shortcut goes outside the
/// field, and into it only when the field reaches every corner of the display. The message that
/// comes by itself (`toastWhileTyping`) goes into such a field only where it holds no text.
///
/// Nothing here asks another app anything: what lies under a place is answered by the caller.
public enum OverlayPlacement {
    public enum Place: Equatable, Sendable {
        /// Outside the field, along that edge of it.
        case above, below, right, left
        /// In the strip of the window above the field (the title bar), at its right end.
        case titleStrip
        /// In a terminal, on free ground near the line that is typed. The badge only.
        case besideTheLine
        /// Inside a field that fills the display, where it holds no text. A message only.
        case clearInside
        /// Inside the field although text may lie there: the card at the flagged line, or a
        /// message in a field that fills the display and is full of text.
        case leastText
        /// Neither the field nor the window is known: the lower right corner of the display.
        case screenCorner
    }

    public struct Result: Equatable, Sendable {
        public let frame: CGRect
        public let place: Place
        /// False when the place was taken although something that is not text lies under it,
        /// because one sign had to be shown.
        public let isClear: Bool

        public var origin: CGPoint { frame.origin }
    }

    public struct Metrics: Equatable, Sendable {
        /// Room between a piece and the field it goes around. Each piece has a soft shadow
        /// around it, drawn in a transparent margin of this width (`OverlayPieces`), so the
        /// shadow stays off the field as well.
        public var clearance: CGFloat = OverlayPieces.badgeShadowRoom
        /// Room to the edge of the display.
        public var margin: CGFloat = 4
        /// How many places are tried along the top and the bottom edge, from the right end.
        public var stepsPerEdge = 3
        public var stepGap: CGFloat = 6
        /// The height of a plain title bar, used when the field is not known.
        public var titleStrip: CGFloat = 28
        public var stripInset: CGFloat = 10
        public var stripSteps = 3
        /// The least room between the field and a piece in the title strip. A plain title bar is
        /// 28 points high and the badge 26: there the full `clearance` cannot be had.
        public var leastStripRoom: CGFloat = 2
        public var insideInset: CGFloat = 8
        public var insideSteps = 5
        /// Room between the flagged line and a card that has to sit inside the field.
        public var lineGap: CGFloat = 8
        /// How far from the word or the badge a card outside the field may be. Further than that
        /// it would open out of sight, and the pointer would have a long way to it.
        public var cardReach: CGFloat = 300
        /// Room between two pieces of WriteRight that are on screen together.
        public var pieceGap: CGFloat = 4

        public init() {}

        /// The measures each piece is placed with. The room it keeps from the field is the width
        /// of its own shadow margin.
        public static var badge: Metrics { with(clearance: OverlayPieces.badgeShadowRoom) }
        public static var message: Metrics { with(clearance: OverlayPieces.messageShadowRoom) }
        public static var card: Metrics { with(clearance: OverlayPieces.cardShadowRoom) }
        /// For a message that stays while the person types on (`toastWhileTyping`): so far off
        /// that a field growing by a line or two does not reach it.
        public static var messageWhileTyping: Metrics { with(clearance: SignBoard.reachOfAGrowingField) }

        private static func with(clearance: CGFloat) -> Metrics {
            var metrics = Metrics()
            metrics.clearance = clearance
            return metrics
        }
    }

    // MARK: - Badge and messages

    /// The badge that says "there is a suggestion here".
    ///
    /// Tried in this order, the first place with nothing under it wins: outside the field along
    /// its top edge from the right end leftwards, along its bottom edge, beside its right edge
    /// level with the flagged line, beside its left edge; then the right end of the window's
    /// title strip. All of them lie inside the window, where the app can say what is there. In a
    /// terminal the places near the line that is typed come before all of these.
    ///
    /// When none is free: nil while underlines mark the place (they are the sign then). Without
    /// underlines the first of those places that holds no text is taken, so that one sign shows.
    /// The badge never goes into the field, however large and empty the field is: what is empty
    /// now is where the next lines are written.
    ///
    /// - Parameter keepOff: other pieces of WriteRight on screen (a message), which the app in
    ///   front knows nothing about.
    public static func badge(
        size: CGSize,
        scene: OverlayScene,
        underlinesShown: Bool,
        metrics: Metrics = .badge,
        keepOff: [CGRect] = [],
        occupancy: (CGRect, Scrutiny) -> Occupancy
    ) -> Result? {
        var memo = Memo()
        let nearTheLine = scene.line.map { candidatesByTheLine(size: size, line: $0, metrics: metrics, keepOff: keepOff) } ?? []
        for candidate in nearTheLine + candidates(size: size, scene: scene, metrics: metrics, keepOff: keepOff)
        where memo.verdict(candidate.frame, .isItFree, occupancy) == .free {
            return Result(frame: candidate.frame, place: candidate.place, isClear: true)
        }
        if underlinesShown {
            return nil
        }
        return firstPlaceWithoutText(size, scene, metrics, beyondWindow: false, keepOff, occupancy, &memo)
    }

    /// A short message ("Fixed", "Checking…"). It answers something the person just asked for, so
    /// it is always shown, and outside the field wherever that can be done: on a free place
    /// beside the field or in the title bar; else on such a place, or beside the window, with
    /// something under it that is not text; else in a corner of the display that the field does
    /// not reach.
    ///
    /// Only a field that reaches all four corners of the display gets the message inside: where
    /// it holds no text, else in the corner furthest from the lines that are being written. A
    /// window whose field is not known (a terminal) is treated as one field below its title strip.
    ///
    /// - Parameter keepOff: other pieces of WriteRight on screen (the badge).
    public static func toast(
        size: CGSize,
        scene: OverlayScene,
        metrics: Metrics = .message,
        keepOff: [CGRect] = [],
        occupancy: (CGRect, Scrutiny) -> Occupancy
    ) -> Result? {
        var memo = Memo()
        for candidate in candidates(size: size, scene: scene, metrics: metrics, keepOff: keepOff)
        where memo.verdict(candidate.frame, .isItFree, occupancy) == .free {
            return Result(frame: candidate.frame, place: candidate.place, isClear: true)
        }
        if let place = firstPlaceWithoutText(size, scene, metrics, beyondWindow: true, keepOff, occupancy, &memo) {
            return place
        }
        let corners = screenCorners(size, scene, metrics)
        if let text = textArea(of: scene, metrics: metrics),
           let offTheField = corners.first(where: { !$0.intersects(text) && isClear($0, of: keepOff, metrics) })
        {
            return Result(frame: offTheField, place: .screenCorner, isClear: false)
        }
        for candidate in insideCandidates(size, scene, metrics)
        where memo.verdict(candidate.frame, .holdsText, occupancy) == .free {
            return Result(frame: candidate.frame, place: candidate.place, isClear: true)
        }
        return lastResort(corners, scene, metrics)
    }

    /// A message that comes up by itself while the person types, and stays when they type on
    /// ("Will not change … again").
    ///
    /// It goes through the same places as any other message, but first through those further off
    /// the field, where a field growing by a line or two does not reach it. When none of them is
    /// free it goes where other messages go. The field is watched as long as it is on screen
    /// (`SignBoard.watchesField`).
    ///
    /// Nobody asked for it, so it is never put on the text of the field that is typed in: nil when
    /// that field fills the display and has no empty spot, and then there is no message. Around
    /// the field it is a message like any other: with no free place left it lies on a line of
    /// somebody's message, or in a corner of the display on whatever is there.
    public static func toastWhileTyping(
        size: CGSize,
        scene: OverlayScene,
        keepOff: [CGRect] = [],
        occupancy: (CGRect, Scrutiny) -> Occupancy
    ) -> Result? {
        for candidate in candidates(size: size, scene: scene, metrics: .messageWhileTyping, keepOff: keepOff)
        where occupancy(candidate.frame, .isItFree) == .free {
            return Result(frame: candidate.frame, place: candidate.place, isClear: true)
        }
        let usual = toast(size: size, scene: scene, keepOff: keepOff, occupancy: occupancy)
        return usual?.place == .leastText ? nil : usual
    }

    /// The place for a message of either kind. Nil when it is to be left out, which only happens
    /// to one that comes by itself (`toastWhileTyping`). One that answers a key (`toast`) is shown
    /// even on a display too small for any of the places: near its lower right corner.
    ///
    /// - Parameter outlastsTyping: see `SignBoard.messageShown`.
    public static func message(
        size: CGSize,
        scene: OverlayScene,
        outlastsTyping: Bool,
        keepOff: [CGRect] = [],
        occupancy: (CGRect, Scrutiny) -> Occupancy
    ) -> Result? {
        if outlastsTyping {
            return toastWhileTyping(size: size, scene: scene, keepOff: keepOff, occupancy: occupancy)
        }
        if let place = toast(size: size, scene: scene, keepOff: keepOff, occupancy: occupancy) {
            return place
        }
        let shadow = OverlayPieces.messageShadowRoom
        let corner = CGPoint(x: scene.screen.maxX - size.width - 20 - shadow, y: scene.screen.minY + 54 + shadow)
        return Result(frame: CGRect(origin: corner, size: size), place: .screenCorner, isClear: false)
    }

    /// A place a small piece could go, before anybody looked at what lies under it.
    public struct Candidate: Equatable, Sendable {
        public let frame: CGRect
        public let place: Place
    }

    /// What nothing is put on: the field, and for a window whose field is not known (a terminal)
    /// everything below its title strip. Nil when neither is known.
    public static func textArea(of scene: OverlayScene, metrics m: Metrics = Metrics()) -> CGRect? {
        if let field = scene.field { return field }
        guard let window = scene.window, window.height > m.titleStrip else { return nil }
        return CGRect(x: window.minX, y: window.minY, width: window.width, height: window.height - m.titleStrip)
    }

    /// The places for a badge or a message, in the order they are tried. The first one with
    /// nothing under it is taken. None of them touches the field, the flagged words or the caret
    /// (an app may report a field smaller than its text), and all lie inside the window.
    public static func candidates(
        size: CGSize,
        scene: OverlayScene,
        metrics m: Metrics = .badge,
        keepOff: [CGRect] = []
    ) -> [Candidate] {
        (outsideCandidates(size, scene, m, withinWindow: true) + stripCandidates(size, scene, m))
            .filter { isOffTheWriting($0.frame, scene, m) && isClear($0.frame, of: keepOff, m) }
    }

    /// The places for a sign that has to be shown although none of `candidates` is free. Never
    /// inside the field. The first one that holds no text is taken.
    ///
    /// - Parameter beyondWindow: also the places around the field that lie outside its window.
    ///   Nobody can be asked what lies there, so they are for a message only, which is read and
    ///   gone and takes no clicks.
    public static func fallbackCandidates(
        size: CGSize,
        scene: OverlayScene,
        metrics m: Metrics = .badge,
        beyondWindow: Bool,
        keepOff: [CGRect] = []
    ) -> [Candidate] {
        var ordered = outsideCandidates(size, scene, m, withinWindow: true) + stripCandidates(size, scene, m)
        if beyondWindow {
            for candidate in outsideCandidates(size, scene, m, withinWindow: false)
            where !ordered.contains(where: { $0.frame == candidate.frame }) {
                ordered.append(candidate)
            }
        }
        return ordered.filter { isOffTheWriting($0.frame, scene, m) && isClear($0.frame, of: keepOff, m) }
    }

    /// False when the place touches a flagged word or the caret. Inside the field that cannot
    /// happen; it does when an app reports a field frame that is smaller than its text.
    private static func isOffTheWriting(_ frame: CGRect, _ scene: OverlayScene, _ m: Metrics) -> Bool {
        let room = max(0, m.clearance - 0.5)
        return !(scene.flagged + [scene.caret].compactMap { $0 }).contains {
            $0.insetBy(dx: -room, dy: -room).intersects(frame)
        }
    }

    /// False when the place touches another piece of WriteRight.
    private static func isClear(_ frame: CGRect, of others: [CGRect], _ m: Metrics) -> Bool {
        !others.contains { $0.insetBy(dx: -m.pieceGap, dy: -m.pieceGap).intersects(frame) }
    }

    /// What was already asked. A place is asked about once, and a second time only when the
    /// first look stopped at the first thing it found and now every part has to be known.
    private struct Memo {
        private var answers: [(frame: CGRect, answer: Occupancy, sawAll: Bool)] = []

        mutating func verdict(
            _ frame: CGRect,
            _ scrutiny: Scrutiny,
            _ occupancy: (CGRect, Scrutiny) -> Occupancy
        ) -> Occupancy {
            let index = answers.firstIndex { $0.frame == frame }
            if let index {
                let known = answers[index]
                // Text is text, and "free" was only said after seeing all of it.
                if known.answer != .content || known.sawAll || scrutiny == .isItFree {
                    return known.answer
                }
            }
            let answer = occupancy(frame, scrutiny)
            let entry = (frame: frame, answer: answer, sawAll: scrutiny == .holdsText)
            if let index {
                answers[index] = entry
            } else {
                answers.append(entry)
            }
            return answer
        }
    }

    private static func firstPlaceWithoutText(
        _ size: CGSize,
        _ scene: OverlayScene,
        _ m: Metrics,
        beyondWindow: Bool,
        _ keepOff: [CGRect],
        _ occupancy: (CGRect, Scrutiny) -> Occupancy,
        _ memo: inout Memo
    ) -> Result? {
        for candidate in fallbackCandidates(size: size, scene: scene, metrics: m, beyondWindow: beyondWindow, keepOff: keepOff)
        where memo.verdict(candidate.frame, .holdsText, occupancy) != .text {
            return Result(frame: candidate.frame, place: candidate.place, isClear: false)
        }
        if scene.field == nil, scene.window == nil {
            return screenCorner(size, scene, m, keepOff)
        }
        return nil
    }

    /// The places that hug the field from outside, in the order they are tried. Each lies fully
    /// on the display, and inside the field's window when `withinWindow` is set. They are built
    /// off the field: `clearance` away from the edge they belong to, and moved only along it.
    private static func outsideCandidates(
        _ size: CGSize,
        _ scene: OverlayScene,
        _ m: Metrics,
        withinWindow: Bool
    ) -> [Candidate] {
        guard let field = textArea(of: scene, metrics: m) else { return [] }
        var area = scene.screen.insetBy(dx: m.margin, dy: m.margin)
        if withinWindow, let window = scene.window {
            area = area.intersection(window)
        }
        guard !area.isNull, area.width >= size.width, area.height >= size.height else { return [] }

        var found: [Candidate] = []
        func add(_ origin: CGPoint, _ place: Place) {
            var frame = CGRect(origin: origin, size: size)
            // A place may slide along its edge to stay on the display, never across the edge.
            if place == .above || place == .below {
                frame.origin.x = clamp(frame.minX, area.minX, area.maxX - size.width)
            } else {
                frame.origin.y = clamp(frame.minY, area.minY, area.maxY - size.height)
            }
            guard contains(area, frame) else { return }
            guard !found.contains(where: { $0.frame == frame }) else { return }
            found.append(Candidate(frame: frame, place: place))
        }

        let step = size.width + m.stepGap
        for (y, place) in [(field.maxY + m.clearance, Place.above), (field.minY - m.clearance - size.height, Place.below)] {
            for k in 0..<max(1, m.stepsPerEdge) {
                let x = field.maxX - size.width - CGFloat(k) * step
                if k > 0, x < field.minX { break }
                add(CGPoint(x: x, y: y), place)
            }
        }

        let level = levelWithLine(height: size.height, scene: scene, field: field)
        add(CGPoint(x: field.maxX + m.clearance, y: level), .right)
        add(CGPoint(x: field.minX - m.clearance - size.width, y: level), .left)
        return found
    }

    /// The y at which a piece beside the field is level with the flagged line, else with the
    /// caret, else with the middle of the field.
    private static func levelWithLine(height: CGFloat, scene: OverlayScene, field: CGRect) -> CGFloat {
        guard field.height > height else { return field.midY - height / 2 }
        let line = scene.flagged.first ?? scene.caret
        let wanted = (line?.midY ?? field.midY) - height / 2
        return clamp(wanted, field.minY, field.maxY - height)
    }

    /// The right end of the window's title bar: the band at the top of the window, above the
    /// field. A piece there stays inside the window; what lies above the window is not this
    /// app's, and nobody can be asked about it. Where the bar is high enough the piece keeps the
    /// usual room from the field; in a plain title bar it keeps what there is, and where the
    /// field reaches so far up that not even `leastStripRoom` is left, the title strip is no
    /// place at all.
    ///
    /// This is the one place where a piece may touch the edge of the display: a maximized window
    /// has its title bar there. A window whose field is not known has its title bar taken to be
    /// `titleStrip` high; a message, which is higher than that, stands out of it at the top.
    private static func stripCandidates(_ size: CGSize, _ scene: OverlayScene, _ m: Metrics) -> [Candidate] {
        guard let window = scene.window else { return [] }
        var y = window.maxY - m.titleStrip + max(0, (m.titleStrip - size.height) / 2)
        if let field = scene.field {
            y = min(max(y, field.maxY + m.clearance), window.maxY - size.height)
            guard y >= field.maxY + m.leastStripRoom else { return [] }
        }

        var found: [Candidate] = []
        let step = size.width + m.stepGap
        for k in 0..<max(1, m.stripSteps) {
            let x = window.maxX - m.stripInset - size.width - CGFloat(k) * step
            if x < window.minX { break }
            let frame = CGRect(x: x, y: y, width: size.width, height: size.height)
            guard scene.screen.contains(frame) else { continue }
            found.append(Candidate(frame: frame, place: .titleStrip))
        }
        return found
    }

    /// Spots inside a field that fills the display, for a message: away from the caret and the
    /// flagged lines, down the right edge from the top, then the two lower corners. Whether a
    /// spot holds text is for the caller to answer.
    private static func insideCandidates(_ size: CGSize, _ scene: OverlayScene, _ m: Metrics) -> [Candidate] {
        guard let text = textArea(of: scene, metrics: m) else { return [] }
        var region = text.intersection(scene.screen.insetBy(dx: m.margin, dy: m.margin))
        if let window = scene.window {
            region = region.intersection(window)
        }
        guard !region.isNull else { return [] }
        let inner = region.insetBy(dx: m.insideInset, dy: m.insideInset)
        guard inner.width >= size.width, inner.height >= size.height else { return [] }
        let bands = linesToKeepClear(scene, across: region)

        var found: [Candidate] = []
        func add(_ origin: CGPoint) {
            let frame = CGRect(origin: origin, size: size)
            guard contains(inner, frame),
                  !bands.contains(where: { $0.intersects(frame) }),
                  !found.contains(where: { $0.frame == frame })
            else { return }
            found.append(Candidate(frame: frame, place: .clearInside))
        }

        let step = size.height + m.stepGap
        for k in 0..<max(1, m.insideSteps) {
            add(CGPoint(x: inner.maxX - size.width, y: inner.maxY - size.height - CGFloat(k) * step))
        }
        add(CGPoint(x: inner.maxX - size.width, y: inner.minY))
        add(CGPoint(x: inner.minX, y: inner.minY))
        return found
    }

    /// The caret's line and the flagged lines, each with a line of room above and below, across
    /// the whole width: where the person is writing.
    private static func linesToKeepClear(_ scene: OverlayScene, across region: CGRect) -> [CGRect] {
        (scene.flagged + [scene.caret].compactMap { $0 }).map { line in
            let room = max(16, line.height) * 1.5
            return CGRect(x: region.minX, y: line.minY - room, width: region.width, height: line.height + 2 * room)
        }
    }

    /// The corners of the display, the lower right one first.
    static func screenCorners(_ size: CGSize, _ scene: OverlayScene, _ m: Metrics) -> [CGRect] {
        let area = scene.screen.insetBy(dx: m.margin, dy: m.margin)
        guard area.width >= size.width, area.height >= size.height else { return [] }
        let right = max(area.minX, area.maxX - size.width - 16)
        let left = min(area.maxX - size.width, area.minX + 16)
        let bottom = min(area.maxY - size.height, area.minY + 24)
        let top = max(area.minY, area.maxY - size.height - 24)
        return [CGPoint(x: right, y: bottom), CGPoint(x: right, y: top), CGPoint(x: left, y: bottom), CGPoint(x: left, y: top)]
            .map { CGRect(origin: $0, size: size) }
    }

    /// For a piece that has to be shown when nothing is known about the window: the first
    /// corner of the display that no other piece stands in.
    private static func screenCorner(_ size: CGSize, _ scene: OverlayScene, _ m: Metrics, _ keepOff: [CGRect]) -> Result? {
        let corners = screenCorners(size, scene, m)
        return (corners.first { isClear($0, of: keepOff, m) } ?? corners.first)
            .map { Result(frame: $0, place: .screenCorner, isClear: false) }
    }

    /// For a message that has to be shown although the field reaches every corner of the
    /// display and has no spot without text: the corner furthest from what is being written,
    /// the caret and the flagged words alike. Without a known field, the lower right corner.
    private static func lastResort(_ corners: [CGRect], _ scene: OverlayScene, _ m: Metrics) -> Result? {
        guard textArea(of: scene, metrics: m) != nil else {
            return corners.first.map { Result(frame: $0, place: .screenCorner, isClear: false) }
        }
        let written = scene.flagged + [scene.caret].compactMap { $0 }
        guard !written.isEmpty else {
            return corners.dropFirst().first.map { Result(frame: $0, place: .leastText, isClear: false) }
        }
        func room(_ corner: CGRect) -> CGFloat {
            written.map { distance(corner, $0) }.min() ?? 0
        }
        // `max(by:)` keeps the first of equals, and the corners are listed with the lower right
        // one first: among corners equally far, that one is taken.
        let furthest = corners.max { room($0) < room($1) }
        return furthest.map { Result(frame: $0, place: .leastText, isClear: false) }
    }

    // MARK: - Suggestion card

    /// The card with the corrected sentence. `trigger` is what the pointer is on: an underlined
    /// word, or the badge.
    ///
    /// It goes entirely outside the field: above it when the display has the room, else below,
    /// else beside it, near the trigger. It covers neither the trigger nor any of `keepOff` (the
    /// badge, when the trigger is a word): a click meant for the badge never lands on the card.
    ///
    /// A field too large to go around (no side has the room, or the card would open further than
    /// `cardReach` from the trigger) gets the card right above or below the flagged line, on the
    /// side where less lies under it (below when both are equal); when the display has room on
    /// neither side of the line, beside the word.
    ///
    /// Nil only when the display is smaller than the card.
    public static func card(
        size: CGSize,
        trigger: CGRect,
        scene: OverlayScene,
        metrics m: Metrics = .card,
        keepOff: [CGRect] = [],
        occupancy: (CGRect, Scrutiny) -> Occupancy
    ) -> Result? {
        let area = scene.screen.insetBy(dx: m.margin, dy: m.margin)
        guard area.width >= size.width, area.height >= size.height else { return nil }
        // The trigger is kept clear on its own account.
        let others = keepOff.filter { $0 != trigger }

        if let keep = scene.field ?? scene.window {
            let triggerIsOutside = !keep.intersects(trigger)
            for side in sidesInOrder(trigger: trigger, around: keep) {
                if let frame = cardFrame(size, side, trigger, keep, others, area, m, alignRight: triggerIsOutside),
                   distance(frame, trigger) <= m.cardReach
                {
                    return Result(frame: frame, place: side, isClear: true)
                }
            }
        }

        let x = clamp(trigger.minX - 6, area.minX, area.maxX - size.width)
        // In a terminal the card keeps off every row of the line that is typed, as long as it stays near the trigger.
        var flagged = trigger
        if let line = scene.line?.frame, line.union(trigger).height <= m.cardReach { flagged = line.union(trigger) }
        // In a terminal the badge may stand right there as well: the card goes on past it.
        let below = past(
            others, CGRect(x: x, y: flagged.minY - m.lineGap - size.height, width: size.width, height: size.height), .below, m, room: m.lineGap
        )
        let above = past(others, CGRect(x: x, y: flagged.maxY + m.lineGap, width: size.width, height: size.height), .above, m, room: m.lineGap)
        let belowFits = contains(area, below)
        let aboveFits = contains(area, above)
        switch (belowFits, aboveFits) {
        case (true, true):
            let counts = amountCovered(below, above, occupancy)
            let frame = counts.first <= counts.second ? below : above
            return Result(frame: frame, place: .leastText, isClear: false)
        case (true, false):
            return Result(frame: below, place: .leastText, isClear: false)
        case (false, true):
            return Result(frame: above, place: .leastText, isClear: false)
        case (false, false):
            return Result(frame: besideTheTrigger(size, trigger, others, area, m), place: .leastText, isClear: false)
        }
    }

    /// For a display with room neither above nor below the flagged line: right of the word, else
    /// left of it, level with it. Only when that fails too is the card pushed onto the display
    /// from below the word, which then lies under it.
    private static func besideTheTrigger(_ size: CGSize, _ trigger: CGRect, _ others: [CGRect], _ area: CGRect, _ m: Metrics) -> CGRect {
        let y = clamp(trigger.midY - size.height / 2, area.minY, area.maxY - size.height)
        let right = past(others, CGRect(x: trigger.maxX + m.lineGap, y: y, width: size.width, height: size.height), .right, m, room: m.lineGap)
        if contains(area, right) { return right }
        let left = past(
            others, CGRect(x: trigger.minX - m.lineGap - size.width, y: y, width: size.width, height: size.height), .left, m, room: m.lineGap
        )
        if contains(area, left) { return left }
        return CGRect(
            x: clamp(trigger.minX - 6, area.minX, area.maxX - size.width),
            y: clamp(trigger.minY - m.lineGap - size.height, area.minY, area.maxY - size.height),
            width: size.width,
            height: size.height
        )
    }

    private static func sidesInOrder(trigger: CGRect, around keep: CGRect) -> [Place] {
        if trigger.minY >= keep.maxY - 1 { return [.above, .below, .right, .left] }
        if trigger.maxY <= keep.minY + 1 { return [.below, .above, .right, .left] }
        if trigger.minX >= keep.maxX - 1 { return [.right, .above, .below, .left] }
        if trigger.maxX <= keep.minX + 1 { return [.left, .above, .below, .right] }
        return [.above, .below, .right, .left]
    }

    private static func cardFrame(
        _ size: CGSize,
        _ side: Place,
        _ trigger: CGRect,
        _ keep: CGRect,
        _ others: [CGRect],
        _ area: CGRect,
        _ m: Metrics,
        alignRight: Bool
    ) -> CGRect? {
        var frame = CGRect(origin: .zero, size: size)
        switch side {
        case .above, .below:
            let wantedX = alignRight ? trigger.maxX - size.width : trigger.minX - 6
            frame.origin.x = clamp(wantedX, area.minX, area.maxX - size.width)
            frame.origin.y = side == .above
                ? max(keep.maxY, trigger.maxY) + m.clearance
                : min(keep.minY, trigger.minY) - m.clearance - size.height
        case .right, .left:
            frame.origin.y = clamp(trigger.midY - size.height / 2, area.minY, area.maxY - size.height)
            frame.origin.x = side == .right
                ? max(keep.maxX, trigger.maxX) + m.clearance
                : min(keep.minX, trigger.minX) - m.clearance - size.width
        default:
            return nil
        }
        // Another piece in the way (the badge above the box, when the card opens from a word):
        // the card goes on past it, in the direction it was going.
        frame = past(others, frame, side, m, room: m.clearance)
        guard contains(area, frame),
              !others.contains(where: { $0.intersects(frame) })
        else { return nil }
        return frame
    }

    /// The card moved on in the direction it opens in, until none of the other pieces is in its way.
    private static func past(_ others: [CGRect], _ frame: CGRect, _ side: Place, _ m: Metrics, room: CGFloat) -> CGRect {
        var frame = frame
        // One after the other: behind the first there may be a second.
        for _ in others {
            for other in others where other.insetBy(dx: -m.pieceGap, dy: -m.pieceGap).intersects(frame) {
                switch side {
                case .above: frame.origin.y = other.maxY + room
                case .below: frame.origin.y = other.minY - room - frame.height
                case .right: frame.origin.x = other.maxX + room
                default: frame.origin.x = other.minX - room - frame.width
                }
            }
        }
        return frame
    }

    /// How much lies under each of two places, looked at in six small spots each. The spots are
    /// asked in turns, so that a caller who runs out of time has still treated both alike.
    private static func amountCovered(
        _ first: CGRect,
        _ second: CGRect,
        _ occupancy: (CGRect, Scrutiny) -> Occupancy
    ) -> (first: Int, second: Int) {
        var counts = (first: 0, second: 0)
        let a = spots(in: first)
        let b = spots(in: second)
        for index in a.indices {
            if occupancy(a[index], .isItFree) != .free { counts.first += 1 }
            if occupancy(b[index], .isItFree) != .free { counts.second += 1 }
        }
        return counts
    }

    static func spots(in frame: CGRect) -> [CGRect] {
        var result: [CGRect] = []
        for row in 0..<2 {
            for column in 0..<3 {
                let center = CGPoint(
                    x: frame.minX + frame.width * (CGFloat(column) + 0.5) / 3,
                    y: frame.minY + frame.height * (CGFloat(row) + 0.5) / 2
                )
                result.append(CGRect(x: center.x - 8, y: center.y - 5, width: 16, height: 10))
            }
        }
        return result
    }

    // MARK: - Helpers

    /// The shortest way between two rectangles; zero when they touch or overlap.
    public static func distance(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let dx = max(0, max(a.minX - b.maxX, b.minX - a.maxX))
        let dy = max(0, max(a.minY - b.maxY, b.minY - a.maxY))
        return (dx * dx + dy * dy).squareRoot()
    }

    private static func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
        high < low ? low : min(max(value, low), high)
    }

    /// `CGRect.contains` with half a point of tolerance: frames from other apps come in fractions.
    private static func contains(_ outer: CGRect, _ inner: CGRect) -> Bool {
        outer.insetBy(dx: -0.5, dy: -0.5).contains(inner)
    }
}

/// Keeps the red underlines and the tint behind a sentence on the line they belong to.
public enum UnderlineGeometry {
    /// A rectangle higher than this is not one line of ordinary text.
    public static let tallestLine: CGFloat = 44

    /// The rectangles that may be drawn. An app can answer the question "where is this word" with
    /// a rectangle that spans two lines (a word that wraps) or a whole paragraph (when it only
    /// knows the frame of the paragraph). An underline under that would sit under the wrong line
    /// and run across the full width, and the tint would lie over lines that are fine. Such a
    /// rectangle is left out.
    ///
    /// - Parameters:
    ///   - caret: its height is the height of a line here, when known.
    ///   - field: the part of the field that can be seen now. A word that is no longer in it
    ///     (the field was scrolled or has shrunk since the word was measured) is left out.
    public static func drawable(
        spans: [CGRect],
        sentence: [CGRect],
        caret: CGRect?,
        within field: CGRect? = nil
    ) -> (spans: [CGRect], sentence: [CGRect]) {
        let limit: CGFloat
        if let caret = OverlayScene.usable(caret, least: 0), caret.height >= 8 {
            limit = max(14, caret.height * 1.6)
        } else {
            limit = tallestLine
        }
        let visible = OverlayScene.usable(field, least: 10)?.insetBy(dx: -4, dy: -4)
        func isOneLine(_ rect: CGRect) -> Bool {
            guard let r = OverlayScene.usable(rect, least: 1) else { return false }
            if let visible, !visible.intersects(r) { return false }
            return r.width >= 2 && r.height >= 4 && r.height <= limit
        }
        let goodSpans = spans.filter(isOneLine)
        // A tint only where one of the underlined words is.
        let goodSentence = sentence.filter { line in
            isOneLine(line) && goodSpans.contains { $0.minY < line.maxY && $0.maxY > line.minY }
        }
        return (goodSpans, goodSentence)
    }
}
