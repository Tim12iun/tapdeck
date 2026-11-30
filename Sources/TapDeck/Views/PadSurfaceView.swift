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
                        grid
                            .padding(gap)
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
                }
            }
            .aspectRatio(1.55, contentMode: .fit)

            HStack(spacing: Space.m) {
                Text(hint)
                    .font(TextStyle.caption)
                    .foregroundColor(app.armed ? Theme.textSecondary : Theme.textTertiary)
                Spacer()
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
        return "Noten werden erst nach „Spielen“ (⌘↩) gesendet  ·  Pad anklicken zum Vorhören  ·  Pads ziehen zum Tauschen"
    }

    private var grid: some View {
        let layout = app.layout
        return VStack(spacing: gap) {
            ForEach(Array((0..<layout.rows).reversed()), id: \.self) { row in
                HStack(spacing: gap) {
                    ForEach(0..<layout.cols, id: \.self) { col in
                        cell(layout: layout, index: row * layout.cols + col)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func cell(layout: PadLayout, index: Int) -> some View {
        if layout.pads.indices.contains(index) {
            PadCell(
                pad: layout.pads[index],
                isSelected: !app.armed && app.selectedPad == index,
                velocity: app.hits[index]
            )
            .onTapGesture { app.select(index) }
            .draggable(String(index))
            .dropDestination(for: String.self) { items, _ in
                guard let first = items.first, let from = Int(first) else { return false }
                app.swapPads(from, index)
                return true
            }
        } else {
            Color.clear
        }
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

            VStack(alignment: .leading, spacing: 2) {
                if !pad.label.isEmpty {
                    Text(pad.label)
                        .font(TextStyle.label)
                        .foregroundColor(Theme.textPrimary)
                        .lineLimit(1)
                }
                Text(MIDINote.name(pad.note))
                    .font(TextStyle.padNote)
                    .foregroundColor(velocity == nil ? color : Theme.textPrimary)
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
