import SwiftUI

/// ⌘P: fuzzy-find any file or folder under the current folder and jump to it.
/// Folders open; files are revealed (their folder opens with the file selected).
struct QuickOpenView: View {
    @ObservedObject var model: BrowserModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var index: [QuickOpenIndex.Entry] = []
    @State private var indexing = true
    @State private var truncated = false
    @State private var selected = 0
    @FocusState private var fieldFocused: Bool

    private var root: URL {
        model.isVirtual ? FileManager.default.homeDirectoryForCurrentUser : model.currentURL
    }

    private var results: [QuickOpenIndex.Entry] {
        QuickOpenIndex.search(query, in: index, limit: 60)
    }

    var body: some View {
        let results = self.results
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Go to file or folder in “\(root.displayName)”…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($fieldFocused)
                    .onSubmit { open(results) }
                    .onKeyPress(.downArrow) { move(1, results.count); return .handled }
                    .onKeyPress(.upArrow) { move(-1, results.count); return .handled }
                    .onExitCommand { dismiss() }
                if indexing { ProgressView().controlSize(.small) }
            }
            .padding(14)
            Divider()

            ScrollViewReader { proxy in
                List(Array(results.enumerated()), id: \.element.url) { i, entry in
                    row(entry, isSelected: i == selected)
                        .id(i)
                        .contentShape(Rectangle())
                        .onTapGesture { selected = i; open(results) }
                        .listRowBackground(i == selected ? Color.accentColor.opacity(0.2) : Color.clear)
                }
                .listStyle(.plain)
                .onChange(of: selected) { _, i in proxy.scrollTo(i) }
            }
            .overlay {
                if !indexing && results.isEmpty {
                    Text(query.isEmpty ? "Type to search \(index.count.formatted()) items" : "No matches")
                        .foregroundStyle(.secondary)
                }
            }

            Divider()
            HStack {
                Text("↑ ↓ to choose · Return to open · Esc to close")
                Spacer()
                if truncated { Text("Searched the first \(QuickOpenIndex.maxEntries.formatted()) items") }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .frame(width: 600, height: 440)
        .onChange(of: query) { _, _ in selected = 0 }
        .task {
            fieldFocused = true
            let (entries, cut) = await QuickOpenIndex.build(root: root, showHidden: model.showHidden)
            index = entries
            truncated = cut
            indexing = false
        }
    }

    private func row(_ entry: QuickOpenIndex.Entry, isSelected: Bool) -> some View {
        HStack(spacing: 8) {
            FileIcon(url: entry.url).frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.name).lineLimit(1)
                Text(entry.parentPath.isEmpty ? "/" : entry.parentPath)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
        }
        .padding(.vertical, 2)
    }

    private func move(_ delta: Int, _ count: Int) {
        guard count > 0 else { return }
        selected = min(max(selected + delta, 0), count - 1)
    }

    private func open(_ results: [QuickOpenIndex.Entry]) {
        guard results.indices.contains(selected) else { return }
        let entry = results[selected]
        dismiss()
        if entry.isFolder { model.navigate(to: entry.url) } else { model.reveal(entry.url) }
    }
}

/// Builds and searches the quick-open index.
enum QuickOpenIndex {
    struct Entry: Sendable {
        let url: URL
        let name: String
        /// Folder path relative to the search root ("" for the root itself).
        let parentPath: String
        let isFolder: Bool
        let lowerName: String
        let lowerPath: String
    }

    static let maxEntries = 60_000
    /// Folders that are huge and almost never what you're looking for.
    static let skipped: Set<String> = ["node_modules", ".git", ".build", "DerivedData", ".Trash", "Pods", ".venv", "__pycache__"]

    /// Walks `root` off the main thread. Returns the entries and whether the cap was hit.
    static func build(root: URL, showHidden: Bool) async -> ([Entry], Bool) {
        await Task.detached(priority: .userInitiated) { () -> ([Entry], Bool) in
            let home = FileManager.default.homeDirectoryForCurrentUser.normalized
            var options: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
            if !showHidden { options.insert(.skipsHiddenFiles) }
            guard let e = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
                options: options, errorHandler: { _, _ in true }
            ) else { return ([], false) }
            let rootPath = root.path.hasSuffix("/") ? root.path : root.path + "/"
            var entries: [Entry] = []
            while let url = e.nextObject() as? URL {
                let name = url.lastPathComponent
                let v = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
                let isDir = (v?.isDirectory ?? false) && !(v?.isPackage ?? false)
                if isDir, skipped.contains(name) || url.normalized == home.appendingPathComponent("Library").normalized {
                    e.skipDescendants()
                    continue
                }
                let rel = url.path.hasPrefix(rootPath) ? String(url.path.dropFirst(rootPath.count)) : url.path
                let parent = (rel as NSString).deletingLastPathComponent
                entries.append(Entry(url: url, name: name, parentPath: parent, isFolder: isDir,
                                     lowerName: name.lowercased(), lowerPath: rel.lowercased()))
                if entries.count >= maxEntries { return (entries, true) }
            }
            return (entries, false)
        }.value
    }

    /// Fuzzy search: the query's characters must appear in order. Matches in
    /// the name beat matches in the path; consecutive characters and the starts
    /// of words score higher; shorter paths win ties.
    static func search(_ query: String, in entries: [Entry], limit: Int) -> [Entry] {
        let q = Array(query.lowercased().filter { !$0.isWhitespace })
        guard !q.isEmpty else { return [] }
        var scored: [(Int, Entry)] = []
        for entry in entries {
            let nameScore = score(q, entry.lowerName).map { $0 * 3 + 20 }
            guard let s = nameScore ?? score(q, entry.lowerPath) else { continue }
            scored.append((s - entry.lowerPath.count / 12, entry))
        }
        return scored.sorted { $0.0 > $1.0 }.prefix(limit).map(\.1)
    }

    private static func score(_ q: [Character], _ s: String) -> Int? {
        let chars = Array(s)
        var j = 0, total = 0, streak = 0
        for (i, c) in chars.enumerated() {
            guard j < q.count else { break }
            if c == q[j] {
                streak += 1
                total += streak * 2
                if i == 0 || " -_./".contains(chars[i - 1]) { total += 6 }
                j += 1
            } else {
                streak = 0
            }
        }
        return j == q.count ? total : nil
    }
}
