import Foundation

/// The places for the badge in a terminal, where the whole window is text and only what is written says which ground is free.
///
/// The badge goes where the person looks: level with the line that is typed, right of everything written there, else just below
/// it or just above it, else a row or two further. It is higher than a row, so the rows next to it have to be empty at that
/// place as well. What is empty beside the line is where its next words go, but the badge leaves with the first key, before the
/// letter is there (`SignBoard.key`), and with everything a program writes under it (`TypedLineWatch`).
extension OverlayPlacement {
    /// Room beside what is written.
    static let roomBesideWords: CGFloat = 14
    /// Room beside the cursor, which stands behind the line and is as wide as a letter (`TypedLinePlace.cursorRoom`).
    static let roomBesideTheCursor: CGFloat = 4
    /// Room above or below the row of the line, where the underline is.
    static let roomBelowTheLine: CGFloat = 3
    /// How many full rows may lie between the line and the badge.
    static let rowsPassedOver = 2
    /// A place further from the line than this is tried after the closer ones.
    static let closeToTheLine: CGFloat = 160

    /// In the order they are tried. All of them are free of everything written there.
    static func candidatesByTheLine(size: CGSize, line: TypedLinePlace, metrics m: Metrics, keepOff: [CGRect]) -> [Candidate] {
        guard let written = line.written, let first = line.rows.first, let last = line.rows.last else { return [] }
        let area = written.area.insetBy(dx: m.margin, dy: 0)
        guard area.width >= size.width, area.height >= size.height else { return [] }

        var others = keepOff.map { $0.insetBy(dx: -m.pieceGap, dy: -m.pieceGap) }
        let behind = max(roomBesideWords, line.cursorRoom + roomBesideTheCursor)
        others.append(CGRect(x: last.minX, y: last.minY, width: last.width + behind, height: last.height))
        if last.maxX + behind > area.maxX {
            // No room for the cursor behind the line: it stands at the beginning of the next row, or will.
            others.append(CGRect(x: written.area.minX, y: last.minY - last.height, width: m.margin + behind, height: last.height))
        }
        let word = (line.flagged.first ?? last).minX
        func level(with row: CGRect) -> CGFloat { min(max(row.midY - size.height / 2, area.minY), area.maxY - size.height) }
        var spots = [(x: last.maxX + behind, y: level(with: last))]
        for rows in 0...rowsPassedOver {
            let further = CGFloat(rows) * first.height
            spots.append((word, last.minY - roomBelowTheLine - size.height - further))
            spots.append((word, first.maxY + roomBelowTheLine + further))
        }
        if line.rows.count > 1 { spots.append((first.maxX + roomBesideWords, level(with: first))) }

        var found: [Candidate] = []
        for spot in spots where spot.y >= area.minY && spot.y + size.height <= area.maxY {
            let band = CGRect(x: area.minX, y: spot.y, width: area.width, height: size.height)
            let taken = written.ink.map { $0.insetBy(dx: -roomBesideWords, dy: 0) } + others
            let free = gaps(in: band, without: taken).filter { $0.upperBound - $0.lowerBound >= size.width }
            // In each gap the spot nearest to the one wanted, and of the gaps the nearest two.
            let nearest = free.map { min(max(spot.x, $0.lowerBound), $0.upperBound - size.width) }
                .sorted { abs($0 - spot.x) < abs($1 - spot.x) }.prefix(2)
            found += nearest.map { Candidate(frame: CGRect(x: $0, y: spot.y, width: size.width, height: size.height), place: .besideTheLine) }
        }
        func isClose(_ candidate: Candidate) -> Bool {
            line.rows.contains { distance($0, candidate.frame) <= closeToTheLine }
        }
        return found.filter(isClose) + found.filter { !isClose($0) }
    }

    /// The stretches of a band that none of the rectangles reaches into.
    private static func gaps(in band: CGRect, without taken: [CGRect]) -> [ClosedRange<CGFloat>] {
        var gaps: [ClosedRange<CGFloat>] = []
        var from = band.minX
        for rect in taken.filter({ $0.intersects(band) }).sorted(by: { $0.minX < $1.minX }) {
            if rect.minX > from { gaps.append(from...rect.minX) }
            from = max(from, rect.maxX)
        }
        if from < band.maxX { gaps.append(from...band.maxX) }
        return gaps
    }
}
