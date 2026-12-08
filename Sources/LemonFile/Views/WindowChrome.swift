import AppKit
import SwiftUI

/// One-time AppKit window setup for the custom header bar.
///
/// The SwiftUI scene uses `.windowStyle(.hiddenTitleBar)`, which leaves a
/// short (≈32pt) titlebar with the traffic lights centred at y≈16. Giving the
/// window an *empty* unified NSToolbar makes the titlebar 52pt tall and
/// centres the traffic lights at ≈26, matching `HeaderBar.height`. The
/// titlebar is transparent and the content extends under it, so HeaderBar
/// draws (and receives clicks) in that space.
///
/// This only configures the window once. It doesn't touch the toolbar
/// afterwards; SwiftUI has no toolbar items of its own here.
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
            if let window { onWindow(window) }
            guard let window, window.toolbar == nil else { return }
            let toolbar = NSToolbar(identifier: "LemonFile.header")
            toolbar.displayMode = .iconOnly
            window.toolbar = toolbar
            window.toolbarStyle = .unified
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.styleMask.insert(.fullSizeContentView)
            // SwiftUI ignores navigationSplitViewColumnWidth here (and restores
            // saved widths below the minimum), so enforce it on AppKit's split view.
            DispatchQueue.main.async { Self.enforceSidebarWidth(in: window) }
        }

        static let sidebarMin: CGFloat = 200
        static let sidebarDefault: CGFloat = 220
        static let sidebarMax: CGFloat = 320

        static func enforceSidebarWidth(in window: NSWindow) {
            guard let split = findSplitView(in: window.contentView),
                  let controller = split.delegate as? NSSplitViewController,
                  let sidebar = controller.splitViewItems.first else { return }
            sidebar.minimumThickness = sidebarMin
            sidebar.maximumThickness = sidebarMax
            if !sidebar.isCollapsed, let first = split.arrangedSubviews.first, first.frame.width < sidebarMin {
                split.setPosition(sidebarDefault, ofDividerAt: 0)
            }
        }

        private static func findSplitView(in view: NSView?) -> NSSplitView? {
            guard let view else { return nil }
            if let split = view as? NSSplitView { return split }
            for sub in view.subviews {
                if let found = findSplitView(in: sub) { return found }
            }
            return nil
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
