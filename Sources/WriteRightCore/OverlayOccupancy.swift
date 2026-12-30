import Foundation

/// The parts of the question "what lies under this place?" that need no other app: which kinds of
/// element count as empty ground, which points of a place are looked at, and how long the looking
/// may take. The asking itself is done by the app, through Accessibility, and reads the kind of
/// an element only (its role), never its content.
public enum OverlayGround {
    /// Kinds of element that are ground: a piece over them hides nothing. A point where one of
    /// these is the innermost element holds no button and no text.
    static let groundRoles: Set<String> = [
        "AXWindow", "AXGroup", "AXScrollArea", "AXSplitGroup", "AXToolbar", "AXLayoutArea",
        "AXLayoutItem", "AXList", "AXOutline", "AXTable", "AXRow", "AXColumn", "AXCell", "AXGrid",
        "AXBrowser", "AXWebArea", "AXTabGroup", "AXApplication", "AXDrawer", "AXSheet",
    ]

    /// Kinds of element that hold text somebody can edit.
    static let editableRoles: Set<String> = [
        "AXTextField", "AXTextArea", "AXComboBox",
    ]

    /// What the innermost element at a point means for a piece that would cover it.
    ///
    /// - Parameters:
    ///   - role: its Accessibility role; nil when the app did not answer.
    ///   - insideField: the point lies within the text field that is being typed in.
    public static func occupancy(role: String?, insideField: Bool) -> Occupancy {
        guard let role else {
            // Not known is not free.
            return insideField ? .text : .content
        }
        if groundRoles.contains(role) {
            return .free
        }
        // Inside the field everything that is not ground is part of what was written: a run of
        // text, a link, a picture of an emoji.
        if insideField || editableRoles.contains(role) {
            return .text
        }
        return .content
    }

    /// The points of a place that are looked at: a grid that reaches to two points from every
    /// edge, with no two neighbours further apart than `sampleSpacing`, and the middle. The
    /// middle comes first, then the four corners: something that reaches in from a side is found
    /// with few questions. A small spot is looked at in its middle only.
    ///
    /// The first version looked at the middle and at four points halfway to the corners, which
    /// left the outer quarter on every side unseen: 13 points of a badge, 52 of a message.
    public static func samplePoints(in frame: CGRect) -> [CGPoint] {
        let center = CGPoint(x: frame.midX, y: frame.midY)
        guard frame.width > 24, frame.height > 14 else { return [center] }
        func line(from low: CGFloat, to high: CGFloat) -> [CGFloat] {
            let count = max(3, Int(((high - low) / sampleSpacing).rounded(.up)) + 1)
            return (0..<count).map { low + (high - low) * CGFloat($0) / CGFloat(count - 1) }
        }
        let xs = line(from: frame.minX + sampleInset, to: frame.maxX - sampleInset)
        let ys = line(from: frame.minY + sampleInset, to: frame.maxY - sampleInset)
        var corners: [CGPoint] = []
        var others: [CGPoint] = []
        for (row, y) in ys.enumerated() {
            for (column, x) in xs.enumerated() {
                let point = CGPoint(x: x, y: y)
                if point == center { continue }
                let isCorner = (row == 0 || row == ys.count - 1) && (column == 0 || column == xs.count - 1)
                if isCorner { corners.append(point) } else { others.append(point) }
            }
        }
        return [center] + corners + others
    }

    static let sampleSpacing: CGFloat = 48
    static let sampleInset: CGFloat = 2

    /// The worst of several answers: one point with text makes the whole place text.
    public static func worst(_ answers: [Occupancy]) -> Occupancy {
        if answers.contains(.text) { return .text }
        if answers.contains(.content) { return .content }
        return .free
    }

    /// The part of a text element that can be seen. A text view inside a scroll view reports the
    /// frame of its whole document, which reaches far above and below the window; what counts for
    /// placing anything is the part inside the scroll view and the window. Nil when nothing of it
    /// is on screen.
    public static func visiblePart(of element: CGRect, clippedBy clips: [CGRect?]) -> CGRect? {
        var visible = element.standardized
        for clip in clips {
            guard let clip, !clip.isNull, !clip.isInfinite else { continue }
            visible = visible.intersection(clip.standardized)
            if visible.isNull { return nil }
        }
        return visible.width > 0 && visible.height > 0 ? visible : nil
    }
}

/// The time one placement may spend asking another app. Each question gets a short time to be
/// answered in; when the whole budget is used up, every further place counts as occupied.
public struct ProbeBudget: Equatable, Sendable {
    public let startedAt: TimeInterval
    public let limit: TimeInterval
    /// The longest one question may take.
    public let longestCall: TimeInterval

    public init(startedAt: TimeInterval, limit: TimeInterval = 0.040, longestCall: TimeInterval = 0.015) {
        self.startedAt = startedAt
        self.limit = limit
        self.longestCall = longestCall
    }

    public func remaining(at now: TimeInterval) -> TimeInterval {
        max(0, limit - (now - startedAt))
    }

    public func isSpent(at now: TimeInterval) -> Bool {
        remaining(at: now) <= 0
    }

    /// How long the next question may take: what is left of the budget, at most `longestCall`,
    /// and never so short that an app that answers at once would be cut off.
    public func callTimeout(at now: TimeInterval) -> TimeInterval {
        min(longestCall, max(0.003, remaining(at: now)))
    }
}
