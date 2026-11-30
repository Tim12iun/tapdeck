import SwiftUI

struct InspectorView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var updater: Updater
    @State private var layoutName = ""
    @State private var confirmOverwrite = false
    @State private var confirmDelete = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s) {
                if app.settings.mode == .fx {
                    fxSection(title: "Finger 1", first: 0)
                    fxSection(title: "Finger 2", first: 3, expanded: false)
                    fxOptionsSection
                    outputSection
                    inputSection
                } else {
                    padSection
                    layoutSection
                    velocitySection
                    hapticSection
                    outputSection
                    captureSection
                    inputSection
                }
            }
            .padding(Space.m)

            Text("VERSION \(updater.currentVersion)  ·  BUILD \(updater.currentBuild)")
                .font(TextStyle.caption)
                .kerning(0.6)
                .foregroundColor(Theme.textTertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.l)
                .padding(.bottom, Space.m)
        }
        .background(Theme.surface)
        .disabled(app.armed)
        .opacity(app.armed ? 0.5 : 1)
        .onAppear { layoutName = app.layout.name }
        .onChange(of: app.layout.name) { layoutName = $0 }
        .alert("Layout „\(layoutName)“ überschreiben?", isPresented: $confirmOverwrite) {
            Button("Abbrechen", role: .cancel) {}
            Button("Überschreiben", role: .destructive) { app.saveLayout(named: layoutName) }
        } message: {
            Text("Das gespeicherte Layout mit diesem Namen wird ersetzt.")
        }
        .alert("Layout „\(app.layout.name)“ löschen?", isPresented: $confirmDelete) {
            Button("Abbrechen", role: .cancel) {}
            Button("Löschen", role: .destructive) { app.deleteSavedLayout(named: app.layout.name) }
        } message: {
            Text("Die Felder auf dem Trackpad bleiben, nur das gespeicherte Layout wird entfernt.")
        }
    }

    // MARK: Pad

    @ViewBuilder
    private var padSection: some View {
        InspectorSection(title: "Pad") {
            if let index = app.selectedPad, app.layout.pads.indices.contains(index) {
                let pad = app.layout.pads[index]

                InspectorRow(label: "Note") {
                    Text("\(MIDINote.name(pad.note))  ·  \(pad.note)")
                        .font(TextStyle.number)
                        .foregroundColor(Theme.textPrimary)
                }
                InspectorRow(label: "Name") {
                    TextField("z. B. Kick", text: Binding(
                        get: { pad.label },
                        set: { value in app.updatePad(index) { $0.label = value } }
                    ))
                    .textFieldStyle(.plain)
                    .font(TextStyle.body)
                    .foregroundColor(Theme.textPrimary)
                    .padding(.horizontal, Space.s)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: Radius.s).fill(Theme.raised))
                    .frame(width: 150)
                }
                InspectorRow(label: "Farbe") {
                    HStack(spacing: 6) {
                        ForEach(0..<Theme.padColors.count, id: \.self) { i in
                            Circle()
                                .fill(Theme.padColor(i))
                                .frame(width: 14, height: 14)
                                .overlay(Circle().stroke(Theme.textPrimary, lineWidth: pad.colorIndex == i ? 2 : 0))
                                .onTapGesture { app.updatePad(index) { $0.colorIndex = i } }
                        }
                    }
                }
            } else {
                Text("Klick ein Pad an: Daneben öffnet sich das Raster für die Note.")
                    .font(TextStyle.caption)
                    .foregroundColor(Theme.textSecondary)
            }
        }
    }

    // MARK: Layout

    private var layoutSection: some View {
        InspectorSection(title: "Layout", expandedByDefault: false) {
            InspectorRow(label: "Aktuell") {
                Menu(app.layout.name.isEmpty ? "Nicht gespeichert" : app.layout.name) {
                    Section("Meine Layouts") {
                        ForEach(app.savedLayouts, id: \.name) { saved in
                            Button(saved.name) { app.applyPreset(saved) }
                        }
                    }
                    Section("Vorlagen") {
                        Button("4 × 4 wie Drum Rack") { app.applyPreset(.chromatic(rows: 4, cols: 4, baseNote: 36)) }
                        Button("2 × 4") { app.applyPreset(.chromatic(rows: 2, cols: 4, baseNote: 36)) }
                        Button("3 × 3") { app.applyPreset(.chromatic(rows: 3, cols: 3, baseNote: 36)) }
                        Button("2 × 3 Drum-Kit") { app.applyPreset(.defaultDrums) }
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            HStack(spacing: Space.s) {
                TextField("Name für dieses Layout", text: $layoutName)
                    .textFieldStyle(.plain)
                    .font(TextStyle.body)
                    .foregroundColor(Theme.textPrimary)
                    .padding(.horizontal, Space.s)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: Radius.s).fill(Theme.raised))
                Button("Speichern") {
                    if app.hasSavedLayout(named: layoutName.trimmingCharacters(in: .whitespaces)) {
                        confirmOverwrite = true
                    } else {
                        app.saveLayout(named: layoutName)
                    }
                }
                .buttonStyle(DeckButtonStyle())
                .disabled(layoutName.trimmingCharacters(in: .whitespaces).isEmpty)
                Button(action: { confirmDelete = true }) {
                    Image(systemName: "trash").frame(width: 16)
                }
                .buttonStyle(DeckButtonStyle())
                .disabled(!app.hasSavedLayout(named: app.layout.name))
                .help("Gespeichertes Layout löschen")
            }

            InspectorRow(label: "Raster: Zeilen") {
                HStack(spacing: Space.xs) {
                    StepButton(symbol: "minus") { app.resize(rows: app.layout.rows - 1, cols: app.layout.cols) }
                    Text("\(app.layout.rows)").font(TextStyle.number).foregroundColor(Theme.textPrimary).frame(minWidth: 24)
                    StepButton(symbol: "plus") { app.resize(rows: app.layout.rows + 1, cols: app.layout.cols) }
                }
            }
            InspectorRow(label: "Raster: Spalten") {
                HStack(spacing: Space.xs) {
                    StepButton(symbol: "minus") { app.resize(rows: app.layout.rows, cols: app.layout.cols - 1) }
                    Text("\(app.layout.cols)").font(TextStyle.number).foregroundColor(Theme.textPrimary).frame(minWidth: 24)
                    StepButton(symbol: "plus") { app.resize(rows: app.layout.rows, cols: app.layout.cols + 1) }
                }
            }
            Button("Noten wie im Drum Rack belegen") { app.fillLikeDrumRack() }
                .buttonStyle(DeckButtonStyle())
                .help("Legt alle Pads der Reihe nach auf die Noten ab C1, unten links beginnend, so wie das Drum Rack sie anordnet")
            Text("Frei verschieben und in der Größe ändern: „Layout bearbeiten“ unter dem Trackpad. Die Raster-Knöpfe ordnen alle Felder wieder gleichmäßig an.")
                .font(TextStyle.caption)
                .foregroundColor(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Velocity

    private var velocitySection: some View {
        InspectorSection(title: "Anschlag", expandedByDefault: false) {
            Toggle("Anschlagstärke messen", isOn: app.velocityBinding(\.dynamic))
                .toggleStyle(TwoDotToggleStyle())

            // Both groups stay in place; the one that does not apply is greyed out.
            Group {
                SliderRow(label: "Empfindlichkeit", value: app.velocityBinding(\.sensitivity), range: 0.4...2.5,
                          display: String(format: "%.1f×", app.velocity.sensitivity))
                SliderRow(label: "Kurve", value: app.velocityBinding(\.curve), range: 0.4...2.5,
                          display: app.velocity.curve < 0.95 ? "weich" : (app.velocity.curve > 1.05 ? "hart" : "linear"))
                SliderRow(label: "Leiseste Velocity", value: intBinding(\.minVelocity), range: 1...127,
                          display: "\(app.velocity.minVelocity)")
                SliderRow(label: "Lauteste Velocity", value: intBinding(\.maxVelocity), range: 1...127,
                          display: "\(app.velocity.maxVelocity)")
                SliderRow(label: "Messzeit", value: app.velocityBinding(\.senseMs), range: 0...20,
                          display: String(format: "%.0f ms", app.velocity.senseMs))
            }
            .disabled(!app.velocity.dynamic)
            .opacity(app.velocity.dynamic ? 1 : 0.35)

            SliderRow(label: "Feste Velocity", value: intBinding(\.fixed), range: 1...127,
                      display: "\(app.velocity.fixed)")
                .disabled(app.velocity.dynamic)
                .opacity(app.velocity.dynamic ? 0.35 : 1)

            VStack(alignment: .leading, spacing: Space.xs) {
                HStack {
                    Text("Letzter Anschlag")
                        .font(TextStyle.caption)
                        .foregroundColor(Theme.textSecondary)
                    Spacer()
                    Text("\(app.lastVelocity)")
                        .font(TextStyle.number)
                        .foregroundColor(Theme.textPrimary)
                        .frame(width: 32, alignment: .trailing)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.raised)
                        Capsule().fill(Theme.accent)
                            .frame(width: geo.size.width * CGFloat(app.lastVelocity) / 127)
                    }
                }
                .frame(height: 6)
                Text(String(format: "Sensor: Fläche %.2f  ·  Druck %.0f", app.rawSize, app.rawPressure))
                    .font(TextStyle.caption)
                    .foregroundColor(Theme.textTertiary)
            }
        }
    }

    // MARK: Haptics

    private var hapticSection: some View {
        InspectorSection(title: "Haptik", expandedByDefault: false) {
            InspectorRow(label: "Tick") {
                HStack(spacing: Space.xs) {
                    Picker("Tick", selection: $app.settings.haptics) {
                        ForEach(HapticMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                    Button("Testen") { app.testHaptic() }
                        .buttonStyle(DeckButtonStyle())
                }
            }

            Group {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Auslösen")
                        .font(TextStyle.body)
                        .foregroundColor(Theme.textSecondary)
                    SegmentPicker(options: HapticTrigger.allCases.map { (value: $0, title: $0.short) },
                                  selection: $app.settings.hapticTrigger)
                }
                SliderRow(label: "Druckschwelle", value: $app.settings.hapticThreshold, range: 0.05...1,
                          display: String(format: "%.0f %%", app.settings.hapticThreshold * 100))
                    .disabled(app.settings.hapticTrigger != .pressure)
                    .opacity(app.settings.hapticTrigger == .pressure ? 1 : 0.35)
            }
            .disabled(app.settings.haptics == .off)
            .opacity(app.settings.haptics == .off ? 0.35 : 1)

            Text(app.hapticSummary)
                .font(TextStyle.caption)
                .foregroundColor(Theme.textTertiary)
            Toggle("Systemklick im Spielmodus stumm", isOn: $app.settings.muteSystemClicks)
                .toggleStyle(TwoDotToggleStyle())
                .help("Schaltet die beiden Klickstufen des Trackpads ab, solange gespielt wird. Beim Beenden kommen sie zurück.")
        }
    }

    private func intBinding(_ keyPath: WritableKeyPath<VelocitySettings, Int>) -> Binding<Double> {
        let source = app.velocityBinding(keyPath)
        return Binding<Double>(
            get: { Double(source.wrappedValue) },
            set: { source.wrappedValue = Int($0.rounded()) }
        )
    }

    // MARK: Output

    private var outputSection: some View {
        InspectorSection(title: "Ausgabe", expandedByDefault: false) {
            InspectorRow(label: "MIDI-Kanal") {
                HStack(spacing: Space.xs) {
                    StepButton(symbol: "minus") { app.settings.channel = max(1, app.settings.channel - 1) }
                    Text("\(app.settings.channel)").font(TextStyle.number).foregroundColor(Theme.textPrimary).frame(minWidth: 24)
                    StepButton(symbol: "plus") { app.settings.channel = min(16, app.settings.channel + 1) }
                }
            }
            if app.settings.mode != .fx {
                Toggle("Druck als Aftertouch senden", isOn: $app.settings.aftertouch)
                    .toggleStyle(TwoDotToggleStyle())
            }
        }
    }

    // MARK: Input

    private var inputSection: some View {
        InspectorSection(title: "Trackpad und Spielen", expandedByDefault: false) {
            SegmentPicker(options: InputDevice.allCases.map { (value: $0, title: $0.short) },
                          selection: $app.settings.inputDevice)

            Text(app.deviceSummary)
                .font(TextStyle.caption)
                .foregroundColor(Theme.textSecondary)

            Toggle("Maus bleibt im Spielmodus frei", isOn: Binding(
                get: { app.settings.pointerMode == .detach || app.settings.inputDevice == .external },
                set: { app.settings.pointerMode = $0 ? .detach : .freeze }
            ))
            .toggleStyle(TwoDotToggleStyle())
            .disabled(app.settings.inputDevice == .external)
            .opacity(app.settings.inputDevice == .external ? 0.35 : 1)
            .help("An: Nur das gespielte Trackpad wird gesperrt, braucht die Erlaubnis „Bedienungshilfen“. Aus: Der Zeiger wird festgehalten.")

            // Fixed widths, so the row looks the same with and without a shortcut.
            HStack(spacing: Space.s) {
                Text("Kürzel für Spielen")
                    .font(TextStyle.label)
                    .foregroundColor(Theme.textPrimary)
                Spacer()
                Button(action: { app.toggleHotKeyRecording() }) {
                    Text(app.recordingHotKey ? "Taste drücken" : (app.hotKeyLabel.isEmpty ? "Festlegen" : app.hotKeyLabel))
                        .frame(width: 96)
                }
                .buttonStyle(DeckButtonStyle(foreground: app.recordingHotKey ? Theme.accent : Theme.textPrimary,
                                             border: app.recordingHotKey ? Theme.accent : Theme.stroke))
                .help("Schaltet den Spielmodus ein und aus, auch wenn eine andere App vorn ist. Anklicken und die gewünschte Tastenkombination drücken.")
                Button(action: { app.clearHotKey() }) {
                    Image(systemName: "xmark")
                        .frame(width: 16)
                }
                .buttonStyle(DeckButtonStyle())
                .disabled(app.hotKeyLabel.isEmpty)
                .help("Kürzel entfernen")
            }
        }
        // Looks for trackpads again whenever the choice changes, so no extra button is needed.
        .onChange(of: app.settings.inputDevice) { _ in app.rescanDevices() }
    }

    // MARK: Capture

    private var captureSection: some View {
        InspectorSection(title: "Capture", expandedByDefault: false) {
            SliderRow(label: "Phrase endet nach Pause von", value: $app.settings.pauseSeconds, range: 2...12,
                      display: String(format: "%.0f s", app.settings.pauseSeconds))
        }
    }

    // MARK: Modulation

    private func fxSection(title: String, first: Int, expanded: Bool = true) -> some View {
        InspectorSection(title: title, expandedByDefault: expanded) {
            FXSourceRow(source: first, label: "X")
            FXSourceRow(source: first + 1, label: "Y")
            FXSourceRow(source: first + 2, label: "Druck")
        }
    }

    private var fxOptionsSection: some View {
        InspectorSection(title: "Verhalten", expandedByDefault: false) {
            Toggle("X und Y beim Loslassen halten", isOn: $app.settings.fx.hold)
                .toggleStyle(TwoDotToggleStyle())
            SliderRow(label: "Druck-Empfindlichkeit", value: $app.settings.fx.sensitivity, range: 0.4...2.5,
                      display: String(format: "%.1f×", app.settings.fx.sensitivity))
            Text("Zuweisen in Ableton: MIDI-Map einschalten (⌘M), Parameter anklicken, hier bei der gewünschten Quelle „Senden“ drücken.")
                .font(TextStyle.caption)
                .foregroundColor(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            Text(String(format: "Sensor: Druck %.0f", app.rawPressure))
                .font(TextStyle.caption)
                .foregroundColor(Theme.textTertiary)
        }
    }
}

// MARK: - Building blocks

/// A group of settings that folds away. Whether it is open is remembered per group.
struct InspectorSection<Content: View>: View {
    private let title: String
    private let content: () -> Content
    @AppStorage private var expanded: Bool

    init(title: String, expandedByDefault: Bool = true, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
        _expanded = AppStorage(wrappedValue: expandedByDefault, "inspector.open.\(title)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: { expanded.toggle() }) {
                HStack {
                    Text(title.uppercased())
                        .font(TextStyle.section)
                        .kerning(0.8)
                        .foregroundColor(Theme.textSecondary)
                    Spacer()
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(Theme.textTertiary)
                }
                .padding(.horizontal, Space.m)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                VStack(alignment: .leading, spacing: Space.m) {
                    content()
                }
                .padding(.horizontal, Space.m)
                .padding(.bottom, Space.m)
            }
        }
        .background(RoundedRectangle(cornerRadius: Radius.m).fill(Theme.raised.opacity(0.55)))
    }
}

struct InspectorRow<Content: View>: View {
    var label: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack {
            Text(label)
                .font(TextStyle.body)
                .foregroundColor(Theme.textSecondary)
            Spacer()
            content()
        }
    }
}

struct SliderRow: View {
    var label: String
    var value: Binding<Double>
    var range: ClosedRange<Double>
    var display: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label)
                    .font(TextStyle.body)
                    .foregroundColor(Theme.textSecondary)
                Spacer()
                Text(display)
                    .font(TextStyle.number)
                    .foregroundColor(Theme.textPrimary)
            }
            Slider(value: value, in: range)
                .controlSize(.small)
                .tint(Theme.accent)
        }
    }
}

struct StepButton: View {
    var symbol: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(Theme.textPrimary)
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: Radius.s).fill(Theme.raised))
        }
        .buttonStyle(.plain)
    }
}

/// One modulation source: its controller number, a button that sends it alone for MIDI learn, and its live value.
struct FXSourceRow: View {
    @EnvironmentObject var app: AppState
    var source: Int
    var label: String

    var body: some View {
        let cc = app.fxController(source)
        let value = app.fxValues.indices.contains(source) ? max(0, app.fxValues[source]) : 0

        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.xs) {
                Text(label)
                    .font(TextStyle.body)
                    .foregroundColor(Theme.textSecondary)
                Spacer()
                StepButton(symbol: "minus") { app.stepFXController(source, by: -1) }
                Text(cc < 0 ? "Aus" : "CC \(cc)")
                    .font(TextStyle.number)
                    .foregroundColor(Theme.textPrimary)
                    .frame(minWidth: 52)
                StepButton(symbol: "plus") { app.stepFXController(source, by: 1) }
                Button("Senden") { app.learn(source) }
                    .buttonStyle(DeckButtonStyle())
                    .disabled(cc < 0)
                    .help("Sendet nur diesen Controller, damit die DAW ihn beim Zuweisen eindeutig erkennt")
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.raised)
                    Capsule().fill(Theme.accent)
                        .frame(width: geo.size.width * CGFloat(value) / 127)
                }
            }
            .frame(height: 4)
        }
    }
}
