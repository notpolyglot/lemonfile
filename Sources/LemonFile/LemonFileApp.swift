import AppKit
import Quartz
import SwiftUI

@main
struct LemonFileApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // Each window gets its own starting folder; nil means Home.
        WindowGroup(id: WindowID.browser, for: URL.self) { $url in
            ContentView(startURL: url)
        }
        .defaultSize(width: 1100, height: 700)
        // No system titlebar/toolbar: HeaderBar replaces it.
        .windowStyle(.hiddenTitleBar)
        .commands { FileCommands() }

        // One Properties window per file (⌘I / right-click → Properties).
        // Opening the same file again brings its window to the front.
        WindowGroup("Properties", id: WindowID.properties, for: URL.self) { $url in
            if let url { PropertiesView(url: url) }
        }
        .windowResizability(.contentSize)

        Settings { SettingsView() }
    }
}

/// Scene IDs. Both window groups take a URL, so opening a window must say which.
enum WindowID {
    static let browser = "browser"
    static let properties = "properties"
}

final class AppDelegate: NSResponder, NSApplicationDelegate {
    // Quick Look: the panel looks for a controller in the responder chain,
    // which includes the app delegate.
    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated { QuickLookController.shared.beginControl(panel) }
    }
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated { QuickLookController.shared.endControl(panel) }
    }

    /// Quitting with unsaved edits in the gallery text editor asks first.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            TextFileEditor.confirmBeforeQuit() ? .terminateNow : .terminateCancel
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when run via `swift run` (no .app bundle).
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        MainActor.assumeIsolated {
            KeyboardController.install()
            MouseButtonController.install()
        }
    }
}
