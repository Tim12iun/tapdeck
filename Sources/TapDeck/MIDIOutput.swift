import CoreMIDI
import Foundation

/// A virtual MIDI source. Every DAW sees it as an input device with the given name.
final class MIDIOutput {
    private var client = MIDIClientRef()
    private var source = MIDIEndpointRef()
    private(set) var isReady = false
    /// Messages handed to the system since launch, and what the system answered last (0 = fine).
    private(set) var sentCount = 0
    private(set) var lastStatus: OSStatus = 0
    let name: String

    init(name: String) {
        self.name = name
        var status = MIDIClientCreateWithBlock(name as CFString, &client, nil)
        guard status == noErr else { return }
        status = MIDISourceCreate(client, name as CFString, &source)
        guard status == noErr else { return }

        // Keep the same unique ID across launches so the DAW remembers the port and its settings.
        let key = "midiSourceUniqueID"
        let saved = UserDefaults.standard.integer(forKey: key)
        if saved != 0 {
            MIDIObjectSetIntegerProperty(source, kMIDIPropertyUniqueID, Int32(truncatingIfNeeded: saved))
        } else {
            var uid: Int32 = 0
            MIDIObjectGetIntegerProperty(source, kMIDIPropertyUniqueID, &uid)
            UserDefaults.standard.set(Int(uid), forKey: key)
        }
        isReady = true
    }

    deinit {
        if source != 0 { MIDIEndpointDispose(source) }
        if client != 0 { MIDIClientDispose(client) }
    }

    /// Sends one short MIDI message (up to 3 bytes) immediately. Safe to call from any thread.
    func send(_ bytes: [UInt8]) {
        guard isReady, !bytes.isEmpty else { return }
        var list = MIDIPacketList()
        let packet = MIDIPacketListInit(&list)
        _ = MIDIPacketListAdd(&list, MemoryLayout<MIDIPacketList>.size, packet, 0, bytes.count, bytes)
        lastStatus = MIDIReceived(source, &list)
        sentCount += 1
    }

    func noteOn(_ note: Int, velocity: Int, channel: UInt8) {
        send([0x90 | (channel & 0x0F), UInt8(MIDINote.clamp(note)), UInt8(min(127, max(1, velocity)))])
    }

    func noteOff(_ note: Int, channel: UInt8) {
        send([0x80 | (channel & 0x0F), UInt8(MIDINote.clamp(note)), 0])
    }

    func polyPressure(_ note: Int, value: Int, channel: UInt8) {
        send([0xA0 | (channel & 0x0F), UInt8(MIDINote.clamp(note)), UInt8(min(127, max(0, value)))])
    }
}
