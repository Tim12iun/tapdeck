import CMultitouch
import IOKit.hid
import AppKit
import Combine
import QuartzCore
import SwiftUI

final class AppState: ObservableObject {
    static let portName = "TapDeck"

    @Published var settings: AppSettings {
        didSet {
            guard settings != oldValue else { return }
            recordUndo(from: oldValue)
            persist()
            pushConfig()
            if settings.pinned != oldValue.pinned { applyPin() }
        }
    }
    @Published var selectedPad: Int? = 0
    /// The note grid is open next to the selected pad.
    @Published var pickerOpen = false
    /// Pads can be moved, resized, added and removed on the surface.
    @Published var editingLayout = false
    /// The pads picked while editing the layout; several can be joined or deleted together.
    @Published var editSelection: Set<Int> = []
    /// Layouts the user saved under a name, shared by both pad modes.
    @Published var savedLayouts: [PadLayout] = []
    @Published var armed = false
    @Published var dots: [TouchDot] = []
    @Published var hits: [Int: Int] = [:]
    @Published var rawSize: Double = 0
    @Published var rawPressure: Double = 0
    @Published var lastVelocity: Int = 0
    @Published var fxValues: [Int] = []
    @Published var takes: [Take] = []
    @Published var isRecording = false
    @Published var bufferCount = 0
    @Published var bufferSeconds: Double = 0
    @Published var touchAvailable = false
    /// true once the trackpad has actually delivered a touch.
    @Published var sensorSeen = false
    @Published var deviceSummary = ""
    /// macOS permission "Input Monitoring"; without it newer systems deliver no touches.
    @Published var inputMonitoring = false
    @Published var accessibility = false
    /// Play mode without a frozen pointer: the external trackpad was detached from the pointer instead.
    @Published var pointerFree = false
    @Published var midiAvailable = false
    @Published var toast: String?

    private let midi: MIDIOutput
    private let capture: CaptureBuffer
    private let engine: TouchEngine
    private var keyMonitor: Any?
    private let seizer = PointerSeizer()
    private let pointerTap = PointerTap()
    private let hotKey = GlobalHotKey()
    /// The system-wide shortcut that switches play mode, shown as text. Empty when none is set.
    @Published var hotKeyLabel = ""
    /// true while the next key press is taken as the new shortcut.
    @Published var recordingHotKey = false
    /// Result of the last attempt to lock only the trackpad, for the diagnostics.
    private var pointerLockNote = "noch nicht versucht"
    private var clicksMuted = false

    /// Earlier and later states of the two pad layouts, for ⌘Z and ⇧⌘Z.
    private struct LayoutState: Equatable {
        var pads: PadLayout
        var drums: PadLayout
    }
    private var undoStack: [LayoutState] = []
    private var redoStack: [LayoutState] = []
    private var restoringLayout = false
    private var lastUndoRecord: Double = 0
    @Published var canUndo = false
    @Published var canRedo = false
    private var statsTimer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var toastToken = 0

    private static let settingsKey = "settings.v1"
    private static let layoutsKey = "layouts.v1"
    private static let maxTakes = 10

    init() {
        var loaded = AppSettings()
        if let data = UserDefaults.standard.data(forKey: AppState.settingsKey),
           let decoded = AppState.decodeSettings(data) {
            loaded = decoded
        }
        settings = loaded
        if let data = UserDefaults.standard.data(forKey: AppState.layoutsKey),
           let decoded = try? JSONDecoder().decode([PadLayout].self, from: data) {
            savedLayouts = decoded
        }

        let midiOutput = MIDIOutput(name: AppState.portName)
        let captureBuffer = CaptureBuffer()
        captureBuffer.pauseSeconds = loaded.pauseSeconds
        midi = midiOutput
        capture = captureBuffer
        engine = TouchEngine(midi: midiOutput, capture: captureBuffer, config: AppState.makeConfig(loaded))

        midiAvailable = midi.isReady
        engine.onSnapshot = { [weak self] snapshot in
            guard let self = self else { return }
            self.dots = snapshot.dots
            self.hits = snapshot.hits
            self.lastVelocity = snapshot.lastVelocity
            if snapshot.fx != self.fxValues { self.fxValues = snapshot.fx }
            if !snapshot.dots.isEmpty {
                if !self.sensorSeen { self.sensorSeen = true }
                self.rawSize = snapshot.rawSize
                self.rawPressure = snapshot.rawPressure
            }
        }
        engine.onPhraseFinished = { [weak self] notes in
            self?.addTake(notes, isAuto: true)
        }
        touchAvailable = engine.start()
        updateDeviceSummary()
        refreshPermissions()
        // Shows the system's own question once; afterwards the setup window explains what is missing.
        if !inputMonitoring { _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) }

        hotKey.onPress = { [weak self] in self?.toggleArmed() }
        let defaults = UserDefaults.standard
        if let label = defaults.string(forKey: "hotkey.label"), !label.isEmpty {
            let flags = NSEvent.ModifierFlags(rawValue: UInt(defaults.integer(forKey: "hotkey.modifiers")))
            if hotKey.register(keyCode: defaults.integer(forKey: "hotkey.code"), modifiers: flags) { hotKeyLabel = label }
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self else { return event }
            if self.recordingHotKey {
                self.finishHotKeyRecording(with: event)
                return nil
            }
            if event.keyCode == 53, !self.armed, self.pickerOpen {
                self.pickerOpen = false
                return nil
            }
            guard self.armed else { return event }
            switch event.keyCode {
            case 53: // Esc
                self.disarm()
                return nil
            case 49: // Space
                self.captureNow()
                return nil
            case 15: // R
                self.toggleRecording()
                return nil
            case 9: // V
                self.settings.visualizer.toggle()
                return nil
            default:
                return event
            }
        }

        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            let stats = self.capture.stats(now: CACurrentMediaTime())
            if stats.count != self.bufferCount { self.bufferCount = stats.count }
            if abs(stats.seconds - self.bufferSeconds) > 0.05 { self.bufferSeconds = stats.seconds }
        }
        RunLoop.main.add(timer, forMode: .common)
        statsTimer = timer

        // Never leave the pointer frozen when the app loses focus or quits.
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            // With a free pointer the whole point is to keep working in the DAW while playing.
            if self?.pointerFree == false { self?.disarm() }
        })
        observers.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] _ in
            self?.applyPin()
            self?.refreshPermissions()
        })
        observers.append(center.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            self?.disarm()
        })
    }

    // MARK: - Mode dependent settings

    var layout: PadLayout {
        get { settings.mode == .drums ? settings.drumLayout : settings.padLayout }
        set {
            if settings.mode == .drums { settings.drumLayout = newValue } else { settings.padLayout = newValue }
        }
    }

    var velocity: VelocitySettings {
        get { settings.mode == .drums ? settings.drumVelocity : settings.padVelocity }
        set {
            if settings.mode == .drums { settings.drumVelocity = newValue } else { settings.padVelocity = newValue }
        }
    }

    func velocityBinding<T>(_ keyPath: WritableKeyPath<VelocitySettings, T>) -> Binding<T> {
        Binding(
            get: { self.velocity[keyPath: keyPath] },
            set: { newValue in
                var v = self.velocity
                v[keyPath: keyPath] = newValue
                self.velocity = v
            }
        )
    }

    private static func makeConfig(_ s: AppSettings) -> EngineConfig {
        EngineConfig(
            mode: s.mode,
            input: s.inputDevice,
            haptics: s.haptics,
            hapticTrigger: s.hapticTrigger,
            hapticThreshold: s.hapticThreshold,
            fx: s.fx,
            layout: s.mode == .drums ? s.drumLayout : s.padLayout,
            velocity: s.mode == .drums ? s.drumVelocity : s.padVelocity,
            channel: s.channel,
            aftertouch: s.aftertouch
        )
    }

    private func pushConfig() {
        engine.setConfig(AppState.makeConfig(settings))
        capture.pauseSeconds = settings.pauseSeconds
        if let selected = selectedPad, selected >= layout.pads.count {
            selectedPad = layout.pads.isEmpty ? nil : 0
        }
        if editSelection.contains(where: { $0 >= layout.pads.count }) { editSelection = [] }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: AppState.settingsKey)
        }
    }

    // MARK: - Undo

    private func recordUndo(from old: AppSettings) {
        guard !restoringLayout else { return }
        guard old.padLayout != settings.padLayout || old.drumLayout != settings.drumLayout else { return }
        // A burst of changes, like typing a name or holding a stepper, counts as one step.
        let now = CACurrentMediaTime()
        let burst = now - lastUndoRecord < 0.6 && !undoStack.isEmpty
        lastUndoRecord = now
        if !burst {
            undoStack.append(LayoutState(pads: old.padLayout, drums: old.drumLayout))
            if undoStack.count > 100 { undoStack.removeFirst() }
        }
        redoStack.removeAll()
        canUndo = true
        canRedo = false
    }

    private func restore(_ state: LayoutState) {
        restoringLayout = true
        settings.padLayout = state.pads
        settings.drumLayout = state.drums
        restoringLayout = false
        lastUndoRecord = 0
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }

    func undo() {
        guard !armed, let previous = undoStack.popLast() else { return }
        redoStack.append(LayoutState(pads: settings.padLayout, drums: settings.drumLayout))
        restore(previous)
    }

    func redo() {
        guard !armed, let next = redoStack.popLast() else { return }
        undoStack.append(LayoutState(pads: settings.padLayout, drums: settings.drumLayout))
        restore(next)
    }

    // MARK: - Editing

    /// A click on a pad: hear it and, outside of layout editing, open the note grid next to it.
    func select(_ index: Int) {
        guard layout.pads.indices.contains(index) else { return }
        selectedPad = index
        if editingLayout {
            // While editing, a click adds a pad to the selection or takes it out again.
            if editSelection.contains(index) { editSelection.remove(index) } else { editSelection.insert(index) }
        } else {
            pickerOpen = true
        }
        engine.audition(note: layout.pads[index].note)
    }

    func updatePad(_ index: Int, _ change: (inout Pad) -> Void) {
        var l = layout
        guard l.pads.indices.contains(index) else { return }
        change(&l.pads[index])
        l.pads[index].note = MIDINote.clamp(l.pads[index].note)
        layout = l
    }

    func setNote(_ index: Int, to note: Int) {
        guard layout.pads.indices.contains(index) else { return }
        let clamped = MIDINote.clamp(note)
        updatePad(index) { $0.note = clamped }
        engine.audition(note: clamped)
    }

    func resize(rows: Int, cols: Int) {
        var l = layout
        l.resize(rows: rows, cols: cols)
        layout = l
    }

    /// Lays the notes out like the Drum Rack: bottom-left pad first, then upwards in half steps from C1.
    func fillLikeDrumRack() {
        var l = layout
        l.fillChromatic(from: 36)
        layout = l
    }

    func applyPreset(_ preset: PadLayout) {
        layout = preset
        selectedPad = 0
        pickerOpen = false
    }

    /// Assigns a note from the grid to a pad and moves on to the next pad.
    func assign(note: Int, to index: Int) {
        setNote(index, to: note)
        let count = layout.pads.count
        if count > 1 {
            selectedPad = (index + 1) % count
        }
    }

    // MARK: - Free layout

    func toggleLayoutEditing() {
        editingLayout.toggle()
        pickerOpen = false
        editSelection = []
    }

    /// Called when a drag starts on a pad: that pad alone becomes the selection.
    func beginEditing(_ index: Int) {
        selectedPad = index
        editSelection = [index]
    }

    /// Moves a pad. Positions that leave the trackpad or cover another pad are ignored.
    func movePad(_ index: Int, x: Double, y: Double) {
        var l = layout
        guard l.pads.indices.contains(index) else { return }
        let p = l.pads[index]
        guard p.x != x || p.y != y, l.fits(x: x, y: y, w: p.w, h: p.h, ignoring: index) else { return }
        l.pads[index].x = x
        l.pads[index].y = y
        layout = l
    }

    /// Resizes a pad, starting from the layout as it was when the drag began, so neighbours that
    /// gave way get their room back when the pad is dragged smaller again.
    func resizePad(_ index: Int, in start: PadLayout, x: Double, y: Double, w: Double, h: Double) {
        guard let placed = start.placing(index, x: x, y: y, w: w, h: h), placed != layout else { return }
        layout = placed
    }

    func addPad() {
        var l = layout
        if let index = l.addPad() {
            layout = l
            beginEditing(index)
        } else {
            showToast("Kein Platz frei, erst ein Feld kleiner ziehen")
        }
    }

    /// Deletes every selected pad; at least one pad always remains.
    func deleteSelectedPads() {
        var l = layout
        let chosen = editSelection.filter { l.pads.indices.contains($0) }.sorted(by: >)
        guard !chosen.isEmpty, chosen.count < l.pads.count else { return }
        for index in chosen { l.removePad(index) }
        layout = l
        editSelection = []
        selectedPad = min(chosen.last ?? 0, l.pads.count - 1)
    }

    func mergeSelectedPads() {
        guard let merged = layout.merging(editSelection) else {
            showToast("Dazwischen liegt ein Feld, das nicht ausweichen kann")
            return
        }
        let keep = editSelection.min() ?? 0
        layout = merged
        beginEditing(keep)
    }

    func splitSelectedPad() {
        guard editSelection.count == 1, let index = editSelection.first else { return }
        var l = layout
        if l.splitPad(index, aspect: 1.55) != nil {
            layout = l
        } else {
            showToast("Das Feld ist zum Teilen zu klein")
        }
    }

    func hasSavedLayout(named name: String) -> Bool {
        savedLayouts.contains { $0.name == name }
    }

    /// Stores the current layout under a name, replacing a saved one with the same name.
    func saveLayout(named rawName: String) {
        let name = rawName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        var l = layout
        l.name = name
        layout = l
        if let existing = savedLayouts.firstIndex(where: { $0.name == name }) {
            savedLayouts[existing] = l
        } else {
            savedLayouts.append(l)
        }
        persistLayouts()
        showToast("Layout „\(name)“ gespeichert")
    }

    func deleteSavedLayout(named name: String) {
        savedLayouts.removeAll { $0.name == name }
        persistLayouts()
        if layout.name == name {
            var l = layout
            l.name = ""
            layout = l
        }
    }

    private func persistLayouts() {
        if let data = try? JSONEncoder().encode(savedLayouts) {
            UserDefaults.standard.set(data, forKey: AppState.layoutsKey)
        }
    }

    /// Plays every pad once, bottom-left to top-right, so the matching Drum Rack pads light up in the DAW.
    func playAllPads() {
        let pads = layout.pads
        for (i, pad) in pads.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.28 * Double(i)) { [weak self] in
                guard let self = self, !self.armed else { return }
                self.selectedPad = i
                self.engine.audition(note: pad.note)
            }
        }
    }

    func sendTestNote() {
        let index = selectedPad ?? 0
        let note = layout.pads.indices.contains(index) ? layout.pads[index].note : 36
        engine.audition(note: note)
    }

    // MARK: - Haptics

    func testHaptic() {
        engine.tick(settings.haptics.pattern(velocity: 100) ?? 3)
        if engine.actuatorCount == 0 {
            showToast("Kein Haptik-Motor direkt ansteuerbar, nutze den Systemweg")
        }
    }

    var hapticSummary: String {
        let count = engine.actuatorCount
        if count == 0 { return "Haptik-Motor: nicht direkt ansteuerbar, Systemweg aktiv" }
        return count == 1 ? "Haptik-Motor: 1 gefunden" : "Haptik-Motor: \(count) gefunden"
    }

    /// Everything needed to tell from a distance why something does not work.
    func diagnostics(version: String) -> String {
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        return [
            "TapDeck \(version)",
            "macOS \(os)",
            "MIDI-Port: \(midiAvailable ? "aktiv" : "nicht verfügbar")",
            "MIDI gesendet: \(midi.sentCount) Nachrichten, letzte Antwort \(midi.lastStatus)",
            "Trackpads: \(deviceSummary)",
            "Berührung empfangen: \(sensorSeen ? "ja" : "nein")",
            sensorReport,
            "Eingabeüberwachung: \(IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted ? "erlaubt" : "nicht erlaubt")",
            String(format: "Sensor zuletzt: Fläche %.2f, Druck %.0f", rawSize, rawPressure),
            hapticSummary,
            "Eingabegerät: \(settings.inputDevice.title)",
            "Zeiger: \(settings.pointerMode.title)",
            "Bedienungshilfen: \(PointerTap.trusted ? "erlaubt" : "nicht erlaubt")",
            "Trackpad-Sperre: \(pointerLockNote)",
            "Zeiger-Ereignisse: \(pointerTap.stats.droppedByDevice) per Gerät gesperrt, \(pointerTap.stats.droppedByTouch) per Berührung gesperrt, \(pointerTap.stats.passed) durchgelassen, Absender erkannt: \(pointerTap.stats.senderKnown ? "ja" : "nein")",
            "Haptik: \(settings.haptics.title), \(settings.hapticTrigger.title)",
        ].joined(separator: "\n")
    }

    // MARK: - Settings and shortcut

    /// Reads saved settings even when a newer version added fields, instead of falling back to defaults.
    private static func decodeSettings(_ data: Data) -> AppSettings? {
        if let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) { return decoded }
        guard let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let base = try? JSONEncoder().encode(AppSettings()),
              var merged = try? JSONSerialization.jsonObject(with: base) as? [String: Any] else { return nil }
        for (key, value) in saved { merged[key] = value }
        guard let combined = try? JSONSerialization.data(withJSONObject: merged) else { return nil }
        return try? JSONDecoder().decode(AppSettings.self, from: combined)
    }

    func toggleHotKeyRecording() {
        recordingHotKey.toggle()
    }

    private func finishHotKeyRecording(with event: NSEvent) {
        recordingHotKey = false
        if event.keyCode == 53 { return } // Esc keeps the old shortcut
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard flags.contains(.command) || flags.contains(.option) || flags.contains(.control) else {
            showToast("Bitte mit ⌘, ⌥ oder ⌃ kombinieren")
            return
        }
        guard hotKey.register(keyCode: Int(event.keyCode), modifiers: flags) else {
            clearHotKey()
            showToast("Dieses Kürzel ist schon vergeben")
            return
        }
        hotKeyLabel = GlobalHotKey.label(for: event)
        let defaults = UserDefaults.standard
        defaults.set(hotKeyLabel, forKey: "hotkey.label")
        defaults.set(Int(event.keyCode), forKey: "hotkey.code")
        defaults.set(Int(flags.rawValue), forKey: "hotkey.modifiers")
    }

    func clearHotKey() {
        hotKey.clear()
        hotKeyLabel = ""
        UserDefaults.standard.removeObject(forKey: "hotkey.label")
    }

    // MARK: - Permissions

    func refreshPermissions() {
        let listen = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
        let trusted = PointerTap.trusted
        if listen != inputMonitoring { inputMonitoring = listen }
        if trusted != accessibility { accessibility = trusted }
    }

    func requestInputMonitoring() {
        _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        openPrivacyPane("Privacy_ListenEvent")
    }

    func requestAccessibility() {
        PointerTap.requestTrust()
        openPrivacyPane("Privacy_Accessibility")
    }

    private func openPrivacyPane(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    /// The trackpad was found but stays silent and the permission is missing: that is the likely reason.
    var touchBlocked: Bool { touchAvailable && !sensorSeen && !inputMonitoring }

    private var sensorReport: String {
        let frames = TDMultitouchFrameCount()
        var parts: [String] = []
        for i in 0..<engine.deviceCount {
            parts.append("Gerät \(i + 1): Start \(TDMultitouchStartResult(Int32(i))), läuft \(TDMultitouchIsRunning(Int32(i)))")
        }
        return "Sensor-Daten: \(frames) Pakete" + (parts.isEmpty ? "" : ", " + parts.joined(separator: ", "))
    }

    func copyDiagnostics(version: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(diagnostics(version: version), forType: .string)
        showToast("Diagnose kopiert")
    }

    // MARK: - Input device

    /// Looks for trackpads again, for example after connecting a Magic Trackpad.
    func rescanDevices() {
        disarm()
        touchAvailable = engine.restart()
        updateDeviceSummary()
    }

    private func updateDeviceSummary() {
        let total = engine.deviceCount
        let external = engine.externalCount
        if total == 0 {
            deviceSummary = "Kein Trackpad gefunden"
        } else if external == 0 {
            deviceSummary = total == 1 ? "1 Trackpad gefunden, kein externes" : "\(total) Trackpads gefunden, kein externes"
        } else {
            deviceSummary = "\(total) Trackpads gefunden, davon \(external) extern"
        }
    }

    // MARK: - Modulation

    /// What the liquid visualisation uses for colors: the pads, or one plain field in modulation mode.
    var visualLayout: PadLayout {
        settings.mode == .fx ? PadLayout(rows: 1, cols: 1, pads: [Pad(id: 0, note: 0, label: "", colorIndex: 4, x: 0, y: 0, w: 1, h: 1)]) : layout
    }

    func fxController(_ source: Int) -> Int {
        settings.fx.cc.indices.contains(source) ? settings.fx.cc[source] : -1
    }

    func stepFXController(_ source: Int, by delta: Int) {
        guard settings.fx.cc.indices.contains(source) else { return }
        settings.fx.cc[source] = min(127, max(-1, settings.fx.cc[source] + delta))
    }

    /// Sends only this controller, for the DAW's MIDI learn.
    func learn(_ source: Int) {
        engine.sendLearn(source: source)
        showToast("\(FXSettings.sourceNames[min(5, max(0, source))]) gesendet")
    }

    // MARK: - Window

    /// Pinned: the window floats above other apps, on every desktop and next to full-screen apps.
    func applyPin() {
        for window in NSApp.windows where window.canBecomeMain {
            window.level = settings.pinned ? .floating : .normal
            if settings.pinned {
                window.collectionBehavior.insert([.canJoinAllSpaces, .fullScreenAuxiliary])
            } else {
                window.collectionBehavior.remove([.canJoinAllSpaces, .fullScreenAuxiliary])
            }
        }
    }

    // MARK: - Play mode

    func toggleArmed() {
        if armed { disarm() } else { arm() }
    }

    func arm() {
        guard !armed else { return }
        editingLayout = false
        pickerOpen = false
        // A trackpad connected after launch is picked up here, without a separate search button.
        if !touchAvailable || !sensorSeen {
            touchAvailable = engine.restart()
            updateDeviceSummary()
        }
        guard touchAvailable else {
            showToast("Kein Trackpad gefunden")
            return
        }
        if settings.muteSystemClicks {
            clicksMuted = engine.setSystemClicks(enabled: false)
            if !clicksMuted { showToast("Der Systemklick ließ sich nicht abschalten") }
        }
        if settings.pointerMode == .detach || settings.inputDevice == .external {
            if !PointerTap.trusted {
                PointerTap.requestTrust()
                pointerLockNote = "Erlaubnis „Bedienungshilfen“ fehlt"
                showToast("Erlaubnis „Bedienungshilfen“ fehlt, Zeiger wird festgehalten")
            } else if !seizer.prepare(target: settings.inputDevice) {
                pointerLockNote = "keine Maus gefunden"
                showToast("Keine Maus gefunden, Zeiger wird festgehalten")
            } else {
                pointerTap.trackpadIDs = seizer.trackpadIDs
                pointerTap.otherIDs = seizer.otherIDs
                pointerTap.isTouching = { [weak self] in self?.engine.touchedRecently() ?? false }
                if pointerTap.start() {
                    // The played trackpad no longer moves the pointer; mouse and keyboard keep working.
                    pointerLockNote = "aktiv, \(seizer.otherCount) anderes Zeigegerät, direkt gesperrt: \(seizer.seizedCount)"
                    pointerFree = true
                    armed = true
                    engine.setArmed(true)
                    return
                }
                seizer.release()
                pointerLockNote = "Sperre ließ sich nicht einrichten"
                showToast("Trackpad ließ sich nicht sperren, Zeiger wird festgehalten")
            }
        }
        // Park the pointer on the pad surface and freeze it there, so drumming doesn't click around.
        if let window = NSApp.keyWindow ?? NSApp.mainWindow, let screen = NSScreen.screens.first {
            let frame = window.frame
            let x = frame.minX + (frame.width - 300) / 2
            let y = screen.frame.height - frame.midY
            CGWarpMouseCursorPosition(CGPoint(x: x, y: y))
        }
        CGAssociateMouseAndMouseCursorPosition(0)
        NSCursor.hide()
        armed = true
        engine.setArmed(true)
    }

    func disarm() {
        guard armed else { return }
        armed = false
        engine.setArmed(false)
        if clicksMuted {
            _ = engine.setSystemClicks(enabled: true)
            clicksMuted = false
        }
        if pointerFree {
            pointerFree = false
            pointerTap.stop()
            seizer.release()
            return
        }
        CGAssociateMouseAndMouseCursorPosition(1)
        NSCursor.unhide()
    }

    // MARK: - Capture and recording

    func captureNow() {
        if isRecording {
            toggleRecording()
            return
        }
        if let notes = capture.flush(now: CACurrentMediaTime()) {
            addTake(notes, isAuto: false)
            showToast("Take gesichert")
        } else if let index = takes.firstIndex(where: { $0.isAuto }) {
            // Nothing new in the buffer, but the last phrase was kept automatically: promote it.
            takes[index].isAuto = false
            showToast("Letzte Phrase gesichert")
        } else {
            showToast("Noch nichts gespielt")
        }
    }

    func toggleRecording() {
        let now = CACurrentMediaTime()
        if isRecording {
            isRecording = false
            if let notes = capture.setRecording(false, now: now) {
                addTake(notes, isAuto: false)
                showToast("Aufnahme gesichert")
            } else {
                showToast("Aufnahme war leer")
            }
        } else {
            isRecording = true
            if let previous = capture.setRecording(true, now: now) {
                addTake(previous, isAuto: true)
            }
        }
    }

    func removeTake(_ take: Take) {
        takes.removeAll { $0.id == take.id }
        if let url = take.fileURL {
            try? FileManager.default.removeItem(at: url)
        }
    }

    func reveal(_ take: Take) {
        if let url = take.fileURL {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    private func addTake(_ notes: [NoteSpan], isAuto: Bool) {
        // Automatic takes of one or two stray notes are noise, not phrases.
        if isAuto && notes.count < 3 { return }
        var take = Take(date: Date(), notes: notes, bpm: settings.bpm, isAuto: isAuto, fileURL: nil)
        take.fileURL = writeFile(for: take)
        takes.insert(take, at: 0)

        // Keep the list short. Automatic takes go first, and their files with them.
        while takes.count > AppState.maxTakes {
            let index = takes.lastIndex(where: { $0.isAuto }) ?? (takes.count - 1)
            let removed = takes.remove(at: index)
            if removed.isAuto, let url = removed.fileURL {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    private func writeFile(for take: Take) -> URL? {
        let fm = FileManager.default
        guard let music = fm.urls(for: .musicDirectory, in: .userDomainMask).first else { return nil }
        let folder = music.appendingPathComponent("TapDeck", isDirectory: true)
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
            let base = "TapDeck \(formatter.string(from: take.date))"
            var url = folder.appendingPathComponent(base + ".mid")
            var counter = 2
            while fm.fileExists(atPath: url.path) {
                url = folder.appendingPathComponent("\(base) \(counter).mid")
                counter += 1
            }
            let data = MIDIFileWriter.data(notes: take.notes, bpm: take.bpm, name: base)
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            showToast("Datei konnte nicht gespeichert werden")
            return nil
        }
    }

    func showToast(_ text: String) {
        toastToken += 1
        let token = toastToken
        toast = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            guard let self = self, self.toastToken == token else { return }
            self.toast = nil
        }
    }
}
