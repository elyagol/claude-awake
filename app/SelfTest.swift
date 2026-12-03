// Developer self-test: `ClaudeAwake --selftest <outdir>`.
// Logic checks (ladder, hysteresis, fx queue, commit/cancel) plus frozen frames of the real overlay
// layers rendered to PNG, and the menu-bar icon set. Never runs in normal use.
import AppKit

final class TestHost: DragHost {
    var committed: [Double] = []
    var began = 0, ended = 0
    func dragBegan() { began += 1 }
    func dragEnded() { ended += 1 }
    func dragCommitted(minutes: Double) { committed.append(minutes) }
    var aiName: String { return "Claude" }
}

enum SelfTest {
    static var fails = 0
    static func check(_ ok: Bool, _ what: String) {
        print((ok ? "PASS " : "FAIL ") + what)
        if !ok { fails += 1 }
    }

    static func run(_ args: [String]) {
        _ = NSApplication.shared
        let out = args.drop(while: { $0 != "--selftest" }).dropFirst().first ?? "/tmp/awake-selftest"
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        logic()
        drags(out)
        icons(out)
        print(fails == 0 ? "ALL PASS" : "\(fails) FAILED")
    }

    static func logic() {
        // every step's own start distance + hysteresis
        for (i, s) in Tok.steps.enumerated() {
            check(Tok.stepFor(s.d + 4, i == 0 ? -1 : i - 1) == i, "enter step \(i) at d=\(s.d)+4")
            if i > 0 { check(Tok.stepFor(s.d + 3, i - 1) == i - 1, "not yet step \(i) at d=\(s.d)+3") }
            if i > 0 { check(Tok.stepFor(s.d - 3, i) == i, "hold step \(i) at d=\(s.d)-3 going down") }
            check(Tok.stepFor(s.d - 4.5, i) == i - 1, "leave step \(i) at d=\(s.d)-4.5")
        }
        check(Tok.stepFor(10, -1) == -1, "dead zone d=10")
        check(Tok.stepFor(500, -1) == 9, "far pull = infinity")
        check(abs(Tok.posFor(52) - 1) < 0.001 && abs(Tok.posFor(376) - 9) < 0.001, "fill position at rungs")
        check(Tok.name(120) == "שעתיים" && Tok.name(.infinity) == "∞", "names")
    }

    static func makeEngine(_ host: TestHost, clock: UnsafeMutablePointer<Double>, reduce: Bool = false) -> DragEngine {
        let e = DragEngine()
        e.offscreen = true
        e.soundOn = false
        e.forceReduce = reduce
        e.host = host
        e.screensOverride = [NSScreen.main ?? NSScreen.screens[0]]
        e.clock = { clock.pointee }
        return e
    }

    /// Pull from the icon to (dist, angle) over `pullMs`, hold for `holdMs`, return the engine mid-flight.
    static func pull(_ e: DragEngine, clock: UnsafeMutablePointer<Double>, icon: CGPoint, dist: CGFloat, angleDeg: CGFloat, pullMs: Double, holdMs: Double) {
        e.begin(iconG: icon, mouseG: CGPoint(x: icon.x, y: icon.y + 5))
        let a = angleDeg * .pi / 180
        let steps = max(1, Int(pullMs / 16))
        for k in 1...steps {
            clock.pointee += 16
            let d = dist * CGFloat(k) / CGFloat(steps)
            e.move(to: CGPoint(x: e.sx - sin(a) * d, y: e.sy + cos(a) * d))
            e.tick()
        }
        var held = 0.0
        while held < holdMs { clock.pointee += 16; held += 16; e.tick() }
    }

    static func snap(_ e: DragEngine, _ path: String, dark: Bool, crop: CGRect) {
        guard let s = e.scenes.first else { print("no scene"); return }
        let sc: CGFloat = 2
        let W = Int(crop.width * sc), H = Int(crop.height * sc)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        // desktop stand-in, like the prototype's light and dark backgrounds
        let g = CGGradient(colorsSpace: cs, colors: (dark ? [Geo.rgb(0x10172B), Geo.rgb(0x2B1D33)] : [Geo.rgb(0xB9D3EE), Geo.rgb(0xF6DCC6)]) as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: W, y: H), options: [])
        // menu bar strip
        ctx.setFillColor(dark ? CGColor(gray: 0.12, alpha: 0.8) : CGColor(gray: 0.93, alpha: 0.8))
        let barTopLocal = s.gRect.height - (0 - crop.minY)   // not used for math below, kept for clarity
        _ = barTopLocal
        ctx.scaleBy(x: sc, y: sc)
        // map: crop rect (in G) -> bitmap. Root layer is local y-up; local = (g.x - gx0, H - (g.y - gy0)).
        let localCropMinY = s.gRect.height - (crop.maxY - s.gRect.minY)
        ctx.fill(CGRect(x: 0, y: crop.height - (24 - (crop.minY - s.gRect.minY)), width: crop.width, height: 24))
        ctx.translateBy(x: -(crop.minX - s.gRect.minX), y: -localCropMinY)
        func disp(_ l: CALayer) { l.displayIfNeeded(); l.sublayers?.forEach(disp) }
        disp(s.root)
        s.root.render(in: ctx)
        if let img = ctx.makeImage() {
            let rep = NSBitmapImageRep(cgImage: img)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }

    static func drags(_ out: String) {
        let scr = NSScreen.main ?? NSScreen.screens[0]
        let gr = GSpace.rect(of: scr)
        let icon = CGPoint(x: gr.maxX - 140, y: gr.minY + 12)
        let crop = CGRect(x: gr.maxX - 640, y: gr.minY, width: 640, height: 520)
        let clk = UnsafeMutablePointer<Double>.allocate(capacity: 1); clk.pointee = 100_000

        // 1) every step: pull, release, check the committed duration
        for (i, s) in Tok.steps.enumerated() {
            let host = TestHost(), e = makeEngine(host, clock: clk)
            pull(e, clock: clk, icon: icon, dist: s.d + 10, angleDeg: 35, pullMs: 400, holdMs: 100)
            check(e.step == i, "drag to d=\(s.d + 10) shows step \(i) (\(Tok.name(s.minutes)))")
            e.release()
            for _ in 0..<400 { clk.pointee += 16; e.tick() }
            check(host.committed == [s.minutes], "release commits \(Tok.name(s.minutes)), got \(host.committed)")
            check(host.ended == 1 && !e.active, "overlay closes after release")
        }
        // 2) dead zone and above-the-anchor releases cancel
        do {
            let host = TestHost(), e = makeEngine(host, clock: clk)
            pull(e, clock: clk, icon: icon, dist: 15, angleDeg: 20, pullMs: 200, holdMs: 50)
            e.release(); for _ in 0..<100 { clk.pointee += 16; e.tick() }
            check(host.committed.isEmpty && host.ended == 1, "release in dead zone cancels")
            let h2 = TestHost(), e2 = makeEngine(h2, clock: clk)
            pull(e2, clock: clk, icon: icon, dist: 200, angleDeg: 35, pullMs: 300, holdMs: 50)
            e2.cancel(); for _ in 0..<100 { clk.pointee += 16; e2.tick() }
            check(h2.committed.isEmpty && h2.ended == 1, "Esc cancels with step 6 showing")
        }
        // 3) queue: one flick to infinity queues coffee, cup, can, line at 0/380/760/1280
        do {
            let host = TestHost(), e = makeEngine(host, clock: clk)
            e.begin(iconG: icon, mouseG: CGPoint(x: icon.x, y: icon.y + 5))
            clk.pointee += 16; e.move(to: CGPoint(x: e.sx - 230, y: e.sy + 330)); e.tick()
            let t0 = e.fx.first?.t0 ?? 0
            let offs = e.fx.map { Int($0.t0 - t0) }, kinds = e.fx.map { $0.kind }
            check(kinds == ["coffee", "cola", "energy", "line"], "items in order: \(kinds)")
            check(offs == [0, 380, 760, 1280], "queue offsets \(offs)")
            e.release()
            // commit waits for the queue: still open at 2.5 s, closed by 3.3 s
            var closedAt = 0.0; let r0 = clk.pointee
            for _ in 0..<300 { clk.pointee += 16; e.tick(); if !e.active { closedAt = clk.pointee - r0; break } }
            check(closedAt > 2400 && closedAt < 3300, "overlay held for the queue, closed at \(Int(closedAt)) ms")
            check(host.committed == [.infinity], "flick to infinity commits no cap")
        }
        // 4) frozen frames for the eye
        let shots: [(String, CGFloat, CGFloat, Double, Bool)] = [
            ("01-deadzone", 14, 30, 200, false),
            ("02-15min", 40, 35, 300, false),
            ("03-45min", 150, 35, 400, false),
            ("04-1h-coffee-hang", 190, 35, 200, false),       // coffee at its rung (hang)
            ("05-1h-coffee-flight", 190, 35, 520, false),     // mid flight
            ("06-1h-gulp", 190, 35, 900, false),              // gulp + stars
            ("07-2h-cup", 236, 35, 220, false),
            ("08-3h-can", 284, 35, 220, false),
            ("09-4h", 330, 35, 2200, false),
            ("10-inf-tile", 390, 35, 1480, false),
            ("11-inf-dip", 390, 35, 1280 + 700, false),
            ("12-inf-jerk", 390, 35, 1280 + 880, false),
            ("13-inf-after", 390, 35, 3600, false),
            ("14-2h-dark", 236, 20, 1400, true),
            ("15-30min-left", 120, -50, 400, false),
        ]
        for (name, dist, ang, hold, dark) in shots {
            let host = TestHost(), e = makeEngine(host, clock: clk)
            pull(e, clock: clk, icon: icon, dist: dist, angleDeg: ang, pullMs: 240, holdMs: hold)
            snap(e, out + "/\(name).png", dark: dark, crop: crop)
        }
        // release mid-pop
        do {
            let host = TestHost(), e = makeEngine(host, clock: clk)
            pull(e, clock: clk, icon: icon, dist: 150, angleDeg: 35, pullMs: 240, holdMs: 300)
            e.release(); for _ in 0..<9 { clk.pointee += 16; e.tick() }
            snap(e, out + "/16-release-pop.png", dark: false, crop: crop)
        }
        // reduce motion
        do {
            let host = TestHost(), e = makeEngine(host, clock: clk, reduce: true)
            pull(e, clock: clk, icon: icon, dist: 190, angleDeg: 35, pullMs: 240, holdMs: 500)
            snap(e, out + "/17-reduce-1h.png", dark: false, crop: crop)
        }
    }

    static func icons(_ out: String) {
        var list: [(String, NSImage)] = [("moon", Geo.templateMoon()), ("waiting", Geo.templateSun(Geo.waiting, key: "t-w")), ("working", Geo.templateSun(Geo.working, key: "t-k"))]
        for n in stride(from: 7, through: 1, by: -1) { list.append(("w\(n)", Geo.templateSun(Geo.working, lit: Geo.litMask(n), key: "t-k\(n)"))) }
        var dz = Geo.K[0]; dz.rayLen = 0.9
        list.append(("drowsy", Geo.templateSun(dz, lit: Geo.litMask(1), key: "t-d")))
        for (i, k) in Geo.K.enumerated() { list.append(("K\(i)", Geo.templateSun(k, key: "t-K\(i)"))) }
        let cell: CGFloat = 80, W = cell * CGFloat(list.count), H: CGFloat = 4 * cell
        let img = NSImage(size: NSSize(width: W, height: H), flipped: false) { _ in
            for (row, (bg, fg, sz)) in [(NSColor(white: 0.91, alpha: 1), NSColor.black, CGFloat(18)), (NSColor(white: 0.17, alpha: 1), NSColor.white, 18),
                                        (NSColor(white: 0.91, alpha: 1), NSColor.black, 72), (NSColor(white: 0.17, alpha: 1), NSColor.white, 72)].enumerated() {
                bg.setFill(); NSRect(x: 0, y: H - CGFloat(row + 1) * cell, width: W, height: cell).fill()
                for (i, (_, im)) in list.enumerated() {
                    let r = NSRect(x: CGFloat(i) * cell + (cell - sz) / 2, y: H - CGFloat(row + 1) * cell + (cell - sz) / 2, width: sz, height: sz)
                    let tinted = NSImage(size: r.size, flipped: false) { rr in
                        im.draw(in: rr); fg.set(); rr.fill(using: .sourceAtop); return true
                    }
                    tinted.draw(in: r)
                }
            }
            return true
        }
        if let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out + "/icons.png"))
        }
        print("icons: " + list.map { $0.0 }.joined(separator: " "))
    }
}
