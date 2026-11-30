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
    /// Place on the trackpad, 0...1, origin bottom-left. A width of 0 means "not placed yet".
    var x: Double = 0
    var y: Double = 0
    var w: Double = 0
    var h: Double = 0
}

extension Pad {
    /// Layouts saved by earlier versions carry no positions; they are placed when the layout is read.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        note = try c.decode(Int.self, forKey: .note)
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? ""
        colorIndex = try c.decodeIfPresent(Int.self, forKey: .colorIndex) ?? 0
        x = try c.decodeIfPresent(Double.self, forKey: .x) ?? 0
        y = try c.decodeIfPresent(Double.self, forKey: .y) ?? 0
        w = try c.decodeIfPresent(Double.self, forKey: .w) ?? 0
        h = try c.decodeIfPresent(Double.self, forKey: .h) ?? 0
    }
}

/// The pads on the trackpad. Every pad is a free rectangle; `rows` and `cols` only describe the
/// even grid a layout was last laid out in. Index 0 is the bottom-left pad of that grid, counting
/// left to right, then upwards (the same order Ableton's Drum Rack uses).
struct PadLayout: Codable, Equatable {
    var rows: Int
    var cols: Int
    var pads: [Pad]
    /// Name of the saved layout this one came from, empty for an unsaved one.
    var name: String = ""

    /// Pads snap to this many steps across and up while they are moved or resized.
    static let stepsX = 24
    static let stepsY = 16

    static func chromatic(rows: Int, cols: Int, baseNote: Int) -> PadLayout {
        var pads: [Pad] = []
        for i in 0..<(rows * cols) {
            pads.append(Pad(id: i, note: MIDINote.clamp(baseNote + i), label: "", colorIndex: (i / cols) % 8))
        }
        var layout = PadLayout(rows: rows, cols: cols, pads: pads)
        layout.arrangeGrid()
        return layout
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
        var layout = PadLayout(rows: 2, cols: 3, pads: pads)
        layout.arrangeGrid()
        return layout
    }

    /// Lays all pads out as an even grid of `rows` by `cols`.
    mutating func arrangeGrid() {
        let c = max(1, cols)
        let r = max(1, rows)
        for i in pads.indices {
            pads[i].id = i
            pads[i].x = Double(i % c) / Double(c)
            pads[i].y = Double(min(r - 1, i / c)) / Double(r)
            pads[i].w = 1 / Double(c)
            pads[i].h = 1 / Double(r)
        }
    }

    /// Pad under a normalized trackpad position (origin bottom-left), -1 where no pad lies.
    func index(x: Double, y: Double) -> Int {
        for i in pads.indices.reversed() {
            let p = pads[i]
            if x >= p.x && x <= p.x + p.w && y >= p.y && y <= p.y + p.h { return i }
        }
        return -1
    }

    /// true when a pad of this size fits there: inside the trackpad and not on top of another pad.
    func fits(x: Double, y: Double, w: Double, h: Double, ignoring index: Int?) -> Bool {
        let e = 0.0005
        guard w > e, h > e, x >= -e, y >= -e, x + w <= 1 + e, y + h <= 1 + e else { return false }
        for i in pads.indices where i != index {
            let p = pads[i]
            if x < p.x + p.w - e && p.x < x + w - e && y < p.y + p.h - e && p.y < y + h - e { return false }
        }
        return true
    }

    static let minW = 2.0 / Double(stepsX)
    static let minH = 2.0 / Double(stepsY)

    /// The layout with pad `index` at the given place. Pads it would cover give way: each is cut back on
    /// the side that leaves it the most room. nil when a covered pad cannot get any smaller.
    func placing(_ index: Int, x: Double, y: Double, w: Double, h: Double) -> PadLayout? {
        let e = 0.0005
        guard pads.indices.contains(index), w > e, h > e, x >= -e, y >= -e, x + w <= 1 + e, y + h <= 1 + e else { return nil }
        var result = self
        result.pads[index].x = x
        result.pads[index].y = y
        result.pads[index].w = w
        result.pads[index].h = h
        for i in pads.indices where i != index {
            let p = pads[i]
            guard x < p.x + p.w - e && p.x < x + w - e && y < p.y + p.h - e && p.y < y + h - e else { continue }
            // What is left of the covered pad on each side: (x, y, w, h).
            let options: [(Double, Double, Double, Double)] = [
                (p.x, p.y, x - p.x, p.h),
                (x + w, p.y, p.x + p.w - (x + w), p.h),
                (p.x, p.y, p.w, y - p.y),
                (p.x, y + h, p.w, p.y + p.h - (y + h)),
            ]
            let usable = options.filter { $0.2 >= PadLayout.minW - e && $0.3 >= PadLayout.minH - e }
            guard let best = usable.max(by: { $0.2 * $0.3 < $1.2 * $1.3 }) else { return nil }
            result.pads[i].x = best.0
            result.pads[i].y = best.1
            result.pads[i].w = best.2
            result.pads[i].h = best.3
        }
        return result
    }

    /// Joins the given pads into one that spans all of them. It keeps the note and name of the first.
    /// nil when another pad lies in between and cannot give way.
    func merging(_ indices: Set<Int>) -> PadLayout? {
        let chosen = indices.filter { pads.indices.contains($0) }.sorted()
        guard chosen.count >= 2, let keep = chosen.first else { return nil }
        let x0 = chosen.map { pads[$0].x }.min() ?? 0
        let y0 = chosen.map { pads[$0].y }.min() ?? 0
        let x1 = chosen.map { pads[$0].x + pads[$0].w }.max() ?? 1
        let y1 = chosen.map { pads[$0].y + pads[$0].h }.max() ?? 1
        var reduced = self
        for i in chosen.dropFirst().reversed() { reduced.pads.remove(at: i) }
        for i in reduced.pads.indices { reduced.pads[i].id = i }
        return reduced.placing(keep, x: x0, y: y0, w: x1 - x0, h: y1 - y0)
    }

    /// Cuts a pad into two halves along its longer side. Returns the index of the new half.
    mutating func splitPad(_ index: Int, aspect: Double) -> Int? {
        guard pads.indices.contains(index) else { return nil }
        let p = pads[index]
        let note = MIDINote.clamp((pads.map { $0.note }.max() ?? 35) + 1)
        var half = Pad(id: pads.count, note: note, label: "", colorIndex: p.colorIndex, x: p.x, y: p.y, w: p.w, h: p.h)
        if p.w * aspect >= p.h {
            let mid = ((p.x + p.w / 2) * Double(PadLayout.stepsX)).rounded() / Double(PadLayout.stepsX)
            guard mid - p.x >= PadLayout.minW - 0.0005, p.x + p.w - mid >= PadLayout.minW - 0.0005 else { return nil }
            pads[index].w = mid - p.x
            half.x = mid
            half.w = p.x + p.w - mid
        } else {
            let mid = ((p.y + p.h / 2) * Double(PadLayout.stepsY)).rounded() / Double(PadLayout.stepsY)
            guard mid - p.y >= PadLayout.minH - 0.0005, p.y + p.h - mid >= PadLayout.minH - 0.0005 else { return nil }
            pads[index].h = mid - p.y
            half.y = mid
            half.h = p.y + p.h - mid
        }
        pads.append(half)
        return pads.count - 1
    }

    /// Adds a pad in the first free spot, looking from the top left. Returns its index, nil when the trackpad is full.
    mutating func addPad() -> Int? {
        let sx = 1 / Double(PadLayout.stepsX)
        let sy = 1 / Double(PadLayout.stepsY)
        for size in [(6, 4), (4, 4), (3, 2), (2, 2)] {
            let w = Double(size.0) * sx
            let h = Double(size.1) * sy
            for row in stride(from: PadLayout.stepsY - size.1, through: 0, by: -1) {
                for col in 0...(PadLayout.stepsX - size.0) {
                    let x = Double(col) * sx
                    let y = Double(row) * sy
                    if fits(x: x, y: y, w: w, h: h, ignoring: nil) {
                        let note = MIDINote.clamp((pads.map { $0.note }.max() ?? 35) + 1)
                        pads.append(Pad(id: pads.count, note: note, label: "", colorIndex: pads.count % 8, x: x, y: y, w: w, h: h))
                        return pads.count - 1
                    }
                }
            }
        }
        return nil
    }

    mutating func removePad(_ index: Int) {
        guard pads.indices.contains(index), pads.count > 1 else { return }
        pads.remove(at: index)
        for i in pads.indices { pads[i].id = i }
    }

    /// Back to an even grid of the given size. Pads keep their notes in order; missing ones are added.
    mutating func resize(rows newRows: Int, cols newCols: Int) {
        let r = min(6, max(1, newRows))
        let c = min(8, max(1, newCols))
        let base = pads.first?.note ?? 36
        var result: [Pad] = []
        for i in 0..<(r * c) {
            if i < pads.count {
                result.append(pads[i])
            } else {
                result.append(Pad(id: i, note: MIDINote.clamp(base + i), label: "", colorIndex: (i / c) % 8))
            }
        }
        rows = r
        cols = c
        pads = result
        arrangeGrid()
    }

    mutating func fillChromatic(from base: Int) {
        for i in pads.indices {
            pads[i].note = MIDINote.clamp(base + i)
        }
    }
}

extension PadLayout {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rows = try c.decode(Int.self, forKey: .rows)
        cols = try c.decode(Int.self, forKey: .cols)
        pads = try c.decode([Pad].self, forKey: .pads)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        if pads.contains(where: { $0.w <= 0 || $0.h <= 0 }) { arrangeGrid() }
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
