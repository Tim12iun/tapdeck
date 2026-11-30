import SwiftUI

/// The trackpad, drawn in its real proportions: pads, and the fingers currently on it.
struct PadSurfaceView: View {
    @EnvironmentObject var app: AppState

    private let gap: CGFloat = 8

    var body: some View {
        VStack(spacing: Space.m) {
            GeometryReader { geo in
                ZStack {
                    RoundedRectangle(cornerRadius: Radius.l)
                        .fill(Theme.surface)
                    RoundedRectangle(cornerRadius: Radius.l)
                        .stroke(app.armed ? Theme.accent : Theme.stroke, lineWidth: app.armed ? 2 : 1)

                    if app.settings.mode == .fx {
                        FXField(size: geo.size)
                    } else {
                        pads(in: geo.size)
                            .allowsHitTesting(!app.armed)
                            .opacity(app.settings.visualizer && app.armed ? 0.45 : 1)
                    }

                    if app.settings.visualizer {
                        FluidView()
                            .clipShape(RoundedRectangle(cornerRadius: Radius.l))
                    } else {
                        ForEach(app.dots) { dot in
                            FingerDot(strength: dot.strength)
                                .position(x: CGFloat(dot.x) * geo.size.width,
                                          y: CGFloat(1 - dot.y) * geo.size.height)
                        }
                        .allowsHitTesting(false)
                    }

                    if app.settings.mode != .fx, app.pickerOpen, !app.armed, !app.editingLayout,
                       let index = app.selectedPad, app.layout.pads.indices.contains(index) {
                        let pad = app.layout.pads[index]
                        NoteCard(index: index, pad: pad)
                            .position(cardPosition(for: pad, in: geo.size))
                    }
                }
            }
            .aspectRatio(1.55, contentMode: .fit)

            // Always the same buttons in the same place; what is not usable right now is greyed out.
            HStack(spacing: Space.s) {
                Button(action: { app.toggleLayoutEditing() }) {
                    HStack(spacing: Space.s) {
                        Image(systemName: "rectangle.3.group")
                        Text("Layout bearbeiten")
                    }
                }
                .buttonStyle(DeckButtonStyle(foreground: app.editingLayout ? Theme.accent : Theme.textPrimary,
                                             border: app.editingLayout ? Theme.accent : Theme.stroke))
                .disabled(app.armed || app.settings.mode == .fx)
                .help("Felder verschieben, in der Größe ändern, hinzufügen und löschen")

                Button(action: { app.addPad() }) {
                    Image(systemName: "plus").frame(width: 16)
                }
                .buttonStyle(DeckButtonStyle())
                .disabled(!app.editingLayout)
                .help("Feld hinzufügen")

                Button("Verbinden") { app.mergeSelectedPads() }
                    .buttonStyle(DeckButtonStyle())
                    .disabled(!app.editingLayout || app.editSelection.count < 2)
                    .help("Macht aus den ausgewählten Feldern ein großes. Erst die Felder nacheinander anklicken.")

                Button("Teilen") { app.splitSelectedPad() }
                    .buttonStyle(DeckButtonStyle())
                    .disabled(!app.editingLayout || app.editSelection.count != 1)
                    .help("Teilt das ausgewählte Feld in zwei Hälften")

                Button(action: { app.deleteSelectedPads() }) {
                    Image(systemName: "trash").frame(width: 16)
                }
                .buttonStyle(DeckButtonStyle())
                .disabled(!app.editingLayout || app.editSelection.isEmpty || app.editSelection.count >= app.layout.pads.count)
                .help("Ausgewählte Felder löschen (⌘Z holt sie zurück)")

                Text(hint)
                    .font(TextStyle.caption)
                    .foregroundColor(app.armed ? Theme.textSecondary : Theme.textTertiary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Button(action: { app.settings.visualizer.toggle() }) {
                    HStack(spacing: Space.s) {
                        Image(systemName: app.settings.visualizer ? "drop.fill" : "drop")
                        Text("Visualisierung")
                    }
                }
                .buttonStyle(DeckButtonStyle(foreground: app.settings.visualizer ? Theme.accent : Theme.textPrimary,
                                             border: app.settings.visualizer ? Theme.accent : Theme.stroke))
                .help("Zeigt Finger und Druck als fließende Animation (V im Spielmodus)")
            }
        }
    }

    private var hint: String {
        if app.armed && app.pointerFree {
            return "Trackpad ist zum Spielen gesperrt  ·  der Mauszeiger bleibt frei  ·  Beenden über den Knopf oben rechts oder Esc"
        }
        if app.armed {
            return "Esc beendet  ·  Leertaste sichert einen Take  ·  R Aufnahme  ·  V Visualisierung"
        }
        if app.settings.mode == .fx {
            return "Noten und Controller werden erst nach „Spielen“ (⌘↩) gesendet  ·  bis zu zwei Finger steuern X, Y und Druck"
        }
        if app.editingLayout {
            return "Feld ziehen: verschieben  ·  Ecke ziehen: Größe, Nachbarn weichen aus  ·  mehrere anklicken: verbinden"
        }
        return "Pad anklicken: Note wählen und vorhören  ·  gespielt wird erst nach „Spielen“ (⌘↩)"
    }

    private func pads(in size: CGSize) -> some View {
        // The pads fill the surface up to half a gap from its edge, so neighbours end up one gap apart.
        let area = CGSize(width: max(1, size.width - gap), height: max(1, size.height - gap))
        return ZStack {
            ForEach(app.layout.pads) { pad in
                PadTile(pad: pad, area: area, gap: gap)
            }
        }
        .frame(width: area.width, height: area.height)
    }

    /// Next to the pad, on whichever side has room, and always fully inside the surface.
    private func cardPosition(for pad: Pad, in size: CGSize) -> CGPoint {
        let card = NoteCard.size
        let left = CGFloat(pad.x) * size.width
        let right = CGFloat(pad.x + pad.w) * size.width
        let midY = CGFloat(1 - pad.y - pad.h / 2) * size.height
        var x = right + Space.s + card.width / 2
        if x + card.width / 2 > size.width { x = left - Space.s - card.width / 2 }
        x = min(max(card.width / 2, x), max(card.width / 2, size.width - card.width / 2))
        let y = min(max(card.height / 2, midY), max(card.height / 2, size.height - card.height / 2))
        return CGPoint(x: x, y: y)
    }
}

struct PadCell: View {
    var pad: Pad
    var isSelected: Bool
    var velocity: Int?

    var body: some View {
        let color = Theme.padColor(pad.colorIndex)
        let level = velocity.map { 0.35 + 0.65 * Double($0) / 127 } ?? 0

        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: Radius.m)
                .fill(Theme.raised)
            RoundedRectangle(cornerRadius: Radius.m)
                .fill(color.opacity(velocity == nil ? 0.14 : level))
            RoundedRectangle(cornerRadius: Radius.m)
                .stroke(isSelected ? Theme.textPrimary : color.opacity(0.45), lineWidth: isSelected ? 2 : 1)

            // The name is what you read while playing; the note stays small underneath.
            VStack(alignment: .leading, spacing: 2) {
                if pad.label.isEmpty {
                    Text(MIDINote.name(pad.note))
                        .font(TextStyle.padNote)
                        .foregroundColor(velocity == nil ? color : Theme.textPrimary)
                } else {
                    Text(pad.label)
                        .font(TextStyle.padNote)
                        .foregroundColor(Theme.textPrimary)
                        .lineLimit(1)
                    Text(MIDINote.name(pad.note))
                        .font(TextStyle.caption)
                        .foregroundColor(velocity == nil ? color : Theme.textPrimary)
                }
            }
            .padding(Space.s)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .animation(.easeOut(duration: 0.12), value: velocity)
    }
}

struct FingerDot: View {
    var strength: Double

    var body: some View {
        let size = 26 + 30 * CGFloat(strength)
        Circle()
            .fill(Color.white.opacity(0.22))
            .overlay(Circle().stroke(Color.white.opacity(0.8), lineWidth: 1.5))
            .frame(width: size, height: size)
    }
}

/// Modulation mode: an open field with a crosshair per finger.
struct FXField: View {
    @EnvironmentObject var app: AppState
    var size: CGSize

    var body: some View {
        ZStack {
            Canvas { context, canvasSize in
                var lines = Path()
                for i in 1..<4 {
                    let x = canvasSize.width * CGFloat(i) / 4
                    let y = canvasSize.height * CGFloat(i) / 4
                    lines.move(to: CGPoint(x: x, y: 0))
                    lines.addLine(to: CGPoint(x: x, y: canvasSize.height))
                    lines.move(to: CGPoint(x: 0, y: y))
                    lines.addLine(to: CGPoint(x: canvasSize.width, y: y))
                }
                context.stroke(lines, with: .color(Theme.stroke), lineWidth: 1)

                for dot in app.dots {
                    let x = CGFloat(dot.x) * canvasSize.width
                    let y = CGFloat(1 - dot.y) * canvasSize.height
                    var cross = Path()
                    cross.move(to: CGPoint(x: x, y: 0))
                    cross.addLine(to: CGPoint(x: x, y: canvasSize.height))
                    cross.move(to: CGPoint(x: 0, y: y))
                    cross.addLine(to: CGPoint(x: canvasSize.width, y: y))
                    context.stroke(cross, with: .color(Theme.accent.opacity(0.55)), lineWidth: 1)
                }
            }

            VStack {
                Spacer()
                HStack {
                    Text(axisLabel("X", source: 0))
                    Spacer()
                    Text(axisLabel("Y", source: 1))
                    Spacer()
                    Text(axisLabel("Druck", source: 2))
                }
                .font(TextStyle.caption)
                .foregroundColor(Theme.textTertiary)
                .padding(Space.m)
            }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }

    private func axisLabel(_ name: String, source: Int) -> String {
        let cc = app.fxController(source)
        return cc < 0 ? "\(name): aus" : "\(name): CC \(cc)"
    }
}
