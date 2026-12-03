// Claude Awake - menu bar switch for claude-lid-awake.
// Each switch (Claude, GPT) lets the Mac stay awake with the lid closed, only while
// that app is working. Off: normal sleep. Switches are flag files the root watcher reads.
import AppKit
import ServiceManagement

let home = FileManager.default.homeDirectoryForCurrentUser.path
let flagDir = home + "/Library/Application Support/ClaudeLidAwake"
let daemonPlist = "/Library/LaunchDaemons/com.elyagol.claude-lid-awake.plist"
let daemonScript = "/usr/local/libexec/claude-lid-awake.sh"
let statePath = "/var/run/claude-lid-awake.state"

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
        track.shadowOffset = .zero
        track.shadowRadius = 11
        knob.frame = CGRect(x: 2, y: 2, width: th - 4, height: th - 4)
        knob.cornerRadius = (th - 4) / 2
        knob.backgroundColor = NSColor.white.cgColor
        knob.shadowColor = NSColor.black.cgColor
        knob.shadowOpacity = 0.25; knob.shadowRadius = 1.5; knob.shadowOffset = CGSize(width: 0, height: -1)
        track.addSublayer(knob)
        layer?.addSublayer(track)
        update(animated: false)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func update(animated: Bool) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(animated ? 0.22 : 0)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        let th = track.bounds.height, tw = track.bounds.width
        knob.frame.origin.x = isOn ? tw - th + 2 : 2
        track.backgroundColor = (isOn ? green : NSColor(white: 0.55, alpha: 0.45)).cgColor
        track.shadowColor = green.cgColor
        track.shadowOpacity = 0
        CATransaction.commit()
        // no glow
    }
    /// One soft glow pulse when it switches on.
    private func pulse() {
        let a = CABasicAnimation(keyPath: "shadowRadius")
        a.fromValue = 20; a.toValue = 11; a.duration = 0.5
        a.timingFunction = CAMediaTimingFunction(name: .easeOut)
        track.add(a, forKey: "pulse")
    }
    override func mouseUp(with e: NSEvent) {
        guard isEnabledSwitch else { return }
        isOn.toggle()
        onChange?(isOn)
    }
    override func mouseDown(with e: NSEvent) {}
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let menu = NSMenu()
    var timer: Timer?

    var installed: Bool { FileManager.default.fileExists(atPath: daemonPlist) }
    /// v2 watcher understands the GPT switch; v1 only reads the old "enabled" file.
    var supportsGPT: Bool { ((try? String(contentsOfFile: daemonScript, encoding: .utf8)) ?? "").contains("v2 (gpt)") }
    var holding: Bool { (try? String(contentsOfFile: statePath, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) == "1" }

    func flagPath(_ t: Target) -> String {
        if t.key == "claude" && !supportsGPT { return flagDir + "/enabled" }
        return flagDir + "/" + t.key
    }
    func isOn(_ t: Target) -> Bool { FileManager.default.fileExists(atPath: flagPath(t)) }
    var anyOn: Bool { isOn(claude) || (supportsGPT && isOn(gpt)) }
    func setOn(_ t: Target, _ on: Bool) {
        if on {
            try? FileManager.default.createDirectory(atPath: flagDir, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: flagPath(t), contents: nil)
        } else {
            try? FileManager.default.removeItem(atPath: flagPath(t))
        }
    }
    func working(_ t: Target, _ assertions: String) -> Bool {
        assertions.range(of: "\\((\(t.processes))\\).*(NoIdleSleepAssertion|PreventUserIdleSystemSleep|PreventSystemSleep)",
                         options: .regularExpression) != nil
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        menu.delegate = self
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        refreshIcon()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.refreshIcon() }
    }

    @objc func clicked() {
        let e = NSApp.currentEvent
        let wantsMenu = !installed || e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true
        if wantsMenu {
            item.menu = menu
            item.button?.performClick(nil)
        } else {
            masterToggle()
        }
    }
    func menuDidClose(_ m: NSMenu) { item.menu = nil }

    /// Left click: anything on -> everything off. All off -> Claude on (and GPT, if supported).
    func masterToggle() {
        if anyOn {
            setOn(claude, false); setOn(gpt, false)
        } else {
            setOn(claude, true); if supportsGPT { setOn(gpt, true) }
        }
        celebrate(anyOn)
    }

    func refreshIcon() {
        let name: String
        let tip: String
        if !installed { name = "exclamationmark.triangle"; tip = "Claude Awake - לא מותקן" }
        else if !anyOn { name = "moon.zzz"; tip = "Claude Awake - כבוי, שינה רגילה" }
        else if holding { name = "cup.and.saucer.fill"; tip = "Claude Awake - AI עובד, המחשב ער" }
        else { name = "cup.and.saucer"; tip = "Claude Awake - דלוק, ממתין שה-AI יעבוד" }
        item.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: tip)
        item.button?.toolTip = tip
    }

    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        let a = run("/usr/bin/pmset", ["-g", "assertions"])
        var busy: [String] = []
        if isOn(claude) && working(claude, a) { busy.append("Claude") }
        if supportsGPT && isOn(gpt) && working(gpt, a) { busy.append("GPT") }
        let status: String
        if !installed { status = "לא מותקן עדיין" }
        else if !anyOn { status = "כבוי - המחשב נרדם כרגיל" }
        else if !busy.isEmpty { status = busy.joined(separator: " + ") + " עובד - המחשב ער גם עם מכסה סגור" }
        else { status = "דלוק - ממתין שאחד מהם יתחיל לעבוד" }
        let s = NSMenuItem(title: status, action: nil, keyEquivalent: ""); s.isEnabled = false
        m.addItem(s)
        m.addItem(.separator())

        if installed {
            let r1 = NSMenuItem(); r1.view = switchRow(claude, enabled: true, note: "גם עם מכסה סגור")
            m.addItem(r1)
            let r2 = NSMenuItem()
            r2.view = switchRow(gpt, enabled: supportsGPT,
                                note: supportsGPT ? "ChatGPT או Codex עובדים ברקע" : "דורש עדכון קטן - למטה")
            m.addItem(r2)
            m.addItem(.separator())
            if !supportsGPT {
                let u = NSMenuItem(title: "עדכן כדי להפעיל את GPT (מבקש סיסמה פעם אחת)", action: #selector(install), keyEquivalent: "")
                u.target = self; m.addItem(u)
            }
        } else {
            let i = NSMenuItem(title: "התקן (פעם אחת, מבקש סיסמה)", action: #selector(install), keyEquivalent: "")
            i.target = self; m.addItem(i)
            m.addItem(.separator())
        }

        let login = NSMenuItem(title: "פתח אוטומטית בהפעלת המחשב", action: #selector(toggleLogin), keyEquivalent: "")
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off; login.target = self
        m.addItem(login)
        m.addItem(.separator())
        if installed {
            let u = NSMenuItem(title: "הסר את הכלי", action: #selector(uninstall), keyEquivalent: "")
            u.target = self; m.addItem(u)
        }
        let q = NSMenuItem(title: "סגור את הווידג'ט", action: #selector(quit), keyEquivalent: "q")
        q.target = self; m.addItem(q)
    }

    func switchRow(_ t: Target, enabled: Bool, note: String) -> NSView {
        let v = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 44))
        let sw = GlowSwitch(frame: NSRect(x: 6, y: 0, width: 62, height: 44), on: isOn(t))
        sw.isEnabledSwitch = enabled
        sw.onChange = { [weak self] on in
            guard let self else { return }
            self.setOn(t, on)
            self.celebrate(on)
        }
        let title = NSTextField(labelWithString: t.title)
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        title.textColor = enabled ? .labelColor : .disabledControlTextColor
        title.alignment = .right
        title.frame = NSRect(x: 64, y: 20, width: 220, height: 18)
        let sub = NSTextField(labelWithString: note)
        sub.font = .systemFont(ofSize: 11); sub.textColor = .secondaryLabelColor
        sub.alignment = .right
        sub.frame = NSRect(x: 64, y: 4, width: 220, height: 15)
        v.addSubview(sw); v.addSubview(title); v.addSubview(sub)
        return v
    }
    func celebrate(_ on: Bool) {
        // Short icon flourish + sound so the switch feels physical.
        NSSound(named: on ? "Glass" : "Pop")?.play()
        let frames = on ? ["sparkles", "cup.and.saucer.fill"] : ["moon.stars.fill", "moon.zzz.fill"]
        for (i, f) in frames.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18 * Double(i)) {
                self.item.button?.image = NSImage(systemSymbolName: f, accessibilityDescription: nil)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18 * Double(frames.count) + 0.25) { self.refreshIcon() }
    }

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
    @objc func uninstall() { openInTerminal("uninstall.command") }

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

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
