import SwiftUI

struct TopBar: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var updater: Updater
    @State private var showSetup = false

    var body: some View {
        HStack(spacing: Space.m) {
            Text("TapDeck")
                .font(TextStyle.title)
                .foregroundColor(Theme.textPrimary)

            SegmentPicker(options: PlayMode.allCases.map { (value: $0, title: $0.title) },
                          selection: $app.settings.mode)
                .frame(width: 320)
                .disabled(app.armed)
                .opacity(app.armed ? 0.35 : 1)

            Spacer(minLength: Space.s)

            // Fixed width, so a changing message never pushes the buttons around.
            StatusPill(text: statusText, isProblem: !(app.midiAvailable && app.touchAvailable) || app.touchBlocked)
                .frame(width: 168, alignment: .leading)
                .help("MIDI-Port „\(AppState.portName)“. „Bereit“ erscheint, sobald das Trackpad eine Berührung gemeldet hat.")

            // Always in place; only usable once a new version is fully downloaded.
            Button(action: { updater.install() }) {
                Image(systemName: "arrow.down.circle")
                    .frame(width: 16)
            }
            .buttonStyle(DeckButtonStyle(foreground: updater.isReady ? Theme.accent : Theme.textPrimary,
                                         border: updater.isReady ? Theme.accent : Theme.stroke))
            .disabled(!updater.isReady || app.armed)
            .help(updater.isReady ? "Aktualisieren: \(updater.summary). Die App startet danach neu." : "Aktualisieren: \(updater.summary)")

            Button(action: { showSetup.toggle() }) {
                Image(systemName: "questionmark.circle")
                    .frame(width: 16)
            }
            .buttonStyle(DeckButtonStyle())
            .disabled(app.armed)
            .help("Einrichtung und Diagnose")
            // A sheet stays inside the window and scrolls, whatever the window's size.
            .sheet(isPresented: $showSetup) {
                SetupGuide(onClose: { showSetup = false })
                    .environmentObject(app)
                    .environmentObject(updater)
            }

            Button(action: { app.settings.pinned.toggle() }) {
                Image(systemName: app.settings.pinned ? "pin.fill" : "pin")
                    .frame(width: 16)
            }
            .buttonStyle(DeckButtonStyle(foreground: app.settings.pinned ? Theme.accent : Theme.textPrimary,
                                         border: app.settings.pinned ? Theme.accent : Theme.stroke))
            .help(app.settings.pinned ? "Fixiert: Das Fenster bleibt über allen anderen Apps" : "Fixieren: Fenster über allen anderen Apps halten")

            // The one filled main action. Same size in both states.
            Button(action: { app.toggleArmed() }) {
                HStack(spacing: Space.s) {
                    Image(systemName: app.armed ? "stop.fill" : "play.fill")
                    Text(app.armed ? "Beenden" : "Spielen")
                }
                .frame(width: 92)
            }
            .buttonStyle(DeckButtonStyle(tint: app.armed ? Theme.raised : Theme.accent,
                                         foreground: app.armed ? Theme.accent : .black,
                                         border: app.armed ? Theme.accent : Color.clear))
            .keyboardShortcut(.return, modifiers: .command)
            .help(app.armed ? "Spielen beenden (Esc oder ⌘↩)" : "Trackpad scharf schalten (⌘↩)")
        }
        .padding(.leading, 84) // room for the window buttons
        .padding(.trailing, Space.l)
        .frame(height: 52)
        .background(Theme.surface)
    }

    private var statusText: String {
        if !app.midiAvailable { return "MIDI-Port nicht verfügbar" }
        if !app.touchAvailable { return "Kein Trackpad gefunden" }
        if app.touchBlocked { return "Erlaubnis fehlt, siehe ?" }
        return app.sensorSeen ? "Bereit" : "Trackpad antippen"
    }
}

struct StatusPill: View {
    var text: String
    var isProblem: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            if isProblem {
                Text("!")
                    .font(TextStyle.label)
                    .foregroundColor(Theme.danger)
            } else {
                Circle().fill(Theme.textSecondary).frame(width: 6, height: 6)
            }
            Text(text)
                .font(TextStyle.caption)
                .foregroundColor(isProblem ? Theme.danger : Theme.textSecondary)
                .lineLimit(1)
        }
    }
}

/// Three steps to get sound out of the DAW, with buttons to check the connection.
struct SetupGuide: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var updater: Updater
    var onClose: () -> Void = {}

    private let steps: [(String, String)] = [
        ("MIDI-Eingang einschalten", "Ableton: Einstellungen, Link/Tempo/MIDI. Beim Eingang „TapDeck“ den Haken bei „Track“ setzen. Das ist nur einmal nötig."),
        ("Spur vorbereiten", "MIDI-Spur mit Drum Rack anlegen, „MIDI From“ auf „TapDeck“ stellen und die Spur scharf schalten."),
        ("Verbindung prüfen", "„Alle Pads durchspielen“ lässt im Drum Rack der Reihe nach die Pads aufleuchten, die deine Noten empfangen."),
        ("Für Modulation", "Beim Eingang „TapDeck“ zusätzlich „Remote“ anhaken. Dann MIDI-Map einschalten (⌘M), einen Regler anklicken und in TapDeck bei der Quelle „Senden“ drücken."),
    ]

    private func permissionRow(_ title: String, _ detail: String, granted: Bool, action: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(title): \(granted ? "erlaubt" : "fehlt")")
                    .font(TextStyle.label)
                    .foregroundColor(granted ? Theme.textPrimary : Theme.danger)
                Text(detail)
                    .font(TextStyle.caption)
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("Erlauben", action: action)
                .buttonStyle(DeckButtonStyle())
                .disabled(granted)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Einrichtung")
                    .font(TextStyle.title)
                    .foregroundColor(Theme.textPrimary)
                Spacer()
                Button("Fertig", action: onClose)
                    .buttonStyle(DeckButtonStyle())
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, Space.xl)
            .padding(.vertical, Space.l)

            Divider().overlay(Theme.stroke)

            ScrollView {
                content
                    .padding(Space.xl)
            }
        }
        .frame(width: 440, height: 480)
        .background(Theme.surface)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            VStack(alignment: .leading, spacing: Space.m) {
                Text("ERLAUBNIS IN MACOS")
                    .font(TextStyle.section)
                    .kerning(0.6)
                    .foregroundColor(Theme.textTertiary)
                permissionRow("Eingabeüberwachung", "Damit die App die Finger auf dem Trackpad lesen darf. Danach die App einmal neu starten.",
                              granted: app.inputMonitoring) { app.requestInputMonitoring() }
                permissionRow("Bedienungshilfen", "Nur nötig, wenn die Maus im Spielmodus frei bleiben soll.",
                              granted: app.accessibility) { app.requestAccessibility() }
            }

            Divider().overlay(Theme.stroke)

            Text("In Ableton")
                .font(TextStyle.label)
                .foregroundColor(Theme.textPrimary)

            ForEach(0..<steps.count, id: \.self) { i in
                HStack(alignment: .top, spacing: Space.m) {
                    Text("\(i + 1)")
                        .font(TextStyle.number)
                        .foregroundColor(Theme.textPrimary)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Theme.raisedHigh))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(steps[i].0)
                            .font(TextStyle.label)
                            .foregroundColor(Theme.textPrimary)
                        Text(steps[i].1)
                            .font(TextStyle.caption)
                            .foregroundColor(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            HStack(spacing: Space.s) {
                Button("Testton senden") { app.sendTestNote() }
                    .buttonStyle(DeckButtonStyle())
                Button("Alle Pads durchspielen") { app.playAllPads() }
                    .buttonStyle(DeckButtonStyle())
            }

            Text("In anderen DAWs funktioniert es genauso: „TapDeck“ als MIDI-Eingang der Spur wählen.")
                .font(TextStyle.caption)
                .foregroundColor(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)

            Divider().overlay(Theme.stroke)

            VStack(alignment: .leading, spacing: Space.s) {
                Text("DIAGNOSE")
                    .font(TextStyle.section)
                    .kerning(0.6)
                    .foregroundColor(Theme.textTertiary)
                Text(app.diagnostics(version: updater.currentVersion))
                    .font(TextStyle.caption)
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                Button("Diagnose kopieren") { app.copyDiagnostics(version: updater.currentVersion) }
                    .buttonStyle(DeckButtonStyle())
            }

            Divider().overlay(Theme.stroke)

            HStack(spacing: Space.s) {
                Text(updater.summary)
                    .font(TextStyle.caption)
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Nach Updates suchen") { updater.check(silent: false) }
                    .buttonStyle(DeckButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
