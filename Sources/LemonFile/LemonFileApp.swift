import AppKit
import SwiftUI

@main
struct LemonFileApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // Each window gets its own starting folder; nil means Home.
        WindowGroup(for: URL.self) { $url in
            ContentView(startURL: url)
        }
        .defaultSize(width: 1100, height: 700)
        // No system titlebar/toolbar: HeaderBar replaces it.
        .windowStyle(.hiddenTitleBar)
        .commands { FileCommands() }

        Settings { SettingsView() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when run via `swift run` (no .app bundle).
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
}
