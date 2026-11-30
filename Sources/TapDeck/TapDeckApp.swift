import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct TapDeckApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var app = AppState()
    @StateObject private var updater = Updater()

    init() {
        // `--selftest` checks MIDI and trackpad without the window and quits.
        SelfTest.runIfRequested()
    }

    var body: some Scene {
        WindowGroup("TapDeck") {
            ContentView()
                .environmentObject(app)
                .environmentObject(updater)
                .preferredColorScheme(.dark)
                .onAppear { updater.startChecking() }
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .undoRedo) {
                Button("Widerrufen") { app.undo() }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!app.canUndo)
                Button("Wiederholen") { app.redo() }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(!app.canRedo)
            }
        }
    }
}
