import SwiftUI

/// The note grid that opens next to a clicked pad. It mirrors one page of Ableton's Drum Rack:
/// click the cell your sound sits on and the pad plays that note.
struct NoteCard: View {
    @EnvironmentObject var app: AppState
    var index: Int
    var pad: Pad
    @State private var bank: Int? = nil

    static let size = CGSize(width: 236, height: 268)

    /// Drum Rack pages are 16 notes wide and one of them starts at C1 (36).
    static func bankStart(for note: Int) -> Int {
        let n = max(4, note)
        return 4 + ((n - 4) / 16) * 16
    }

    var body: some View {
        let base = bank ?? NoteCard.bankStart(for: pad.note)
        let used = Set(app.layout.pads.filter { $0.id != pad.id }.map { $0.note })

        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                Text("Pad \(index + 1)  ·  \(MIDINote.name(pad.note))")
                    .font(TextStyle.label)
                    .foregroundColor(Theme.textPrimary)
                Spacer()
                Button(action: { app.pickerOpen = false }) {
                    Image(systemName: "xmark").frame(width: 12)
                }
                .buttonStyle(DeckButtonStyle())
                .help("Schließen (Esc)")
            }

            TextField("Name, z. B. Kick", text: Binding(
                get: { pad.label },
                set: { value in app.updatePad(index) { $0.label = value } }
            ))
            .textFieldStyle(.plain)
            .font(TextStyle.body)
            .foregroundColor(Theme.textPrimary)
            .padding(.horizontal, Space.s)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: Radius.s).fill(Theme.raised))

            Text("Wo liegt der Sound im Drum Rack?")
                .font(TextStyle.caption)
                .foregroundColor(Theme.textSecondary)

            VStack(spacing: 4) {
                ForEach([3, 2, 1, 0], id: \.self) { row in
                    HStack(spacing: 4) {
                        ForEach(0..<4, id: \.self) { col in
                            cell(note: base + row * 4 + col, used: used)
                        }
                    }
                }
            }

            HStack(spacing: Space.xs) {
                Text("\(MIDINote.name(base)) bis \(MIDINote.name(min(127, base + 15)))")
                    .font(TextStyle.caption)
                    .foregroundColor(Theme.textSecondary)
                Spacer()
                StepButton(symbol: "chevron.down") { bank = max(4, base - 16) }
                    .help("Tiefere Seite des Drum Racks")
                StepButton(symbol: "chevron.up") { bank = min(116, base + 16) }
                    .help("Höhere Seite des Drum Racks")
            }
        }
        .padding(Space.m)
        .frame(width: NoteCard.size.width, height: NoteCard.size.height, alignment: .top)
        .background(RoundedRectangle(cornerRadius: Radius.m).fill(Theme.raisedHigh))
        .overlay(RoundedRectangle(cornerRadius: Radius.m).stroke(Theme.stroke, lineWidth: 1))
        .onChange(of: index) { _ in bank = nil }
    }

    @ViewBuilder
    private func cell(note: Int, used: Set<Int>) -> some View {
        if note <= 127 {
            let isCurrent = note == pad.note
            let isUsed = used.contains(note)
            Button(action: { app.assign(note: note, to: index) }) {
                Text(MIDINote.name(note))
                    .font(TextStyle.caption)
                    .foregroundColor(isCurrent ? Theme.accent : (isUsed ? Theme.textTertiary : Theme.textPrimary))
                    .frame(maxWidth: .infinity)
                    .frame(height: 30)
                    .background(RoundedRectangle(cornerRadius: Radius.s).fill(Theme.raised))
                    .overlay(RoundedRectangle(cornerRadius: Radius.s).stroke(isCurrent ? Theme.accent : Color.clear, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help(isUsed ? "Liegt schon auf einem anderen Pad" : "Dieses Pad auf \(MIDINote.name(note)) legen")
        } else {
            Color.clear.frame(maxWidth: .infinity).frame(height: 30)
        }
    }
}

/// One pad on the surface. While the layout is being edited it can be dragged, and resized at every
/// corner; positions snap to a fine grid, and neighbours give way to a pad that grows.
struct PadTile: View {
    @EnvironmentObject var app: AppState
    var pad: Pad
    var area: CGSize
    var gap: CGFloat

    /// The layout as it was when the current drag began.
    @State private var start: PadLayout?

    private enum Corner: CaseIterable {
        case topLeft, topRight, bottomLeft, bottomRight

        var alignment: Alignment {
            switch self {
            case .topLeft: return .topLeading
            case .topRight: return .topTrailing
            case .bottomLeft: return .bottomLeading
            case .bottomRight: return .bottomTrailing
            }
        }
        var isRight: Bool { self == .topRight || self == .bottomRight }
        var isTop: Bool { self == .topLeft || self == .topRight }
    }

    var body: some View {
        let width = max(8, CGFloat(pad.w) * area.width - gap)
        let height = max(8, CGFloat(pad.h) * area.height - gap)
        let centerX = CGFloat(pad.x + pad.w / 2) * area.width
        let centerY = CGFloat(1 - pad.y - pad.h / 2) * area.height
        let selected = app.editingLayout ? app.editSelection.contains(pad.id) : app.selectedPad == pad.id

        PadCell(pad: pad, isSelected: !app.armed && selected, velocity: app.hits[pad.id])
            .overlay(alignment: .topLeading) { handle(.topLeft) }
            .overlay(alignment: .topTrailing) { handle(.topRight) }
            .overlay(alignment: .bottomLeading) { handle(.bottomLeft) }
            .overlay(alignment: .bottomTrailing) { handle(.bottomRight) }
            .frame(width: width, height: height)
            .onTapGesture { app.select(pad.id) }
            .gesture(moveGesture, including: app.editingLayout ? .all : .subviews)
            .position(x: centerX, y: centerY)
    }

    private func handle(_ corner: Corner) -> some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(Theme.accent)
            .frame(width: 12, height: 12)
            .padding(4)
            .contentShape(Rectangle())
            .gesture(resizeGesture(corner))
            .opacity(app.editingLayout ? 1 : 0)
            .allowsHitTesting(app.editingLayout)
            .help("Ziehen, um die Größe zu ändern")
    }

    private func snap(_ value: Double, _ steps: Int) -> Double {
        (value * Double(steps)).rounded() / Double(steps)
    }

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .onChanged { value in
                guard let (from, _) = begin() else { return }
                let x = min(1 - from.w, max(0, snap(from.x + Double(value.translation.width / area.width), PadLayout.stepsX)))
                let y = min(1 - from.h, max(0, snap(from.y - Double(value.translation.height / area.height), PadLayout.stepsY)))
                app.movePad(pad.id, x: x, y: y)
            }
            .onEnded { _ in start = nil }
    }

    /// The dragged corner follows the pointer, the opposite corner stays where it is.
    private func resizeGesture(_ corner: Corner) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { value in
                guard let (from, layout) = begin() else { return }
                let dx = Double(value.translation.width / area.width)
                let dy = -Double(value.translation.height / area.height)
                var left = from.x
                var right = from.x + from.w
                var bottom = from.y
                var top = from.y + from.h
                if corner.isRight {
                    right = min(1, max(left + PadLayout.minW, snap(right + dx, PadLayout.stepsX)))
                } else {
                    left = max(0, min(right - PadLayout.minW, snap(left + dx, PadLayout.stepsX)))
                }
                if corner.isTop {
                    top = min(1, max(bottom + PadLayout.minH, snap(top + dy, PadLayout.stepsY)))
                } else {
                    bottom = max(0, min(top - PadLayout.minH, snap(bottom + dy, PadLayout.stepsY)))
                }
                app.resizePad(pad.id, in: layout, x: left, y: bottom, w: right - left, h: top - bottom)
            }
            .onEnded { _ in start = nil }
    }

    /// The pad and the whole layout as they were when the drag began.
    private func begin() -> (Pad, PadLayout)? {
        let layout: PadLayout
        if let existing = start {
            layout = existing
        } else {
            layout = app.layout
            start = layout
            app.beginEditing(pad.id)
        }
        guard layout.pads.indices.contains(pad.id) else { return nil }
        return (layout.pads[pad.id], layout)
    }
}
