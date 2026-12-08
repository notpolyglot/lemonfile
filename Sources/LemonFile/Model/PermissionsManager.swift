import AppKit

/// Folder access permissions (macOS privacy/TCC).
///
/// macOS has no single prompt for "all files". The options are:
/// - **Full Disk Access**: one switch in System Settings that covers every
///   protected location. Apps can't prompt for it, only open the right
///   settings page; we detect it by trying to read a file only FDA can read.
/// - **Per-folder prompts**: Desktop, Documents and Downloads each show the
///   standard "would like to access files in…" dialog the first time they're
///   read. `askForFolders()` reads them one after another to trigger all of
///   them up front.
@MainActor
final class PermissionsManager: ObservableObject {
    static let shared = PermissionsManager()

    enum FolderStatus: Equatable {
        case unknown, granted, denied
    }

    struct ProtectedFolder: Identifiable {
        let name: String
        let symbol: String
        let url: URL
        var id: String { name }
    }

    static let folders: [ProtectedFolder] = {
        let fm = FileManager.default
        func dir(_ d: FileManager.SearchPathDirectory) -> URL {
            fm.urls(for: d, in: .userDomainMask).first ?? fm.homeDirectoryForCurrentUser
        }
        return [
            ProtectedFolder(name: "Desktop", symbol: "menubar.dock.rectangle", url: dir(.desktopDirectory)),
            ProtectedFolder(name: "Documents", symbol: "doc", url: dir(.documentDirectory)),
            ProtectedFolder(name: "Downloads", symbol: "arrow.down.circle", url: dir(.downloadsDirectory)),
        ]
    }()

    @Published private(set) var hasFullDiskAccess = false
    @Published private(set) var folderStatus: [String: FolderStatus] = [:]
    @Published private(set) var isAsking = false

    private static let onboardingKey = "didShowPermissionsOnboarding"

    /// True until the user has seen the first-launch permissions sheet.
    var shouldShowOnboarding: Bool {
        !DemoMode.isOn && !UserDefaults.standard.bool(forKey: Self.onboardingKey)
    }

    func markOnboardingShown() {
        UserDefaults.standard.set(true, forKey: Self.onboardingKey)
    }

    private init() { refresh() }

    // MARK: Full Disk Access

    /// FDA can't be queried directly. The TCC database is only readable with
    /// Full Disk Access, and trying to open it never shows a prompt.
    func refresh() {
        let probe = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/com.apple.TCC/TCC.db")
        if let handle = try? FileHandle(forReadingFrom: probe) {
            try? handle.close()
            hasFullDiskAccess = true
        } else {
            hasFullDiskAccess = false
        }
        if hasFullDiskAccess {
            for f in Self.folders { folderStatus[f.name] = .granted }
        }
    }

    func openFullDiskAccessSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles",
        ]
        for s in candidates {
            if let url = URL(string: s), NSWorkspace.shared.open(url) { return }
        }
    }

    func openFilesAndFoldersSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Shows LemonFile.app in Finder so it can be dragged into the Full Disk
    /// Access list if it isn't there yet.
    func revealApp() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    // MARK: Per-folder prompts

    /// Reads Desktop, Documents and Downloads in turn. Each read shows its
    /// system prompt if the user hasn't decided yet, and blocks until they
    /// answer, so the prompts appear one after another.
    func askForFolders() {
        guard !isAsking else { return }
        isAsking = true
        Task {
            for folder in Self.folders {
                let url = folder.url
                let ok = await Task.detached(priority: .userInitiated) {
                    (try? FileManager.default.contentsOfDirectory(atPath: url.path)) != nil
                }.value
                folderStatus[folder.name] = ok ? .granted : .denied
            }
            isAsking = false
            refresh()
        }
    }
}
