// Claude Awake v2 - menu-bar switch for claude-lid-awake.
// Each switch (Claude, GPT) lets the Mac stay awake with the lid closed, only while that app is working,
// and only inside the time window picked by dragging the sun (or from the menu). Off: normal sleep.
// Switches are flag files the root watcher reads; each carries its expiry (epoch seconds, or "inf"),
// so a timer still ends on time if this app is closed or crashes.
import AppKit
import ServiceManagement

let home = FileManager.default.homeDirectoryForCurrentUser.path
let flagDir = ProcessInfo.processInfo.environment["AWAKE_FLAGDIR"] ?? (home + "/Library/Application Support/ClaudeLidAwake")
let daemonPlist = "/Library/LaunchDaemons/com.elyagol.claude-lid-awake.plist"
let daemonScript = "/usr/local/libexec/claude-lid-awake.sh"
let statePath = "/var/run/claude-lid-awake.state"
let RLM = "\u{200F}", LRM = "\u{200E}"

func run(_ cmd: String, _ args: [String]) -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: cmd)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = Pipe()
    do { try p.run() } catch { return "" }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return String(data: data, encoding: .utf8) ?? ""
}

struct Target {
    let key: String        // flag file name
    let title: String      // shown in the menu
    let processes: String  // regex of process names as pmset prints them
}
let claude = Target(key: "claude", title: "Claude", processes: "Claude")
let gpt = Target(key: "gpt", title: "GPT (ChatGPT, Codex)", processes: "ChatGPT|Codex")

/// Toggle drawn by hand: a grey NSSwitch inside a menu looks inactive, this one is solid green when on.
final class GlowSwitch: NSView {
    var isOn: Bool { didSet { update(animated: true) } }
    var isEnabledSwitch = true { didSet { alphaValue = isEnabledSwitch ? 1 : 0.4 } }
    var onChange: ((Bool) -> Void)?
    private let track = CALayer()
    private let knob = CALayer()
    private let green = NSColor(srgbRed: 0.20, green: 0.84, blue: 0.40, alpha: 1)

    init(frame: NSRect, on: Bool) {
        isOn = on
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        let tw: CGFloat = 46, th: CGFloat = 26
        track.frame = CGRect(x: (frame.width - tw) / 2, y: (frame.height - th) / 2, width: tw, height: th)
        track.cornerRadius = th / 2
        knob.frame = CGRect(x: 2, y: 2, width: th - 4, height: th - 4)
        knob.cornerRadius = (th - 4) / 2
        knob.backgroundColor = NSColor.white.cgColor
        knob.shadowColor = NSColor.black.cgColor
        knob.shadowOpacity = 0.25; knob.shadowRadius = 1.5; knob.shadowOffset = CGSize(width: 0, height: -1)
        track.addSublayer(knob)
        layer?.addSublayer(track)
        update(animated: false)
        setAccessibilityElement(true)
        setAccessibilityRole(.checkBox)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func update(animated: Bool) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(animated ? 0.22 : 0)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        let th = track.bounds.height, tw = track.bounds.width
        knob.frame.origin.x = isOn ? tw - th + 2 : 2
        track.backgroundColor = (isOn ? green : NSColor(white: 0.55, alpha: 0.45)).cgColor
        CATransaction.commit()
        setAccessibilityValue(isOn ? 1 : 0)
        // no glow (design decision, 2026-11-22)
    }
    override func mouseUp(with e: NSEvent) {
        guard isEnabledSwitch else { return }
        isOn.toggle()
        onChange?(isOn)
    }
    override func mouseDown(with e: NSEvent) {}
    override func accessibilityPerformPress() -> Bool {
        guard isEnabledSwitch else { return false }
        isOn.toggle(); onChange?(isOn); return true
    }
}

/// One duration chip in the menu (spec 2.11 item 5). A real button for VoiceOver.
final class Chip: NSView {
    let title: String
    let current: Bool
    var onPick: (() -> Void)?
    private var hover = false { didSet { needsDisplay = true } }
    private let font = NSFont.systemFont(ofSize: 12)
    private let fontCur = NSFont.systemFont(ofSize: 12, weight: .semibold)

    init(title: String, current: Bool) {
        self.title = title; self.current = current
        super.init(frame: .zero)
        let sz = (title as NSString).size(withAttributes: [.font: current ? fontCur : font])
        frame = NSRect(x: 0, y: 0, width: ceil(sz.width) + 18, height: 24)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
        if current { setAccessibilitySelected(true) }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
    }
    override func mouseEntered(with e: NSEvent) { hover = true }
    override func mouseExited(with e: NSEvent) { hover = false }
    override func mouseDown(with e: NSEvent) {}
    override func mouseUp(with e: NSEvent) { onPick?() }
    override func accessibilityPerformPress() -> Bool { onPick?(); return true }
    override func draw(_ r: NSRect) {
        let solid = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let bg: NSColor, fg: NSColor
        if current { bg = NSColor(srgbRed: 1, green: 0xB2 / 255.0, blue: 0x1F / 255.0, alpha: 1); fg = NSColor(srgbRed: 0x2A / 255.0, green: 0x1B / 255.0, blue: 0x0A / 255.0, alpha: 1) }
        else if hover { bg = NSColor(srgbRed: 0x0A / 255.0, green: 0x66 / 255.0, blue: 1, alpha: 1); fg = .white }
        else {
            bg = solid ? (dark ? NSColor(white: 0.30, alpha: 1) : NSColor(white: 0.86, alpha: 1)) : NSColor(white: 0.5, alpha: 0.18)
            fg = .labelColor
        }
        bg.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
        let attrs: [NSAttributedString.Key: Any] = [.font: current ? fontCur : font, .foregroundColor: fg]
        let t = (RLM + title) as NSString   // "15 דק׳": number first in Hebrew reading order, unit to its left
        let sz = t.size(withAttributes: attrs)
        t.draw(at: NSPoint(x: (bounds.width - sz.width) / 2, y: (bounds.height - sz.height) / 2), withAttributes: attrs)
    }
}

/// Sits on top of the status item button and owns the mouse: click, drag, right-click.
/// One line per press to ~/Library/Logs/Claude Awake/press.log (capped), so a single real attempt on a
/// Mac we cannot drive shows how the press arrived: how late, with the button still down or not.
enum PressLog {
    static let url: URL = {
        let d = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Claude Awake")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d.appendingPathComponent("press.log")
    }()
    static func line(_ s: String) {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"
        let text = f.string(from: Date()) + " " + s + "\n"
        if let a = try? FileManager.default.attributesOfItem(atPath: url.path), (a[.size] as? Int ?? 0) > 200_000 {
            try? FileManager.default.removeItem(at: url)
        }
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(text.data(using: .utf8)!); try? h.close() }
        else { try? text.data(using: .utf8)!.write(to: url) }
    }
}

/// The press on the status item. Left press + move past the slop = the pull (the main interaction).
/// A left press that never moves opens the same menu as a right click. A left click never toggles.
/// Two input paths feed one state machine, because on some menu bars the item's own mouseDown only
/// arrives after the button is already up (design decision, 2026-12-02: every press acted as a click):
///  - the view's own mouseDown, which then owns the press with an event-tracking loop;
///  - a global mouse monitor, which sees the press in real time when the system routes it elsewhere first.
final class StatusTracker: NSView {
    weak var app: AppDelegate?
    private var downAt: CGPoint? = nil
    private var dragging = false
    private var viaMonitor = false
    private var lastFinish: TimeInterval = 0
    private var monitor: Any?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }
    override func hitTest(_ p: NSPoint) -> NSView? { return frame.contains(p) ? self : nil }

    func installMonitor() {
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] e in
            self?.global(e)
        }
    }
    private func iconRectCocoa() -> NSRect? {
        guard let w = window else { return nil }
        return w.convertToScreen(convert(bounds, to: nil))
    }
    private func global(_ e: NSEvent) {
        guard let app, !app.demoPointer else { return }
        let p = NSEvent.mouseLocation
        switch e.type {
        case .leftMouseDown:
            guard downAt == nil, let r = iconRectCocoa(), r.insetBy(dx: -2, dy: -2).contains(p) else { return }
            if e.modifierFlags.contains(.control) || !app.installed { return }
            PressLog.line("monitor down at \(Int(p.x)),\(Int(p.y))")
            viaMonitor = true
            start(GSpace.fromCocoa(p))
        case .leftMouseDragged:
            if viaMonitor { track(GSpace.fromCocoa(p)) }
        case .leftMouseUp:
            if viaMonitor { track(GSpace.fromCocoa(p)); finishPress() }
        default: break
        }
    }
    private func start(_ g: CGPoint) {
        downAt = g
        dragging = false
        app?.item.button?.highlight(true)
        SoundBox.shared.warm()
    }

    override func mouseDown(with e: NSEvent) {
        let age = ProcessInfo.processInfo.systemUptime - e.timestamp
        let held = (NSEvent.pressedMouseButtons & 1) != 0
        PressLog.line(String(format: "view down age %.0f ms, button %@, monitor %@", age * 1000, held ? "down" : "up", viaMonitor ? "yes" : "no"))
        if viaMonitor { return }                                   // the monitor already owns this press
        if ProcessInfo.processInfo.systemUptime - lastFinish < 0.4 { return }   // late echo of a press the monitor finished
        if e.modifierFlags.contains(.control) || app?.installed == false { app?.openMenu(); return }
        start(GSpace.fromCocoa(NSEvent.mouseLocation))
        if app?.demoPointer == true { return }   // developer demo feeds mouseDragged/mouseUp itself
        // The button is already up: this press arrived late. Never start a pull from a released button,
        // or a pointer that moved after the release would commit a step nobody asked for.
        if !held { finishPress(); return }
        while downAt != nil && !viaMonitor {
            let ev = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: Date(timeIntervalSinceNow: 1.0 / 60),
                                     inMode: .eventTracking, dequeue: true)
            let up = ev?.type == .leftMouseUp || (NSEvent.pressedMouseButtons & 1) == 0
            track(GSpace.fromCocoa(NSEvent.mouseLocation))
            if up { finishPress() }
        }
    }
    private func track(_ g: CGPoint) {
        guard let d0 = downAt, let app else { return }
        if !dragging && hypot(g.x - d0.x, g.y - d0.y) > Tok.slop {
            dragging = true
            app.item.button?.highlight(false)
            PressLog.line("drag began")
            app.drag.begin(iconG: app.iconCenterG(), mouseG: g)
        }
        if dragging { app.drag.move(to: g) }
    }
    private func finishPress() {
        guard downAt != nil, let app else { return }
        downAt = nil
        viaMonitor = false
        lastFinish = ProcessInfo.processInfo.systemUptime
        app.item.button?.highlight(false)
        if dragging {
            dragging = false
            PressLog.line("drag released")
            app.drag.release()
        } else {
            PressLog.line("plain click -> menu")
            DispatchQueue.main.async { app.openMenu() }
        }
    }
    override func mouseDragged(with e: NSEvent) {
        guard let app, app.demoPointer else { return }
        track(GSpace.fromCocoa(app.demoMouse))
    }
    override func mouseUp(with e: NSEvent) {
        guard let app, app.demoPointer else { return }
        finishPress()
    }
    override func rightMouseDown(with e: NSEvent) { app?.openMenu() }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, DragHost {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let menu = NSMenu()
    let drag = DragEngine()
    var timer: Timer?
    var tracker: StatusTracker!
    var flourishing = false
    var dragUp = false
    var knownOn = false
    var keyMonitor: Any?
    let defaults = UserDefaults.standard

    var installed: Bool { FileManager.default.fileExists(atPath: daemonPlist) }
    private var scriptText: String { (try? String(contentsOfFile: daemonScript, encoding: .utf8)) ?? "" }
    /// v2+ watcher understands the GPT switch; v1 only reads the old "enabled" file.
    var supportsGPT: Bool { scriptText.contains("(gpt") }
    /// v3 watcher honours the expiry inside each flag file.
    var supportsTimer: Bool { scriptText.contains("expiry") }
    var holding: Bool { (try? String(contentsOfFile: statePath, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) == "1" }
    var aiName: String { (!isOn(claude) && isOn(gpt)) ? "GPT" : "Claude" }

    // MARK: flags and the timer

    func flagPath(_ t: Target) -> String {
        if t.key == "claude" && installed && !supportsGPT { return flagDir + "/enabled" }
        return flagDir + "/" + t.key
    }
    /// Expiry in a flag: nil = no flag, .infinity = no cap.
    func expiry(_ t: Target) -> Double? {
        guard let data = FileManager.default.contents(atPath: flagPath(t)) else { return nil }
        let s = String(decoding: data.prefix(32), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty || s == "inf" { return .infinity }
        return Double(s) ?? 0
    }
    func isOn(_ t: Target) -> Bool {
        guard let e = expiry(t) else { return false }
        return e > Date().timeIntervalSince1970
    }
    var targets: [Target] { supportsGPT || !installed ? [claude, gpt] : [claude] }
    var anyOn: Bool { targets.contains { isOn($0) } }
    /// The window's end for whatever is on, .infinity for no cap, nil when off.
    var windowEnd: Double? {
        let ends = targets.compactMap { isOn($0) ? expiry($0) : nil }
        return ends.max()
    }
    var timerTotalSec: Double { defaults.double(forKey: "timerTotalSec") }

    func writeFlag(_ t: Target, end: Double) {
        try? FileManager.default.createDirectory(atPath: flagDir, withIntermediateDirectories: true)
        let s = end.isInfinite ? "inf" : String(Int(end.rounded()))
        FileManager.default.createFile(atPath: flagPath(t), contents: (s + "\n").data(using: .utf8))
    }
    func removeFlag(_ t: Target) { try? FileManager.default.removeItem(atPath: flagPath(t)) }

    /// Arm a new window of `minutes` from now (a new total, never an add-on).
    func arm(minutes: Double, on list: [Target]? = nil) {
        let now = Date().timeIntervalSince1970
        let end = minutes.isInfinite ? Double.infinity : now + minutes * 60
        let current = targets.filter { isOn($0) }
        let use = list ?? (current.isEmpty ? defaultTargets : current)
        for t in use { writeFlag(t, end: end) }
        dbg("armed \(use.map { flagPath($0) }) end \(end)")
        defaults.set(minutes.isInfinite ? 0 : minutes * 60, forKey: "timerTotalSec")
        defaults.set(minutes.isInfinite ? "inf" : String(Int(minutes)), forKey: "lastDuration")
        knownOn = true
    }
    var defaultTargets: [Target] { (installed && !supportsGPT) ? [claude] : [claude, gpt] }
    var lastDuration: Double {
        guard let s = defaults.string(forKey: "lastDuration"), s != "inf", let m = Double(s), m > 0 else { return .infinity }
        return m
    }
    func allOff() {
        for t in [claude, gpt] { removeFlag(t) }
        if installed && !supportsGPT { try? FileManager.default.removeItem(atPath: flagDir + "/claude") }
        knownOn = false
    }

    // MARK: lifecycle

    func applicationDidFinishLaunching(_ n: Notification) {
        menu.delegate = self
        drag.host = self
        defaults.register(defaults: ["showRemaining": true])
        if let b = item.button {
            b.imagePosition = .imageRight
            tracker = StatusTracker(frame: b.bounds)
            tracker.autoresizingMask = [.width, .height]
            tracker.app = self
            b.addSubview(tracker)
            tracker.installMonitor()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { SoundBox.shared.prepare() }
        }
        // A timer found already expired at launch ends silently.
        if !anyOn && targets.contains(where: { FileManager.default.fileExists(atPath: flagPath($0)) }) { allOff() }
        knownOn = anyOn
        refreshIcon()
        timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.heartbeat() }
        RunLoop.main.add(timer!, forMode: .common)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            if e.keyCode == 53, let self, self.drag.active { self.drag.cancel(); return nil }
            return e
        }
        if let demo = ProcessInfo.processInfo.environment["AWAKE_DEMO"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in self?.runDemo(demo) }
        }
        let args = CommandLine.arguments
        if !defaults.bool(forKey: "v2HintShown") && !args.contains("--no-hint") {
            defaults.set(true, forKey: "v2HintShown")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in self?.showHint() }
        }
    }

    func heartbeat() {
        let on = anyOn
        if knownOn && !on && !dragUp {
            // the window ran out (or a flag was removed): clean up, Pop, sunset
            allOff()
            SoundBox.shared.pop()
            flourish(["K2", "K0", "moon"])
        } else if !on && targets.contains(where: { FileManager.default.fileExists(atPath: flagPath($0)) }) {
            allOff()
        }
        knownOn = on
        refreshIcon()
    }

    func iconCenterG() -> CGPoint {
        guard let b = item.button, let w = b.window else { return .zero }
        let r = w.convertToScreen(b.convert(b.bounds, to: nil))
        // centre of the 18 pt image, which sits at the right end of the button
        let x = (item.length > 0 && b.title.isEmpty) ? r.midX : r.maxX - 4 - 9
        return GSpace.fromCocoa(CGPoint(x: x, y: r.midY))
    }

    // MARK: clicks

    func openMenu() {
        if drag.active { return }
        item.menu = menu
        dbg("menu opened")
        item.button?.performClick(nil)
    }
    func menuDidClose(_ m: NSMenu) { item.menu = nil }

    func showHint() {
        guard !drag.active, item.button?.window != nil else { return }
        drag.hint(iconG: iconCenterG())
    }

    /// Developer demo, never used by the app itself: AWAKE_DEMO="<distance>,<angleDeg>,<holdMs>,<commit 0|1>".
    /// Logs the icon centre and drives the real overlay with a scripted pointer.
    func runDemo(_ spec: String) {
        if spec.hasPrefix("events") { eventsDemo(spec); return }
        let v = spec.split(separator: ",").map { Double($0) ?? 0 }
        guard v.count >= 4 else { return }
        let c = iconCenterG()
        FileHandle.standardError.write("icon centre G \(c)\n".data(using: .utf8)!)
        let dist = CGFloat(v[0]), ang = CGFloat(v[1]) * .pi / 180, hold = v[2], pullMs = 500.0
        drag.scripted(iconG: c, commit: v[3] != 0) { t, a in
            if t > pullMs + hold { return nil }
            let d = dist * CGFloat(min(1, t / pullMs))
            return CGPoint(x: a.x - sin(ang) * d, y: a.y + cos(ang) * d)
        }
    }

    /// Developer demo: real NSEvents sent through the status item's own window, so hit-testing and the
    /// StatusTracker handlers run exactly as for a hand on the mouse. "events-click", "events-menu",
    /// "events-drag,<dist>,<angleDeg>,<steps>".
    func eventsDemo(_ spec: String) {
        guard let b = item.button, let w = b.window else { return }
        let parts = spec.split(separator: ",").map(String.init)
        let local = b.convert(NSPoint(x: b.bounds.maxX - 13, y: b.bounds.midY), to: nil)
        func ev(_ t: NSEvent.EventType, _ p: NSPoint, mods: NSEvent.ModifierFlags = []) -> NSEvent {
            return NSEvent.mouseEvent(with: t, location: p, modifierFlags: mods, timestamp: ProcessInfo.processInfo.systemUptime,
                                      windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        dbg("events at window point \(local), hit view \(String(describing: w.contentView?.hitTest(w.contentView!.convert(local, from: nil))))")
        switch parts[0] {
        case "events-click":
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.menu.cancelTracking() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.dbg("after click anyOn=\(self.anyOn)") }
            w.sendEvent(ev(.leftMouseDown, local)); w.sendEvent(ev(.leftMouseUp, local))
        case "events-menu":
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.menu.cancelTracking() }
            w.sendEvent(ev(.rightMouseDown, local))
            dbg("menu closed")
        default:   // events-drag
            let dist = CGFloat(Double(parts[1]) ?? 150), ang = CGFloat(Double(parts[2]) ?? 35) * .pi / 180, n = Int(parts[3]) ?? 30
            demoPointer = true; drag.externalPointer = true
            w.sendEvent(ev(.leftMouseDown, local))
            for k in 1...n {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.016 * Double(k)) {
                    let d = dist * CGFloat(k) / CGFloat(n)
                    let p = NSPoint(x: local.x - sin(ang) * d, y: local.y - cos(ang) * d)
                    self.demoMouse = w.convertPoint(toScreen: p)
                    w.sendEvent(ev(.leftMouseDragged, p))
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.016 * Double(n) + 1.5) {
                let d = dist, p = NSPoint(x: local.x - sin(ang) * d, y: local.y - cos(ang) * d)
                w.sendEvent(ev(.leftMouseUp, p))
            }
        }
    }
    var demoPointer = false
    var demoMouse = NSPoint.zero

    // MARK: DragHost

    func dbg(_ m: String) { if ProcessInfo.processInfo.environment["AWAKE_DEMO"] != nil { FileHandle.standardError.write((m + "\n").data(using: .utf8)!) } }
    func dragBegan() { dbg("began"); dragUp = true; item.button?.alphaValue = 0 }
    func dragEnded() { dbg("ended"); dragUp = false; item.button?.alphaValue = 1; refreshIcon(force: true) }
    func dragCommitted(minutes: Double) {
        dbg("committed \(minutes)")
        arm(minutes: minutes)
        SoundBox.shared.glass()
        refreshIcon(force: true)
    }

    // MARK: icon

    func flourish(_ keys: [String]) {
        flourishing = true
        for (i, k) in keys.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.095 * Double(i)) {
                self.item.button?.image = k == "moon" ? Geo.templateMoon() : Geo.templateSun(Geo.K[Int(k.dropFirst())!], key: "stretch-" + k)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.095 * Double(keys.count) + 0.04) {
            self.flourishing = false; self.refreshIcon(force: true)
        }
    }

    func hhmm(_ t: Double) -> String {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; f.locale = Locale(identifier: "he_IL")
        return f.string(from: Date(timeIntervalSince1970: t))
    }
    var untilText: String {
        guard let end = windowEnd else { return "" }
        return end.isInfinite ? "בלי הגבלת זמן" : "עד " + hhmm(end)
    }
    func remainingShort() -> String {
        guard let end = windowEnd else { return "" }
        if end.isInfinite { return "∞" }
        let m = Int(ceil(max(0, end - Date().timeIntervalSince1970) / 60))
        return m >= 60 ? "\(m / 60):" + String(format: "%02d", m % 60) : "\(m) ד׳"
    }

    func refreshIcon(force: Bool = false) {
        guard let b = item.button else { return }
        if dragUp || flourishing { return }
        let image: NSImage
        var tip: String
        var ax: String
        if !installed {
            image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil) ?? Geo.templateMoon()
            tip = "Claude Awake - לא מותקן"; ax = "Claude Awake, לא מותקן"
        } else if !anyOn {
            image = Geo.templateMoon()
            tip = "Claude Awake - כבוי, שינה רגילה\nגרירה: בחירת זמן · לחיצה: תפריט"
            ax = "Claude Awake, כבוי"
        } else {
            let end = windowEnd ?? .infinity
            let st = holding ? "working" : "waiting"
            let now = Date().timeIntervalSince1970
            if end.isFinite && end - now < 60 {
                var p = Geo.K[0]; p.rayLen = 0.9
                image = Geo.templateSun(p, lit: Geo.litMask(1), key: "drowsy")
            } else {
                let total = timerTotalSec
                let n = end.isInfinite || total <= 0 ? 8 : max(1, min(8, Int(ceil(8 * (end - now) / total))))
                image = Geo.templateSun(holding ? Geo.working : Geo.waiting, lit: n < 8 ? Geo.litMask(n) : nil, key: "\(st)\(n)")
            }
            let who = aiName
            tip = end.isInfinite ? "Claude Awake - דלוק בלי הגבלת זמן, ער רק כל עוד \(who) עובד"
                                 : "Claude Awake - דלוק עד \(hhmm(end)), ער רק כל עוד \(who) עובד"
            ax = end.isInfinite ? "Claude Awake, דלוק בלי הגבלת זמן" : "Claude Awake, דלוק עד \(hhmm(end))"
        }
        if b.image !== image || force { b.image = image }
        // remaining time next to the icon (spec 2.10)
        let txt = (installed && defaults.bool(forKey: "showRemaining")) ? remainingShort() : ""
        if txt.isEmpty {
            if b.attributedTitle.length > 0 { b.attributedTitle = NSAttributedString(string: "") }
        } else {
            // Hebrew order: the number first, the unit after it, read right to left ("20 ד׳"). design decision 2026-12-02,
            // replaces the spec's LTR setting, which put the unit before the number.
            let rtl = txt.contains("ד׳")
            let para = NSMutableParagraphStyle(); para.baseWritingDirection = rtl ? .rightToLeft : .leftToRight
            let a = NSAttributedString(string: (rtl ? RLM : LRM) + txt, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .paragraphStyle: para])
            if b.attributedTitle.string != a.string { b.attributedTitle = a }
        }
        tip = RLM + tip
        if b.toolTip != tip { b.toolTip = tip }
        b.setAccessibilityLabel(ax)
        b.setAccessibilityHelp("גרירה: בחירת זמן · לחיצה: תפריט")
    }

    // MARK: menu

    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        let a = run("/usr/bin/pmset", ["-g", "assertions"])
        var busy: [String] = []
        if isOn(claude) && working(claude, a) { busy.append("Claude") }
        if supportsGPT && isOn(gpt) && working(gpt, a) { busy.append("GPT") }
        let status: String
        if !installed { status = "לא מותקן עדיין" }
        else if !anyOn { status = "כבוי - המחשב נרדם כרגיל" }
        else if !busy.isEmpty {
            let end = windowEnd ?? .infinity
            status = busy.joined(separator: " + ") + " עובד - המחשב ער, " + (end.isInfinite ? "בלי הגבלת זמן" : "עד " + hhmm(end))
        } else {
            status = "דלוק " + untilText + " - ער רק כש-\(aiName) עובד"
        }
        let s = NSMenuItem(title: RLM + status, action: nil, keyEquivalent: ""); s.isEnabled = false
        m.addItem(s)
        m.addItem(.separator())

        if installed {
            let r1 = NSMenuItem(); r1.view = switchRow(claude, enabled: true, note: "גם עם מכסה סגור")
            m.addItem(r1)
            let r2 = NSMenuItem()
            r2.view = switchRow(gpt, enabled: supportsGPT, note: supportsGPT ? "ChatGPT או Codex עובדים ברקע" : "דורש עדכון קטן - למטה")
            m.addItem(r2)
            m.addItem(.separator())
            let d = NSMenuItem(); d.view = durationRow()
            m.addItem(d)
            m.addItem(.separator())
            if !supportsTimer {
                let u = NSMenuItem(title: "עדכן כדי להפעיל את הטיימר ואת GPT (מבקש סיסמה פעם אחת)", action: #selector(install), keyEquivalent: "")
                u.target = self; m.addItem(u)
                m.addItem(.separator())
            }
        } else {
            let i = NSMenuItem(title: "התקן (פעם אחת, מבקש סיסמה)", action: #selector(install), keyEquivalent: "")
            i.target = self; m.addItem(i)
            m.addItem(.separator())
        }

        let login = NSMenuItem(title: "פתח אוטומטית בהפעלת המחשב", action: #selector(toggleLogin), keyEquivalent: "")
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off; login.target = self
        m.addItem(login)
        let rem = NSMenuItem(title: "הצג זמן שנותר בסרגל", action: #selector(toggleRemaining), keyEquivalent: "")
        rem.state = defaults.bool(forKey: "showRemaining") ? .on : .off; rem.target = self
        m.addItem(rem)
        let h = NSMenuItem(title: "הצג רמז", action: #selector(hintFromMenu), keyEquivalent: "")
        h.target = self; m.addItem(h)
        m.addItem(.separator())
        let q = NSMenuItem(title: "סגור את הווידג'ט", action: #selector(quit), keyEquivalent: "q")
        q.target = self; m.addItem(q)
    }

    func working(_ t: Target, _ assertions: String) -> Bool {
        assertions.range(of: "\\((\(t.processes))\\).*(NoIdleSleepAssertion|PreventUserIdleSystemSleep|PreventSystemSleep)",
                         options: .regularExpression) != nil
    }

    func switchRow(_ t: Target, enabled: Bool, note: String) -> NSView {
        let v = NSView(frame: NSRect(x: 0, y: 0, width: 316, height: 44))
        let sw = GlowSwitch(frame: NSRect(x: 6, y: 0, width: 62, height: 44), on: isOn(t))
        sw.isEnabledSwitch = enabled
        sw.setAccessibilityLabel(t.title)
        sw.onChange = { [weak self] on in
            guard let self else { return }
            if on {
                // join the running window, or start a new one with the last duration
                if let end = self.windowEnd { self.writeFlag(t, end: end); self.knownOn = true }
                else { self.arm(minutes: self.lastDuration, on: [t]) }
            } else {
                self.removeFlag(t)
                if !self.anyOn { self.allOff() }
            }
            self.knownOn = self.anyOn
            self.celebrate(on)
        }
        let title = NSTextField(labelWithString: t.title)
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        title.textColor = enabled ? .labelColor : .disabledControlTextColor
        title.alignment = .right
        title.frame = NSRect(x: 64, y: 20, width: 236, height: 18)
        let sub = NSTextField(labelWithString: note)
        sub.font = .systemFont(ofSize: 11); sub.textColor = .secondaryLabelColor
        sub.alignment = .right
        sub.frame = NSRect(x: 64, y: 4, width: 236, height: 15)
        v.addSubview(sw); v.addSubview(title); v.addSubview(sub)
        return v
    }

    /// Caption + ten chips, right to left (spec 2.11 item 5). The accessible route to every duration.
    func durationRow() -> NSView {
        let width: CGFloat = 316, padX: CGFloat = 14, gap: CGFloat = 5
        let on = anyOn
        let curTotal: Double? = on ? (windowEnd?.isInfinite == true ? .infinity : (timerTotalSec > 0 ? timerTotalSec / 60 : nil)) : nil
        let chips = Tok.steps.map { s -> Chip in
            let c = Chip(title: Tok.name(s.minutes), current: curTotal != nil && (curTotal!.isInfinite ? s.minutes.isInfinite : abs(curTotal! - s.minutes) < 0.5))
            c.onPick = { [weak self] in
                guard let self else { return }
                self.menu.cancelTracking()
                self.arm(minutes: s.minutes)
                SoundBox.shared.glass()
                self.refreshIcon(force: true)
            }
            return c
        } + [{
            // "כבוי" right after ∞ (design decision, 2026-12-02): the off switch lives in the same list
            let c = Chip(title: "כבוי", current: !on)
            c.onPick = { [weak self] in
                guard let self else { return }
                self.menu.cancelTracking()
                if self.anyOn { self.turnOffNow() }
            }
            return c
        }()]
        // flow layout, rows filled right to left
        var rows: [[Chip]] = [[]]; var rowW: CGFloat = 0
        for c in chips {
            if rowW + c.frame.width > width - 2 * padX && !rows[rows.count - 1].isEmpty { rows.append([]); rowW = 0 }
            rows[rows.count - 1].append(c); rowW += c.frame.width + gap
        }
        let capH: CGFloat = 20, rowH: CGFloat = 24
        let h = 4 + capH + CGFloat(rows.count) * rowH + CGFloat(rows.count - 1) * gap + 6
        let v = NSView(frame: NSRect(x: 0, y: 0, width: width, height: h))
        let cap = NSTextField(labelWithString: "ער עד... (רק כל עוד ה-AI עובד)")
        cap.font = .systemFont(ofSize: 11); cap.textColor = .secondaryLabelColor; cap.alignment = .right
        cap.frame = NSRect(x: padX, y: h - 4 - capH + 2, width: width - 2 * padX - 2, height: 16)
        v.addSubview(cap)
        var y = h - 4 - capH - rowH
        for r in rows {
            var x = width - padX
            for c in r { x -= c.frame.width; c.frame.origin = NSPoint(x: x, y: y); v.addSubview(c); x -= gap }
            y -= rowH + gap
        }
        return v
    }

    func celebrate(_ on: Bool) {
        if on { SoundBox.shared.glass(); flourish(["K0", "K2", "K4"]) }
        else { SoundBox.shared.pop(); if !anyOn { flourish(["K4", "K2", "K0", "moon"]) } else { refreshIcon(force: true) } }
    }

    @objc func turnOffNow() {
        allOff(); SoundBox.shared.pop(); flourish(["K4", "K2", "K0", "moon"])
    }
    @objc func toggleRemaining() {
        defaults.set(!defaults.bool(forKey: "showRemaining"), forKey: "showRemaining"); refreshIcon(force: true)
    }
    @objc func hintFromMenu() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.showHint() } }

    func openInTerminal(_ file: String) {
        // The .command files sit next to the app bundle. If they are not there (app moved to
        // /Applications, or run from a translocated path), use the copies inside the bundle.
        let dir = Bundle.main.bundleURL.deletingLastPathComponent()
        var url = dir.appendingPathComponent(file)
        if !FileManager.default.fileExists(atPath: url.path),
           let bundled = Bundle.main.url(forResource: (file as NSString).deletingPathExtension, withExtension: "command") {
            url = bundled
        }
        NSWorkspace.shared.open(url)
    }
    @objc func install() { openInTerminal("install.command") }

    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            let a = NSAlert(); a.messageText = "לא הצלחתי לשנות פתיחה אוטומטית"
            a.informativeText = error.localizedDescription; a.runModal()
        }
    }
    @objc func quit() { NSApp.terminate(nil) }
}

if CommandLine.arguments.contains("--selftest") {
    SelfTest.run(CommandLine.arguments)
    exit(0)
}
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
