// Claude Awake v2 - sun, moon and caffeine-item geometry.
// A line-by-line port of Tal's src/sun-geometry.js (the single source for the icon SVGs and the prototype).
// All drawing is in SVG coordinates (y down): callers hand in a y-down CGContext.
import AppKit

struct SunP {
    var ringIn: CGFloat, fill: CGFloat, eye: CGFloat, rayLen: CGFloat
    var spark = false, bulge = false
}

enum Geo {
    static let C: CGFloat = 9
    static let ringOuter: CGFloat = 4.95, rayInner: CGFloat = 5.9, rayStroke: CGFloat = 1.3
    static let rayShortInner: CGFloat = 6.2, rayShortLen: CGFloat = 0.9

    static let waiting = SunP(ringIn: 3.65, fill: 0, eye: 0.45, rayLen: 1.5)
    static let working = SunP(ringIn: 0, fill: 1, eye: 1.0, rayLen: 2.4)
    static let K: [SunP] = [
        SunP(ringIn: 3.65, fill: 0, eye: 0.10, rayLen: 0.5),
        SunP(ringIn: 3.65, fill: 0.25, eye: 0.30, rayLen: 1.0),
        SunP(ringIn: 3.65, fill: 0.50, eye: 0.52, rayLen: 1.6),
        SunP(ringIn: 3.65, fill: 0.75, eye: 0.75, rayLen: 2.0),
        SunP(ringIn: 0, fill: 1, eye: 1.0, rayLen: 2.4),
        SunP(ringIn: 0, fill: 1, eye: 1.0, rayLen: 2.4, spark: true, bulge: true),
    ]

    /// Continuous sun for the pull, f 0...1 through K0..K4 (prototype paramsAt).
    static func params(at f: CGFloat) -> SunP {
        let x = max(0, min(1, f)) * 4, i = min(3, Int(floor(x))), t = x - CGFloat(i)
        let a = K[i], b = K[i + 1]
        func l(_ p: CGFloat, _ q: CGFloat) -> CGFloat { return p + (q - p) * t }
        return SunP(ringIn: l(a.ringIn, b.ringIn), fill: l(a.fill, b.fill), eye: l(a.eye, b.eye), rayLen: l(a.rayLen, b.rayLen))
    }

    static func f(_ v: CGFloat) -> String { return String(format: "%.3f", Double(v)) }
    static func circle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) -> String {
        return "M\(f(cx - r)) \(f(cy))a\(f(r)) \(f(r)) 0 1 0 \(f(2 * r)) 0a\(f(r)) \(f(r)) 0 1 0 \(f(-2 * r)) 0Z"
    }
    static func ellipse(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> String {
        return "M\(f(cx - rx)) \(f(cy))a\(f(rx)) \(f(ry)) 0 1 0 \(f(2 * rx)) 0a\(f(rx)) \(f(ry)) 0 1 0 \(f(-2 * rx)) 0Z"
    }

    struct Eye { var rx, ry, dx, cy, lidY, pr, lid: CGFloat; var closed: Bool }
    static func eyeShape(_ o: CGFloat) -> Eye {
        let rx = 0.45 + 1.1 * o, ry = 0.35 + 1.75 * o, dx = 1.2 + 0.55 * o, cy: CGFloat = -0.3
        let lidCover = max(0, 0.62 * pow(1 - o, 1.2))
        let lidY = cy - ry + 2 * ry * lidCover
        let pr = min(rx, ry) * (0.52 - 0.30 * o * o)
        return Eye(rx: rx, ry: ry, dx: dx, cy: cy, lidY: lidY, pr: pr, lid: lidCover, closed: o < 0.2)
    }
    static func eyePath(_ cx: CGFloat, _ cyAbs: CGFloat, _ e: Eye) -> String {
        if e.lid < 0.02 { return ellipse(cx, cyAbs, e.rx, e.ry) }
        let yl = cyAbs + (e.lidY - e.cy), k = (yl - cyAbs) / e.ry, w = e.rx * sqrt(max(0, 1 - k * k))
        return "M\(f(cx + w)) \(f(yl))A\(f(e.rx)) \(f(e.ry)) 0 \(yl < cyAbs ? 1 : 0) 1 \(f(cx - w)) \(f(yl))Z"
    }
    static func pupilPos(_ cx: CGFloat, _ cyAbs: CGFloat, _ e: Eye) -> CGPoint {
        let yl = cyAbs + (e.lidY - e.cy)
        let base = e.lid < 0.02 ? cyAbs : min(yl + e.pr * 1.05, cyAbs + e.ry - e.pr)
        return CGPoint(x: cx, y: base)
    }

    /// lit: 8 booleans, index 0 at 12 o'clock, clockwise. nil = all lit.
    static func rayLines(_ len: CGFloat, _ lit: [Bool]?, _ spark: Bool) -> String {
        var s = ""
        for k in 0..<8 {
            if let lit = lit, !lit[k] { continue }
            let a = (-90 + CGFloat(k) * 45) * .pi / 180, c = cos(a), si = sin(a)
            s += "M\(f(C + c * rayInner)) \(f(C + si * rayInner))L\(f(C + c * (rayInner + len))) \(f(C + si * (rayInner + len)))"
            if spark {
                let b = a + .pi / 8, cb = cos(b), sb = sin(b)
                s += "M\(f(C + cb * rayShortInner)) \(f(C + sb * rayShortInner))L\(f(C + cb * (rayShortInner + rayShortLen))) \(f(C + sb * (rayShortInner + rayShortLen)))"
            }
        }
        return s
    }

    static func sunPaths(_ p: SunP, lit: [Bool]? = nil, eyes: Bool = true) -> (fill: String, rays: String) {
        var fill = circle(C, C, ringOuter)
        if p.ringIn > 0 { fill += circle(C, C, p.ringIn) }
        if eyes {
            let e = eyeShape(p.eye)
            if e.closed {
                fill += ellipse(C - e.dx, C + e.cy + 0.3, 0.55, 0.2) + ellipse(C + e.dx, C + e.cy + 0.3, 0.55, 0.2)
            } else {
                for sgn: CGFloat in [-1, 1] {
                    let cx = C + sgn * e.dx, cyA = C + e.cy
                    fill += eyePath(cx, cyA, e)
                    if p.ringIn <= 0 && e.rx > 0.9 {
                        let pp = pupilPos(cx, cyA, e)
                        fill += circle(pp.x, pp.y, max(0.28, e.pr))
                    }
                }
            }
        }
        return (fill, rayLines(p.rayLen, lit, p.spark))
    }

    static let crescent: String = {
        let c1 = (x: CGFloat(7.3), y: CGFloat(10.9), r: CGFloat(5.6)), c2 = (x: CGFloat(9.9), y: CGFloat(8.5), r: CGFloat(4.7))
        let dx = c2.x - c1.x, dy = c2.y - c1.y, d = hypot(dx, dy)
        let a = (c1.r * c1.r - c2.r * c2.r + d * d) / (2 * d), h = sqrt(c1.r * c1.r - a * a)
        let mx = c1.x + a * dx / d, my = c1.y + a * dy / d
        let p1 = CGPoint(x: mx + h * dy / d, y: my - h * dx / d), p2 = CGPoint(x: mx - h * dy / d, y: my + h * dx / d)
        return "M\(f(p1.x)) \(f(p1.y))A\(c1.r) \(c1.r) 0 1 0 \(f(p2.x)) \(f(p2.y))A\(c2.r) \(c2.r) 0 0 1 \(f(p1.x)) \(f(p1.y))Z"
    }()
    static let zzz = "M10.9 5.4H13.6L10.9 8.5H13.7M14 1.6H16.1L14 3.9H16.2"

    // MARK: template images (menu bar, 18 x 18 pt)

    private static var imgCache: [String: NSImage] = [:]

    static func templateSun(_ p: SunP, lit: [Bool]? = nil, key: String) -> NSImage {
        if let i = imgCache[key] { return i }
        let (fill, rays) = sunPaths(p, lit: lit)
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.addPath(SVGPath.path(fill)); ctx.fillPath(using: .evenOdd)
            ctx.setStrokeColor(NSColor.black.cgColor); ctx.setLineWidth(rayStroke); ctx.setLineCap(.round)
            ctx.addPath(SVGPath.path(rays)); ctx.strokePath()
            return true
        }
        img.isTemplate = true
        imgCache[key] = img
        return img
    }
    static func templateMoon() -> NSImage {
        if let i = imgCache["moon"] { return i }
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.addPath(SVGPath.path(crescent)); ctx.fillPath()
            ctx.setStrokeColor(NSColor.black.cgColor); ctx.setLineWidth(1.15); ctx.setLineCap(.round); ctx.setLineJoin(.round)
            ctx.addPath(SVGPath.path(zzz)); ctx.strokePath()
            return true
        }
        img.isTemplate = true
        imgCache["moon"] = img
        return img
    }
    static func litMask(_ n: Int) -> [Bool] { return (0..<8).map { $0 >= 8 - n } }

    // MARK: colour sun (overlay). 100 x 100 box, centre (50,50), scale 5.5 from the template grid.

    static func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
        return CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
    }
    static let ink = rgb(0x2A1B0A), rayCol = rgb(0xFFB21F), empty = rgb(0xFFF1CC), halo = CGColor(srgbRed: 1, green: 190 / 255, blue: 60 / 255, alpha: 0.55)
    static let coreGradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [rgb(0xFFE27A), rgb(0xFFB21F), rgb(0xFF8A1F)] as CFArray, locations: [0, 0.55, 1])!

    struct SunOpts {
        var lookX: CGFloat = 0
        var pulse: CGFloat = 1
        var rayRot: CGFloat = 0
        var jitter: CGFloat = 0
        var jr: [CGFloat] = [0, 0, 0, 0]
        var mouthSq: CGFloat = 1
        var nose: CGFloat = 0
        var sniff: CGFloat = 0
    }

    static func stroke(_ ctx: CGContext, _ d: String, _ col: CGColor, _ w: CGFloat, cap: CGLineCap = .butt, join: CGLineJoin = .miter) {
        ctx.addPath(SVGPath.path(d)); ctx.setStrokeColor(col); ctx.setLineWidth(w); ctx.setLineCap(cap); ctx.setLineJoin(join); ctx.strokePath()
    }
    static func fill(_ ctx: CGContext, _ d: String, _ col: CGColor) {
        ctx.addPath(SVGPath.path(d)); ctx.setFillColor(col); ctx.fillPath()
    }
    static func fillStroke(_ ctx: CGContext, _ d: String, _ fc: CGColor, _ sc: CGColor, _ w: CGFloat, join: CGLineJoin = .miter, cap: CGLineCap = .butt) {
        let p = SVGPath.path(d)
        ctx.addPath(p); ctx.setFillColor(fc); ctx.fillPath()
        ctx.addPath(p); ctx.setStrokeColor(sc); ctx.setLineWidth(w); ctx.setLineJoin(join); ctx.setLineCap(cap); ctx.strokePath()
    }

    static func drawColorSun(_ ctx: CGContext, _ p: SunP, _ o: SunOpts) {
        let S: CGFloat = 5.5, c: CGFloat = 50, ro = ringOuter * S, ringW = 1.3 * S
        let fillAmt = p.fill
        let inner = ro - ringW
        let rc = fillAmt > 0 ? inner * sqrt(fillAmt) : 0
        let e = eyeShape(p.eye)
        // halo
        ctx.saveGState()
        ctx.setAlpha(0.1 + 0.6 * fillAmt)
        ctx.addPath(SVGPath.path(circle(c, c, ro + 2.2 * S * fillAmt))); ctx.setFillColor(halo); ctx.fillPath()
        ctx.restoreGState()
        // rays
        var rays = ""
        for k in 0..<8 {
            let a = (-90 + CGFloat(k) * 45) * .pi / 180, ca = cos(a), sa = sin(a)
            let r0 = rayInner * S, r1 = (rayInner + p.rayLen * o.pulse) * S
            rays += "M\(f(c + ca * r0)) \(f(c + sa * r0))L\(f(c + ca * r1)) \(f(c + sa * r1))"
            if p.spark {
                let b = a + .pi / 8, cb = cos(b), sb = sin(b)
                rays += "M\(f(c + cb * rayShortInner * S)) \(f(c + sb * rayShortInner * S))L\(f(c + cb * (rayShortInner + rayShortLen) * S)) \(f(c + sb * (rayShortInner + rayShortLen) * S))"
            }
        }
        ctx.saveGState()
        ctx.translateBy(x: c, y: c); ctx.rotate(by: o.rayRot * .pi / 180); ctx.translateBy(x: -c, y: -c)
        stroke(ctx, rays, rayCol, rayStroke * S, cap: .round)
        ctx.restoreGState()
        // ring
        fillStroke(ctx, circle(c, c, ro - ringW / 2), empty, rayCol, ringW)
        // amber core, radial gradient (cx .4, cy .36, r .78 of its box)
        if rc > 0.5 {
            ctx.saveGState()
            ctx.addPath(SVGPath.path(circle(c, c, rc))); ctx.clip()
            let gc = CGPoint(x: c - rc + 0.4 * 2 * rc, y: c - rc + 0.36 * 2 * rc)
            ctx.drawRadialGradient(coreGradient, startCenter: gc, startRadius: 0, endCenter: gc, endRadius: 0.78 * 2 * rc, options: [.drawsAfterEndLocation])
            ctx.restoreGState()
        }
        // mouth
        let mouthO = max(0, (p.eye - 0.6) / 0.4)
        if mouthO > 0 {
            let rx = (0.3 + 0.55 * mouthO) * S * (1 + (1 - o.mouthSq) * 0.6)
            let ry = max(0.12, (0.2 + 0.8 * mouthO) * o.mouthSq) * S
            fill(ctx, ellipse(c, c + 3.9 * S, rx, ry), ink)
        }
        // eyes
        let bl: CGFloat = p.bulge ? 1.16 : 1
        let lx = max(-1, min(1, o.lookX))
        for (ix, sg) in [CGFloat(-1), 1].enumerated() {
            let cx = c + sg * e.dx * S * (p.bulge ? 1.06 : 1), cyA = c + e.cy * S
            if e.closed {
                stroke(ctx, "M\(f(cx - 0.7 * S)) \(f(cyA))q\(f(0.7 * S)) \(f(0.5 * S)) \(f(1.4 * S)) 0", ink, 0.42 * S, cap: .round)
                continue
            }
            let se = (rx: e.rx * S * bl, ry: e.ry * S * bl, cy: e.cy * S, lidY: e.lidY * S, pr: e.pr * S * (p.bulge ? 0.8 : 1), lid: e.lid)
            let path: String
            if se.lid < 0.02 { path = ellipse(cx, cyA, se.rx, se.ry) }
            else {
                let yl = cyA + (se.lidY - se.cy), k = (yl - cyA) / se.ry, w = se.rx * sqrt(max(0, 1 - k * k))
                path = "M\(f(cx + w)) \(f(yl))A\(f(se.rx)) \(f(se.ry)) 0 \(yl < cyA ? 1 : 0) 1 \(f(cx - w)) \(f(yl))Z"
            }
            let yl2 = cyA + (se.lidY - se.cy)
            let py = se.lid < 0.02 ? cyA : min(yl2 + se.pr * 1.05, cyA + se.ry - se.pr)
            let pxx = cx + lx * max(0, se.rx - se.pr) * 0.7 + o.jitter * S * o.jr[ix * 2]
            let pyy = py + o.jitter * S * o.jr[ix * 2 + 1]
            fillStroke(ctx, path, CGColor(gray: 1, alpha: 1), ink, 0.24 * S, join: .round)
            if p.bulge {
                let v = "M\(f(cx - se.rx * 0.95)) \(f(cyA))l\(f(se.rx * 0.4)) \(f(-0.2 * S))M\(f(cx + se.rx * 0.95)) \(f(cyA))l\(f(-se.rx * 0.4)) \(f(-0.2 * S))M\(f(cx)) \(f(cyA + se.ry * 0.95))l0 \(f(-se.ry * 0.35))"
                stroke(ctx, v, rgb(0xE5484D), 0.12 * S, cap: .round)
            }
            fill(ctx, circle(pxx, pyy, se.pr), ink)
            if se.lid >= 0.02 {
                stroke(ctx, "M\(f(cx - se.rx)) \(f(yl2))L\(f(cx + se.rx)) \(f(yl2))", ink, 0.34 * S, cap: .round)
            }
        }
        // nose (snort)
        if o.nose > 0 {
            ctx.saveGState()
            ctx.translateBy(x: c, y: c + 2.45 * S)
            ctx.scaleBy(x: o.nose * (1 + o.sniff * 0.5), y: o.nose * (1 - o.sniff * 0.15))
            fillStroke(ctx, ellipse(0, 0, 1.15 * S, 0.8 * S), rgb(0xF08A24), ink, 0.16 * S)
            fill(ctx, ellipse(-0.45 * S, 0.12 * S, 0.2 * S * (1 + o.sniff), 0.28 * S), ink)
            fill(ctx, ellipse(0.45 * S, 0.12 * S, 0.2 * S * (1 + o.sniff), 0.28 * S), ink)
            ctx.restoreGState()
        }
        // sweat drop
        if p.bulge {
            let d = "M\(f(c + 4.9 * S)) \(f(c - 3.4 * S))q\(f(0.9 * S)) \(f(1.5 * S)) 0 \(f(2.3 * S))q\(f(-0.9 * S)) \(f(-0.8 * S)) 0 \(f(-2.3 * S))Z"
            fillStroke(ctx, d, rgb(0x6CC4FF), ink, 0.12 * S)
        }
    }

    // MARK: caffeine items. 40 x 40 box, origin top-left. Generic on purpose: no brand marks.

    static func drawItem(_ ctx: CGContext, _ kind: String, t: Double) {
        let white = CGColor(gray: 1, alpha: 1)
        switch kind {
        case "coffee":
            fillStroke(ctx, ellipse(19, 36, 16, 3), white, ink, 1.6)
            stroke(ctx, "M30 17H33A4.6 4.6 0 0 1 33 26H29", ink, 2.4, cap: .round)
            fillStroke(ctx, "M7 13H31V21A12 12 0 0 1 7 21Z", white, ink, 2, join: .round)
            fillStroke(ctx, ellipse(19, 13.4, 12, 2.6), rgb(0x6B3B1A), ink, 1.6)
            for i in 0..<3 {
                let ph = t / 420 + Double(i) * 1.7, dx = CGFloat(sin(ph) * 2.2)
                let k = CGFloat((t / 900 + Double(i) / 3).truncatingRemainder(dividingBy: 1))
                stroke(ctx, "M\(f(14 + CGFloat(i) * 5 + dx)) \(f(11 - k * 5))q-3-3 0-6t0-6", CGColor(gray: 1, alpha: (1 - k) * 0.9), 2, cap: .round)
            }
        case "cola":
            stroke(ctx, "M23 9L27.5 2.6H34", ink, 5, cap: .round, join: .round)
            stroke(ctx, "M23 9L27.5 2.6H34", rgb(0xE5484D), 3, cap: .round, join: .round)
            stroke(ctx, "M26 6.2L27.5 2.6H29.4", white, 3, cap: .butt)
            fillStroke(ctx, "M7.6 12H32.4L29.2 36.6Q28.9 39 26.5 39H13.5Q11.1 39 10.8 36.6Z", rgb(0xE5484D), ink, 2, join: .round)
            fillStroke(ctx, "M9.4 21.2Q14 18 20 21.2T30.6 21.2L29.8 29Q25 32 20 29T10.4 29Z", white, ink, 1.2, join: .round)
            stroke(ctx, "M11.4 14.4L13.4 35", CGColor(gray: 1, alpha: 0.35), 1.8, cap: .round)
            fillStroke(ctx, "M7.4 12.2Q7.4 7.2 20 7.2T32.6 12.2Z", white, ink, 2, join: .round)
            let r = CGPath(roundedRect: CGRect(x: 5.8, y: 11, width: 28.4, height: 3.4), cornerWidth: 1.7, cornerHeight: 1.7, transform: nil)
            ctx.addPath(r); ctx.setFillColor(white); ctx.fillPath()
            ctx.addPath(r); ctx.setStrokeColor(ink); ctx.setLineWidth(1.8); ctx.strokePath()
        case "energy":
            fillStroke(ctx, "M10.5 15Q3 7 0.8 10.4Q4.2 11.6 2.4 15.6Q6.2 14.8 5.4 19.4Q9 18.6 10.5 22.6Z", white, ink, 1.5, join: .round)
            fillStroke(ctx, "M29.5 15Q37 7 39.2 10.4Q35.8 11.6 37.6 15.6Q33.8 14.8 34.6 19.4Q31 18.6 29.5 22.6Z", white, ink, 1.5, join: .round)
            fillStroke(ctx, "M10.5 9Q10.5 6.2 13.5 6.2H26.5Q29.5 6.2 29.5 9V35Q29.5 37.8 26.5 37.8H13.5Q10.5 37.8 10.5 35Z", rgb(0x2B6BFF), ink, 2)
            for y: CGFloat in [5, 34] {
                let r = CGPath(roundedRect: CGRect(x: 10.5, y: y, width: 19, height: 4.4), cornerWidth: 2, cornerHeight: 2, transform: nil)
                ctx.addPath(r); ctx.setFillColor(rgb(0xC9D1DA)); ctx.fillPath()
                ctx.addPath(r); ctx.setStrokeColor(ink); ctx.setLineWidth(1.4); ctx.strokePath()
            }
            fillStroke(ctx, "M22.4 12L15.6 23.6H20.2L18.4 32.4L25.4 20H20.8Z", rgb(0xFFE14A), ink, 1.2, join: .round)
            stroke(ctx, "M13.6 12V32", CGColor(gray: 1, alpha: 0.35), 1.6, cap: .round)
        case "line":
            let r = CGPath(roundedRect: CGRect(x: 1.5, y: 12.5, width: 37, height: 15), cornerWidth: 4.5, cornerHeight: 4.5, transform: nil)
            ctx.addPath(r); ctx.setFillColor(rgb(0x2A2A2E)); ctx.fillPath()
            ctx.addPath(r); ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.35)); ctx.setLineWidth(1.2); ctx.strokePath()
            stroke(ctx, "M7 20q3-3.4 6 0t6 0t6 0t6 0", white, 4, cap: .round)
            fill(ctx, circle(33, 23.5, 0.9), white); fill(ctx, circle(9, 24.5, 0.8), white); fill(ctx, circle(14, 16.6, 0.7), white)
            fill(ctx, "M34 5l1.1 2.9L38 9l-2.9 1.1L34 13l-1.1-2.9L30 9l2.9-1.1Z", rgb(0xFFE14A))
            fill(ctx, "M5 31l.8 2.1L8 34l-2.2.9L5 37l-.8-2.1L2 34l2.2-.9Z", rgb(0xFFE14A))
        default: break
        }
    }

    static let starPath = "M0 -5L1.4 -1.4L5 0L1.4 1.4L0 5L-1.4 1.4L-5 0L-1.4 -1.4Z"
    static func drawStar(_ ctx: CGContext, _ x: CGFloat, _ y: CGFloat, _ k: CGFloat, _ alpha: CGFloat) {
        guard k > 0.001, alpha > 0.001 else { return }
        ctx.saveGState()
        ctx.setAlpha(alpha)
        ctx.translateBy(x: x, y: y); ctx.scaleBy(x: k, y: k)
        fillStroke(ctx, starPath, rgb(0xFFD070), ink, 1.2)
        ctx.restoreGState()
    }
}
