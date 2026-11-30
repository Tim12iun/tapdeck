import AppKit
import ApplicationServices
import CMultitouch
import CoreMIDI
import Foundation
import IOKit.hid

/// Checks the two halves of the app separately and writes down what it finds:
/// does a note sent through the virtual MIDI port arrive, and does the trackpad deliver touches.
/// Started with `--selftest [seconds]`; the report goes to the console and to a file in ~/Library/Logs.
enum SelfTest {
    private static var frames = 0
    private static var touchFrames = 0
    private static var maxTouches = 0
    private static var sample = ""
    private static var received = 0

    static var reportURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/TapDeck-Selbsttest.txt")
    }

    static func runIfRequested() {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--selftest") else { return }
        let seconds = arguments.indices.contains(flag + 1) ? (Double(arguments[flag + 1]) ?? 12) : 12
        let report = run(listenSeconds: seconds)
        print(report)
        try? report.write(to: reportURL, atomically: true, encoding: .utf8)
        exit(report.contains("MIDI-Weg: OK") ? 0 : 1)
    }

    static func run(listenSeconds: Double) -> String {
        var lines: [String] = []
        let info = Bundle.main.infoDictionary
        lines.append("TapDeck Selbsttest \(info?["CFBundleShortVersionString"] as? String ?? "?")")
        lines.append("macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        lines.append("Eingabeüberwachung: \(IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted ? "erlaubt" : "nicht erlaubt")")
        lines.append("Bedienungshilfen: \(AXIsProcessTrusted() ? "erlaubt" : "nicht erlaubt")")

        // 1. MIDI: send notes through a virtual port and listen for them like a DAW would.
        let output = MIDIOutput(name: "TapDeck Selbsttest")
        var client = MIDIClientRef()
        var port = MIDIPortRef()
        var status = MIDIClientCreateWithBlock("TapDeck Selbsttest Hörer" as CFString, &client, nil)
        lines.append("MIDI-Port angelegt: \(output.isReady ? "ja" : "nein"), Hörer: \(status)")
        status = MIDIInputPortCreateWithBlock(client, "in" as CFString, &port) { list, _ in
            SelfTest.received += Int(list.pointee.numPackets)
        }
        var found = false
        for i in 0..<MIDIGetNumberOfSources() {
            let source = MIDIGetSource(i)
            var name: Unmanaged<CFString>?
            MIDIObjectGetStringProperty(source, kMIDIPropertyName, &name)
            if (name?.takeRetainedValue() as String?) == "TapDeck Selbsttest" {
                found = true
                MIDIPortConnectSource(port, source, nil)
            }
        }
        lines.append("Port für andere Programme sichtbar: \(found ? "ja" : "nein")")
        for note in [36, 38, 42] {
            output.noteOn(note, velocity: 100, channel: 0)
            output.noteOff(note, channel: 0)
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        lines.append("Gesendet: 6 Nachrichten, angekommen: \(received)")
        lines.append(found && received >= 6 ? "MIDI-Weg: OK" : "MIDI-Weg: FEHLER")

        // 2. Trackpad: count what the sensor delivers while someone touches it.
        let devices = TDMultitouchStart({ touches, count, _, _ in
            SelfTest.frames += 1
            guard count > 0, let touches = touches else { return }
            SelfTest.touchFrames += 1
            SelfTest.maxTouches = max(SelfTest.maxTouches, Int(count))
            if SelfTest.sample.isEmpty {
                let t = touches[0]
                SelfTest.sample = String(format: "x %.2f, y %.2f, Fläche %.2f, Druck %.0f, Zustand %d", t.x, t.y, t.size, t.pressure, t.state)
            }
        }, nil)
        lines.append("Trackpads: \(devices)")
        if devices > 0 {
            for i in 0..<Int(devices) {
                lines.append("Gerät \(i + 1): eingebaut \(TDMultitouchDeviceIsBuiltIn(Int32(i))), Start \(TDMultitouchStartResult(Int32(i))), läuft \(TDMultitouchIsRunning(Int32(i)))")
            }
            RunLoop.current.run(until: Date().addingTimeInterval(listenSeconds))
            lines.append(String(format: "In %.0f s: %d Sensor-Pakete, davon %d mit Fingern, höchstens %d Finger", listenSeconds, frames, touchFrames, maxTouches))
            if !sample.isEmpty { lines.append("Erste Berührung: \(sample)") }
            lines.append(touchFrames > 0 ? "Trackpad: OK" : "Trackpad: KEINE BERÜHRUNG EMPFANGEN")
        } else {
            lines.append("Trackpad: KEIN GERÄT")
        }
        TDMultitouchStop()
        return lines.joined(separator: "\n") + "\n"
    }
}
