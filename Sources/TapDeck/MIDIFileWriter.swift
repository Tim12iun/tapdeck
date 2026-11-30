import Foundation

/// Writes a Standard MIDI File (format 0) that DAWs accept by drag and drop.
enum MIDIFileWriter {
    static let ticksPerBeat = 480

    static func data(notes: [NoteSpan], bpm: Double, name: String) -> Data {
        let tempo = min(300, max(20, bpm))
        let ticksPerSecond = Double(ticksPerBeat) * tempo / 60

        // (tick, order, bytes): note-offs sort before note-ons on the same tick.
        var events: [(Int, Int, [UInt8])] = []
        var lastTick = 0
        for n in notes {
            let on = max(0, Int((n.start * ticksPerSecond).rounded()))
            let off = max(on + 10, Int(((n.start + n.duration) * ticksPerSecond).rounded()))
            let note = UInt8(MIDINote.clamp(n.note))
            let velocity = UInt8(min(127, max(1, n.velocity)))
            events.append((on, 1, [0x90, note, velocity]))
            events.append((off, 0, [0x80, note, 0]))
            lastTick = max(lastTick, off)
        }
        events.sort { a, b in
            if a.0 != b.0 { return a.0 < b.0 }
            return a.1 < b.1
        }

        var track: [UInt8] = []

        // Track name
        let nameBytes = Array(name.utf8.prefix(120))
        track += [0x00, 0xFF, 0x03] + variableLength(nameBytes.count) + nameBytes

        // Tempo
        let microsPerBeat = Int((60_000_000 / tempo).rounded())
        track += [0x00, 0xFF, 0x51, 0x03,
                  UInt8((microsPerBeat >> 16) & 0xFF), UInt8((microsPerBeat >> 8) & 0xFF), UInt8(microsPerBeat & 0xFF)]

        // Time signature 4/4
        track += [0x00, 0xFF, 0x58, 0x04, 0x04, 0x02, 0x18, 0x08]

        var tick = 0
        for e in events {
            track += variableLength(e.0 - tick) + e.2
            tick = e.0
        }

        // End the clip on a full bar so it loops cleanly.
        let barTicks = ticksPerBeat * 4
        let endTick = max(barTicks, ((lastTick + barTicks - 1) / barTicks) * barTicks)
        track += variableLength(endTick - tick) + [0xFF, 0x2F, 0x00]

        var file: [UInt8] = []
        file += Array("MThd".utf8) + be32(6) + be16(0) + be16(1) + be16(ticksPerBeat)
        file += Array("MTrk".utf8) + be32(track.count) + track
        return Data(file)
    }

    private static func variableLength(_ value: Int) -> [UInt8] {
        var v = max(0, value)
        var bytes: [UInt8] = [UInt8(v & 0x7F)]
        v >>= 7
        while v > 0 {
            bytes.insert(UInt8((v & 0x7F) | 0x80), at: 0)
            v >>= 7
        }
        return bytes
    }

    private static func be16(_ v: Int) -> [UInt8] {
        [UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]
    }

    private static func be32(_ v: Int) -> [UInt8] {
        [UInt8((v >> 24) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]
    }
}
