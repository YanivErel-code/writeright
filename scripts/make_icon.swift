// WriteRight app icon.
//
// The mark is a check mark set like a letter, with the text cursor (the I-beam) standing right
// after it: something has just been typed, and it is right. The check is the larger of the two.
// The cursor is slim, a little taller than the check and stands clear of it: its upper flare ends
// just short of the tip of the check, so the two never join into one sign.
//
//   swift make_icon.swift <iconset folder>                      writes the eight PNGs of the icon
//   swift make_icon.swift <iconset folder> --sheet <file.png>   also writes a contact sheet
//   swift make_icon.swift <iconset folder> --with-small-1x      also writes icon_16x16.png and icon_32x32.png
//
// Why eight files and not the usual ten: macOS 27 (checked on 27.3) shows the 1x renditions of 16
// and 32 points shrunk on a grey plate, whatever they contain. Without those two files it scales
// the 128-pixel file down for both sizes, and no plate appears at any size. The 2x renditions of
// the same sizes are used as they are. --with-small-1x is for a system that needs the two files.
//
// A known limit follows from that: at 16 points on a screen that is not Retina the cursor is less
// than a pixel wide and fades into the green. It cannot be mended in the small files, which are
// not used there. It would take a heavier cursor at 128 pixels, where it would be wrong.
//
// Everything is drawn with CoreGraphics paths and gradients: no bitmap assets and no fonts in the
// icon. All drawing goes into off-screen bitmaps; nothing is shown on screen.

import AppKit
import CoreGraphics
import Foundation

// MARK: - The container

/// The rounded-rectangle body of a macOS app icon.
///
/// The numbers are measured from the system's own app icons as macOS 27 draws them: on the 1024
/// canvas the body is 824 x 824 with a margin of 100, and the corner is the continuous curve with
/// a radius of 215. The small sizes are fitted to whole pixels the same way the system's icons
/// are: a 14-pixel body at 16, 26 at 32, 52 at 64 and 104 at 128.
///
/// macOS 27 cuts an icon like this out along its body, fills its own mask with it and adds its own
/// rim light and shadow. So nothing is drawn along the edge of the body, and the body is fully
/// opaque: a see-through body would be put on a grey plate.
struct Container {
    static let designSide: CGFloat = 824
    static let designRadius: CGFloat = 215

    let pixelSize: Int
    let side: CGFloat
    let origin: CGFloat

    init(pixelSize: Int) {
        self.pixelSize = pixelSize
        let side: Int
        switch pixelSize {
        case 16: side = 14
        case 32: side = 26
        case 64: side = 52
        case 128: side = 104
        default: side = Int((Double(pixelSize) * 824.0 / 1024.0 / 2.0).rounded()) * 2
        }
        self.side = CGFloat(side)
        self.origin = CGFloat(pixelSize - side) / 2
    }

    /// Pixels per design unit. The design space is the body, 824 units across, y pointing down.
    var scale: CGFloat { side / Container.designSide }
    var rect: CGRect { CGRect(x: origin, y: origin, width: side, height: side) }
    var path: CGPath { continuousRoundedRect(rect, radius: Container.designRadius * scale) }

    /// The soft shadow under the body, in pixels: blur, downward offset, opacity. Fitted for each
    /// size to the shadow the system's icons carry (it does not shrink in proportion).
    var shadow: Shadow {
        switch pixelSize {
        case 16: return Shadow(blur: 1.7, offset: 0.36, alpha: 0.40)
        case 32: return Shadow(blur: 2.84, offset: 0.76, alpha: 0.28)
        case 64: return Shadow(blur: 4.96, offset: 1.26, alpha: 0.28)
        case 128: return Shadow(blur: 5.9, offset: 1.5, alpha: 0.28)
        case 256: return Shadow(blur: 9.6, offset: 2.95, alpha: 0.25)
        case 512: return Shadow(blur: 17.5, offset: 4.4, alpha: 0.25)
        default:
            let f = CGFloat(pixelSize) / 1024
            return Shadow(blur: 30 * f, offset: 8 * f, alpha: 0.25)
        }
    }
}

struct Shadow {
    var blur: CGFloat
    var offset: CGFloat
    var alpha: CGFloat
    var colour: UInt32 = 0x000000
}

/// A rounded rectangle whose corners have continuous curvature (three cubic segments each).
func continuousRoundedRect(_ r: CGRect, radius R: CGFloat) -> CGPath {
    let ext: CGFloat = 1.52866483, c1: CGFloat = 1.08849296, c2: CGFloat = 0.86840694
    let px: CGFloat = 0.63149379, py: CGFloat = 0.07491139
    let q1: CGFloat = 0.37282383, q2: CGFloat = 0.16905956
    let (x0, y0, x1, y1) = (r.minX, r.minY, r.maxX, r.maxY)
    func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    let p = CGMutablePath()
    p.move(to: P(x0 + ext * R, y0))
    p.addLine(to: P(x1 - ext * R, y0))
    p.addCurve(to: P(x1 - px * R, y0 + py * R), control1: P(x1 - c1 * R, y0), control2: P(x1 - c2 * R, y0))
    p.addCurve(to: P(x1 - py * R, y0 + px * R), control1: P(x1 - q1 * R, y0 + q2 * R), control2: P(x1 - q2 * R, y0 + q1 * R))
    p.addCurve(to: P(x1, y0 + ext * R), control1: P(x1, y0 + c2 * R), control2: P(x1, y0 + c1 * R))
    p.addLine(to: P(x1, y1 - ext * R))
    p.addCurve(to: P(x1 - py * R, y1 - px * R), control1: P(x1, y1 - c1 * R), control2: P(x1, y1 - c2 * R))
    p.addCurve(to: P(x1 - px * R, y1 - py * R), control1: P(x1 - q2 * R, y1 - q1 * R), control2: P(x1 - q1 * R, y1 - q2 * R))
    p.addCurve(to: P(x1 - ext * R, y1), control1: P(x1 - c2 * R, y1), control2: P(x1 - c1 * R, y1))
    p.addLine(to: P(x0 + ext * R, y1))
    p.addCurve(to: P(x0 + px * R, y1 - py * R), control1: P(x0 + c1 * R, y1), control2: P(x0 + c2 * R, y1))
    p.addCurve(to: P(x0 + py * R, y1 - px * R), control1: P(x0 + q1 * R, y1 - q2 * R), control2: P(x0 + q2 * R, y1 - q1 * R))
    p.addCurve(to: P(x0, y1 - ext * R), control1: P(x0, y1 - c2 * R), control2: P(x0, y1 - c1 * R))
    p.addLine(to: P(x0, y0 + ext * R))
    p.addCurve(to: P(x0 + py * R, y0 + px * R), control1: P(x0, y0 + c1 * R), control2: P(x0, y0 + c2 * R))
    p.addCurve(to: P(x0 + px * R, y0 + py * R), control1: P(x0 + q2 * R, y0 + q1 * R), control2: P(x0 + q1 * R, y0 + q2 * R))
    p.addCurve(to: P(x0 + ext * R, y0), control1: P(x0 + c2 * R, y0), control2: P(x0 + c1 * R, y0))
    p.closeSubpath()
    return p
}

// MARK: - Colour

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: sRGB, components: [
        CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255, CGFloat(hex & 0xFF) / 255, alpha
    ])!
}

func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
    CGGradient(colorsSpace: sRGB, colors: stops.map { $0.1 } as CFArray, locations: stops.map { $0.0 })!
}

enum Colour {
    // the body: the emerald the app has always had, cooler than the yellow-greens of the system apps
    static let bodyTop: UInt32 = 0x3ADB98
    static let bodyBottom: UInt32 = 0x0F9E69
    static let bodyLight: CGFloat = 0.10        // soft light from the upper left
    // the check: white, a breath of green at the foot
    static let checkTop: UInt32 = 0xFFFFFF
    static let checkBottom: UInt32 = 0xEAFAF1
    // the cursor: lime, the one warm note; strong enough not to pass for white
    static let cursorTop: UInt32 = 0xEAFF9E
    static let cursorBottom: UInt32 = 0xCDF462
    // the cursor at 32 pixels and below: close to white, with a breath of the lime. So small, it
    // has to stand out from the green before anything else.
    static let smallCursorTop: UInt32 = 0xF8FFD8
    static let smallCursorBottom: UInt32 = 0xEBFCAC
    static let glyphShadow: UInt32 = 0x02281A
}

// MARK: - The mark

/// Everything that describes the mark, in design units (824 across the body, y down).
struct Spec {
    // the cursor: slim, with short flares, so that it reads as an I-beam and not as a capital I
    var top: CGFloat = 167                // top of the cursor
    var bottom: CGFloat = 657             // bottom of the cursor
    var stem: CGFloat = 44
    var reach: CGFloat = 74               // from the middle of the stem to the end of a flare
    var tip: CGFloat = 20                 // thickness of a flare at its end
    var sweep: CGFloat = 76               // height over which a flare runs into the stem
    var dip: CGFloat = 18                 // the notch between the two flares
    var tipRadius: CGFloat = 8
    var flares = true
    // the check: the larger and heavier of the two
    var capTop: CGFloat = 216             // top of the long stroke
    var baseline: CGFloat = 608           // the foot stands here
    var leftTop: CGFloat = 410            // top of the short stroke
    var weight: CGFloat = 90              // thickness of the strokes
    var rise: CGFloat = 58                // angle of the long stroke, degrees
    var fall: CGFloat = 52                // angle of the short stroke, degrees
    var foot: CGFloat = 28                // width of the flat foot
    var corner: CGFloat = 13              // outer corners
    var notch: CGFloat = 5                // the inner corner
    // the pair
    var tipGap: CGFloat = 58              // between the tip of the check and the stem: wider than a flare is long
    var shiftX: CGFloat = -18             // optical correction after centring: the check is the heavier half
    var shadow: Shadow? = nil
}

/// A closed polygon with every corner rounded.
func roundedPolygon(_ pts: [CGPoint], radii: [CGFloat]) -> CGPath {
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

/// The check, drawn like a letter: both strokes are cut level at the top and it stands on a small
/// flat foot. `footX` is the middle of the foot. Returns the outline and the x of its left and
/// right ends.
func checkOutline(_ s: Spec, footX: CGFloat) -> (path: CGPath, left: CGFloat, right: CGFloat) {
    let runR = 1 / tan(s.rise * .pi / 180), runL = 1 / tan(s.fall * .pi / 180)
    let wideR = s.weight / sin(s.rise * .pi / 180), wideL = s.weight / sin(s.fall * .pi / 180)
    let xl = footX - s.foot / 2, xr = footX + s.foot / 2
    let hR = s.baseline - s.capTop, hL = s.baseline - s.leftTop
    let notch = (wideL + wideR - s.foot) / (runR + runL)      // height of the inner corner above the baseline
    let pts = [
        CGPoint(x: xl - runL * hL, y: s.leftTop),
        CGPoint(x: xl - runL * hL + wideL, y: s.leftTop),
        CGPoint(x: xl + wideL - runL * notch, y: s.baseline - notch),
        CGPoint(x: xr + runR * hR - wideR, y: s.capTop),
        CGPoint(x: xr + runR * hR, y: s.capTop),
        CGPoint(x: xr, y: s.baseline),
        CGPoint(x: xl, y: s.baseline)
    ]
    let radii = [s.corner, s.corner, s.notch, s.corner, s.corner, s.corner, s.corner]
    return (roundedPolygon(pts, radii: radii), pts[0].x, pts[4].x)
}

/// The text cursor. With flares it is the I-beam: a stem that opens into two short arms at each
/// end, with a small notch between them. Without, it is a plain bar (the smallest size).
func cursorOutline(_ s: Spec, x: CGFloat) -> CGPath {
    let p = CGMutablePath()
    guard s.flares else {
        let r = min(s.tipRadius, s.stem / 2)
        p.addRoundedRect(in: CGRect(x: x - s.stem / 2, y: s.top, width: s.stem, height: s.bottom - s.top),
                         cornerWidth: r, cornerHeight: r)
        return p
    }
    typealias Segment = (CGPoint, CGPoint, CGPoint, CGPoint)
    let h = s.stem / 2, f = s.reach, t = s.tip, g = s.sweep, d = s.dip, rc = s.tipRadius
    let kappa: CGFloat = 0.5523
    func L(_ u: CGFloat, _ v: CGFloat) -> CGPoint { CGPoint(x: u, y: v) }
    // one quarter, from the notch out along the arm and back in to the stem;
    // u = distance from the middle of the stem, v = distance from the end of the cursor
    let quarter: [Segment] = [
        (L(0, d), L(0.22 * f, 0.1 * d), L(0.55 * f, 0), L(f - rc, 0)),
        (L(f - rc, 0), L(f - rc + kappa * rc, 0), L(f, rc - kappa * rc), L(f, rc)),
        (L(f, rc), L(f, rc), L(f, t - rc), L(f, t - rc)),
        (L(f, t - rc), L(f, t - rc + kappa * rc), L(f - rc + kappa * rc, t), L(f - rc, t)),
        (L(f - rc, t), L(h + (1 - kappa) * (f - rc - h), t), L(h, t + (1 - kappa) * g), L(h, t + g))
    ]
    func add(_ place: (CGPoint) -> CGPoint, backwards: Bool, first: Bool = false) {
        let segments: [Segment] = backwards ? quarter.reversed().map { ($0.3, $0.2, $0.1, $0.0) } : quarter
        for (i, sg) in segments.enumerated() {
            if i == 0 { if first { p.move(to: place(sg.0)) } else { p.addLine(to: place(sg.0)) } }
            p.addCurve(to: place(sg.3), control1: place(sg.1), control2: place(sg.2))
        }
    }
    add({ CGPoint(x: x + $0.x, y: s.top + $0.y) }, backwards: false, first: true)
    add({ CGPoint(x: x + $0.x, y: s.bottom - $0.y) }, backwards: true)
    add({ CGPoint(x: x - $0.x, y: s.bottom - $0.y) }, backwards: false)
    add({ CGPoint(x: x - $0.x, y: s.top + $0.y) }, backwards: true)
    p.closeSubpath()
    return p
}

/// The mark for one pixel size. The four smallest sizes are not scaled-down copies: the cursor
/// keeps a sturdier stem than the slim one of the large sizes, 16 and 32 are set pixel by pixel,
/// and at 16 the cursor loses its flares. At every size the stem of the cursor and all level edges
/// lie on whole pixels.
///
/// At 32 pixels (16 points on a Retina screen: list views, search results, title bars) the stem
/// is three pixels wide and nearly white. Slimmer and lime it sank into the green at real size,
/// and what was left to see was a white check on green.
func spec(for c: Container) -> Spec {
    var s = Spec()
    let k = c.scale
    func whole(_ v: CGFloat) -> CGFloat { (v * k).rounded() / k }
    switch c.pixelSize {
    case 16:
        let u = Container.designSide / 14         // one pixel of the 14-pixel body
        s.top = 2 * u; s.bottom = 12 * u; s.shiftX = -0.75 * u
        s.stem = 2 * u; s.flares = false; s.tipRadius = 0.45 * u
        s.capTop = 3 * u; s.baseline = 11 * u; s.leftTop = 7 * u
        s.weight = 2.0 * u; s.rise = 60; s.fall = 50; s.foot = 0.4 * u; s.corner = 0.25 * u; s.notch = 0
        s.tipGap = 1 * u
        return s
    case 32:
        let u = Container.designSide / 26         // one pixel of the 26-pixel body
        // the pair sits one pixel left of centre, as the check is the heavier half
        s.top = 5 * u; s.bottom = 21 * u; s.shiftX = -1.25 * u
        // flares of two whole pixels: longer ones run into the tip of the check
        s.stem = 3 * u; s.reach = 3.5 * u; s.tip = 1.5 * u; s.sweep = 1.6 * u; s.dip = 0.35 * u; s.tipRadius = 0.3 * u
        s.capTop = 7 * u; s.baseline = 20 * u; s.leftTop = 13.5 * u
        s.weight = 3.0 * u; s.foot = 0.7 * u; s.corner = 0.3 * u; s.notch = 0
        // a clear pixel between the tip of the check and the flare: both are light here, and
        // colour no longer keeps them apart
        s.tipGap = 2.6 * u
        return s
    case 64:
        // the slim cursor of the large sizes would thin out to a faint line here
        s.stem = 4 / k; s.tip = 2 / k; s.tipRadius = 5; s.dip = 14
        s.shadow = Shadow(blur: 2.0, offset: 0.6, alpha: 0.22, colour: Colour.glyphShadow)
    case 128:
        s.stem = 6 / k; s.tip = 3 / k
        s.shadow = Shadow(blur: 3.2, offset: 1.0, alpha: 0.24, colour: Colour.glyphShadow)
    default:
        s.shadow = Shadow(blur: 26 * k, offset: 8 * k, alpha: 0.26, colour: Colour.glyphShadow)
    }
    s.stem = whole(s.stem)
    s.tip = whole(s.tip)
    s.top = whole(s.top); s.bottom = whole(s.bottom)
    s.capTop = whole(s.capTop); s.baseline = whole(s.baseline); s.leftTop = whole(s.leftTop)
    return s
}

/// Places the pair: centred in the body, the tip of the check a fixed gap away from the stem.
func layout(_ s: Spec, in c: Container) -> (check: CGPath, cursor: CGPath) {
    let probe = checkOutline(s, footX: 0)
    let cursorHalf = s.flares ? s.reach : s.stem / 2
    let width = (probe.right - probe.left) + s.tipGap + s.stem / 2 + cursorHalf
    var cursorX = (Container.designSide - width) / 2 + s.shiftX + (probe.right - probe.left) + s.tipGap + s.stem / 2
    let k = c.scale
    cursorX = ((cursorX - s.stem / 2) * k).rounded() / k + s.stem / 2      // the stem on whole pixels
    let footX = cursorX - s.stem / 2 - s.tipGap - probe.right
    return (checkOutline(s, footX: footX).path, cursorOutline(s, x: cursorX))
}

// MARK: - Drawing

func makeContext(width: Int, height: Int) -> CGContext {
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // y down, one unit = one pixel
    ctx.translateBy(x: 0, y: CGFloat(height))
    ctx.scaleBy(x: 1, y: -1)
    ctx.interpolationQuality = .high
    return ctx
}

func bitmap(from ctx: CGContext) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    rep.size = NSSize(width: ctx.width, height: ctx.height)
    return rep
}

/// Fills a path with a top-to-bottom gradient. A shadow, if any, is drawn only outside the shape,
/// so it never shows through the soft pixels along the edge.
func fill(_ ctx: CGContext, _ path: CGPath, top: UInt32, bottom: UInt32, shadow: Shadow? = nil) {
    if let sh = shadow, sh.alpha > 0 {
        ctx.saveGState()
        let outside = CGMutablePath()
        outside.addRect(CGRect(x: -4096, y: -4096, width: 8192, height: 8192))
        outside.addPath(path)
        ctx.addPath(outside)
        ctx.clip(using: .evenOdd)
        ctx.setShadow(offset: CGSize(width: 0, height: -sh.offset), blur: sh.blur, color: rgb(sh.colour, sh.alpha))
        ctx.addPath(path)
        ctx.setFillColor(rgb(0x000000))
        ctx.fillPath()
        ctx.restoreGState()
    }
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let box = path.boundingBoxOfPath
    ctx.drawLinearGradient(gradient([(0, rgb(top)), (1, rgb(bottom))]),
                           start: CGPoint(x: box.midX, y: box.minY), end: CGPoint(x: box.midX, y: box.maxY),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
}

func drawIcon(pixelSize: Int) -> NSBitmapImageRep {
    let ctx = makeContext(width: pixelSize, height: pixelSize)
    let c = Container(pixelSize: pixelSize)
    let k = c.scale

    // body: shadow, opaque gradient, a little light from the upper left
    drawBody(ctx, c, top: Colour.bodyTop, bottom: Colour.bodyBottom)
    ctx.saveGState()
    ctx.addPath(c.path)
    ctx.clip()
    let lamp = CGPoint(x: c.origin + 290 * k, y: c.origin + 110 * k)
    ctx.drawRadialGradient(gradient([(0, rgb(0xFFFFFF, Colour.bodyLight)), (1, rgb(0xFFFFFF, 0))]),
                           startCenter: lamp, startRadius: 0, endCenter: lamp, endRadius: 640 * k, options: [])

    // the mark
    let s = spec(for: c)
    let mark = layout(s, in: c)
    var toPixels = CGAffineTransform(translationX: c.origin, y: c.origin).scaledBy(x: k, y: k)
    let small = pixelSize <= 32
    fill(ctx, mark.cursor.copy(using: &toPixels)!, top: small ? Colour.smallCursorTop : Colour.cursorTop,
         bottom: small ? Colour.smallCursorBottom : Colour.cursorBottom, shadow: s.shadow)
    fill(ctx, mark.check.copy(using: &toPixels)!, top: Colour.checkTop, bottom: Colour.checkBottom, shadow: s.shadow)
    ctx.restoreGState()
    return bitmap(from: ctx)
}

/// The shadow of the body and the body itself. CoreGraphics moves a shadow by whole pixels only,
/// so up to 128 pixels the shadow is drawn eight times larger and scaled down.
func drawBody(_ ctx: CGContext, _ c: Container, top: UInt32, bottom: UInt32) {
    let sh = c.shadow
    let factor = c.pixelSize <= 128 ? 8 : 1
    let big = makeContext(width: c.pixelSize * factor, height: c.pixelSize * factor)
    big.scaleBy(x: CGFloat(factor), y: CGFloat(factor))
    let outside = CGMutablePath()
    outside.addRect(CGRect(x: -64, y: -64, width: CGFloat(c.pixelSize) + 128, height: CGFloat(c.pixelSize) + 128))
    outside.addPath(c.path)
    big.addPath(outside)
    big.clip(using: .evenOdd)
    big.setShadow(offset: CGSize(width: 0, height: -sh.offset * CGFloat(factor)), blur: sh.blur * CGFloat(factor),
                  color: rgb(sh.colour, sh.alpha))
    big.addPath(c.path)
    big.setFillColor(rgb(0x000000))
    big.fillPath()
    ctx.saveGState()
    ctx.translateBy(x: 0, y: CGFloat(c.pixelSize))      // the context is flipped; keep the image upright
    ctx.scaleBy(x: 1, y: -1)
    ctx.draw(big.makeImage()!, in: CGRect(x: 0, y: 0, width: c.pixelSize, height: c.pixelSize))
    ctx.restoreGState()
    fill(ctx, c.path, top: top, bottom: bottom)
}

/// A plain body with no mark, for comparing weight and shape on the contact sheet.
func drawPlain(pixelSize: Int) -> NSBitmapImageRep {
    let ctx = makeContext(width: pixelSize, height: pixelSize)
    drawBody(ctx, Container(pixelSize: pixelSize), top: 0xA9A9AE, bottom: 0x86868B)
    return bitmap(from: ctx)
}

// MARK: - Contact sheet

/// The icon at 512, 128, 64, 32 and 16 on a light and on a dark ground, each next to a plain
/// container of the same size, and the two smallest sizes enlarged pixel for pixel.
func drawSheet() -> NSBitmapImageRep {
    let pad: CGFloat = 56, gap: CGFloat = 44, text: CGFloat = 30
    let panel = pad + 512 + gap + 512 + pad
    let height = pad + 512 + gap + 128 + text + gap + 160 + text + pad - 16
    let ctx = makeContext(width: Int(panel * 2), height: Int(height))

    func place(_ rep: NSBitmapImageRep, x: CGFloat, y: CGFloat, zoom: CGFloat = 1) {
        let size = CGFloat(rep.pixelsWide) * zoom
        ctx.saveGState()
        ctx.interpolationQuality = zoom == 1 ? .high : .none
        ctx.translateBy(x: x, y: y + size)       // the context is flipped; turn the image upright
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(rep.cgImage!, in: CGRect(x: 0, y: 0, width: size, height: size))
        ctx.restoreGState()
    }
    func label(_ string: String, x: CGFloat, y: CGFloat, colour: NSColor) {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .regular), .foregroundColor: colour
        ]))
        ctx.saveGState()
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    for (index, dark) in [false, true].enumerated() {
        let left = CGFloat(index) * panel
        ctx.setFillColor(dark ? rgb(0x1C1C1F) : rgb(0xF1F1F3))
        ctx.fill(CGRect(x: left, y: 0, width: panel, height: height))
        let ink = dark ? NSColor(white: 1, alpha: 0.55) : NSColor(white: 0, alpha: 0.55)
        let columns: [(CGFloat, (Int) -> NSBitmapImageRep)] = [(left + pad, drawIcon), (left + pad + 512 + gap, drawPlain)]

        var y = pad
        for (x, draw) in columns { place(draw(512), x: x, y: y) }
        y += 512 + gap
        for (x, draw) in columns {
            var cx = x
            for size in [128, 64, 32, 16] {
                place(draw(size), x: cx, y: y + 128 - CGFloat(size))
                cx += CGFloat(size) + 40
            }
        }
        label("512, then 128, 64, 32 and 16 pixels at real size. Right: the plain container.", x: left + pad, y: y + 128 + 22, colour: ink)
        y += 128 + text + gap
        for (x, draw) in columns {
            place(draw(32), x: x, y: y, zoom: 5)
            place(draw(16), x: x + 160 + 40, y: y, zoom: 10)
        }
        label("32 pixels five times and 16 pixels ten times enlarged, pixel for pixel. 16 is only written with --with-small-1x.",
              x: left + pad, y: y + 160 + 22, colour: ink)
    }
    return bitmap(from: ctx)
}

// MARK: - Main

func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
    exit(code)
}

func writePNG(_ rep: NSBitmapImageRep, to path: String) {
    guard let data = rep.representation(using: .png, properties: [:]) else { fail("could not encode \(path)") }
    do { try data.write(to: URL(fileURLWithPath: path)) } catch { fail("could not write \(path): \(error)") }
}

var arguments = Array(CommandLine.arguments.dropFirst())
var withSmall1x = false
if let i = arguments.firstIndex(of: "--with-small-1x") {
    withSmall1x = true
    arguments.remove(at: i)
}
var sheetPath: String?
if let i = arguments.firstIndex(of: "--sheet") {
    guard i + 1 < arguments.count else { fail("--sheet needs a file name", code: 2) }
    sheetPath = arguments[i + 1]
    arguments.removeSubrange(i...(i + 1))
}
guard let folder = arguments.first else {
    fail("usage: swift make_icon.swift <iconset folder> [--sheet <file.png>] [--with-small-1x]", code: 2)
}
do {
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
} catch { fail("could not create \(folder): \(error)") }

let entries: [(String, Int)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024)
]
for (name, size) in entries {
    if !withSmall1x && (name == "icon_16x16.png" || name == "icon_32x32.png") { continue }
    writePNG(drawIcon(pixelSize: size), to: (folder as NSString).appendingPathComponent(name))
}
if let sheetPath {
    writePNG(drawSheet(), to: sheetPath)
}
