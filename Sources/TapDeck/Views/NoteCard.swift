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

/// One pad on the surface. While the layout is being edited it can be dragged and resized;
/// positions snap to a fine grid and never cover another pad.
struct PadTile: View {
    @EnvironmentObject var app: AppState
    var pad: Pad
    var area: CGSize
    var gap: CGFloat

    @State private var start: Pad?

    private let minW = 2.0 / Double(PadLayout.stepsX)
    private let minH = 2.0 / Double(PadLayout.stepsY)

    var body: some View {
        let width = max(8, CGFloat(pad.w) * area.width - gap)
        let height = max(8, CGFloat(pad.h) * area.height - gap)
        let centerX = CGFloat(pad.x + pad.w / 2) * area.width
        let centerY = CGFloat(1 - pad.y - pad.h / 2) * area.height

        PadCell(pad: pad,
                isSelected: !app.armed && app.selectedPad == pad.id,
                velocity: app.hits[pad.id])
            .overlay(alignment: .bottomTrailing) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(Theme.accent)
                    .frame(width: 14, height: 14)
                    .padding(4)
                    .contentShape(Rectangle())
                    .gesture(resizeGesture)
                    .opacity(app.editingLayout ? 1 : 0)
                    .allowsHitTesting(app.editingLayout)
                    .help("Ziehen, um die Größe zu ändern")
            }
            .frame(width: width, height: height)
            .onTapGesture { app.select(pad.id) }
            .gesture(moveGesture, including: app.editingLayout ? .all : .subviews)
            .position(x: centerX, y: centerY)
    }

    private func snap(_ value: Double, _ steps: Int) -> Double {
        (value * Double(steps)).rounded() / Double(steps)
    }

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .onChanged { value in
                let from = begin()
                let x = min(1 - from.w, max(0, snap(from.x + Double(value.translation.width / area.width), PadLayout.stepsX)))
                let y = min(1 - from.h, max(0, snap(from.y - Double(value.translation.height / area.height), PadLayout.stepsY)))
                app.placePad(pad.id, x: x, y: y, w: from.w, h: from.h)
            }
            .onEnded { _ in start = nil }
    }

    /// The handle sits at the lower right corner: the left and top edges stay where they are.
    private var resizeGesture: some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { value in
                let from = begin()
                let right = min(1, max(from.x + minW, snap(from.x + from.w + Double(value.translation.width / area.width), PadLayout.stepsX)))
                let top = from.y + from.h
                let bottom = max(0, min(top - minH, snap(from.y - Double(value.translation.height / area.height), PadLayout.stepsY)))
                app.placePad(pad.id, x: from.x, y: bottom, w: right - from.x, h: top - bottom)
            }
            .onEnded { _ in start = nil }
    }

    private func begin() -> Pad {
        if let start = start { return start }
        start = pad
        app.selectedPad = pad.id
        return pad
    }
}
