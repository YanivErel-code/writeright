import Foundation

/// Where the line somebody types in a terminal stands on screen, in AppKit screen coordinates.
public struct TypedLinePlace: Equatable, Sendable {
    /// The flagged words. One that goes over the end of a row is two rectangles.
    public let flagged: [CGRect]
    /// The line itself, a rectangle for each row, from the top down.
    public let rows: [CGRect]
    /// What is written around it. Nil when that could not be found out: then nothing is put there.
    public let written: WrittenGround?
    /// The place of its first letter in the text of the terminal.
    public let start: Int
    /// How far the cursor behind the line reaches from its last letter.
    public let cursorRoom: CGFloat

    public init(flagged: [CGRect], rows: [CGRect], written: WrittenGround?, start: Int = 0, cursorRoom: CGFloat = 0) {
        self.flagged = flagged
        self.rows = rows
        self.written = written
        self.start = start
        self.cursorRoom = cursorRoom
    }

    /// All rows of the line together.
    public var frame: CGRect { rows.reduce(CGRect.null) { $0.union($1) } }

    /// True while the signs that were put there are still right: the line and its flagged words are where they were, and
    /// nothing was written under a badge that stands beside it.
    /// - Parameters:
    ///   - now: the same line as it is found now, nil when it is not.
    ///   - badge: where the badge is. One in the title bar has nothing to do with the text.
    public func stillHolds(_ now: TypedLinePlace?, badge: CGRect?) -> Bool {
        guard let now, Self.areSame(rows, now.rows), Self.areSame(flagged, now.flagged) else { return false }
        guard let badge, let written, written.area.contains(badge) else { return true }
        return now.written?.isFree(badge) == true
    }

    private static func areSame(_ first: [CGRect], _ second: [CGRect]) -> Bool {
        first.count == second.count && zip(first, second).allSatisfy(FieldWatch.isSame)
    }
}

/// A part of a terminal's window of which it is known where something is written. Everywhere else in it the ground is free.
public struct WrittenGround: Equatable, Sendable {
    /// The part that was looked at. Nothing is said about the rest of the window.
    public let area: CGRect
    /// What is written there, in pieces of a row each. Of a line that is drawn through a row, only the stroke itself.
    public let ink: [CGRect]

    public init(area: CGRect, ink: [CGRect]) {
        self.area = area
        self.ink = ink
    }

    public func isFree(_ frame: CGRect) -> Bool {
        area.contains(frame) && !ink.contains { $0.intersects(frame) }
    }

    /// Nil for a point outside the part that was looked at.
    public func isWritten(at point: CGPoint) -> Bool? {
        area.contains(point) ? ink.contains { $0.contains(point) } : nil
    }
}
