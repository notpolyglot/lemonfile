import AppKit

/// Screenshot mode for regenerating the README images (see
/// `scripts/screenshots.sh`). Only active in DEBUG builds with
/// `LEMONFILE_SCREENSHOTS` set; release builds always see it as off.
///
/// While on, it:
/// - opens `LEMONFILE_DEMO_DIR` instead of Home,
/// - shows the default favourites plus demo folders, and a generic
///   "Macintosh HD", instead of the user's real favourites and drive names,
/// - doesn't save view preferences,
/// - steps through each view mode for `scripts/screenshots.sh` to capture,
///   then quits.
enum DemoMode {
    #if DEBUG
    private static let env = ProcessInfo.processInfo.environment
    #else
    private static let env: [String: String] = [:]
    #endif

    static var screenshotDir: URL? { env["LEMONFILE_SCREENSHOTS"].map { URL(fileURLWithPath: $0) } }
    static var isOn: Bool { screenshotDir != nil }
    static var demoFolder: URL? { env["LEMONFILE_DEMO_DIR"].map { URL(fileURLWithPath: $0).normalized } }

    static var demoFavorites: [Place] {
        let extras = ["Projects", "Photos"].compactMap { name in
            demoFolder.map { Place(name: name, symbol: "folder", url: $0.appendingPathComponent(name).normalized) }
        }
        return Place.standard + extras
    }

    /// Sets up each view, then hands off to `scripts/screenshots.sh`, which
    /// captures just this window with `screencapture -l <window id>`. For each
    /// shot it writes `<dir>/.ready` containing "<name> <window id>" and waits
    /// for the script to delete it.
    @MainActor
    static func run(_ model: BrowserModel) async {
        guard let dir = screenshotDir else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let name = env["LEMONFILE_APPEARANCE"] {
            NSApp.appearance = NSAppearance(named: name == "light" ? .aqua : .darkAqua)
        }
        let suffix = env["LEMONFILE_APPEARANCE"].map { "-\($0)" } ?? ""

        func pause(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
        await pause(1.0)
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 300 }) else { return }
        window.setFrame(NSRect(x: 120, y: 120, width: 1180, height: 740), display: true, animate: false)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        func item(_ name: String) -> URL? { model.items.first { $0.name == name }?.id }

        func capture(_ name: String) async {
            let marker = dir.appendingPathComponent(".ready")
            try? "\(name)\(suffix) \(window.windowNumber)".write(to: marker, atomically: true, encoding: .utf8)
            for _ in 0..<100 where FileManager.default.fileExists(atPath: marker.path) {
                await pause(0.1)
            }
        }

        model.viewMode = .list
        model.selection = Set([item("lemon-grove.jpg")].compactMap { $0 })
        await pause(1.5)
        await capture("list")

        model.viewMode = .grid
        model.iconSize = 96
        model.selection = Set([item("menton-harbour.jpg")].compactMap { $0 })
        await pause(2.5) // thumbnails
        await capture("grid")

        model.viewMode = .gallery
        model.selection = Set([item("menton-harbour.jpg")].compactMap { $0 })
        await pause(2.5)
        await capture("gallery")

        NSApp.terminate(nil)
    }
}
