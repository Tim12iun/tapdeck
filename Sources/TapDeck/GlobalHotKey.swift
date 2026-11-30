import AppKit
import Carbon.HIToolbox

/// One system-wide keyboard shortcut that also works while another app (the DAW) is in front.
/// Uses the classic hot key service, which needs no permission.
final class GlobalHotKey {
    var onPress: (() -> Void)?

    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData = userData else { return noErr }
            let me = Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { me.onPress?() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    /// Returns false when macOS refuses the combination, usually because something else already uses it.
    func register(keyCode: Int, modifiers: NSEvent.ModifierFlags) -> Bool {
        clear()
        guard keyCode >= 0 else { return false }
        var carbon: UInt32 = 0
        if modifiers.contains(.command) { carbon |= UInt32(cmdKey) }
        if modifiers.contains(.shift) { carbon |= UInt32(shiftKey) }
        if modifiers.contains(.option) { carbon |= UInt32(optionKey) }
        if modifiers.contains(.control) { carbon |= UInt32(controlKey) }
        let id = EventHotKeyID(signature: OSType(0x5444_484B), id: 1)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(keyCode), carbon, id, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let created = ref else { return false }
        hotKey = created
        return true
    }

    func clear() {
        if let hotKey = hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
    }

    /// "⌥⌘P" for display.
    static func label(for event: NSEvent) -> String {
        let flags = event.modifierFlags
        var text = ""
        if flags.contains(.control) { text += "⌃" }
        if flags.contains(.option) { text += "⌥" }
        if flags.contains(.shift) { text += "⇧" }
        if flags.contains(.command) { text += "⌘" }
        let named: [UInt16: String] = [49: "Leertaste", 36: "↩", 48: "⇥", 51: "⌫", 123: "←", 124: "→", 125: "↓", 126: "↑",
                                       122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
                                       101: "F9", 109: "F10", 103: "F11", 111: "F12"]
        if let name = named[event.keyCode] { return text + name }
        return text + (event.charactersIgnoringModifiers ?? "?").uppercased()
    }
}
