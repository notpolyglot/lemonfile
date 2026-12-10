import AppKit
import SwiftUI

/// One-time AppKit window setup for the custom title strip + header bar.
///
/// The SwiftUI scene uses `.windowStyle(.hiddenTitleBar)`, which leaves a
/// short titlebar with the traffic lights centred in it. We keep that height
/// (no NSToolbar, which would make it 52pt and put the traffic lights *inside*
/// the header bar). The titlebar is transparent and the content extends under
/// it, so `TitleStrip` draws in that space and `HeaderBar` sits below it, on
/// its own row. The strip is empty apart from the title, so there's always
/// somewhere to grab when dragging the window.
struct WindowChrome: NSViewRepresentable {
    /// Told which window this is (lets menu commands find the window's browser).
    var onWindow: (NSWindow) -> Void = { _ in }

    func makeNSView(context: Context) -> NSView {
        let v = ConfigView()
        v.onWindow = onWindow
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class ConfigView: NSView {
        var onWindow: (NSWindow) -> Void = { _ in }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            onWindow(window)
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.styleMask.insert(.fullSizeContentView)
        }
    }
}

/// Makes a window behave like a dialog: fixed size, no fullscreen, no zoom.
/// Tiling window managers (AeroSpace, yabai, Amethyst…) float windows that
/// can't go fullscreen or be resized, instead of stretching them into a tile.
struct DialogWindowStyle: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { ConfigView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class ConfigView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.collectionBehavior.remove(.fullScreenPrimary)
            window.collectionBehavior.insert(.fullScreenNone)
            window.styleMask.remove(.resizable)
            window.standardWindowButton(.zoomButton)?.isEnabled = false
        }
    }
}
