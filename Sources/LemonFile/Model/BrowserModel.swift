import AppKit
import SwiftUI

/// State for one browser window: location, history, listing, selection,
/// view options and file operations.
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

    // MARK: Location & listing
    @Published private(set) var currentURL: URL
    @Published private(set) var items: [FileItem] = []
    @Published private(set) var loadError: String?
    @Published private(set) var isLoaded = false
    @Published private(set) var freeSpace: Int64?
    @Published private(set) var backStack: [URL] = []
    @Published private(set) var forwardStack: [URL] = []

    // MARK: UI state
    @Published var selection: Set<URL> = []
    @Published var searchText = ""
    @Published var sortOrder: [KeyPathComparator<FileItem>] = [
        KeyPathComparator(\FileItem.name, comparator: .localizedStandard)
    ]
    @Published var isEditingLocation = false
    /// GNOME-style search: the path bar is replaced by a search field.
    @Published var isSearching = false
    /// File open in the editor pane (right-click → Edit / ⌘E), if any.
    @Published var editingURL: URL?
    @Published var renameTarget: FileItem?
    @Published var renameText = ""
    @Published var alertMessage: String?

    // MARK: Persisted preferences
    private let defaults = UserDefaults.standard
    // Not saved in screenshot mode, so it doesn't overwrite the user's settings.
    @Published var viewMode: ViewMode { didSet { if !DemoMode.isOn { defaults.set(viewMode.rawValue, forKey: "viewMode") } } }
    @Published var showHidden: Bool { didSet { defaults.set(showHidden, forKey: "showHidden"); reload() } }
    @Published var iconSize: Double { didSet { if !DemoMode.isOn { defaults.set(iconSize, forKey: "iconSize") } } }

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
    /// URLs placed on the pasteboard by "Cut"; a paste of exactly these moves instead of copies.
    private static var cutURLs: [URL] = []

    init(url: URL) {
        currentURL = url.normalized
        viewMode = ViewMode(rawValue: defaults.string(forKey: "viewMode") ?? "") ?? .list
        showHidden = defaults.bool(forKey: "showHidden")
        let size = defaults.double(forKey: "iconSize")
        iconSize = size == 0 ? 72 : size
        Self.all.add(self)
        load()
    }

    // MARK: Derived

    var title: String { currentURL.displayName }

    /// Filtered + sorted listing, folders first.
    var displayItems: [FileItem] {
        var list = items
        if !searchText.isEmpty {
            list = list.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
        }
        list.sort(using: sortOrder)
        return list.filter(\.isFolder) + list.filter { !$0.isFolder }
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
        endSearch()
        isEditingLocation = false
        load()
    }

    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }
    var canGoUp: Bool { currentURL.path != "/" }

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
            navigate(to: url.deletingLastPathComponent())
            selection = [url.normalized]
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
        for item in targets {
            NSWorkspace.shared.open(item.url)
        }
    }

    func open(_ item: FileItem) { open([item]) }

    // MARK: Loading

    func reload() { load(keepSelection: true) }

    private func load(keepSelection: Bool = false) {
        let url = currentURL
        let hidden = showHidden
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                Result { try FileItem.contents(of: url, showHidden: hidden) }
            }.value
            guard let self, !Task.isCancelled, url == self.currentURL else { return }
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
            self.freeSpace = (try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
                .volumeAvailableCapacityForImportantUsage
            self.watcher.watch(url) { [weak self] in self?.reload() }
        }
    }

    // MARK: Selection (used by grid & gallery; the list's Table handles its own)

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

    // MARK: File operations

    /// Folder that "Open in Terminal" should use for the given targets.
    func workingDirectory(for targets: [FileItem]) -> URL {
        guard targets.count == 1, let item = targets.first else { return currentURL }
        return item.isFolder ? item.url : item.url.deletingLastPathComponent()
    }

    func newFolder() {
        let url = uniqueURL(named: "untitled folder", in: currentURL)
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            afterCreate(url)
        } catch { alertMessage = error.localizedDescription }
    }

    func newFile() {
        let url = uniqueURL(named: "untitled.txt", in: currentURL)
        if FileManager.default.createFile(atPath: url.path, contents: Data()) {
            afterCreate(url)
        } else {
            alertMessage = "Couldn't create a file in this folder."
        }
    }

    private func afterCreate(_ url: URL) {
        if let item = FileItem(url: url) {
            items.append(item)
            selection = [item.id]
            beginRename(item)
        }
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

    func commitRename() {
        guard let item = renameTarget else { return }
        renameTarget = nil
        let newName = renameText.trimmingCharacters(in: .whitespaces)
        guard !newName.isEmpty, newName != item.url.lastPathComponent else { return }
        guard !newName.contains("/") else { alertMessage = "Names can't contain “/”."; return }
        let dest = item.url.deletingLastPathComponent().appendingPathComponent(newName)
        do {
            try FileManager.default.moveItem(at: item.url, to: dest)
            selection = [dest.normalized]
            reload()
        } catch { alertMessage = error.localizedDescription }
    }

    func trash(_ targets: [FileItem]) {
        for item in targets {
            do { try FileManager.default.trashItem(at: item.url, resultingItemURL: nil) }
            catch { alertMessage = error.localizedDescription }
        }
        selection.subtract(targets.map(\.id))
        reload()
    }

    func trashSelection() {
        // ⌘⌫ is a menu shortcut; don't trash files while the user is editing text.
        if NSApp.keyWindow?.firstResponder is NSText {
            NSApp.sendAction(#selector(NSResponder.deleteToBeginningOfLine(_:)), to: nil, from: nil)
            return
        }
        trash(selectedItems)
    }

    func duplicate(_ targets: [FileItem]) {
        copyItems(targets.map(\.url), into: currentURL, move: false)
    }

    // MARK: Pasteboard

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
        NSPasteboard.general.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    }

    func paste(into folder: URL? = nil) {
        let urls = (NSPasteboard.general.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
        ) as? [URL]) ?? []
        guard !urls.isEmpty else { return }
        let move = !Self.cutURLs.isEmpty && Set(Self.cutURLs) == Set(urls)
        if move { Self.cutURLs = [] }
        copyItems(urls, into: folder ?? currentURL, move: move)
    }

    /// Drag-and-drop into `folder`. Items already in that folder are ignored
    /// (dragging a file around its own folder must not duplicate it), as is
    /// dropping a folder into itself or one of its subfolders.
    /// Returns false when there was nothing to do.
    @discardableResult
    func drop(_ urls: [URL], into folder: URL, move: Bool) -> Bool {
        let dest = folder.normalized
        let incoming = urls.map(\.normalized).filter { src in
            src.deletingLastPathComponent().normalized != dest
                && dest != src
                && !dest.path.hasPrefix(src.path + "/")
        }
        guard !incoming.isEmpty else { return false }
        copyItems(incoming, into: dest, move: move)
        return true
    }

    /// Copies or moves files off the main thread, picking non-clashing names.
    func copyItems(_ urls: [URL], into folder: URL, move: Bool) {
        let targets = urls.map { src -> (URL, URL) in
            let sameFolder = src.deletingLastPathComponent().normalized == folder.normalized
            if move && sameFolder { return (src, src) }
            return (src, uniqueURL(named: src.lastPathComponent, in: folder, copySuffix: sameFolder))
        }
        Task {
            let errors = await Task.detached(priority: .userInitiated) { () -> [String] in
                var errors: [String] = []
                for (src, dst) in targets where src != dst {
                    do {
                        if move { try FileManager.default.moveItem(at: src, to: dst) }
                        else { try FileManager.default.copyItem(at: src, to: dst) }
                    } catch { errors.append(error.localizedDescription) }
                }
                return errors
            }.value
            if !errors.isEmpty { alertMessage = errors.joined(separator: "\n") }
            selection = Set(targets.map { $0.1.normalized })
            reload()
        }
    }

    /// "name", "name 2", "name 3"… (or "name copy", "name copy 2" when duplicating).
    func uniqueURL(named name: String, in folder: URL, copySuffix: Bool = false) -> URL {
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
