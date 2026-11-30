import SwiftUI

/// Bottom bar: capture, record, and the takes that can be dragged into the DAW.
struct CaptureBar: View {
    @EnvironmentObject var app: AppState
    @State private var takeToDelete: Take?

    var body: some View {
        HStack(spacing: Space.l) {
            VStack(alignment: .leading, spacing: Space.s) {
                HStack(spacing: Space.s) {
                    Button(action: { app.captureNow() }) {
                        HStack(spacing: Space.s) {
                            Image(systemName: "viewfinder")
                            Text("Capture")
                        }
                    }
                    .buttonStyle(DeckButtonStyle(foreground: app.bufferCount > 0 ? Theme.accent : Theme.textPrimary,
                                                 border: app.bufferCount > 0 ? Theme.accent : Theme.stroke))
                    .help("Sichert, was du seit der letzten Pause gespielt hast (Leertaste im Spielmodus)")

                    Button(action: { app.toggleRecording() }) {
                        HStack(spacing: Space.s) {
                            Image(systemName: app.isRecording ? "stop.fill" : "record.circle")
                            Text(app.isRecording ? "Stopp" : "Aufnahme")
                        }
                        .frame(width: 88)
                    }
                    .buttonStyle(DeckButtonStyle(foreground: app.isRecording ? Theme.record : Theme.textPrimary,
                                                 border: app.isRecording ? Theme.record : Theme.stroke))
                    .help("Nimmt ohne Zeitlimit auf, bis du stoppst (R im Spielmodus)")
                }

                Text(app.toast ?? status)
                    .font(TextStyle.caption)
                    .foregroundColor(app.toast == nil ? Theme.textSecondary : Theme.textPrimary)
                    .lineLimit(1)
            }
            .frame(width: 250, alignment: .leading)

            if app.takes.isEmpty {
                Text("Hier erscheinen deine Takes. Zieh sie von hier direkt in eine MIDI-Spur.")
                    .font(TextStyle.caption)
                    .foregroundColor(Theme.textTertiary)
                Spacer()
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Space.s) {
                        ForEach(app.takes) { take in
                            TakeChip(take: take, onDelete: { takeToDelete = take })
                        }
                    }
                }
            }

            VStack(alignment: .trailing, spacing: Space.xs) {
                Text("Tempo der Takes")
                    .font(TextStyle.caption)
                    .foregroundColor(Theme.textSecondary)
                HStack(spacing: Space.xs) {
                    TextField("", value: $app.settings.bpm, format: .number.precision(.fractionLength(0...1)))
                        .textFieldStyle(.plain)
                        .font(TextStyle.number)
                        .foregroundColor(Theme.textPrimary)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 48)
                        .padding(.horizontal, Space.s)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: Radius.s).fill(Theme.raised))
                        .disabled(app.armed)
                    Text("BPM")
                        .font(TextStyle.label)
                        .foregroundColor(Theme.textSecondary)
                }
                .help("Auf das Tempo deines DAW-Projekts stellen, damit gesicherte Takes im Raster landen")
            }
        }
        .padding(.horizontal, Space.l)
        .frame(height: 104)
        .background(Theme.surface)
        .alert("Take löschen?", isPresented: Binding(
            get: { takeToDelete != nil },
            set: { if !$0 { takeToDelete = nil } }
        )) {
            Button("Abbrechen", role: .cancel) { takeToDelete = nil }
            Button("Löschen", role: .destructive) {
                if let take = takeToDelete { app.removeTake(take) }
                takeToDelete = nil
            }
        } message: {
            Text("Die MIDI-Datei in „Musik/TapDeck“ wird mitgelöscht.")
        }
    }

    private var status: String {
        if app.isRecording {
            return String(format: "Aufnahme läuft  ·  %d Noten  ·  %.0f s", app.bufferCount, app.bufferSeconds)
        }
        if app.bufferCount == 0 {
            return "Puffer leer. Alles, was du spielst, wird gemerkt."
        }
        return String(format: "Im Puffer: %d Noten  ·  %.0f s", app.bufferCount, app.bufferSeconds)
    }
}

struct TakeChip: View {
    @EnvironmentObject var app: AppState
    var take: Take
    var onDelete: () -> Void

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            MiniRoll(notes: take.notes, duration: take.duration)
                .frame(width: 132, height: 34)
                .background(RoundedRectangle(cornerRadius: Radius.s).fill(Theme.background))
                .overlay(alignment: .topTrailing) {
                    HStack(spacing: 2) {
                        ChipIconButton(symbol: "folder", help: "Im Finder zeigen") { app.reveal(take) }
                        ChipIconButton(symbol: "trash", help: "Take löschen") { onDelete() }
                    }
                    .padding(2)
                }

            HStack(spacing: Space.xs) {
                Text(TakeChip.timeFormatter.string(from: take.date))
                    .font(TextStyle.label)
                    .foregroundColor(Theme.textPrimary)
                if take.isAuto {
                    Text("Auto")
                        .font(TextStyle.caption)
                        .foregroundColor(Theme.textTertiary)
                }
                Spacer(minLength: 0)
                Text("\(take.notes.count) Noten")
                    .font(TextStyle.caption)
                    .foregroundColor(Theme.textSecondary)
            }
            .frame(width: 132)
        }
        .padding(Space.s)
        .background(RoundedRectangle(cornerRadius: Radius.m).fill(Theme.raised))
        .overlay(RoundedRectangle(cornerRadius: Radius.m).stroke(take.isAuto ? Color.clear : Theme.textSecondary, lineWidth: 1))
        .opacity(take.fileURL == nil ? 0.5 : 1)
        .onDrag {
            if let url = take.fileURL {
                return NSItemProvider(object: url as NSURL)
            }
            return NSItemProvider()
        }
        .contextMenu {
            Button("Im Finder zeigen") { app.reveal(take) }
            Button("Löschen") { onDelete() }
        }
        .help("In eine MIDI-Spur ziehen. Gespeichert unter Musik/TapDeck.")
    }
}

/// Tiny piano-roll preview of a take.
struct MiniRoll: View {
    var notes: [NoteSpan]
    var duration: Double

    var body: some View {
        Canvas { context, size in
            guard !notes.isEmpty else { return }
            let total = max(duration, 0.001)
            let lowest = notes.map { $0.note }.min() ?? 0
            let highest = notes.map { $0.note }.max() ?? 0
            let lanes = max(1, highest - lowest + 1)
            let laneHeight = min(6, (size.height - 6) / CGFloat(lanes))
            let usedHeight = laneHeight * CGFloat(lanes)
            let top = (size.height - usedHeight) / 2

            for n in notes {
                let x = 3 + CGFloat(n.start / total) * (size.width - 6)
                let w = max(2, CGFloat(n.duration / total) * (size.width - 6))
                let y = top + CGFloat(highest - n.note) * laneHeight
                let rect = CGRect(x: x, y: y, width: min(w, size.width - 3 - x), height: max(1.5, laneHeight - 1))
                let alpha = 0.4 + 0.6 * Double(n.velocity) / 127
                context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(Theme.accent.opacity(alpha)))
            }
        }
    }
}

/// Small icon button on a take, always with a tooltip.
struct ChipIconButton: View {
    var symbol: String
    var help: String
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .regular))
                .foregroundColor(hovering ? Theme.textPrimary : Theme.textSecondary)
                .frame(width: 18, height: 18)
                .background(RoundedRectangle(cornerRadius: 4).fill(Theme.raisedHigh))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}
