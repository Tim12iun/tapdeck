import AppKit
import CMultitouch
import Foundation
import QuartzCore

struct TouchDot: Identifiable, Equatable {
    var id: Int
    var x: Double
    var y: Double
    var strength: Double
}

struct EngineConfig {
    var mode: PlayMode
    var input: InputDevice
    var haptics: HapticMode
    var hapticTrigger: HapticTrigger
    var hapticThreshold: Double
    var fx: FXSettings
    var layout: PadLayout
    var velocity: VelocitySettings
    var channel: Int
    var aftertouch: Bool
}

/// Turns raw trackpad frames into MIDI notes. Runs on the system's multitouch thread,
/// so notes leave without waiting for the UI.
final class TouchEngine {
    struct Snapshot {
        var dots: [TouchDot] = []
        /// pad index -> velocity of the note currently held on it
        var hits: [Int: Int] = [:]
        var rawSize: Double = 0
        var rawPressure: Double = 0
        var lastVelocity: Int = 0
        /// Modulation mode: last value of each of the six sources, -1 while nothing was sent yet.
        var fx: [Int] = []
    }

    private struct Active {
        var padIndex: Int
        var note: Int
        var channel: UInt8
        var startTime: Double
        var peak: Double
        var fired: Bool
        var velocity: Int
        var lastPressure: Int
        /// The pressure tick was given and waits for the finger to ease off before it can repeat.
        var pressureTicked: Bool = false
    }

    // Raw sensor ranges. Contact size is roughly 0...1 for a fingertip, pressure rises once you push into the glass.
    static let sizeFloor = 0.03
    static let sizeSpan = 0.9
    static let pressureFull = 300.0

    let midi: MIDIOutput
    let capture: CaptureBuffer

    /// Called on the main thread with the latest state for drawing.
    var onSnapshot: ((Snapshot) -> Void)?
    /// Called on the main thread when a pause ended a phrase.
    var onPhraseFinished: (([NoteSpan]) -> Void)?

    private let lock = NSLock()
    private var config: EngineConfig
    private var armed = false
    /// Last moment a finger was on a played trackpad.
    private var touchSeenAt: Double = 0
    private var active: [Int: Active] = [:]
    private var pending: Snapshot?
    private var deliveryScheduled = false
    private var lastVelocity = 0
    private var fxSlots: [Int?] = [nil, nil]
    /// device index -> built into the Mac. Missing when the system does not say.
    private var deviceBuiltIn: [Int: Bool] = [:]
    private(set) var deviceCount = 0
    private(set) var externalCount = 0
    private var fxValues: [Int] = Array(repeating: -1, count: 6)

    init(midi: MIDIOutput, capture: CaptureBuffer, config: EngineConfig) {
        self.midi = midi
        self.capture = capture
        self.config = config
    }

    /// Starts reading the trackpad. Returns false when no multitouch device could be opened.
    func start() -> Bool {
        let context = Unmanaged.passUnretained(self).toOpaque()
        let devices = TDMultitouchStart({ touches, count, device, ctx in
            guard let ctx = ctx else { return }
            let engine = Unmanaged<TouchEngine>.fromOpaque(ctx).takeUnretainedValue()
            let buffer = UnsafeBufferPointer(start: touches, count: touches == nil ? 0 : Int(count))
            engine.handleFrame(buffer, device: Int(device))
        }, context)

        var kinds: [Int: Bool] = [:]
        var externals = 0
        if devices > 0 {
            for i in 0..<Int(devices) {
                let kind = TDMultitouchDeviceIsBuiltIn(Int32(i))
                if kind >= 0 { kinds[i] = kind == 1 }
                if kind == 0 { externals += 1 }
            }
        }
        lock.lock()
        deviceBuiltIn = kinds
        deviceCount = max(0, Int(devices))
        externalCount = externals
        lock.unlock()
        return devices > 0
    }

    /// Looks for trackpads again, for one that was connected after launch.
    func restart() -> Bool {
        setArmed(false)
        TDMultitouchStop()
        return start()
    }

    /// Must be called with the lock held.
    private func accepts(device: Int) -> Bool {
        switch config.input {
        case .all: return true
        case .builtIn: return deviceBuiltIn[device] != false
        case .external: return deviceBuiltIn[device] != true
        }
    }

    func setConfig(_ newConfig: EngineConfig) {
        lock.lock()
        config = newConfig
        lock.unlock()
    }

    /// true while fingers are on a played trackpad, and for a moment after they lift.
    func touchedRecently(within seconds: Double = 0.25) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return CACurrentMediaTime() - touchSeenAt < seconds
    }

    func setArmed(_ on: Bool) {
        lock.lock()
        armed = on
        if !on {
            for (_, a) in active where a.fired {
                midi.noteOff(a.note, channel: a.channel)
                capture.noteOff(note: a.note, time: CACurrentMediaTime())
            }
            active.removeAll()
            let channel = UInt8(min(15, max(0, config.channel - 1)))
            for slot in 0..<fxSlots.count where fxSlots[slot] != nil {
                sendFX(slot * 3 + 2, 0, channel: channel)
            }
            fxSlots = [nil, nil]
            pending = Snapshot(dots: [], hits: [:], rawSize: 0, rawPressure: 0, lastVelocity: lastVelocity, fx: fxValues)
        }
        let schedule = !on && !deliveryScheduled
        if schedule { deliveryScheduled = true }
        lock.unlock()
        if schedule { scheduleDelivery() }
    }

    /// Plays a short note, used when a pad is clicked in the editor.
    func audition(note: Int, velocity: Int = 100) {
        lock.lock()
        let channel = UInt8(min(15, max(0, config.channel - 1)))
        lock.unlock()
        midi.noteOn(note, velocity: velocity, channel: channel)
        DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + 0.15) { [midi] in
            midi.noteOff(note, channel: channel)
        }
    }

    /// Sends one controller on its own, so it can be picked up by the DAW's MIDI learn.
    func sendLearn(source: Int) {
        lock.lock()
        let channel = UInt8(min(15, max(0, config.channel - 1)))
        let cc = config.fx.cc.indices.contains(source) ? config.fx.cc[source] : -1
        let current = fxValues.indices.contains(source) ? fxValues[source] : -1
        lock.unlock()
        guard cc >= 0, cc <= 127 else { return }
        midi.send([0xB0 | channel, UInt8(cc), UInt8(current >= 0 ? current : 64)])
    }

    /// Turns the trackpad's own click feedback on or off. Returns false when no trackpad accepted it.
    func setSystemClicks(enabled: Bool) -> Bool {
        TDHapticSetSystemClicks(enabled ? 1 : 0) > 0
    }

    /// Number of haptic motors TapDeck can drive directly.
    var actuatorCount: Int { Int(TDHapticActuatorCount()) }

    /// Gives one haptic tick. Uses the direct route when a motor could be opened, otherwise the
    /// system's public haptics, which only respond while a finger rests on the trackpad.
    func tick(_ pattern: Int32) {
        if TDHapticActuate(0, pattern) == 0 { return }
        DispatchQueue.main.async {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        }
    }

    // MARK: - Modulation mode

    /// Must be called with the lock held.
    private func sendFX(_ source: Int, _ value: Int, channel: UInt8) {
        guard fxValues.indices.contains(source) else { return }
        let v = min(127, max(0, value))
        guard fxValues[source] != v else { return }
        fxValues[source] = v
        let cc = config.fx.cc.indices.contains(source) ? config.fx.cc[source] : -1
        if cc >= 0 && cc <= 127 {
            midi.send([0xB0 | channel, UInt8(cc), UInt8(v)])
        }
    }

    /// Leaves a small margin at the edges so 0 and 127 are easy to reach.
    private func axisValue(_ position: Float) -> Int {
        let n = min(1, max(0, (Double(position) - 0.06) / 0.88))
        return Int((n * 127).rounded())
    }

    /// Must be called with the lock held.
    private func processFX(_ touches: UnsafeBufferPointer<TDTouch>, device: Int) {
        let channel = UInt8(min(15, max(0, config.channel - 1)))
        var seen = Set<Int>()
        var dots: [TouchDot] = []
        var rawSize = 0.0
        var rawPressure = 0.0

        for touch in touches {
            guard touch.state == 3 || touch.state == 4 else { continue }
            let key = device * 1000 + Int(touch.identifier)

            var slot = fxSlots.firstIndex(where: { $0 == key })
            if slot == nil, let free = fxSlots.firstIndex(where: { $0 == nil }) {
                fxSlots[free] = key
                slot = free
            }
            guard let s = slot else { continue }
            seen.insert(key)

            let pressure = min(1, max(0, Double(touch.pressure) / TouchEngine.pressureFull * config.fx.sensitivity))
            rawSize = max(rawSize, Double(touch.size))
            rawPressure = max(rawPressure, Double(touch.pressure))
            dots.append(TouchDot(id: key, x: Double(touch.x), y: Double(touch.y), strength: max(0.15, pressure)))

            sendFX(s * 3, axisValue(touch.x), channel: channel)
            sendFX(s * 3 + 1, axisValue(touch.y), channel: channel)
            sendFX(s * 3 + 2, Int((pressure * 127).rounded()), channel: channel)
        }

        for slot in 0..<fxSlots.count {
            guard let key = fxSlots[slot], key / 1000 == device, !seen.contains(key) else { continue }
            fxSlots[slot] = nil
            sendFX(slot * 3 + 2, 0, channel: channel)
            if !config.fx.hold {
                sendFX(slot * 3, 0, channel: channel)
                sendFX(slot * 3 + 1, 0, channel: channel)
            }
        }

        pending = Snapshot(dots: dots, hits: [:], rawSize: rawSize, rawPressure: rawPressure, lastVelocity: lastVelocity, fx: fxValues)
    }

    // MARK: - Frame handling

    private func strength(of touch: TDTouch, sensitivity: Double) -> Double {
        let size = (Double(touch.size) - TouchEngine.sizeFloor) / TouchEngine.sizeSpan
        let pressure = Double(touch.pressure) / TouchEngine.pressureFull
        return min(1, max(0, max(size, pressure) * sensitivity))
    }

    private func fire(_ a: inout Active, device: Int, now: Double, finished: inout [[NoteSpan]]) {
        a.velocity = config.velocity.velocity(strength: a.peak)
        a.fired = true
        lastVelocity = a.velocity
        midi.noteOn(a.note, velocity: a.velocity, channel: a.channel)
        if config.hapticTrigger == .hit, let pattern = config.haptics.pattern(velocity: a.velocity) {
            tick(pattern)
        }
        if let phrase = capture.noteOn(note: a.note, velocity: a.velocity, time: now) {
            finished.append(phrase)
        }
    }

    private func handleFrame(_ touches: UnsafeBufferPointer<TDTouch>, device: Int) {
        let now = CACurrentMediaTime()
        var finished: [[NoteSpan]] = []

        lock.lock()
        guard accepts(device: device) else {
            lock.unlock()
            return
        }
        if touches.count > 0 { touchSeenAt = now }
        guard armed else {
            // Not playing: no MIDI, but still show the fingers so it is obvious the trackpad is being read.
            var preview: [TouchDot] = []
            var size = 0.0
            var pressure = 0.0
            for touch in touches where touch.state == 3 || touch.state == 4 {
                size = max(size, Double(touch.size))
                pressure = max(pressure, Double(touch.pressure))
                preview.append(TouchDot(id: device * 1000 + Int(touch.identifier), x: Double(touch.x), y: Double(touch.y),
                                        strength: strength(of: touch, sensitivity: config.velocity.sensitivity)))
            }
            pending = Snapshot(dots: preview, hits: [:], rawSize: size, rawPressure: pressure, lastVelocity: lastVelocity, fx: fxValues)
            let schedulePreview = !deliveryScheduled
            if schedulePreview { deliveryScheduled = true }
            lock.unlock()
            if schedulePreview { scheduleDelivery() }
            return
        }

        if config.mode == .fx {
            processFX(touches, device: device)
            let scheduleFX = !deliveryScheduled
            if scheduleFX { deliveryScheduled = true }
            lock.unlock()
            if scheduleFX { scheduleDelivery() }
            return
        }

        let velocitySettings = config.velocity
        let channel = UInt8(min(15, max(0, config.channel - 1)))
        var seen = Set<Int>()
        var dots: [TouchDot] = []
        var rawSize = 0.0
        var rawPressure = 0.0

        for touch in touches {
            // 3 = finger is landing, 4 = finger is down. Everything else is hovering or lifting.
            guard touch.state == 3 || touch.state == 4 else { continue }
            let key = device * 1000 + Int(touch.identifier)
            seen.insert(key)

            let s = strength(of: touch, sensitivity: velocitySettings.sensitivity)
            rawSize = max(rawSize, Double(touch.size))
            rawPressure = max(rawPressure, Double(touch.pressure))
            dots.append(TouchDot(id: key, x: Double(touch.x), y: Double(touch.y), strength: s))

            if var a = active[key] {
                a.peak = max(a.peak, s)
                if !a.fired {
                    if (now - a.startTime) * 1000 >= velocitySettings.senseMs {
                        fire(&a, device: device, now: now, finished: &finished)
                    }
                }
                if a.fired && config.hapticTrigger == .pressure {
                    let level = Double(touch.pressure) / TouchEngine.pressureFull
                    if !a.pressureTicked && level >= config.hapticThreshold {
                        a.pressureTicked = true
                        if let pattern = config.haptics.pattern(velocity: a.velocity) {
                            tick(pattern)
                        }
                    } else if a.pressureTicked && level < config.hapticThreshold * 0.6 {
                        a.pressureTicked = false
                    }
                }
                if a.fired && config.aftertouch {
                    let p = Int(min(1, max(0, Double(touch.pressure) / TouchEngine.pressureFull)) * 127)
                    if abs(p - a.lastPressure) >= 2 {
                        a.lastPressure = p
                        midi.polyPressure(a.note, value: p, channel: a.channel)
                    }
                }
                active[key] = a
            } else {
                let index = config.layout.index(x: Double(touch.x), y: Double(touch.y))
                guard config.layout.pads.indices.contains(index) else { continue }
                var a = Active(padIndex: index, note: config.layout.pads[index].note, channel: channel,
                               startTime: now, peak: s, fired: false, velocity: 0, lastPressure: 0)
                if !velocitySettings.dynamic || velocitySettings.senseMs <= 0 {
                    fire(&a, device: device, now: now, finished: &finished)
                }
                active[key] = a
            }
        }

        // Fingers of this device that are gone: end their notes.
        let gone = active.keys.filter { $0 / 1000 == device && !seen.contains($0) }
        for key in gone {
            guard var a = active.removeValue(forKey: key) else { continue }
            if !a.fired {
                // A tap shorter than the measuring window still has to sound.
                fire(&a, device: device, now: now, finished: &finished)
            }
            midi.noteOff(a.note, channel: a.channel)
            capture.noteOff(note: a.note, time: now)
            if config.hapticTrigger == .release, let pattern = config.haptics.pattern(velocity: a.velocity) {
                tick(pattern)
            }
        }

        var hits: [Int: Int] = [:]
        for (_, a) in active where a.fired {
            hits[a.padIndex] = max(hits[a.padIndex] ?? 0, a.velocity)
        }
        pending = Snapshot(dots: dots, hits: hits, rawSize: rawSize, rawPressure: rawPressure, lastVelocity: lastVelocity)
        let schedule = !deliveryScheduled
        if schedule { deliveryScheduled = true }
        lock.unlock()

        if schedule { scheduleDelivery() }
        if !finished.isEmpty {
            DispatchQueue.main.async { [weak self] in
                for phrase in finished {
                    self?.onPhraseFinished?(phrase)
                }
            }
        }
    }

    private func scheduleDelivery() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.lock.lock()
            let snapshot = self.pending
            self.pending = nil
            self.deliveryScheduled = false
            self.lock.unlock()
            if let snapshot = snapshot {
                self.onSnapshot?(snapshot)
            }
        }
    }
}
