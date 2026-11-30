import SwiftUI

struct TopBar: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var updater: Updater
    @State private var showSetup = false

    var body: some View {
        HStack(spacing: Space.l) {
            Text("TapDeck")
                .font(TextStyle.title)
                .foregroundColor(Theme.textPrimary)

            Picker("Modus", selection: $app.settings.mode) {
                ForEach(PlayMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 340)
            .disabled(app.armed)

            Spacer()

            StatusPill(text: statusText, color: app.midiAvailable && app.touchAvailable && app.sensorSeen ? Theme.ok : Theme.warning)
                .help("MIDI-Port „\(AppState.portName)“. Der Punkt wird grün, sobald das Trackpad eine Berührung gemeldet hat.")

            if case .available(let version, _) = updater.state {
                Button(action: { updater.install() }) {
                    HStack(spacing: Space.s) {
                        Image(systemName: "arrow.down.circle.fill")
                        Text("Update \(version) installieren")
                    }
                }
                .buttonStyle(DeckButtonStyle(tint: Theme.raised, foreground: Theme.accent))
                .disabled(app.armed)
                .help("Lädt die neue Version, ersetzt die App und startet sie neu")
            } else if updater.state == .installing {
                StatusPill(text: "Update wird installiert", color: Theme.warning)
            }

            Button(action: { showSetup.toggle() }) {
                HStack(spacing: Space.s) {
                    Image(systemName: "questionmark.circle")
                    Text("Einrichtung")
                }
            }
            .buttonStyle(DeckButtonStyle())
            .disabled(app.armed)
            .popover(isPresented: $showSetup, arrowEdge: .bottom) {
                SetupGuide()
                    .environmentObject(app)
                    .environmentObject(updater)
            }

            Button(action: { app.settings.pinned.toggle() }) {
                HStack(spacing: Space.s) {
                    Image(systemName: app.settings.pinned ? "pin.fill" : "pin")
                    Text(app.settings.pinned ? "Fixiert" : "Fixieren")
                }
            }
            .buttonStyle(DeckButtonStyle(tint: Theme.raised,
                                         foreground: app.settings.pinned ? Theme.accent : Theme.textPrimary))
            .help("Hält das Fenster über allen anderen Apps, auch über der DAW")

            Button(action: { app.toggleArmed() }) {
                HStack(spacing: Space.s) {
                    Image(systemName: app.armed ? "stop.fill" : "play.fill")
                    Text(app.armed ? (app.pointerFree ? "Beenden" : "Beenden (Esc)") : "Spielen")
                }
            }
            .buttonStyle(DeckButtonStyle(tint: app.armed ? Theme.raised : Theme.accent,
                                         foreground: app.armed ? Theme.textPrimary : .black))
            .keyboardShortcut(.return, modifiers: .command)
            .help("Trackpad scharf schalten (⌘↩). Der Mauszeiger wird solange festgehalten.")
        }
        .padding(.leading, 84) // room for the window buttons
        .padding(.trailing, Space.l)
        .frame(height: 52)
        .background(Theme.surface)
    }

    private var statusText: String {
        if !app.midiAvailable { return "MIDI-Port nicht verfügbar" }
        if !app.touchAvailable { return "Kein Trackpad gefunden" }
        return app.sensorSeen ? "Bereit" : "Trackpad antippen zum Testen"
    }
}

struct StatusPill: View {
    var text: String
    var color: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text)
                .font(TextStyle.caption)
                .foregroundColor(Theme.textSecondary)
                .lineLimit(1)
        }
    }
}

/// Three steps to get sound out of the DAW, with buttons to check the connection.
struct SetupGuide: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var updater: Updater

    private var updateText: String {
        switch updater.state {
        case .idle: return "Version \(updater.currentVersion)"
        case .checking: return "Suche nach Updates"
        case .upToDate: return "Version \(updater.currentVersion) ist aktuell"
        case .available(let version, _): return "Version \(version) ist verfügbar"
        case .installing: return "Update wird installiert"
        case .failed(let reason): return reason
        }
    }

    private let steps: [(String, String)] = [
        ("MIDI-Eingang einschalten", "Ableton: Einstellungen, Link/Tempo/MIDI. Beim Eingang „TapDeck“ den Haken bei „Track“ setzen. Das ist nur einmal nötig."),
        ("Spur vorbereiten", "MIDI-Spur mit Drum Rack anlegen, „MIDI From“ auf „TapDeck“ stellen und die Spur scharf schalten."),
        ("Verbindung prüfen", "„Alle Pads durchspielen“ lässt im Drum Rack der Reihe nach die Pads aufleuchten, die deine Noten empfangen."),
        ("Für Modulation", "Beim Eingang „TapDeck“ zusätzlich „Remote“ anhaken. Dann MIDI-Map einschalten (⌘M), einen Regler anklicken und in TapDeck bei der Quelle „Senden“ drücken."),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text("Einrichtung in Ableton")
                .font(TextStyle.title)
                .foregroundColor(Theme.textPrimary)

            ForEach(0..<steps.count, id: \.self) { i in
                HStack(alignment: .top, spacing: Space.m) {
                    Text("\(i + 1)")
                        .font(TextStyle.number)
                        .foregroundColor(.black)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Theme.accent))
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
                    .buttonStyle(DeckButtonStyle(tint: Theme.accent, foreground: .black))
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
                Text(updateText)
                    .font(TextStyle.caption)
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Nach Updates suchen") { updater.check(silent: false) }
                    .buttonStyle(DeckButtonStyle())
            }
        }
        .padding(Space.xl)
        .frame(width: 360)
        .background(Theme.surface)
    }
}
