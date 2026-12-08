import AppKit
import CoreServices
import SwiftUI

// MARK: - Recents

/// Files you've opened recently (last 30 days), from Spotlight, newest first.
enum Recents {
    static let limit = 200

    nonisolated static func items() -> [FileItem] {
        let query = "kMDItemLastUsedDate >= $time.today(-30) && kMDItemContentTypeTree == 'public.content'"
        guard let q = MDQueryCreate(kCFAllocatorDefault, query as CFString, nil, [kMDItemLastUsedDate] as CFArray)
        else { return [] }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        MDQuerySetSearchScope(q, [home] as CFArray, 0)
        guard MDQueryExecute(q, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return [] }
        var results: [(Date, URL)] = []
        for i in 0..<MDQueryGetResultCount(q) {
            guard let raw = MDQueryGetResultAtIndex(q, i) else { continue }
            let item = Unmanaged<MDItem>.fromOpaque(raw).takeUnretainedValue()
            guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String,
                  !path.contains("/Library/"), !path.contains("/."),
                  let used = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
            else { continue }
            results.append((used, URL(fileURLWithPath: path)))
        }
        return results.sorted { $0.0 > $1.0 }.prefix(limit).compactMap { FileItem(url: $0.1) }
    }
}

// MARK: - Git status

/// Git status letter for a file or folder.
enum GitBadge: String {
    case modified = "M", added = "A", untracked = "U", deleted = "D", renamed = "R", conflict = "!"
    /// A folder that contains changes.
    case containsChanges = "•"

    var color: Color {
        switch self {
        case .modified, .containsChanges: .orange
        case .added, .untracked: .green
        case .deleted, .conflict: .red
        case .renamed: .blue
        }
    }

    var help: String {
        switch self {
        case .modified: "Modified (git)"
        case .added: "Added (git)"
        case .untracked: "Untracked (git)"
        case .deleted: "Deleted (git)"
        case .renamed: "Renamed (git)"
        case .conflict: "Merge conflict (git)"
        case .containsChanges: "Contains changes (git)"
        }
    }
}

enum GitStatus {
    /// A real git binary. Never /usr/bin/git: on a Mac without developer
    /// tools that's a stub that pops up an "install tools" dialog.
    static let gitPath: String? = [
        "/opt/homebrew/bin/git", "/usr/local/bin/git",
        "/Library/Developer/CommandLineTools/usr/bin/git",
        "/Applications/Xcode.app/Contents/Developer/usr/bin/git",
    ].first { FileManager.default.isExecutableFile(atPath: $0) }

    /// The repository root containing `folder`, if any.
    nonisolated static func repoRoot(for folder: URL) -> URL? {
        var dir = folder
        while dir.path != "/" {
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent(".git").path) { return dir }
            dir = dir.deletingLastPathComponent()
        }
        return nil
    }

    /// Badges for the given items (files and folders in `folder`).
    nonisolated static func badges(for items: [URL], in folder: URL) async -> [URL: GitBadge] {
        guard let git = gitPath, let root = repoRoot(for: folder) else { return [:] }
        return await Task.detached(priority: .utility) { () -> [URL: GitBadge] in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: git)
            p.arguments = ["-C", root.path, "status", "--porcelain=v1", "-z", "-unormal", "--ignore-submodules"]
            let out = Pipe()
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            do { try p.run() } catch { return [:] }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            guard p.terminationStatus == 0 else { return [:] }

            // Parse "XY path\0" entries (renames add a second "\0old-path").
            var status: [String: GitBadge] = [:]
            let parts = data.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
            var i = 0
            while i < parts.count {
                let entry = parts[i]
                i += 1
                guard entry.count > 3 else { continue }
                let xy = String(entry.prefix(2))
                let path = String(entry.dropFirst(3))
                let badge: GitBadge
                switch xy {
                case "??": badge = .untracked
                case let s where s.contains("U") || s == "AA" || s == "DD": badge = .conflict
                case let s where s.hasPrefix("R"): badge = .renamed; i += 1
                case let s where s.contains("D"): badge = .deleted
                case let s where s.hasPrefix("A"): badge = .added
                default: badge = .modified
                }
                status[path] = badge
            }

            let rootPath = root.path.hasSuffix("/") ? root.path : root.path + "/"
            var result: [URL: GitBadge] = [:]
            for url in items {
                guard url.path.hasPrefix(rootPath) else { continue }
                let rel = String(url.path.dropFirst(rootPath.count))
                if let b = status[rel] ?? status[rel + "/"] {
                    result[url] = b
                } else if let untrackedDir = status.first(where: { $0.value == .untracked && $0.key.hasSuffix("/") && rel.hasPrefix($0.key) }) {
                    result[url] = untrackedDir.value // inside an untracked folder
                } else if status.keys.contains(where: { $0.hasPrefix(rel + "/") }) {
                    result[url] = .containsChanges
                }
            }
            return result
        }.value
    }
}

// MARK: - Folder sizes

/// Calculates folder sizes in the background for the list's Size column:
/// two at a time, low priority, cached for a minute, cancelled on navigation.
@MainActor
final class FolderSizes: ObservableObject {
    static let shared = FolderSizes()

    @Published private(set) var sizes: [URL: Int64] = [:]
    private var computedAt: [URL: Date] = [:]
    private var queue: [URL] = []
    private var running = 0
    private var generation = 0
    private let maxConcurrent = 2

    func size(of url: URL) -> Int64? { sizes[url] }

    /// Asks for a folder's size (called when its row appears).
    func request(_ url: URL) {
        if let t = computedAt[url], Date().timeIntervalSince(t) < 60 { return }
        guard !queue.contains(url) else { return }
        queue.append(url)
        pump()
    }

    /// Forget queued work (on navigation); running walks finish but are ignored.
    func cancelPending() {
        queue.removeAll()
        generation += 1
    }

    private func pump() {
        while running < maxConcurrent, !queue.isEmpty {
            let url = queue.removeFirst()
            running += 1
            let gen = generation
            Task { [weak self] in
                let total = await Task.detached(priority: .background) { Self.walk(url) }.value
                guard let self else { return }
                self.running -= 1
                if let total {
                    self.sizes[url] = total
                    self.computedAt[url] = Date()
                }
                if gen == self.generation || !self.queue.isEmpty { self.pump() }
            }
        }
    }

    private nonisolated static func walk(_ url: URL) -> Int64? {
        let keys: [URLResourceKey] = [.fileSizeKey, .isRegularFileKey]
        guard let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys, options: [],
                                                     errorHandler: { _, _ in true }) else { return nil }
        var total: Int64 = 0
        while let u = e.nextObject() as? URL {
            if let v = try? u.resourceValues(forKeys: Set(keys)), v.isRegularFile == true {
                total += Int64(v.fileSize ?? 0)
            }
        }
        return total
    }
}

// MARK: - Tags

/// Finder tag colours. Standard tags ("Red", "Blue"…, also localised names)
/// get their colour; other tags show as a grey ring.
enum TagColors {
    static let standard: [String] = ["Red", "Orange", "Yellow", "Green", "Blue", "Purple", "Gray"]

    static func color(for tag: String) -> Color? {
        let english: [String: Color] = [
            "red": .red, "orange": .orange, "yellow": .yellow, "green": .green,
            "blue": .blue, "purple": .purple, "gray": .gray, "grey": .gray,
        ]
        if let c = english[tag.lowercased()] { return c }
        // Localised names: NSWorkspace lists them alongside their colours.
        let labels = NSWorkspace.shared.fileLabels
        let colors = NSWorkspace.shared.fileLabelColors
        if let i = labels.firstIndex(of: tag), i > 0, i < colors.count { return Color(nsColor: colors[i]) }
        return nil
    }
}

/// Up to three overlapping tag dots, like Finder.
struct TagDots: View {
    let tags: [String]

    var body: some View {
        if !tags.isEmpty {
            HStack(spacing: -4) {
                ForEach(Array(tags.prefix(3).enumerated()), id: \.offset) { _, tag in
                    if let c = TagColors.color(for: tag) {
                        Circle().fill(c).frame(width: 9, height: 9)
                            .overlay(Circle().strokeBorder(Color(nsColor: .controlBackgroundColor), lineWidth: 1))
                    } else {
                        Circle().strokeBorder(Color.secondary, lineWidth: 1.5).frame(width: 9, height: 9)
                    }
                }
            }
            .help(tags.joined(separator: ", "))
        }
    }
}

/// Small coloured git status letter.
struct GitBadgeView: View {
    let badge: GitBadge

    var body: some View {
        Text(badge.rawValue)
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .foregroundStyle(badge.color)
            .frame(minWidth: 10)
            .help(badge.help)
    }
}
