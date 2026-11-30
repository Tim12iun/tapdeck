import Foundation

enum PlayMode: String, Codable, CaseIterable, Identifiable {
    case pads
    case drums
    case fx

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pads: return "Pads"
        case .drums: return "Fingerdrumming"
        case .fx: return "Modulation"
        }
    }
}

enum MIDINote {
    private static let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    /// Ableton convention: note 60 is C3, so note 36 (first Drum Rack pad) is C1.
    static func name(_ note: Int) -> String {
        let n = min(127, max(0, note))
        return "\(names[n % 12])\(n / 12 - 2)"
    }

    static func clamp(_ note: Int) -> Int {
        min(127, max(0, note))
    }
}

struct Pad: Codable, Equatable, Identifiable {
    var id: Int
    var note: Int
    var label: String
    var colorIndex: Int
}

/// A grid of pads. Index 0 is the bottom-left pad, counting left to right, then upwards
/// (the same order Ableton's Drum Rack uses).
struct PadLayout: Codable, Equatable {
    var rows: Int
    var cols: Int
    var pads: [Pad]

    static func chromatic(rows: Int, cols: Int, baseNote: Int) -> PadLayout {
        var pads: [Pad] = []
        for i in 0..<(rows * cols) {
            pads.append(Pad(id: i, note: MIDINote.clamp(baseNote + i), label: "", colorIndex: (i / cols) % 8))
        }
        return PadLayout(rows: rows, cols: cols, pads: pads)
    }

    static var defaultPads: PadLayout {
        chromatic(rows: 4, cols: 4, baseNote: 36)
    }

    static var defaultDrums: PadLayout {
        let spec: [(Int, String, Int)] = [
            (36, "Kick", 0), (38, "Snare", 1), (39, "Clap", 2),
            (42, "Hat zu", 4), (46, "Hat offen", 5), (43, "Perc", 6),
        ]
        var pads: [Pad] = []
        for (i, s) in spec.enumerated() {
            pads.append(Pad(id: i, note: s.0, label: s.1, colorIndex: s.2))
        }
        return PadLayout(rows: 2, cols: 3, pads: pads)
    }

    /// Pad under a normalized trackpad position (origin bottom-left).
    func index(x: Double, y: Double) -> Int {
        let col = min(cols - 1, max(0, Int(x * Double(cols))))
        let row = min(rows - 1, max(0, Int(y * Double(rows))))
        return row * cols + col
    }

    mutating func resize(rows newRows: Int, cols newCols: Int) {
        let r = min(6, max(1, newRows))
        let c = min(8, max(1, newCols))
        let base = pads.first?.note ?? 36
        var result: [Pad] = []
        for row in 0..<r {
            for col in 0..<c {
                let i = row * c + col
                if row < rows, col < cols, row * cols + col < pads.count {
                    var pad = pads[row * cols + col]
                    pad.id = i
                    result.append(pad)
                } else {
                    result.append(Pad(id: i, note: MIDINote.clamp(base + i), label: "", colorIndex: row % 8))
                }
            }
        }
        rows = r
        cols = c
        pads = result
    }

    mutating func fillChromatic(from base: Int) {
        for i in pads.indices {
            pads[i].note = MIDINote.clamp(base + i)
        }
    }

    mutating func swap(_ a: Int, _ b: Int) {
        guard a != b, pads.indices.contains(a), pads.indices.contains(b) else { return }
        let pa = pads[a]
        let pb = pads[b]
        pads[a] = Pad(id: a, note: pb.note, label: pb.label, colorIndex: pb.colorIndex)
        pads[b] = Pad(id: b, note: pa.note, label: pa.label, colorIndex: pa.colorIndex)
    }
}

struct VelocitySettings: Codable, Equatable {
    /// true: velocity follows how hard the finger lands. false: every hit uses `fixed`.
    var dynamic: Bool = true
    var fixed: Int = 100
    /// Multiplier on the measured hit strength (0.4 ... 2.5).
    var sensitivity: Double = 1.0
    /// Exponent of the response curve. Below 1 = loud quickly, above 1 = needs harder hits.
    var curve: Double = 1.0
    var minVelocity: Int = 1
    var maxVelocity: Int = 127
    /// How long the hit is measured before the note fires. Longer = more accurate dynamics, more latency.
    var senseMs: Double = 8

    static var padsDefault: VelocitySettings {
        VelocitySettings(dynamic: true, fixed: 100, sensitivity: 1.0, curve: 1.0, minVelocity: 50, maxVelocity: 127, senseMs: 8)
    }

    static var drumsDefault: VelocitySettings {
        VelocitySettings(dynamic: true, fixed: 100, sensitivity: 1.0, curve: 0.8, minVelocity: 8, maxVelocity: 127, senseMs: 8)
    }

    /// Maps a hit strength of 0...1 to a MIDI velocity.
    func velocity(strength: Double) -> Int {
        guard dynamic else { return min(127, max(1, fixed)) }
        let s = min(1, max(0, strength))
        let shaped = pow(s, max(0.1, curve))
        let lo = Double(min(minVelocity, maxVelocity))
        let hi = Double(max(minVelocity, maxVelocity))
        return min(127, max(1, Int((lo + (hi - lo) * shaped).rounded())))
    }
}

/// Haptic tick from the trackpad when a pad is hit.
enum HapticMode: String, Codable, CaseIterable, Identifiable {
    case off
    case light
    case medium
    case strong
    case dynamic

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "Aus"
        case .light: return "Leicht"
        case .medium: return "Mittel"
        case .strong: return "Stark"
        case .dynamic: return "Folgt dem Anschlag"
        }
    }

    /// System actuation ID for a hit of the given velocity, nil when switched off.
    func pattern(velocity: Int) -> Int32? {
        switch self {
        case .off: return nil
        case .light: return 1
        case .medium: return 3
        case .strong: return 5
        case .dynamic: return velocity < 50 ? 1 : (velocity < 100 ? 3 : 5)
        }
    }
}

/// The moment the haptic tick is felt.
enum HapticTrigger: String, Codable, CaseIterable, Identifiable {
    case hit
    case pressure
    case release

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hit: return "Beim Aufsetzen"
        case .pressure: return "Ab einer Druckschwelle"
        case .release: return "Beim Loslassen"
        }
    }

    var short: String {
        switch self {
        case .hit: return "Aufsetzen"
        case .pressure: return "Druck"
        case .release: return "Loslassen"
        }
    }
}

/// What happens to the mouse pointer while playing.
enum PointerMode: String, Codable, CaseIterable, Identifiable {
    /// The pointer stays where it is; nothing can move it.
    case freeze
    /// Only the played trackpad stops moving the pointer; a mouse keeps working.
    case detach

    var id: String { rawValue }

    var title: String {
        switch self {
        case .freeze: return "Zeiger festhalten"
        case .detach: return "Nur Trackpad sperren, Maus bleibt frei"
        }
    }
}

/// Which trackpads TapDeck listens to.
enum InputDevice: String, Codable, CaseIterable, Identifiable {
    case all
    case builtIn
    case external

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "Alle Trackpads"
        case .builtIn: return "Nur eingebautes Trackpad"
        case .external: return "Nur externes Trackpad"
        }
    }

    var short: String {
        switch self {
        case .all: return "Alle"
        case .builtIn: return "Eingebaut"
        case .external: return "Extern"
        }
    }
}

/// Modulation mode: up to two fingers, each sending its position and pressure as MIDI controllers.
struct FXSettings: Codable, Equatable {
    /// Controller numbers for finger 1 (X, Y, pressure) and finger 2 (X, Y, pressure). -1 switches a source off.
    var cc: [Int] = [20, 21, 22, 23, 24, 25]
    /// true: X and Y keep their last value when the finger lifts. false: they fall back to 0.
    var hold: Bool = true
    /// Multiplier on the Force Touch pressure.
    var sensitivity: Double = 1.0

    static let sourceNames = ["Finger 1 · X", "Finger 1 · Y", "Finger 1 · Druck", "Finger 2 · X", "Finger 2 · Y", "Finger 2 · Druck"]
}

struct AppSettings: Codable, Equatable {
    var mode: PlayMode = .pads
    var padLayout: PadLayout = .defaultPads
    var drumLayout: PadLayout = .defaultDrums
    var padVelocity: VelocitySettings = .padsDefault
    var drumVelocity: VelocitySettings = .drumsDefault
    var fx: FXSettings = FXSettings()
    /// 1...16
    var channel: Int = 1
    var bpm: Double = 120
    /// A pause this long ends the current phrase in the capture buffer.
    var pauseSeconds: Double = 5
    /// Sends polyphonic aftertouch from Force Touch pressure while a pad is held.
    var aftertouch: Bool = false
    /// Keeps the window above all other apps.
    var pinned: Bool = false
    /// Shows touches as liquid that reacts to pressure instead of plain dots.
    var visualizer: Bool = false
    var inputDevice: InputDevice = .all
    var haptics: HapticMode = .off
    var hapticTrigger: HapticTrigger = .hit
    /// 0...1 of full pressure, used when the tick is triggered by pressure.
    var hapticThreshold: Double = 0.3
    var pointerMode: PointerMode = .freeze
    /// Silences the trackpad's own click feedback while playing.
    var muteSystemClicks: Bool = false
}

struct NoteSpan: Codable, Equatable {
    var start: Double
    var duration: Double
    var note: Int
    var velocity: Int
}

struct Take: Identifiable, Equatable {
    let id = UUID()
    var date: Date
    var notes: [NoteSpan]
    var bpm: Double
    /// true when the phrase was saved automatically after a pause, false when the user captured or recorded it.
    var isAuto: Bool
    var fileURL: URL?

    var duration: Double {
        notes.map { $0.start + $0.duration }.max() ?? 0
    }

    var bars: Int {
        let beats = duration * bpm / 60
        return max(1, Int((beats / 4).rounded(.up)))
    }
}
