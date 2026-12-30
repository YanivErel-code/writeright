import AppKit

/// The picture in the menu bar: the mark of the app icon, a check with the text cursor after it,
/// as a template image. macOS colours a template image itself, so it is right on a light and on a
/// dark menu bar and while the menu is open.
///
/// The three states differ in shape, not in colour, and use the signs the window uses for them:
/// - working: the check and the cursor;
/// - permission missing: a warning triangle in place of the check;
/// - switched off: a pause sign in place of the check.
///
/// The image carries one bitmap for ordinary and one for Retina screens. Each is drawn for its own
/// pixel grid: the stem of the cursor and all level edges lie on whole pixels.
public enum MenuBarIcon {
    public enum State: CaseIterable, Sendable {
        case active
        case needsPermission
        case paused
    }

    /// In points. The menu bar is 24 points high and its pictures are 16 to 18 points.
    public static let size = NSSize(width: 18, height: 16)

    public static func image(for state: State) -> NSImage {
        let image = NSImage(size: size)
        for scale in [1, 2] {
            image.addRepresentation(bitmap(for: state, scale: scale))
        }
        image.isTemplate = true
        return image
    }

    /// One rendition, `scale` pixels to the point. Black on clear: only the shape counts.
    static func bitmap(for state: State, scale: Int) -> NSBitmapImageRep {
        let width = Int(size.width) * scale, height = Int(size.height) * scale
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        // y down, one unit = one point
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        ctx.setStrokeColor(CGColor(gray: 0, alpha: 1))

        let mark = Mark(pixelsPerPoint: CGFloat(scale))
        ctx.addPath(mark.cursor)
        ctx.fillPath()
        switch state {
        case .active:
            ctx.addPath(mark.check)
            ctx.fillPath()
        case .needsPermission:
            ctx.addPath(mark.warning)
            ctx.fillPath(using: .evenOdd)
        case .paused:
            ctx.addPath(mark.pause)
            ctx.fillPath(using: .evenOdd)
        }

        let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
        rep.size = size
        return rep
    }
}

/// The shapes of the mark for one pixel grid, in points with y pointing down.
private struct Mark {
    let cursor: CGPath
    let check: CGPath
    /// A filled triangle with an exclamation mark cut out of it (fill with the even-odd rule).
    let warning: CGPath
    /// A filled disc with the two bars of a pause sign cut out of it (fill with the even-odd rule).
    let pause: CGPath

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
        let gap = beyond + 0.25                                 // a flare ends just short of the check

        let probe = Mark.checkOutline(capTop: capTop, baseline: baseline, leftTop: leftTop, footX: 0)
        let checkWidth = probe.right - probe.left
        let width = checkWidth + gap + stem + beyond
        let stemLeft = whole((canvas.width - width) / 2 + checkWidth + gap)
        let placed = Mark.checkOutline(capTop: capTop, baseline: baseline, leftTop: leftTop,
                                       footX: stemLeft - gap - probe.right)
        check = placed.path
        cursor = Mark.cursorOutline(x: stemLeft + stem / 2, top: top, bottom: bottom, stem: stem,
                                    reach: stem / 2 + beyond, tip: tip, sweep: 2, dip: k >= 2 ? 0.35 : 0, radius: 0.35)

        // The two signs take the place of the check and fill its box. They keep a little more
        // distance from the cursor than the check does, as they are solid where the check is open.
        let signTop = capTop, signSide = baseline - capTop
        let signLeft = whole(placed.right - 0.5 - signSide)
        let middle = signLeft + signSide / 2
        let bar = pixels(1.5)                                   // two pixels, three on a Retina screen

        // the triangle; its top corner is drawn above the box, as the rounding takes it back down
        let barLeft = whole(middle - bar / 2)
        let axis = barLeft + bar / 2
        let sign = CGMutablePath()
        sign.addPath(Mark.roundedPolygon([
            CGPoint(x: axis, y: signTop - 1.6),
            CGPoint(x: axis + signSide / 2 + 0.5, y: baseline),
            CGPoint(x: axis - signSide / 2 - 0.5, y: baseline)
        ], radii: [1.2, 1.2, 1.2]))
        let dotTop = whole(baseline - 1.5) - bar
        let barTop = whole(signTop + 3)
        sign.addRoundedRect(in: CGRect(x: barLeft, y: barTop, width: bar, height: whole(dotTop - 1) - barTop),
                            cornerWidth: 0.4, cornerHeight: 0.4)
        sign.addRoundedRect(in: CGRect(x: barLeft, y: dotTop, width: bar, height: bar),
                            cornerWidth: 0.4, cornerHeight: 0.4)
        warning = sign

        // the disc and its two bars; the space between the bars is chosen so that they sit on
        // whole pixels with the same margin on either side
        var between = pixels(2)
        if Int(((signSide - 2 * bar - between) * k).rounded()) % 2 != 0 { between -= 1 / k }
        let barsLeft = signLeft + (signSide - 2 * bar - between) / 2
        let barsTop = whole(signTop + signSide * 0.29), barsHeight = signSide - 2 * (barsTop - signTop)
        let disc = CGMutablePath()
        disc.addEllipse(in: CGRect(x: signLeft, y: signTop, width: signSide, height: signSide))
        for x in [barsLeft, barsLeft + bar + between] {
            disc.addRoundedRect(in: CGRect(x: x, y: barsTop, width: bar, height: barsHeight), cornerWidth: 0.4, cornerHeight: 0.4)
        }
        pause = disc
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
