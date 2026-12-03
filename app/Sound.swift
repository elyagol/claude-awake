// Synthesized sounds for the pull (spec 2.8): ratchet tick per step, gulp, snort.
// Rendered once into PCM buffers with the prototype's recipes (WebAudio semantics), played on AVAudioEngine.
// The engine is stopped again after a short idle: a running audio engine keeps the audio device busy,
// and an app that keeps a Mac awake by accident is the one bug this app must not have.
import AVFoundation
import AppKit

final class SoundBox {
    static let shared = SoundBox()
    private let sr: Double = 44100
    private let engine = AVAudioEngine()
    private var players: [AVAudioPlayerNode] = []
    private var next = 0
    private let format: AVAudioFormat
    private var ticks: [[AVAudioPCMBuffer]] = []   // [step][up=1/down=0]
    private var infTicks: AVAudioPCMBuffer!
    private var gulpBuf: AVAudioPCMBuffer!
    private var snortBuf: AVAudioPCMBuffer!
    private var lastTick: Double = 0
    private var stopWork: DispatchWorkItem?
    private var built = false

    private init() {
        format = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1)!
        for _ in 0..<8 {
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: engine.mainMixerNode, format: format)
            players.append(p)
        }
    }

    private func build() {
        if built { return }
        built = true
        ticks = (0...9).map { i in [render(0.07) { self.tick($0, i, false, 0) }, render(0.07) { self.tick($0, i, true, 0) }] }
        infTicks = render(0.3) { buf in for k in 0..<6 { self.tick(buf, 9, true, Double(k) * 0.038) } }
        gulpBuf = render(0.36) { buf in
            self.osc(buf, .sine, 300, 110, 0.16, 0.16, 0)
            self.osc(buf, .sine, 190, 80, 0.12, 0.12, 0.09)
        }
        snortBuf = render(0.5) { buf in
            self.noise(buf, 0.09, 3400, 1300, 0.4, 0, q: 1.4)
            self.noise(buf, 0.09, 3600, 1300, 0.4, 0.1, q: 1.4)
            self.noise(buf, 0.17, 4400, 600, 0.75, 0.19, q: 1.4)
            self.osc(buf, .square, 300, 900, 0.07, 0.05, 0.19)
            self.osc(buf, .triangle, 520, 1100, 0.2, 0.08, 0.26)
        }
    }

    /// Synthesize the buffers ahead of the first press (about 300 ms of work), without starting audio.
    func prepare() { build() }

    /// Call on mouse-down so the first tick is not late.
    func warm() {
        build()
        startEngine()
    }

    private func startEngine() {
        stopWork?.cancel()
        if !engine.isRunning {
            do { try engine.start() } catch { return }
            for p in players { p.play() }
        }
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            for p in self.players { p.stop() }
            self.engine.stop()
        }
        stopWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: w)
    }

    private func play(_ b: AVAudioPCMBuffer?) {
        guard let b else { return }
        startEngine()
        guard engine.isRunning else { return }
        let p = players[next]; next = (next + 1) % players.count
        if !p.isPlaying { p.play() }
        p.scheduleBuffer(b, at: nil, options: [], completionHandler: nil)
    }

    func tick(step: Int, up: Bool) {
        build()
        let now = CACurrentMediaTime()
        if now - lastTick < 0.022 { return }   // rate limit, spec 2.8
        lastTick = now
        play(ticks[max(0, min(9, step))][up ? 1 : 0])
    }
    func infinity() { build(); play(infTicks) }
    func gulp() { build(); play(gulpBuf) }
    func snort() { build(); play(snortBuf) }
    func glass() { NSSound(named: "Glass")?.play() }
    func pop() { NSSound(named: "Pop")?.play() }

    // MARK: offline synthesis (WebAudio semantics)

    private enum Wave { case sine, triangle, square }

    private func render(_ seconds: Double, _ fill: (UnsafeMutablePointer<Float>) -> Void) -> AVAudioPCMBuffer {
        let n = AVAudioFrameCount(seconds * sr)
        let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: n)!
        b.frameLength = n
        let d = b.floatChannelData![0]
        for i in 0..<Int(n) { d[i] = 0 }
        fill(d)
        // soft clip, just in case several layers stack
        for i in 0..<Int(n) { d[i] = tanhf(d[i]) }
        return b
    }

    /// exponentialRampToValueAtTime: v0 * (v1/v0)^(t/T), then holds v1.
    private func expRamp(_ v0: Double, _ v1: Double, _ t: Double, _ T: Double) -> Double {
        if t >= T { return v1 }
        return v0 * pow(v1 / v0, t / T)
    }

    private func osc(_ d: UnsafeMutablePointer<Float>, _ w: Wave, _ f0: Double, _ f1: Double, _ dur: Double, _ g: Double, _ t0: Double, gEnd: Double = 0.0001) {
        let start = Int(t0 * sr), len = Int(dur * sr)
        var ph = 0.0
        for i in 0..<len {
            let t = Double(i) / sr
            let fr = expRamp(f0, f1, t, dur)
            ph += 2 * .pi * fr / sr
            let s: Double
            switch w {
            case .sine: s = sin(ph)
            case .square: s = sin(ph) >= 0 ? 1 : -1
            case .triangle: s = 2 / .pi * asin(sin(ph))
            }
            d[start + i] += Float(s * expRamp(g, gEnd, t, dur))
        }
    }

    /// Band-passed noise burst (RBJ band-pass, constant 0 dB peak), centre frequency ramped exponentially.
    private func noise(_ d: UnsafeMutablePointer<Float>, _ dur: Double, _ f0: Double, _ f1: Double, _ g: Double, _ t0: Double, q: Double, gEnd: Double = 0.001) {
        let start = Int(t0 * sr), len = Int(dur * sr)
        var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
        for i in 0..<len {
            let t = Double(i) / sr
            let fc = expRamp(f0, f1, t, dur)
            let w0 = 2 * .pi * min(fc, sr * 0.45) / sr, alpha = sin(w0) / (2 * q)
            let a0 = 1 + alpha
            let b0 = alpha / a0, b2 = -alpha / a0, a1 = -2 * cos(w0) / a0, a2 = (1 - alpha) / a0
            let x = Double.random(in: -1...1)
            let y = b0 * x + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1; x1 = x; y2 = y1; y1 = y
            d[start + i] += Float(y * expRamp(g, gEnd, t, dur))
        }
    }

    /// Ratchet click: 22 ms band-passed noise + 55 ms triangle thunk falling 18 percent. f = 330 * 2^(i/9 * 1.7).
    private func tick(_ d: UnsafeMutablePointer<Float>, _ i: Int, _ up: Bool, _ t0: Double) {
        let f = 330 * pow(2, Double(i) / 9 * 1.7)
        noise(d, 0.022, f * 3.2, f * 3.2, up ? 0.5 : 0.35, t0, q: 1.2)
        osc(d, .triangle, f, f * 0.82, 0.055, 0.12, t0, gEnd: 0.0005)
    }
}
