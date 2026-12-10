import AppKit
import SwiftUI

/// State for one browser window: location, history, listing, selection and
/// view options. File operations (copy/move/trash/undo…) live in
/// FileOperations.swift.
@MainActor
final class BrowserModel: ObservableObject {
    enum ViewMode: String, CaseIterable, Identifiable {
        case list, grid, gallery
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
        var symbol: String {
            switch self {
            case .list: "list.bullet"
            case .grid: "square.grid.2x2"
            case .gallery: "photo.on.rectangle"
            }
        }
    }

    /// Sidebar "Recents": a virtual location filled from Spotlight.
    static let recentsURL = URL(fileURLWithPath: "/.lemonfile-recents")
    /// Archive types macOS can't open natively; double-click extracts them.
    nonisolated static let extractsOnOpen: Set<String> = ["rar", "7z"]
    static let trashURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash").normalized

    // MARK: Location & listing
    @Published private(set) var currentURL: URL
    @Published var items: [FileItem] = [] { didSet { updateDisplayItems() } }
    /// Filtered + sorted listing, folders first (cached; recomputed only when
    /// the items, search or sort order change, not on every redraw).
    @Published private(set) var displayItems: [FileItem] = []
    /// True while a folder is loading for longer than a moment (shows a spinner).
    @Published private(set) var isSlowLoading = false
    @Published private(set) var loadError: String?
    @Published private(set) var isLoaded = false
    @Published private(set) var freeSpace: Int64?
    @Published private(set) var backStack: [URL] = []
    @Published private(set) var forwardStack: [URL] = []
    /// Git status of the items in the current folder (when it's in a repo).
    @Published private(set) var gitBadges: [URL: GitBadge] = [:]

    // MARK: UI state
    @Published var selection: Set<URL> = [] {
        didSet { QuickLookController.shared.selectionChanged(in: self) }
    }
    @Published var searchText = "" { didSet { updateDisplayItems() } }
    @Published var sortOrder: [KeyPathComparator<FileItem>] = [
        KeyPathComparator(\FileItem.name, comparator: .localizedStandard)
    ] { didSet { updateDisplayItems() } }
    @Published var isEditingLocation = false
    /// Search mode: the path bar is replaced by a search field.
    @Published var isSearching = false
    /// File open in the editor pane (right-click → Edit / ⌘E), if any.
    @Published var editingURL: URL?
    @Published var renameTarget: FileItem?
    @Published var renameText = ""
    @Published var alertMessage: String?
    /// ⌘P quick open sheet.
    @Published var showQuickOpen = false
    /// A copy/move/compress/extract in progress (shown in the status bar).
    @Published var operation: OperationProgress?
    /// Columns currently shown by the grid (for ↑/↓ keyboard navigation).
    var gridColumns = 1

    // MARK: Persisted preferences
    private let defaults = UserDefaults.standard
    // Not saved in screenshot mode, so it doesn't overwrite the user's settings.
    @Published var viewMode: ViewMode { didSet { if !DemoMode.isOn { defaults.set(viewMode.rawValue, forKey: "viewMode") } } }
    @Published var showHidden: Bool { didSet { defaults.set(showHidden, forKey: "showHidden"); reload() } }
    @Published var iconSize: Double { didSet { if !DemoMode.isOn { defaults.set(iconSize, forKey: "iconSize") } } }
    @Published var showFolderSizes: Bool { didSet { defaults.set(showFolderSizes, forKey: "showFolderSizes") } }
    @Published var showGitStatus: Bool { didSet { defaults.set(showGitStatus, forKey: "showGitStatus"); refreshGit() } }

    /// The window showing this browser (set by ContentView).
    weak var window: NSWindow?
    /// Every live browser, so menu commands can find the one in the key window.
    static let all = NSHashTable<BrowserModel>.weakObjects()

    /// The browser in the key window. Menu commands fall back to this when
    /// SwiftUI's focused object is missing, which happens while an AppKit text
    /// view (the editor) has focus.
    static func forKeyWindow() -> BrowserModel? {
        guard let key = NSApp.keyWindow else { return nil }
        return all.allObjects.first { $0.window === key }
    }

    private let watcher = DirectoryWatcher()
    private var loadTask: Task<Void, Never>?
    private var gitTask: Task<Void, Never>?
    /// URLs placed on the pasteboard by "Cut"; a paste of exactly these moves instead of copies.
    static var cutURLs: [URL] = []
    /// Type-to-select: letters typed in quick succession.
    private var typeBuffer = ""
    private var typeBufferTime = Date.distantPast

    init(url: URL) {
        currentURL = url.normalized
        viewMode = ViewMode(rawValue: defaults.string(forKey: "viewMode") ?? "") ?? .list
        showHidden = defaults.bool(forKey: "showHidden")
        let size = defaults.double(forKey: "iconSize")
        iconSize = size == 0 ? 72 : size
        showFolderSizes = defaults.object(forKey: "showFolderSizes") as? Bool ?? true
        showGitStatus = defaults.object(forKey: "showGitStatus") as? Bool ?? true
        Self.all.add(self)
        load()
    }

    // MARK: Derived

    var isRecents: Bool { currentURL == Self.recentsURL }
    var isTrash: Bool { currentURL == Self.trashURL }
    /// True for virtual locations (Recents) where you can't create or paste files.
    var isVirtual: Bool { isRecents }

    var title: String {
        if isRecents { return "Recents" }
        if isTrash { return "Trash" }
        return currentURL.displayName
    }

    /// Recents keeps Spotlight's most-recently-used order.
    private func updateDisplayItems() {
        var list = items
        if !searchText.isEmpty {
            list = list.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
        }
        if !isRecents {
            list.sort(using: sortOrder)
            list = list.filter(\.isFolder) + list.filter { !$0.isFolder }
        }
        if list != displayItems { displayItems = list }
    }

    var selectedItems: [FileItem] { items.filter { selection.contains($0.id) } }

    func items(for ids: Set<URL>) -> [FileItem] { items.filter { ids.contains($0.id) } }

    /// What a right-click on `item` should act on: the whole selection if the
    /// item is part of it, otherwise just that item.
    func contextTargets(for item: FileItem) -> [FileItem] {
        selection.contains(item.id) ? selectedItems : [item]
    }

    // MARK: Navigation

    func navigate(to url: URL, recordHistory: Bool = true) {
        let url = url.normalized
        guard url != currentURL else { return }
        if recordHistory {
            backStack.append(currentURL)
            forwardStack.removeAll()
        }
        currentURL = url
        selection = []
        // Don't clear the list here: the old one stays until the new folder's
        // items arrive (a few ms), so there's never an "empty folder" flash.
        isLoaded = false
        gitBadges = [:]
        endSearch()
        isEditingLocation = false
        FolderSizes.shared.cancelPending()
        load()
    }

    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }
    var canGoUp: Bool { currentURL.path != "/" && !isVirtual }

    func goBack() {
        guard let prev = backStack.popLast() else { return }
        forwardStack.append(currentURL)
        let from = currentURL
        navigate(to: prev, recordHistory: false)
        selection = [from]
    }

    func goForward() {
        guard let next = forwardStack.popLast() else { return }
        backStack.append(currentURL)
        navigate(to: next, recordHistory: false)
    }

    func goUp() {
        guard canGoUp else { return }
        let child = currentURL
        navigate(to: currentURL.deletingLastPathComponent())
        selection = [child]
    }

    /// Opens the folder containing `url` and selects it.
    func reveal(_ url: URL) {
        navigate(to: url.deletingLastPathComponent())
        selection = [url.normalized]
    }

    /// Handles text typed into the location bar. Accepts `~`, absolute paths,
    /// and paths relative to the current folder. A file path opens its parent
    /// and selects the file.
    func go(toPath text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { isEditingLocation = false; return }
        let expanded = (trimmed as NSString).expandingTildeInPath
        let url = expanded.hasPrefix("/")
            ? URL(fileURLWithPath: expanded)
            : currentURL.appendingPathComponent(expanded)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else {
            alertMessage = "“\(trimmed)” doesn't exist."
            return
        }
        if isDir.boolValue {
            navigate(to: url)
        } else {
            reveal(url)
        }
        isEditingLocation = false
    }

    // MARK: Editor pane

    func edit(_ item: FileItem) {
        guard TextFileEditor.canEdit(item) else { NSSound.beep(); return }
        editingURL = item.url
    }

    func closeEditor() { editingURL = nil }

    /// ⌘E: edit the selected text file, or close the editor if it's already open on it.
    func toggleEditSelection() {
        guard selection.count == 1, let item = selectedItems.first else {
            if editingURL != nil { closeEditor() } else { NSSound.beep() }
            return
        }
        if editingURL == item.url { closeEditor() } else { edit(item) }
    }

    func beginSearch() {
        isEditingLocation = false
        isSearching = true
    }

    func endSearch() {
        isSearching = false
        searchText = ""
    }

    func open(_ ids: Set<URL>) { open(items(for: ids)) }

    func open(_ targets: [FileItem]) {
        if let folder = targets.first(where: \.isFolder), targets.count == 1 {
            navigate(to: folder.url)
            return
        }
        var rarSets: Set<String> = []
        for item in targets {
            // macOS can't open RAR / 7z itself (Archive Utility fails on them),
            // so LemonFile extracts those in place instead.
            if Self.extractsOnOpen.contains(item.url.pathExtension.lowercased()) {
                // Opening several parts of one RAR set extracts it once.
                if item.url.pathExtension.lowercased() == "rar",
                   let first = (try? ArchiveExtractor.rarVolumes(for: item.url))?.urls.first {
                    guard rarSets.insert(first.path).inserted else { continue }
                }
                extract(item)
            } else {
                NSWorkspace.shared.open(item.url)
            }
        }
    }

    func open(_ item: FileItem) { open([item]) }

    // MARK: Loading

    func reload() { load(keepSelection: true) }

    private func load(keepSelection: Bool = false) {
        let url = currentURL
        let hidden = showHidden
        let recents = isRecents
        loadTask?.cancel()
        let started = isLoaded
        loadTask = Task { [weak self] in
            // Only show a spinner if loading is genuinely slow (network drives…).
            let spinner = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(250))
                if !Task.isCancelled, !started { self?.isSlowLoading = true }
            }
            let result = await Task.detached(priority: .userInitiated) {
                Result { recents ? Recents.items() : try FileItem.contents(of: url, showHidden: hidden) }
            }.value
            spinner.cancel()
            guard let self, !Task.isCancelled, url == self.currentURL else { return }
            self.isSlowLoading = false
            switch result {
            case .success(let list):
                self.items = list
                self.loadError = nil
            case .failure(let error):
                self.items = []
                self.loadError = error.localizedDescription
            }
            if keepSelection {
                let present = Set(self.items.map(\.id))
                self.selection = self.selection.intersection(present)
            }
            self.isLoaded = true
            if recents {
                self.freeSpace = nil
                self.watcher.stop()
            } else {
                self.watcher.watch(url) { [weak self] in self?.reload() }
                self.updateFreeSpace(for: url)
            }
            self.refreshGit()
        }
    }

    /// "Free space" is a slow call (macOS includes purgeable space), so it runs
    /// off the main thread and never delays showing the files.
    private func updateFreeSpace(for url: URL) {
        Task { [weak self] in
            let free = await Task.detached(priority: .utility) {
                (try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
                    .volumeAvailableCapacityForImportantUsage
            }.value
            guard let self, url == self.currentURL else { return }
            self.freeSpace = free
        }
    }

    /// Re-reads git status for the current folder (if it's inside a repo).
    func refreshGit() {
        gitTask?.cancel()
        guard showGitStatus, !isVirtual else { gitBadges = [:]; return }
        let folder = currentURL
        let names = items.map(\.url)
        gitTask = Task { [weak self] in
            let badges = await GitStatus.badges(for: names, in: folder)
            guard let self, !Task.isCancelled, folder == self.currentURL else { return }
            self.gitBadges = badges
        }
    }

    // MARK: Selection & keyboard

    func click(_ item: FileItem, in ordered: [FileItem]) {
        let mods = NSEvent.modifierFlags
        if mods.contains(.command) {
            if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) }
        } else if mods.contains(.shift),
                  let anchor = ordered.firstIndex(where: { selection.contains($0.id) }),
                  let target = ordered.firstIndex(of: item) {
            let range = min(anchor, target)...max(anchor, target)
            selection = Set(ordered[range].map(\.id))
        } else {
            selection = [item.id]
        }
    }

    /// Arrow-key movement in grid view (`by` = ±1 for ←/→, ±columns for ↑/↓).
    func moveSelection(by delta: Int) {
        let list = displayItems
        guard !list.isEmpty else { return }
        let current = list.lastIndex { selection.contains($0.id) }
        let next = current.map { min(max($0 + delta, 0), list.count - 1) } ?? 0
        selection = [list[next].id]
    }

    /// Type-to-select: jump to the first item whose name starts with what
    /// you've typed (letters typed within a second build up the prefix).
    func typeSelect(_ characters: String) {
        let now = Date()
        typeBuffer = now.timeIntervalSince(typeBufferTime) < 1 ? typeBuffer + characters : characters
        typeBufferTime = now
        let prefix = typeBuffer.lowercased()
        if let match = displayItems.first(where: { $0.name.lowercased().hasPrefix(prefix) }) {
            selection = [match.id]
        } else {
            NSSound.beep()
        }
    }

    // MARK: Helpers

    /// Folder that "Open in Terminal" should use for the given targets.
    func workingDirectory(for targets: [FileItem]) -> URL {
        guard targets.count == 1, let item = targets.first else { return isVirtual ? FileManager.default.homeDirectoryForCurrentUser : currentURL }
        return item.isFolder ? item.url : item.url.deletingLastPathComponent()
    }

    func beginRename(_ item: FileItem) {
        renameText = item.url.lastPathComponent
        renameTarget = item
    }

    func renameSelection() {
        guard selection.count == 1, let item = selectedItems.first else { return }
        beginRename(item)
    }

    func cancelRename() { renameTarget = nil }

    func isRenaming(_ item: FileItem) -> Bool { renameTarget?.id == item.id }

    func trashSelection() {
        // ⌘⌫ is a menu shortcut; don't trash files while the user is editing text.
        if NSApp.keyWindow?.firstResponder is NSText {
            NSApp.sendAction(#selector(NSResponder.deleteToBeginningOfLine(_:)), to: nil, from: nil)
            return
        }
        trash(selectedItems)
    }

    func copyToPasteboard(_ targets: [FileItem], cut: Bool = false) {
        let urls = targets.map(\.url)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(urls as [NSURL])
        Self.cutURLs = cut ? urls : []
    }

    func copyPaths(_ targets: [FileItem]) {
        let text = (targets.isEmpty ? [currentURL] : targets.map(\.url)).map(\.path).joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    var canPaste: Bool {
        !isVirtual && NSPasteboard.general.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    }

    /// "name", "name 2", "name 3"… (or "name copy", "name copy 2" when duplicating).
    nonisolated static func uniqueURL(named name: String, in folder: URL, copySuffix: Bool = false) -> URL {
        let fm = FileManager.default
        let ext = (name as NSString).pathExtension
        let base = (name as NSString).deletingPathExtension
        func make(_ stem: String) -> URL {
            folder.appendingPathComponent(ext.isEmpty ? stem : "\(stem).\(ext)")
        }
        var candidate = copySuffix ? make("\(base) copy") : make(base)
        var n = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = make(copySuffix ? "\(base) copy \(n)" : "\(base) \(n)")
            n += 1
        }
        return candidate
    }

    func uniqueURL(named name: String, in folder: URL, copySuffix: Bool = false) -> URL {
        Self.uniqueURL(named: name, in: folder, copySuffix: copySuffix)
    }

    // MARK: External apps

    func openInDefaultTerminal() {
        guard let term = AppCatalog.shared.defaultTerminal else {
            alertMessage = "No terminal app found."
            return
        }
        AppCatalog.openTerminal(term, at: workingDirectory(for: selectedItems))
    }

    func openInDefaultEditor() {
        guard let editor = AppCatalog.shared.defaultEditor else {
            alertMessage = "No code editor found."
            return
        }
        let targets = selectedItems.isEmpty ? [currentURL] : selectedItems.map(\.url)
        AppCatalog.open(targets, with: editor)
    }

    func revealInFinder(_ targets: [FileItem]) {
        if targets.isEmpty {
            NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: currentURL.path)
        } else {
            NSWorkspace.shared.activateFileViewerSelecting(targets.map(\.url))
        }
    }

    // MARK: Zoom

    func zoom(by delta: Double) { iconSize = min(256, max(32, iconSize + delta)) }
}

/// Progress of a long-running file operation, shown in the status bar.
struct OperationProgress: Equatable {
    var title: String
    var done: Int
    var total: Int
    var fraction: Double { total == 0 ? 0 : Double(done) / Double(total) }
}
