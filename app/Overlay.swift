// Claude Awake v2 - the drag. Pull a string out of the menu-bar sun to pick how long the Mac may stay awake.
// Port of the approved prototype (files/02-Design/v2/src/prototype-src.html): same constants, same timeline.
// Scene math runs in one global, y-down space ("G": origin at the top-left of the primary screen),
// exactly like the prototype's page coordinates; each screen's overlay converts G to its own layers.
import AppKit
import QuartzCore

// MARK: tokens (spec 2.3 / prototype const T)

struct LadderStep { let minutes: Double; let d: CGFloat }
enum Tok {
    static let slop: CGFloat = 4, dead: CGFloat = 24, anchorY: CGFloat = 56, hyst: CGFloat = 4
    static let sunR: CGFloat = 25, maxRot: CGFloat = 30
    static let steps: [LadderStep] = [
        .init(minutes: 15, d: 24), .init(minutes: 20, d: 52), .init(minutes: 25, d: 80), .init(minutes: 30, d: 108),
        .init(minutes: 45, d: 140), .init(minutes: 60, d: 176), .init(minutes: 120, d: 224), .init(minutes: 180, d: 272),
        .init(minutes: 240, d: 320), .init(minutes: .infinity, d: 376),
    ]
    static let sagK: CGFloat = 260, sagC: CGFloat = 16, sagGain: CGFloat = 0.035, sagMax: CGFloat = 38
    static let relK: CGFloat = 380, relC: CGFloat = 16, relMin: CGFloat = -28
    static let growK: CGFloat = 300, growC: CGFloat = 20
    // caffeine fx, ms from the item's start (spec 2.4, v2.1)
    static let fxPop: Double = 150, fxHang: Double = 270, fxFly: Double = 540, fxGulp0: Double = 810, fxGulpD: Double = 310
    static let fxLineFly: Double = 610, fxLineLag: Double = 280, fxGap: Double = 380, fxGapLine: Double = 520, fxKeep: Double = 1500
    static let items: [String?] = ["coffee", "cola", "energy", nil, "line"]    // steps 5...9
    static let itemSize: [String: CGFloat] = ["coffee": 1, "cola": 1.3, "energy": 1.05, "line": 1.05]

    static func name(_ m: Double) -> String {
        switch m { case 15: return "15 דק׳"; case 20: return "20 דק׳"; case 25: return "25 דק׳"; case 30: return "30 דק׳"
        case 45: return "45 דק׳"; case 60: return "שעה"; case 120: return "שעתיים"; case 180: return "3 שעות"; case 240: return "4 שעות"
        default: return "∞" }
    }
    static func short(_ m: Double) -> String {
        switch m { case 15: return "15"; case 20: return "20"; case 25: return "25"; case 30: return "30"; case 45: return "45"
        case 60: return "שעה"; case 120: return "2"; case 180: return "3"; case 240: return "4"; default: return "∞" }
    }

    /// Step with hysteresis: entered at start + 4 going up, left at start - 4 going down.
    static func stepFor(_ d: CGFloat, _ cur: Int) -> Int {
        var i = cur
        if i < 0 { if d < dead { return -1 }; i = 0 }
        while i < steps.count - 1 && d >= steps[i + 1].d + hyst { i += 1 }
        while i >= 0 && d < steps[i].d - hyst { i -= 1 }
        return i
    }
    /// Continuous fill position 0...9.
    static func posFor(_ d: CGFloat) -> CGFloat {
        if d < dead { return 0 }
        for i in 0..<(steps.count - 1) where d < steps[i + 1].d {
            return CGFloat(i) + (d - steps[i].d) / (steps[i + 1].d - steps[i].d)
        }
        return CGFloat(steps.count - 1)
    }
}

@inline(__always) func clampf(_ v: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat { return max(a, min(b, v)) }
@inline(__always) func lerpf(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { return a + (b - a) * t }

// MARK: coordinate helpers

enum GSpace {
    static var primaryTop: CGFloat { return NSScreen.screens.first?.frame.maxY ?? 0 }
    static func fromCocoa(_ p: CGPoint) -> CGPoint { return CGPoint(x: p.x, y: primaryTop - p.y) }
    static func rect(of s: NSScreen) -> CGRect {
        let f = s.frame
        return CGRect(x: f.minX, y: primaryTop - f.maxY, width: f.width, height: f.height)
    }
}

// MARK: drawing payloads

struct ItemDraw { let id: Int; let kind: String; let x, y, scale, rot, alpha: CGFloat }
struct StarDraw { let x, y, k, a: CGFloat }
struct SunFrame {
    var p = Geo.K[0]
    var opts = Geo.SunOpts()
    var cx: CGFloat = 0, cy: CGFloat = 0          // layer centre in G (sx, sunY)
    var tx: CGFloat = 0, ty: CGFloat = 0, rot: CGFloat = 0, scx: CGFloat = 1, scy: CGFloat = 1
    var stars: [StarDraw] = []
    var bar: (left: CGFloat, y: CGFloat, w: CGFloat, U: CGFloat)? = nil
}

final class SunDrawer: NSObject, CALayerDelegate {
    var frame = SunFrame()
    let L: CGFloat
    init(size: CGFloat) { L = size }
    func action(for layer: CALayer, forKey event: String) -> CAAction? { return NSNull() }
    func draw(_ layer: CALayer, in ctx: CGContext) {
        // y-down, origin at G (so everything below is in G coordinates)
        ctx.translateBy(x: 0, y: L); ctx.scaleBy(x: 1, y: -1)
        ctx.translateBy(x: L / 2 - frame.cx, y: L / 2 - frame.cy)
        ctx.saveGState()
        ctx.translateBy(x: frame.tx, y: frame.ty)
        ctx.rotate(by: frame.rot * .pi / 180)
        ctx.scaleBy(x: frame.scx, y: frame.scy)
        ctx.translateBy(x: -50, y: -50)
        Geo.drawColorSun(ctx, frame.p, frame.opts)
        ctx.restoreGState()
        if let b = frame.bar {
            let U = b.U
            let r = CGPath(roundedRect: CGRect(x: b.left, y: b.y - 3.4 * U, width: b.w, height: 6.8 * U),
                           cornerWidth: min(3.4 * U, b.w / 2), cornerHeight: 3.4 * U, transform: nil)
            ctx.addPath(r); ctx.setFillColor(.white); ctx.fillPath()
            ctx.addPath(r); ctx.setStrokeColor(Geo.ink); ctx.setLineWidth(1.5); ctx.strokePath()
            ctx.addPath(SVGPath.path(Geo.circle(b.left + b.w * 0.3, b.y + 6 * U, 0.9 * U))); ctx.setFillColor(.white); ctx.fillPath()
            ctx.addPath(SVGPath.path(Geo.circle(b.left + b.w * 0.7, b.y - 6.5 * U, 0.8 * U))); ctx.fillPath()
        }
        for s in frame.stars { Geo.drawStar(ctx, s.x, s.y, s.k, s.a) }
    }
}

final class ItemDrawer: NSObject, CALayerDelegate {
    let kind: String
    var t: Double = 0
    init(kind: String) { self.kind = kind }
    func action(for layer: CALayer, forKey event: String) -> CAAction? { return NSNull() }
    func draw(_ layer: CALayer, in ctx: CGContext) {
        ctx.translateBy(x: 0, y: 40); ctx.scaleBy(x: 1, y: -1)
        Geo.drawItem(ctx, kind, t: t)
    }
}

/// No implicit animations anywhere in the overlay: every frame sets every value (spec 2.4).
final class NoAnim: NSObject, CALayerDelegate {
    static let shared = NoAnim()
    func action(for layer: CALayer, forKey event: String) -> CAAction? { return NSNull() }
}

// MARK: text images

enum TextArt {
    static func outlined(_ s: String, size: CGFloat, weight: NSFont.Weight, strokeW: CGFloat) -> NSImage {
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        let para = NSMutableParagraphStyle(); para.baseWritingDirection = .rightToLeft; para.alignment = .center
        let base: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: para]
        let sz = (s as NSString).size(withAttributes: base)
        let pad = strokeW + 1
        let img = NSImage(size: NSSize(width: ceil(sz.width + pad * 2), height: ceil(sz.height + pad * 2)), flipped: false) { r in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setLineJoin(.round)
            let rect = NSRect(x: pad, y: pad, width: sz.width, height: sz.height)
            var st = base
            st[.strokeColor] = NSColor(srgbRed: 20 / 255, green: 12 / 255, blue: 0, alpha: 0.6)
            st[.strokeWidth] = strokeW / size * 100
            (s as NSString).draw(in: rect, withAttributes: st)
            var fl = base; fl[.foregroundColor] = NSColor.white
            (s as NSString).draw(in: rect, withAttributes: fl)
            return true
        }
        return img
    }

    /// The label pill (spec 2.5): line 1 the running total, line 2 "כש-Claude עובד".
    static func label(_ main: String, inf: Bool, sub: String, solid: Bool) -> NSImage {
        let para = NSMutableParagraphStyle(); para.baseWritingDirection = .rightToLeft; para.alignment = .center
        let m = NSAttributedString(string: main, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: inf ? 19 : 17, weight: .semibold),
            .foregroundColor: NSColor(srgbRed: 1, green: 0xD0 / 255.0, blue: 0x70 / 255.0, alpha: 1), .paragraphStyle: para])
        let s = NSAttributedString(string: sub, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular),
            .foregroundColor: NSColor(white: 1, alpha: 0.8), .paragraphStyle: para])
        let ms = m.size(), ss = s.size()
        let w = ceil(max(ms.width, ss.width) + 24), h = ceil(ms.height * 0.92 + ss.height + 1 + 10)
        let img = NSImage(size: NSSize(width: w, height: h), flipped: false) { _ in
            let path = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: w, height: h), xRadius: 11, yRadius: 11)
            NSColor(srgbRed: 28 / 255, green: 28 / 255, blue: 30 / 255, alpha: solid ? 1 : 0.9).setFill()
            path.fill()
            NSColor(white: 1, alpha: 0.18).setStroke()
            let ring = NSBezierPath(roundedRect: NSRect(x: 0.25, y: 0.25, width: w - 0.5, height: h - 0.5), xRadius: 10.75, yRadius: 10.75)
            ring.lineWidth = 0.5; ring.stroke()
            s.draw(in: NSRect(x: 0, y: 5, width: w, height: ss.height))
            m.draw(in: NSRect(x: 0, y: 5 + ss.height + 1 - ms.height * 0.08, width: w, height: ms.height))
            return true
        }
        return img
    }
}

// MARK: one screen's layers

final class Scene {
    let screen: NSScreen
    let gRect: CGRect
    let window: OverlayPanel
    let root = CALayer()
    let scrim = CAGradientLayer()
    let rungPassed = CAShapeLayer(), rungAhead = CAShapeLayer()
    var numerals: [CALayer] = []
    let tether = CAShapeLayer(), strUnder = CAShapeLayer(), strOver = CAShapeLayer()
    let knobShadow = CAShapeLayer(), knob = CAShapeLayer()
    let ripple = CAShapeLayer(), sparks = CAShapeLayer(), pulse = CAShapeLayer()
    let sun = CALayer()
    let sunDrawer: SunDrawer
    var items: [Int: (CALayer, ItemDrawer)] = [:]
    let caption = CALayer()
    let label = CALayer()
    var labelKey = ""
    var toLocal: CGAffineTransform
    let scale: CGFloat

    init(screen: NSScreen, numeralImages: [NSImage], captionImage: NSImage, offscreen: Bool = false) {
        self.screen = screen
        gRect = GSpace.rect(of: screen)
        scale = screen.backingScaleFactor
        toLocal = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: -gRect.minX, ty: gRect.height + gRect.minY)
        window = OverlayPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = .popUpMenu
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        let v = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        v.wantsLayer = true
        window.contentView = v
        sunDrawer = SunDrawer(size: 260)

        root.frame = CGRect(origin: .zero, size: screen.frame.size)
        root.delegate = NoAnim.shared
        v.layer?.addSublayer(root)

        scrim.type = .radial
        scrim.frame = root.bounds
        scrim.colors = [CGColor(gray: 0, alpha: 0.05), CGColor(gray: 0, alpha: 0.2), CGColor(gray: 0, alpha: 0.3)]
        scrim.locations = [0, 0.55, 1]
        scrim.opacity = 0
        for l: CALayer in [scrim, rungPassed, rungAhead, tether, strUnder, strOver, knobShadow, knob, ripple, sparks, pulse, sun, caption, label] {
            l.delegate = (l === sun) ? sunDrawer : NoAnim.shared
            l.contentsScale = scale
        }
        rungPassed.strokeColor = Geo.rgb(0xFFB21F); rungPassed.lineWidth = 3.6; rungPassed.lineCap = .round; rungPassed.fillColor = nil
        rungAhead.strokeColor = CGColor(gray: 1, alpha: 0.6); rungAhead.lineWidth = 2.2; rungAhead.lineCap = .round; rungAhead.fillColor = nil
        tether.strokeColor = Geo.rgb(0xFFF3C9, 0.6); tether.lineWidth = 2; tether.lineDashPattern = [2, 5]; tether.lineCap = .round; tether.fillColor = nil
        strUnder.strokeColor = CGColor(srgbRed: 24 / 255, green: 14 / 255, blue: 0, alpha: 0.42); strUnder.lineCap = .round; strUnder.fillColor = nil
        strOver.strokeColor = Geo.rgb(0xFFF3C9); strOver.lineCap = .round; strOver.fillColor = nil
        knobShadow.fillColor = CGColor(srgbRed: 24 / 255, green: 14 / 255, blue: 0, alpha: 0.35)
        knob.strokeColor = .white; knob.lineWidth = 2
        ripple.fillColor = nil; ripple.strokeColor = Geo.rgb(0xFFD070)
        sparks.fillColor = nil; sparks.strokeColor = Geo.rgb(0xFFD070); sparks.lineWidth = 3; sparks.lineCap = .round
        pulse.fillColor = nil; pulse.strokeColor = Geo.rgb(0xFFD070); pulse.lineWidth = 3
        sun.bounds = CGRect(x: 0, y: 0, width: sunDrawer.L, height: sunDrawer.L)
        sun.needsDisplayOnBoundsChange = false
        root.addSublayer(scrim)
        root.addSublayer(rungPassed); root.addSublayer(rungAhead)
        for img in numeralImages {
            let n = CALayer(); n.delegate = NoAnim.shared; n.contentsScale = scale
            n.contents = img.layerContents(forContentsScale: scale)
            n.bounds = CGRect(origin: .zero, size: img.size); n.isHidden = true
            root.addSublayer(n); numerals.append(n)
        }
        for l in [tether, strUnder, strOver, knobShadow, knob, ripple, pulse, sparks, sun] { root.addSublayer(l) }
        caption.contents = captionImage.layerContents(forContentsScale: scale)
        caption.bounds = CGRect(origin: .zero, size: captionImage.size)
        root.addSublayer(caption)
        label.shadowColor = .black; label.shadowOpacity = 0.28; label.shadowRadius = 8; label.shadowOffset = CGSize(width: 0, height: -4)
        root.addSublayer(label)
        _ = offscreen
    }

    func local(_ p: CGPoint) -> CGPoint { return p.applying(toLocal) }
    func localPath(_ p: CGPath) -> CGPath {
        var t = toLocal
        return p.copy(using: &t) ?? p
    }
    func show() { window.orderFrontRegardless() }
    func hide() { window.orderOut(nil) }
}

final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { return true }
    override var canBecomeMain: Bool { return false }
}

// MARK: the engine

protocol DragHost: AnyObject {
    func dragBegan()
    func dragEnded()
    func dragCommitted(minutes: Double)
    var aiName: String { get }
}

final class DragEngine {
    weak var host: DragHost?
    var clock: () -> Double = { CACurrentMediaTime() * 1000 }
    var reduceMotion: Bool { return forceReduce ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    var reduceTransparency: Bool { return NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }
    var forceReduce: Bool? = nil
    var soundOn = true
    var offscreen = false
    var externalPointer = false   // developer demo feeds the pointer itself

    private(set) var active = false
    var phase = ""           // drag / release / cancel
    var virtualDrag = false
    var ix: CGFloat = 0, iy: CGFloat = 0, sx: CGFloat = 0, sy: CGFloat = 0
    var mx: CGFloat = 0, my: CGFloat = 0
    var step = -1
    var sc: CGFloat = 0.36, scv: CGFloat = 0
    var sagX: CGFloat = 0, sagY: CGFloat = 0, sagVX: CGFloat = 0, sagVY: CGFloat = 0
    var kn: CGFloat = 0, knv: CGFloat = 0
    var pulseT: Double = -10000, last: Double = 0, rT: Double = 0, startT: Double = 0
    var commitStep = -1
    var pkx: CGFloat? = nil, pky: CGFloat = 0
    var posKeep: CGFloat = 0
    var lx0: CGFloat = 0, ly0: CGFloat = 0, th0: CGFloat = 0
    var ux: CGFloat = 0, uy: CGFloat = 1
    var side: CGFloat = 1
    var dEff: CGFloat = 0
    struct Fx { let id: Int; let kind: String; let t0: Double; let x, y: CGFloat; var snd = false; var snd2 = false }
    var fx: [Fx] = []
    private var fxSeq = 0
    var scenes: [Scene] = []
    private var timer: Timer?
    private var hintT0: Double = 0, hintX0: CGFloat = 0
    private var commitWork: DispatchWorkItem?
    private var numeralImages: [NSImage] = []
    private var captionImage: NSImage!
    var screensOverride: [NSScreen]? = nil

    init() {
        numeralImages = Tok.steps.enumerated().map { i, s in
            TextArt.outlined(Tok.short(s.minutes), size: i == 9 ? 18 : 12, weight: .semibold, strokeW: 3)
        }
        captionImage = TextArt.outlined("משכו כדי לבחור זמן", size: 13, weight: .semibold, strokeW: 3.5)
    }

    // MARK: input

    /// icon: the status item's centre in G.
    func begin(iconG: CGPoint, mouseG: CGPoint, virtual: Bool = false) {
        if active { return }
        ix = iconG.x; iy = iconG.y
        let scr = screenRect(containing: iconG)
        sx = ix; sy = max(iy, scr.minY + Tok.anchorY)
        fx = []
        side = sx > scr.midX ? -1 : 1
        active = true; phase = "drag"; step = -1; sc = 0.36; scv = 0; kn = 0; knv = 0; pulseT = -10000
        commitStep = -1; mx = mouseG.x; my = mouseG.y; posKeep = 0
        sagX = 0; sagY = 0; sagVX = 0; sagVY = 0; pkx = nil
        virtualDrag = virtual
        last = clock(); startT = last
        buildScenes()
        host?.dragBegan()
        if !offscreen {
            for s in scenes { s.show() }
            if let s = scenes.first(where: { $0.gRect.contains(iconG) }) ?? scenes.first { s.window.makeKey() }
            let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
        tick()
    }

    func move(to g: CGPoint) {
        guard active, phase == "drag", !virtualDrag else { return }
        mx = g.x; my = g.y
    }

    /// Mouse up. Commits if a step is chosen, else cancels.
    func release() {
        guard active, phase == "drag", !virtualDrag else { return }
        endDrag(commit: step >= 0)
    }
    func cancel() {
        guard active, phase == "drag" else { return }
        virtualDrag = false
        endDrag(commit: false)
    }

    /// Developer demo (AWAKE_DEMO): a scripted pointer path through the real overlay. Returns nil to release.
    var scriptPath: ((Double) -> CGPoint?)? = nil
    var scriptCommits = false
    func scripted(iconG: CGPoint, commit: Bool, path: @escaping (Double, CGPoint) -> CGPoint?) {
        if active { return }
        // set the script before begin(): begin() runs the first frame at once
        hintT0 = clock()
        scriptCommits = commit
        scriptPath = { [weak self] t in
            guard let self else { return nil }
            return path(t, CGPoint(x: self.sx, y: self.sy))
        }
        begin(iconG: iconG, mouseG: CGPoint(x: iconG.x, y: iconG.y + 2), virtual: true)
    }

    func hint(iconG: CGPoint) {
        if active { return }
        hintT0 = clock(); hintX0 = iconG.x; scriptPath = nil   // before begin(): it runs the first frame at once
        begin(iconG: iconG, mouseG: CGPoint(x: iconG.x, y: iconG.y + 2), virtual: true)
    }

    // MARK: internals

    private func screenRect(containing p: CGPoint) -> CGRect {
        let list = screensOverride ?? NSScreen.screens
        for s in list { let r = GSpace.rect(of: s); if r.contains(p) { return r } }
        // a point on the menu bar's top edge (y == minY) counts for the screen below it
        for s in list { let r = GSpace.rect(of: s); if p.x >= r.minX && p.x <= r.maxX && p.y >= r.minY - 2 && p.y <= r.maxY { return r } }
        return list.first.map { GSpace.rect(of: $0) } ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private func buildScenes() {
        scenes.forEach { $0.hide() }
        let list = screensOverride ?? NSScreen.screens
        scenes = list.map { Scene(screen: $0, numeralImages: numeralImages, captionImage: captionImage, offscreen: offscreen) }
    }

    private func endDrag(commit: Bool) {
        let now = clock()
        rT = now
        if commit && !fx.isEmpty { rT = max(rT, fx.map { fxEnd($0) }.max()! - 120) }
        kn = my < sy - 6 ? 0 : hypot(mx - sx, my - sy); knv = 0
        if commit {
            phase = "release"; commitStep = step; knv = -60
            let minutes = Tok.steps[max(0, step)].minutes
            let delay = (reduceMotion ? 0 : 240) + max(0, rT - now)
            let w = DispatchWorkItem { [weak self] in self?.host?.dragCommitted(minutes: minutes) }
            commitWork = w
            if offscreen { host?.dragCommitted(minutes: minutes) }
            else { DispatchQueue.main.asyncAfter(deadline: .now() + delay / 1000, execute: w) }
        } else {
            phase = "cancel"; commitStep = -1; knv = -30
            fx = []
        }
        posKeep = Tok.posFor(kn)
    }

    private func fxEnd(_ q: Fx) -> Double {
        return q.t0 + (q.kind == "line" ? 1000 + Tok.fxLineLag : Tok.fxGulp0 + Tok.fxGulpD)
    }

    private func finish() {
        active = false; phase = ""
        timer?.invalidate(); timer = nil
        for s in scenes { s.hide() }
        scenes = []
        fx = []
        host?.dragEnded()
    }

    private func onStep(_ i: Int) {
        let prev = step, now = clock()
        step = i; pulseT = now
        if i > prev {
            if soundOn { SoundBox.shared.tick(step: i, up: true); if i == 9 { SoundBox.shared.infinity() } }
            for j in max(prev + 1, 5)...max(i, 5) where j <= i {
                guard let kind = Tok.items[j - 5] else { continue }
                let nx = -uy, ny = ux, ns: CGFloat = (nx * side > 0) ? -1 : 1, dd = Tok.steps[j].d
                let lastQ = fx.last
                let t0 = lastQ.map { max(now, $0.t0 + (kind == "line" ? Tok.fxGapLine : Tok.fxGap)) } ?? now
                fxSeq += 1
                fx.append(Fx(id: fxSeq, kind: kind, t0: t0, x: sx + ux * dd + nx * ns * 42, y: sy + uy * dd + ny * ns * 42))
            }
        } else if i < prev {
            if soundOn { SoundBox.shared.tick(step: max(i, 0), up: false) }
        }
        if !virtualDrag && !offscreen {
            let hp = NSHapticFeedbackManager.defaultPerformer
            if i == 5 || i == 8 { hp.perform(.levelChange, performanceTime: .now) }
            else if i == 9 {
                hp.perform(.levelChange, performanceTime: .now)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { hp.perform(.generic, performanceTime: .now) }
            } else { hp.perform(.generic, performanceTime: .now) }
            if i >= 0 && NSWorkspace.shared.isVoiceOverEnabled {
                NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                                     userInfo: [.announcement: labelMain(i), .priority: NSAccessibilityPriorityLevel.high.rawValue])
            }
        }
    }

    func labelMain(_ i: Int) -> String {
        let m = Tok.steps[i].minutes
        return m.isInfinite ? "∞ בלי הגבלה" : "עד " + Tok.name(m)
    }

    /// One frame. Public so the self-test can drive it with a synthetic clock.
    func tick() {
        guard active else { return }
        let now = clock()
        var dt = CGFloat(min(0.033, (now - last) / 1000)); if dt <= 0 { dt = 0.016 }
        last = now
        let reduce = reduceMotion
        if virtualDrag, let script = scriptPath {
            if let g = script(now - hintT0) { mx = g.x; my = g.y }
            else { virtualDrag = false; scriptPath = nil; endDrag(commit: scriptCommits && step >= 0) }
        } else if virtualDrag {
            let p = (now - hintT0) / 1500
            if p >= 1 { virtualDrag = false; endDrag(commit: false) }
            else {
                let dd = 92 * CGFloat(pow(sin(p * .pi), 0.85)) + 3
                mx = hintX0 - 0.35 * dd; my = sy + 0.94 * dd
            }
        } else if phase == "drag" && !offscreen && !externalPointer {
            let g = GSpace.fromCocoa(NSEvent.mouseLocation); mx = g.x; my = g.y
            NSCursor.closedHand.set()
        }
        let dx = mx - sx, dy = my - sy, d = hypot(dx, dy)
        if phase == "drag" { if d > 1 { ux = dx / d; uy = dy / d } }
        var kd = d
        dEff = (phase == "drag" && my < sy - 6) ? 0 : d
        if phase == "drag" { let ns = Tok.stepFor(dEff, step); if ns != step { onStep(ns) } }
        else {
            knv += (-Tok.relK * kn - Tok.relC * knv) * dt; kn += knv * dt
            if kn < Tok.relMin { kn = Tok.relMin; knv = abs(knv) * 0.3 }
            kd = reduce ? 0 : kn
        }
        let kx = sx + ux * kd, ky = sy + uy * kd
        if pkx == nil { pkx = kx; pky = ky }
        let vx = (kx - pkx!) / dt, vy = (ky - pky) / dt; pkx = kx; pky = ky
        let tx = reduce ? 0 : clampf(-vx * Tok.sagGain, -Tok.sagMax, Tok.sagMax), ty = reduce ? 0 : clampf(-vy * Tok.sagGain, -Tok.sagMax, Tok.sagMax)
        sagVX += ((tx - sagX) * Tok.sagK - sagVX * Tok.sagC) * dt; sagVY += ((ty - sagY) * Tok.sagK - sagVY * Tok.sagC) * dt
        sagX += sagVX * dt; sagY += sagVY * dt
        if phase == "release" {
            let p = CGFloat(max(0, (now - rT) / 1000))
            if reduce { sc = 1 }
            else { sc = p < 0.26 ? 1 + 0.2 * sin(p / 0.26 * .pi) : (p < 0.38 ? 1 : lerpf(1, 0.36, clampf((p - 0.38) / 0.18, 0, 1))) }
        } else if phase == "cancel" {
            let p = CGFloat((now - rT) / 1000)
            sc = reduce ? 1 : lerpf(1, 0.36, clampf((p - 0.1) / 0.2, 0, 1))
        } else if reduce {
            sc = 1
        } else {
            scv += ((1 - sc) * Tok.growK - scv * Tok.growC) * dt; sc += scv * dt
        }
        draw(now: now, d: d, kx: kx, ky: ky)
        if phase != "drag" {
            let p = now - rT, end: Double = reduce ? 150 : (phase == "release" ? 620 : 380)
            if p >= end { finish(); return }
        }
    }

    // MARK: drawing

    private func draw(now: Double, d: CGFloat, kx: CGFloat, ky: CGFloat) {
        let drag = phase == "drag", reduce = reduceMotion
        var pos = drag ? Tok.posFor(dEff) : posKeep
        if drag { posKeep = pos }
        if reduce && drag { pos = CGFloat(max(0, step)) }   // the sun steps instead of animating (spec 5)
        let f = clampf(pos / 9, 0, 1), isInf = drag ? step == 9 : commitStep == 9
        let nx = -uy, ny = ux

        // ladder
        let ladP = CGMutablePath(), ladA = CGMutablePath()
        var numPos: [CGPoint?] = Array(repeating: nil, count: 10)
        if drag && dEff >= 8 {
            for (i, s) in Tok.steps.enumerated() {
                let px = sx + ux * s.d, py = sy + uy * s.d
                let passed = d >= s.d - 0.5, near = i <= step + 3 || i >= 5
                let path = passed ? ladP : ladA
                path.move(to: CGPoint(x: px - nx * 9, y: py - ny * 9)); path.addLine(to: CGPoint(x: px + nx * 9, y: py + ny * 9))
                if !passed && near {
                    let ns: CGFloat = (nx * side > 0) ? -1 : 1
                    numPos[i] = CGPoint(x: px + nx * ns * 22, y: py + ny * ns * 22)
                }
            }
        }
        // strings
        let w = lerpf(3.6, 1.5, clampf(pos / 9, 0, 1))
        let rad = Tok.sunR * sc
        let sunY = lerpf(iy, sy, clampf((sc - 0.36) / 0.5, 0, 1))
        let above = drag && my < sy - 6
        var strPath: CGPath? = nil, tetherPath: CGPath? = nil
        if above {
            let t = CGMutablePath(); t.move(to: CGPoint(x: ix, y: iy)); t.addLine(to: CGPoint(x: sx, y: sunY)); tetherPath = t
        } else {
            let ax = sx + ux * rad * 0.5, ay = sy + uy * rad * 0.5
            let p = CGMutablePath(); p.move(to: CGPoint(x: ax, y: ay))
            p.addQuadCurve(to: CGPoint(x: kx, y: ky), control: CGPoint(x: (ax + kx) / 2 + sagX, y: (ay + ky) / 2 + sagY))
            strPath = p
        }
        let kr: CGFloat = drag ? (step < 0 ? 7 : 9) : 8
        let knobFill = (step >= 0 || !drag) ? Geo.rgb(0xFFB21F) : Geo.rgb(0xFFF3C9)

        // release ripple + sparks, step pulse
        var ripplePath: CGPath? = nil, rippleAlpha: CGFloat = 0, rippleW: CGFloat = 1
        var sparkPath: CGPath? = nil, sparkAlpha: CGFloat = 0
        if phase == "release" && !reduce {
            let p = clampf(CGFloat((now - rT) / 520), 0, 1), n = isInf ? 16 : 10
            ripplePath = CGPath(ellipseIn: CGRect(x: sx - (30 + 90 * p), y: sunY - (30 + 90 * p), width: 2 * (30 + 90 * p), height: 2 * (30 + 90 * p)), transform: nil)
            rippleAlpha = 0.7 * (1 - p); rippleW = 4 * (1 - p) + 1
            let sp = CGMutablePath()
            for k in 0..<n {
                let an = CGFloat(k) / CGFloat(n) * .pi * 2 + 0.3, r0 = 44 + 80 * p * (isInf ? 1.4 : 1)
                sp.move(to: CGPoint(x: sx + cos(an) * r0, y: sunY + sin(an) * r0)); sp.addLine(to: CGPoint(x: sx + cos(an) * (r0 + 10), y: sunY + sin(an) * (r0 + 10)))
            }
            sparkPath = sp; sparkAlpha = 1 - p
        }
        let pa = clampf(CGFloat(1 - (now - pulseT) / 260), 0, 1)
        var pulsePath: CGPath? = nil
        if drag && pa > 0 && !reduce && step >= 0 {
            let r = 44 + 30 * (1 - pa)
            pulsePath = CGPath(ellipseIn: CGRect(x: sx - r, y: sunY - r, width: 2 * r, height: 2 * r), transform: nil)
        }

        // sun + caffeine fx
        let shake = reduce ? 0 : pow(f, 2) * 2.6
        let jx = CGFloat.random(in: -1...1) * shake, jy = CGFloat.random(in: -1...1) * shake
        let p: SunP = isInf ? Geo.K[5] : Geo.params(at: f)
        let pulse = 1 + (reduce ? 0 : 0.28 * pa)
        let rot: CGFloat = isInf && !reduce ? CGFloat((now / 55).truncatingRemainder(dividingBy: 360)) : 0
        let scl = (sc + (reduce ? 0 : 0.015 * CGFloat(sin(now / 350)))) * 0.91
        let jt: CGFloat = reduce ? 0 : (f > 0.55 ? (f - 0.55) * 0.9 : 0)
        let jr = (0..<4).map { _ in CGFloat.random(in: -1...1) }
        var gul: CGFloat = 0, nose: CGFloat = 0, sniff: CGFloat = 0, shk: CGFloat = 0, pulseX: CGFloat = 1
        var hdx: CGFloat = 0, hdy: CGFloat = 0, hrot: CGFloat = 0, hsy: CGFloat = 1
        var items: [ItemDraw] = [], stars: [StarDraw] = []
        var bar: (left: CGFloat, y: CGFloat, w: CGFloat, U: CGFloat)? = nil
        let U = scl, mX = sx, mY = sunY + 21.5 * U, lineY = sunY + 34 * U, LW = 46 * U
        fx = fx.filter { now - $0.t0 < Tok.fxKeep }
        for qi in fx.indices {
            let q = fx[qi]
            let raw = now - q.t0; if raw < 0 { continue }
            let line = q.kind == "line", k = scl * 1.15 * (Tok.itemSize[q.kind] ?? 1)
            let t = line ? (raw >= Tok.fxLineFly ? raw - Tok.fxLineLag : min(raw, 329)) : raw
            if reduce && !line {
                // Reduce Motion: fade in at the mouth and out, no flight (spec 2.4)
                let a: CGFloat = raw < 150 ? CGFloat(raw / 150) : (raw >= Tok.fxGulp0 ? CGFloat(max(0, 1 - (raw - Tok.fxGulp0) / 150)) : 1)
                if a > 0 { items.append(ItemDraw(id: q.id, kind: q.kind, x: mX, y: mY, scale: k * 0.8, rot: 0, alpha: a)) }
            } else if raw < Tok.fxPop {
                let u = CGFloat(raw / Tok.fxPop), z = u < 0.7 ? u / 0.7 * 1.3 : 1.3 - 0.3 * (u - 0.7) / 0.3
                items.append(ItemDraw(id: q.id, kind: q.kind, x: q.x, y: q.y, scale: z * k, rot: 0, alpha: 1))
            } else if raw < Tok.fxHang {
                let u = CGFloat((raw - Tok.fxPop) / (Tok.fxHang - Tok.fxPop)), wb = reduce ? 0 : sin(u * .pi * 2)
                items.append(ItemDraw(id: q.id, kind: q.kind, x: q.x, y: q.y, scale: (1 + 0.05 * sin(u * .pi)) * k, rot: wb * 4, alpha: 1))
            } else if !line && raw < Tok.fxGulp0 {
                let u = CGFloat((raw - Tok.fxHang) / Tok.fxFly), e = u * u * (3 - 2 * u)
                let x = lerpf(q.x, mX, e), y = lerpf(q.y, mY, e) - sin(u * .pi) * 16
                let z = u < 0.8 ? lerpf(1, 0.8, u / 0.8) : lerpf(0.8, 0.25, (u - 0.8) / 0.2)
                items.append(ItemDraw(id: q.id, kind: q.kind, x: x, y: y, scale: z * k, rot: -14 * u, alpha: 1))
            }
            if !line && raw >= Tok.fxGulp0 && raw < Tok.fxGulp0 + Tok.fxGulpD {
                let u = CGFloat((raw - Tok.fxGulp0) / Tok.fxGulpD); gul = max(gul, sin(u * .pi))
                if !q.snd { fx[qi].snd = true; if soundOn { SoundBox.shared.gulp() } }
                for a2 in 0..<4 {
                    let an = -CGFloat.pi / 2 + (CGFloat(a2) - 1.5) * 0.7, r = 10 + 34 * u
                    stars.append(StarDraw(x: mX + cos(an) * r * 1.2, y: mY - 8 + sin(an) * r, k: (1 - u) * U * 1.2, a: 1 - u))
                }
            }
            if line {
                if raw >= Tok.fxHang && raw < Tok.fxLineFly {
                    let u = CGFloat((raw - Tok.fxHang) / (Tok.fxLineFly - Tok.fxHang)), e = u * u * (3 - 2 * u)
                    if reduce { items.append(ItemDraw(id: q.id, kind: q.kind, x: sx, y: lineY, scale: 0.8 * k, rot: 0, alpha: 1 - e)) }
                    else { items.append(ItemDraw(id: q.id, kind: q.kind, x: lerpf(q.x, sx, e), y: lerpf(q.y, lineY, e), scale: lerpf(1, 0.8, e) * k, rot: 0, alpha: 1)) }
                }
                if t >= 330 && t < 560 {
                    let u = CGFloat((t - 330) / 230), hx = lerpf(0.5, -0.5, clampf((u - 0.25) / 0.7, 0, 1)) * LW * 0.9
                    let left = sx - LW / 2, right = clampf(sx + hx + 3 * U, left, sx + LW / 2)
                    let ww = right - left
                    if ww > 1 { bar = (left, lineY, ww, U) }
                }
                if t >= 330 {
                    nose = max(nose, clampf(CGFloat((t - 330) / 60), 0, 1) * (1 - clampf(CGFloat((t - 760) / 140), 0, 1)))
                    if t < 560 {
                        let u = CGFloat((t - 330) / 230), dipE = clampf(u / 0.3, 0, 1), ease = dipE * dipE * (3 - 2 * dipE)
                        hdy = 18 * U * ease + sin(u * .pi * 4) * 3 * U
                        hdx = lerpf(0.5, -0.5, clampf((u - 0.25) / 0.7, 0, 1)) * LW * 0.9 * 0.7
                        hrot = -13 * ease + sin(u * .pi * 4) * 5; hsy = 1 - 0.05 * ease
                        sniff = max(sniff, 0.5 + 0.5 * abs(sin(u * .pi * 2.2)))
                    } else if t < 620 {
                        let u = CGFloat((t - 560) / 60), e = 1 - pow(1 - u, 3)
                        hdy = lerpf(18 * U, -19 * U, e); hdx = lerpf(-0.5 * LW * 0.63, -3 * U, e); hrot = lerpf(-13, 23, e); hsy = lerpf(0.95, 1.12, e)
                        sniff = 1.3; pulseX = 1.5; shk = max(shk, 2)
                    } else {
                        let k2 = CGFloat((t - 620) / 1000), dmp = exp(-k2 * 8)
                        hdy = -19 * U * dmp * cos(k2 * 36); hdx = -3 * U * dmp; hrot = 23 * dmp * cos(k2 * 36); hsy = 1 + 0.12 * dmp * cos(k2 * 36)
                        sniff = max(sniff, dmp); pulseX = 1 + 0.5 * dmp; shk = max(shk, 1.6 * dmp)
                    }
                }
                if t >= 380 && !q.snd2 { fx[qi].snd2 = true; if soundOn { SoundBox.shared.snort() } }
                if t >= 600 && t < 1000 {
                    let u = CGFloat((t - 600) / 400)
                    for a2 in 0..<7 {
                        let an = CGFloat(a2) / 7 * .pi * 2 + 0.4, r = 30 * U + 46 * u
                        stars.append(StarDraw(x: sx + cos(an) * r, y: sunY + sin(an) * r, k: (1 - u) * U * 1.3, a: 1 - u))
                    }
                }
            }
        }
        if reduce { gul *= 0.4; shk = 0 }
        let sj = shk * CGFloat.random(in: -1...1), sq = 0.08 * gul, hr: CGFloat = reduce ? 0 : 1
        var sf = SunFrame()
        sf.p = p
        sf.opts = Geo.SunOpts(lookX: ux * 0.8, pulse: pulse * pulseX, rayRot: rot, jitter: jt, jr: jr, mouthSq: 1 - 0.8 * gul, nose: nose, sniff: sniff)
        sf.cx = sx; sf.cy = sunY
        sf.tx = sx + jx + sj + hdx * hr; sf.ty = sunY + jy + hdy * hr; sf.rot = hrot * hr
        sf.scx = scl * (1 + sq); sf.scy = scl * (1 - sq) * (reduce ? 1 : hsy)
        sf.stars = stars; sf.bar = bar

        // label
        var labelPos: CGPoint? = nil, labelRot: CGFloat = 0, labelScale: CGFloat = 1, labelAlpha: Float = 0
        let labelSize = currentLabelSize()
        if drag {
            if step >= 0 {
                let hw = labelSize.width / 2
                let scr = screenRect(containing: CGPoint(x: kx, y: ky))
                let lx = clampf(kx + side * (hw + 26), scr.minX + hw + 8, scr.maxX - hw - 8)
                let ly = clampf(ky + 30, scr.minY + 40, scr.maxY - 40)
                var th = atan2(uy, ux) * 180 / .pi; if th > 90 { th -= 180 }; if th < -90 { th += 180 }
                th = clampf(th, -Tok.maxRot, Tok.maxRot)
                let pop = 1 + (reduce ? 0 : 0.18 * clampf(CGFloat(1 - (now - pulseT) / 200), 0, 1))
                lx0 = lx; ly0 = ly; th0 = th
                labelPos = CGPoint(x: lx, y: ly); labelRot = th; labelScale = pop; labelAlpha = 1
            }
        } else if phase == "release" {
            let p2 = clampf(CGFloat((now - rT) / 300), 0, 1), e = p2 * p2
            labelPos = CGPoint(x: lerpf(lx0, sx, e), y: lerpf(ly0, sy, e)); labelRot = th0; labelScale = lerpf(1, 0.4, e)
            labelAlpha = Float(clampf(1 - p2 * 0.9, 0, 1))
        }

        // scrim / overlay opacity
        var scrimA: CGFloat = clampf(CGFloat((now - startT) / 150), 0, 1) * (reduce ? 0.7 : 1)
        var allA: Float = 1
        if phase != "drag" {
            let end: Double = reduce ? 150 : (phase == "release" ? 620 : 380)
            let left = end - (now - rT)
            if reduce { allA = Float(clampf(CGFloat(left / 150), 0, 1)) }
            else { scrimA *= clampf(CGFloat(left / 160), 0, 1) }
        }

        // push to every screen
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let mainLabel = step >= 0 ? labelMain(step) : ""
        for s in scenes {
            s.root.opacity = allA
            s.scrim.opacity = Float(scrimA)
            let c = s.local(CGPoint(x: sx, y: sy))
            let farthest = [CGPoint(x: 0, y: 0), CGPoint(x: s.root.bounds.width, y: 0), CGPoint(x: 0, y: s.root.bounds.height), CGPoint(x: s.root.bounds.width, y: s.root.bounds.height)]
                .map { hypot($0.x - c.x, $0.y - c.y) }.max() ?? 1000
            let W = s.root.bounds.width, H = s.root.bounds.height
            s.scrim.startPoint = CGPoint(x: c.x / W, y: c.y / H)
            s.scrim.endPoint = CGPoint(x: (c.x + farthest) / W, y: (c.y + farthest) / H)
            s.rungPassed.path = s.localPath(ladP); s.rungAhead.path = s.localPath(ladA)
            for (i, n) in s.numerals.enumerated() {
                if let np = numPos[i] { n.isHidden = false; n.position = s.local(np) } else { n.isHidden = true }
            }
            s.tether.path = tetherPath.map { s.localPath($0) }
            s.strUnder.path = strPath.map { s.localPath($0) }; s.strOver.path = s.strUnder.path
            s.strUnder.lineWidth = w + 3.2; s.strOver.lineWidth = w
            let kc = CGPoint(x: kx, y: ky)
            s.knobShadow.path = s.localPath(CGPath(ellipseIn: CGRect(x: kc.x - kr - 3, y: kc.y - kr - 3, width: 2 * (kr + 3), height: 2 * (kr + 3)), transform: nil))
            s.knob.path = s.localPath(CGPath(ellipseIn: CGRect(x: kc.x - kr, y: kc.y - kr, width: 2 * kr, height: 2 * kr), transform: nil))
            s.knob.fillColor = knobFill
            s.ripple.path = ripplePath.map { s.localPath($0) }; s.ripple.opacity = Float(rippleAlpha); s.ripple.lineWidth = rippleW
            s.sparks.path = sparkPath.map { s.localPath($0) }; s.sparks.opacity = Float(sparkAlpha)
            s.pulse.path = pulsePath.map { s.localPath($0) }; s.pulse.opacity = Float(0.55 * pa)
            // sun: redraw only on the screen it is on
            let sunRect = CGRect(x: sx - 130, y: sunY - 130, width: 260, height: 260)
            if s.gRect.intersects(sunRect) {
                s.sun.isHidden = false
                s.sun.position = s.local(CGPoint(x: sx, y: sunY))
                s.sunDrawer.frame = sf
                s.sun.setNeedsDisplay()
            } else { s.sun.isHidden = true }
            // items
            var seen = Set<Int>()
            for it in items {
                seen.insert(it.id)
                let pair: (CALayer, ItemDrawer)
                if let e = s.items[it.id] { pair = e }
                else {
                    let dr = ItemDrawer(kind: it.kind), l = CALayer()
                    l.delegate = dr; l.bounds = CGRect(x: 0, y: 0, width: 40, height: 40); l.contentsScale = s.scale * 2
                    s.root.insertSublayer(l, above: s.sun)
                    pair = (l, dr); s.items[it.id] = pair
                }
                let (l, dr) = pair
                l.position = s.local(CGPoint(x: it.x, y: it.y))
                l.transform = CATransform3DConcat(CATransform3DMakeScale(it.scale, it.scale, 1), CATransform3DMakeRotation(-it.rot * .pi / 180, 0, 0, 1))
                l.opacity = Float(it.alpha)
                if it.kind == "coffee" || dr.t == 0 { dr.t = now; l.setNeedsDisplay() }
            }
            for (id, pair) in s.items where !seen.contains(id) { pair.0.removeFromSuperlayer(); s.items[id] = nil }
            // caption
            if drag && dEff < Tok.dead {
                s.caption.isHidden = false
                s.caption.position = s.local(CGPoint(x: sx, y: sunY + 72 - 4))
            } else { s.caption.isHidden = true }
            // label
            if let lp = labelPos, labelAlpha > 0 {
                let key = mainLabel + (reduceTransparency ? "s" : "")
                if s.labelKey != key, step >= 0 || phase == "release" {
                    if step >= 0 {
                        let img = TextArt.label(mainLabel, inf: step == 9, sub: "כש-\(host?.aiName ?? "Claude") עובד", solid: reduceTransparency)
                        s.label.contents = img.layerContents(forContentsScale: s.scale)
                        s.label.bounds = CGRect(origin: .zero, size: img.size)
                        s.labelKey = key
                    }
                }
                s.label.isHidden = false
                // The prototype rotates the pill about its own top-left-anchored centre (CSS transform-origin),
                // which shifts it off (lx, ly) as it tilts. The design review approved that placement, so it is kept.
                let hw = s.label.bounds.width / 2, hh = s.label.bounds.height / 2, ra = labelRot * .pi / 180
                let rx = (hw * cos(ra) - hh * sin(ra)) * labelScale, ry = (hw * sin(ra) + hh * cos(ra)) * labelScale
                s.label.position = s.local(CGPoint(x: lp.x + hw - rx, y: lp.y + hh - ry))
                s.label.transform = CATransform3DConcat(CATransform3DMakeScale(labelScale, labelScale, 1), CATransform3DMakeRotation(-labelRot * .pi / 180, 0, 0, 1))
                s.label.opacity = labelAlpha
            } else { s.label.isHidden = true }
        }
        CATransaction.commit()
    }

    private var labelSizeCache: [String: CGSize] = [:]
    private func currentLabelSize() -> CGSize {
        guard step >= 0 else { return CGSize(width: 120, height: 40) }
        let key = labelMain(step)
        if let s = labelSizeCache[key] { return s }
        let s = TextArt.label(key, inf: step == 9, sub: "כש-\(host?.aiName ?? "Claude") עובד", solid: false).size
        labelSizeCache[key] = s
        return s
    }
}
