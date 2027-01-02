import AppKit

/// The picture in the menu bar: the mark of the app icon, a check with the text cursor after it,
/// as a template image. macOS colours a template image itself, so it is right on a light and on a
/// dark menu bar and while the menu is open.
///
/// The mark is the same in all states. While WriteRight is not working, the mark is drawn
/// faint and carries a badge at its lower right, at full strength:
/// - working: the check and the cursor;
/// - permission or language model missing: the faint mark with a warning triangle, and the menu says which;
/// - switched off: the faint mark with a pause sign.
/// These are the signs the window uses for these states. The pictures differ in shape and in
/// strength, never in colour, and each picture has a spoken description that names its state.
///
/// A sign standing in place of the check was tried first. Next to the cursor it read as a letter
/// pair ("AI", "OI"), so the sign became a badge and the mark stays whole.
///
/// The image carries one bitmap for ordinary and one for Retina screens. Each is drawn for its own
/// pixel grid: the stem of the cursor and all level edges lie on whole pixels.
public enum MenuBarIcon {
    public enum State: CaseIterable, Sendable {
        case active
        case needsPermission
        /// The language model is not there, or could not be started: sentences are not checked until somebody clicks. An automatic update
        /// opens no window, so a Lite copy that only had a model of an earlier version shows it here.
        case needsModel
        case paused
    }

    public static func state(isEnabled: Bool, accessibilityGranted: Bool, model: LlamaServerState) -> State {
        if !isEnabled { return .paused }
        if !accessibilityGranted { return .needsPermission }
        switch model {
        case .noModel, .failed: return .needsModel
        case .stopped, .downloading, .starting, .preparing, .ready: return .active
        }
    }

    /// In points. The menu bar is 24 points high.
    public static let size = NSSize(width: 19, height: 16)

    /// How strongly the mark is drawn while WriteRight is not working. The badge is always at 1.
    static let faintMark: CGFloat = 0.5

    /// What VoiceOver says for the picture.
    public static func spokenDescription(for state: State) -> String {
        switch state {
        case .active: return "WriteRight, active"
        case .needsPermission: return "WriteRight, needs permission"
        case .needsModel: return "WriteRight, language model not running"
        case .paused: return "WriteRight, paused"
        }
    }

    public static func image(for state: State) -> NSImage {
        let image = NSImage(size: size)
        for scale in [1, 2] {
            image.addRepresentation(bitmap(for: state, scale: scale))
        }
        image.isTemplate = true
        image.accessibilityDescription = spokenDescription(for: state)
        return image
    }

    /// One rendition, `scale` pixels to the point. Black on clear: only shape and strength count.
    static func bitmap(for state: State, scale: Int) -> NSBitmapImageRep {
        let width = Int(size.width) * scale, height = Int(size.height) * scale
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        // y down, one unit = one point
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))

        let mark = Mark(pixelsPerPoint: CGFloat(scale))
        let badge: Mark.Badge?
        switch state {
        case .active: badge = nil
        case .needsPermission, .needsModel: badge = mark.warning
        case .paused: badge = mark.pause
        }

        // The two shapes are filled as one path, so where they are faint they do not add up.
        ctx.setFillColor(CGColor(gray: 0, alpha: badge == nil ? 1 : faintMark))
        ctx.addPath(mark.cursor)
        ctx.addPath(mark.check)
        ctx.fillPath(using: .winding)

        if let badge {
            // Room around the badge: nothing of the mark touches it.
            ctx.saveGState()
            ctx.setBlendMode(.clear)
            for part in badge.room {
                ctx.addPath(part)
                ctx.fillPath(using: .winding)
            }
            ctx.restoreGState()
            ctx.setFillColor(CGColor(gray: 0, alpha: 1))
            ctx.addPath(badge.sign)
            ctx.fillPath(using: .evenOdd)
        }

        let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
        rep.size = size
        return rep
    }
}

/// The shapes of the mark for one pixel grid, in points with y pointing down.
struct Mark {
    /// A sign at the lower right of the mark.
    struct Badge {
        /// The sign: a filled shape with its symbol cut out of it (fill with the even-odd rule).
        let sign: CGPath
        /// What is taken away from the mark before the sign is drawn: the sign itself, a margin
        /// around it, and what would be left of the cursor beside and below it. Each part is
        /// cleared by itself; as one path their overlaps would cancel out.
        let room: [CGPath]
    }

    /// The square the badges stand in: the lower right corner of the picture, one point in from
    /// its edges.
    static let badgeSide: CGFloat = 8
    static var badgeBox: CGRect {
        CGRect(x: MenuBarIcon.size.width - 1 - badgeSide, y: MenuBarIcon.size.height - 1 - badgeSide,
               width: badgeSide, height: badgeSide)
    }
    /// Clear space between a badge and the mark.
    static let badgeMargin: CGFloat = 1

    let cursor: CGPath
    let check: CGPath
    /// A triangle with an exclamation mark cut out of it.
    let warning: Badge
    /// A disc with the two bars of a pause sign cut out of it.
    let pause: Badge

    init(pixelsPerPoint k: CGFloat) {
        func whole(_ v: CGFloat) -> CGFloat { (v * k).rounded() / k }
        func pixels(_ v: CGFloat, atLeast minimum: CGFloat = 1) -> CGFloat { max(minimum, (v * k).rounded()) / k }
        let canvas = MenuBarIcon.size

        // The cursor: a slim stem that opens into two short flares at each end.
        let top: CGFloat = 1, bottom = canvas.height - 1
        let stem = max(1, (1.5 * k).rounded(.down)) / k         // one pixel, three on a Retina screen
        let beyond = pixels(1.5, atLeast: 2)                    // how far a flare reaches past the stem
        let tip = pixels(1)                                     // thickness of a flare at its end

        // The check stands a little inside the height of the cursor and is the heavier of the two.
        let inset = pixels(1.5)
        let capTop = top + inset, baseline = bottom - inset
        let leftTop = whole(capTop + (baseline - capTop) * 0.5)
        let gap = beyond + 0.75                                 // a flare ends short of the check

        let probe = Mark.checkOutline(capTop: capTop, baseline: baseline, leftTop: leftTop, footX: 0)
        let checkWidth = probe.right - probe.left
        let width = checkWidth + gap + stem + beyond
        let stemLeft = whole((canvas.width - width) / 2 + checkWidth + gap)
        let placed = Mark.checkOutline(capTop: capTop, baseline: baseline, leftTop: leftTop,
                                       footX: stemLeft - gap - probe.right)
        check = placed.path
        cursor = Mark.cursorOutline(x: stemLeft + stem / 2, top: top, bottom: bottom, stem: stem,
                                    reach: stem / 2 + beyond, tip: tip, sweep: 2, dip: k >= 2 ? 0.35 : 0, radius: 0.35)

        // The badges. Both stand in the same square, and both cut the cursor off at the same
        // height, so the mark behind them is the same picture in either state.
        let box = Mark.badgeBox
        let margin = Mark.badgeMargin
        let cursorLeft = stemLeft - beyond
        func room(around outline: CGPath) -> [CGPath] {
            [
                outline,
                outline.copy(strokingWithWidth: 2 * margin, lineCap: .round, lineJoin: .round, miterLimit: 4),
                // the cursor ends level, a margin above the badge
                CGPath(rect: CGRect(x: cursorLeft - margin, y: box.minY - margin,
                                    width: canvas.width - cursorLeft + margin, height: canvas.height - box.minY + margin),
                       transform: nil)
            ]
        }

        // the triangle: one point wider than the square, so that its middle falls on the middle
        // of a pixel and the exclamation mark, one pixel wide there, stands on its axis
        let bar = pixels(1)                                     // one pixel, two on a Retina screen
        let base = CGRect(x: box.minX - 1, y: box.minY, width: box.width + 1, height: box.height)
        let barLeft = whole(base.midX - bar / 2)
        let axis = barLeft + bar / 2
        let triangle = Mark.roundedPolygon([
            CGPoint(x: axis, y: base.minY - 0.8),               // the rounding takes the top back down
            CGPoint(x: base.maxX, y: base.maxY),
            CGPoint(x: base.minX, y: base.maxY)
        ], radii: [0.9, 0.9, 0.9])
        let dotTop = whole(base.maxY - 1) - bar
        let barTop = whole(base.minY + 2.5)
        let warningSign = CGMutablePath()
        warningSign.addPath(triangle)
        warningSign.addRect(CGRect(x: barLeft, y: barTop, width: bar, height: whole(dotTop - 1 / k) - barTop))
        warningSign.addRect(CGRect(x: barLeft, y: dotTop, width: bar, height: bar))
        warning = Badge(sign: warningSign, room: room(around: triangle))

        // the disc and its two bars; the space between the bars is chosen so that they sit on
        // whole pixels with the same margin on either side
        let disc = CGMutablePath()
        disc.addEllipse(in: box)
        let pauseBar = stem                                     // as wide as the stem of the cursor
        var between = pixels(2)
        if Int(((box.width - 2 * pauseBar - between) * k).rounded()) % 2 != 0 { between += 1 / k }
        let barsLeft = box.minX + (box.width - 2 * pauseBar - between) / 2
        let barsTop = whole(box.minY + box.height * 0.28), barsHeight = box.height - 2 * (barsTop - box.minY)
        let pauseSign = CGMutablePath()
        pauseSign.addPath(disc)
        for x in [barsLeft, barsLeft + pauseBar + between] {
            pauseSign.addRect(CGRect(x: x, y: barsTop, width: pauseBar, height: barsHeight))
        }
        pause = Badge(sign: pauseSign, room: room(around: disc))
    }

    /// The check, drawn like a letter: both strokes are cut level at the top and it stands on a
    /// small flat foot. `footX` is the left end of the foot.
    static func checkOutline(capTop: CGFloat, baseline: CGFloat, leftTop: CGFloat, footX: CGFloat)
        -> (path: CGPath, left: CGFloat, right: CGFloat) {
        let weight: CGFloat = 2.2, foot: CGFloat = 0.8
        let rise: CGFloat = 58 * .pi / 180, fall: CGFloat = 52 * .pi / 180     // the long and the short stroke
        let runR = 1 / tan(rise), runL = 1 / tan(fall)
        let wideR = weight / sin(rise), wideL = weight / sin(fall)
        let xl = footX, xr = footX + foot
        let hR = baseline - capTop, hL = baseline - leftTop
        let inner = (wideL + wideR - foot) / (runR + runL)      // height of the inner corner above the foot
        let pts = [
            CGPoint(x: xl - runL * hL, y: leftTop),
            CGPoint(x: xl - runL * hL + wideL, y: leftTop),
            CGPoint(x: xl + wideL - runL * inner, y: baseline - inner),
            CGPoint(x: xr + runR * hR - wideR, y: capTop),
            CGPoint(x: xr + runR * hR, y: capTop),
            CGPoint(x: xr, y: baseline),
            CGPoint(x: xl, y: baseline)
        ]
        return (roundedPolygon(pts, radii: [0.35, 0.35, 0.1, 0.35, 0.35, 0.35, 0.35]), pts[0].x, pts[4].x)
    }

    /// The I-beam. One quarter is described and mirrored three times.
    static func cursorOutline(x: CGFloat, top: CGFloat, bottom: CGFloat, stem: CGFloat, reach f: CGFloat,
                              tip t: CGFloat, sweep g: CGFloat, dip d: CGFloat, radius rc: CGFloat) -> CGPath {
        typealias Segment = (CGPoint, CGPoint, CGPoint, CGPoint)
        let h = stem / 2
        let kappa: CGFloat = 0.5523
        func L(_ u: CGFloat, _ v: CGFloat) -> CGPoint { CGPoint(x: u, y: v) }
        // from the notch out along the flare and back in to the stem;
        // u = distance from the middle of the stem, v = distance from the end of the cursor
        let quarter: [Segment] = [
            (L(0, d), L(0.22 * f, 0.1 * d), L(0.55 * f, 0), L(f - rc, 0)),
            (L(f - rc, 0), L(f - rc + kappa * rc, 0), L(f, rc - kappa * rc), L(f, rc)),
            (L(f, rc), L(f, rc), L(f, t - rc), L(f, t - rc)),
            (L(f, t - rc), L(f, t - rc + kappa * rc), L(f - rc + kappa * rc, t), L(f - rc, t)),
            (L(f - rc, t), L(h + (1 - kappa) * (f - rc - h), t), L(h, t + (1 - kappa) * g), L(h, t + g))
        ]
        let p = CGMutablePath()
        func add(_ place: (CGPoint) -> CGPoint, backwards: Bool, first: Bool = false) {
            let segments: [Segment] = backwards ? quarter.reversed().map { ($0.3, $0.2, $0.1, $0.0) } : quarter
            for (i, sg) in segments.enumerated() {
                if i == 0 { if first { p.move(to: place(sg.0)) } else { p.addLine(to: place(sg.0)) } }
                p.addCurve(to: place(sg.3), control1: place(sg.1), control2: place(sg.2))
            }
        }
        add({ CGPoint(x: x + $0.x, y: top + $0.y) }, backwards: false, first: true)
        add({ CGPoint(x: x + $0.x, y: bottom - $0.y) }, backwards: true)
        add({ CGPoint(x: x - $0.x, y: bottom - $0.y) }, backwards: false)
        add({ CGPoint(x: x - $0.x, y: top + $0.y) }, backwards: true)
        p.closeSubpath()
        return p
    }

    /// A closed polygon with every corner rounded.
    static func roundedPolygon(_ pts: [CGPoint], radii: [CGFloat]) -> CGPath {
        let p = CGMutablePath()
        let n = pts.count
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        p.move(to: mid(pts[n - 1], pts[0]))
        for i in 0..<n {
            let c = pts[i], next = pts[(i + 1) % n], prev = pts[(i + n - 1) % n]
            let v1 = CGPoint(x: prev.x - c.x, y: prev.y - c.y), v2 = CGPoint(x: next.x - c.x, y: next.y - c.y)
            let l1 = hypot(v1.x, v1.y), l2 = hypot(v2.x, v2.y)
            let half = acos(max(-1, min(1, (v1.x * v2.x + v1.y * v2.y) / (l1 * l2)))) / 2
            // keep the arc inside half of each neighbouring edge
            let limit = min(l1, l2) / 2 * tan(half)
            p.addArc(tangent1End: c, tangent2End: mid(c, next), radius: min(radii[i], limit))
        }
        p.closeSubpath()
        return p
    }
}
