import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// An installed application we can hand files to.
struct ExternalApp: Identifiable, Hashable {
    let bundleID: String
    let name: String
    let url: URL
    var isDefault = false
    var id: String { url.path }
    var menuIcon: NSImage { IconCache.shared.menuIcon(for: url) }
}

/// How to make a terminal start in a given directory.
enum TerminalLaunch {
    /// `open -a App /dir`: the app opens a window in that folder.
    case openFolder
    /// Launch a new instance with arguments; `{dir}` is replaced with the path.
    case arguments([String])
    /// Warp uses its own URL scheme.
    case warpURL
}

/// Finds installed terminals and code editors and launches them.
@MainActor
final class AppCatalog: ObservableObject {
    static let shared = AppCatalog()

    @Published private(set) var terminals: [ExternalApp] = []
    @Published private(set) var editors: [ExternalApp] = []

    /// Chosen in Settings (stored by bundle ID); falls back to the first installed.
    var defaultTerminal: ExternalApp? {
        let id = UserDefaults.standard.string(forKey: "defaultTerminal")
        return terminals.first { $0.bundleID == id } ?? terminals.first
    }
    var defaultEditor: ExternalApp? {
        let id = UserDefaults.standard.string(forKey: "defaultEditor")
        return editors.first { $0.bundleID == id } ?? editors.first
    }

    /// Known terminals, in preference order (first installed is the default).
    static let knownTerminals: [(id: String, launch: TerminalLaunch)] = [
        ("com.mitchellh.ghostty", .openFolder),
        ("com.googlecode.iterm2", .openFolder),
        ("dev.warp.Warp-Stable", .warpURL),
        ("net.kovidgoyal.kitty", .arguments(["--directory", "{dir}"])),
        ("org.alacritty", .arguments(["--working-directory", "{dir}"])),
        ("io.alacritty", .arguments(["--working-directory", "{dir}"])),
        ("com.github.wez.wezterm", .arguments(["start", "--cwd", "{dir}"])),
        ("com.raphaelamorim.rio", .arguments(["--working-dir", "{dir}"])),
        ("co.zeit.hyper", .openFolder),
        ("org.tabby", .openFolder),
        ("com.apple.Terminal", .openFolder),
    ]

    /// Known code editors / IDEs, in preference order.
    static let knownEditors: [String] = [
        "com.microsoft.VSCode",
        "com.microsoft.VSCodeInsiders",
        "com.vscodium",
        "dev.zed.Zed",
        "dev.zed.Zed-Preview",
        "com.todesktop.230313mzl4w4u92", // Cursor
        "com.exafunction.windsurf",
        "com.sublimetext.4",
        "com.sublimetext.3",
        "com.panic.Nova",
        "com.barebones.bbedit",
        "com.macromates.TextMate",
        "com.apple.dt.Xcode",
        "com.jetbrains.intellij",
        "com.jetbrains.intellij.ce",
        "com.jetbrains.pycharm",
        "com.jetbrains.pycharm.ce",
        "com.jetbrains.WebStorm",
        "com.jetbrains.goland",
        "com.jetbrains.CLion",
        "com.jetbrains.rider",
        "com.jetbrains.rustrover",
        "com.jetbrains.fleet",
        "com.google.android.studio",
    ]

    private init() {
        refresh()
        // Pick up apps installed or removed while we're running.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in AppCatalog.shared.refresh() }
        }
    }

    func refresh() {
        let t = Self.installed(Self.knownTerminals.map(\.id))
        let e = Self.installed(Self.knownEditors)
        if t != terminals { terminals = t }
        if e != editors { editors = e }
    }

    private static func installed(_ ids: [String]) -> [ExternalApp] {
        var seen = Set<String>()
        return ids.compactMap { id in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
                  seen.insert(url.path).inserted else { return nil }
            return ExternalApp(bundleID: id, name: appName(url), url: url)
        }
    }

    static func appName(_ url: URL) -> String {
        (FileManager.default.displayName(atPath: url.path) as NSString).deletingPathExtension
    }

    // MARK: Open With

    private var handlerCache: [String: [ExternalApp]] = [:]

    /// Apps that can open `url`, default app first. Cached per content type
    /// because context menus are rebuilt often.
    func handlers(for url: URL) -> [ExternalApp] {
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType)?.identifier ?? url.pathExtension
        if let cached = handlerCache[type] { return cached }
        let defaultApp = NSWorkspace.shared.urlForApplication(toOpen: url)
        var seen = Set<String>()
        var apps: [ExternalApp] = []
        if let d = defaultApp {
            seen.insert(d.path)
            apps.append(ExternalApp(bundleID: Bundle(url: d)?.bundleIdentifier ?? "", name: Self.appName(d), url: d, isDefault: true))
        }
        let others = NSWorkspace.shared.urlsForApplications(toOpen: url)
            .filter { seen.insert($0.path).inserted }
            .map { ExternalApp(bundleID: Bundle(url: $0)?.bundleIdentifier ?? "", name: Self.appName($0), url: $0) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        apps += others
        handlerCache[type] = apps
        return apps
    }

    // MARK: Launching

    static func open(_ urls: [URL], with app: ExternalApp) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open(urls, withApplicationAt: app.url, configuration: config) { _, error in
            if let error { NSLog("Open with \(app.name) failed: \(error)") }
        }
    }

    static func openTerminal(_ app: ExternalApp, at dir: URL) {
        let launch = knownTerminals.first { $0.id == app.bundleID }?.launch ?? .openFolder
        switch launch {
        case .openFolder:
            open([dir], with: app)
        case .arguments(let template):
            let config = NSWorkspace.OpenConfiguration()
            config.arguments = template.map { $0 == "{dir}" ? dir.path : $0 }
            config.createsNewApplicationInstance = true
            config.activates = true
            NSWorkspace.shared.openApplication(at: app.url, configuration: config) { _, error in
                if let error { NSLog("Launching \(app.name) failed: \(error)") }
            }
        case .warpURL:
            var comps = URLComponents()
            comps.scheme = "warp"
            comps.host = "action"
            comps.path = "/new_tab"
            comps.queryItems = [URLQueryItem(name: "path", value: dir.path)]
            if let url = comps.url { NSWorkspace.shared.open(url) }
        }
    }

    /// "Open With → Other…": lets the user pick any app.
    static func chooseOtherApp(for urls: [URL]) {
        let panel = NSOpenPanel()
        panel.title = "Choose Application"
        panel.prompt = "Open"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let appURL = panel.url else { return }
        open(urls, with: ExternalApp(bundleID: "", name: appName(appURL), url: appURL))
    }
}
