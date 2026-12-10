import AppKit
import UniformTypeIdentifiers

extension URL {
    /// A canonical file URL (no trailing slash, `..` resolved) so URLs from
    /// different sources compare equal.
    var normalized: URL {
        URL(fileURLWithPath: standardizedFileURL.path, isDirectory: false)
    }

    var displayName: String {
        if path == "/" {
            return (try? resourceValues(forKeys: [.volumeLocalizedNameKey]).volumeLocalizedName) ?? "Computer"
        }
        return FileManager.default.displayName(atPath: path)
    }
}

/// One entry in a directory listing.
struct FileItem: Identifiable, Hashable {
    let url: URL
    let isDirectory: Bool
    let isPackage: Bool
    let isHidden: Bool
    let isSymlink: Bool
    let size: Int64
    let modified: Date
    let created: Date?
    let kind: String
    let contentType: UTType?
    /// Display name. In a folder listing this starts as the file name and is
    /// replaced by the localized name (system folders, hidden extensions) in
    /// the background details pass — see `contents(of:)`.
    private(set) var name: String
    /// Finder tags ("Red", "Work"…). Filled in by the background details pass.
    private(set) var tags: [String]

    var id: URL { url }

    /// Something we navigate into (an .app bundle is a directory but opens like a file).
    var isFolder: Bool { isDirectory && !isPackage }
    var isImage: Bool { contentType?.conforms(to: .image) ?? false }

    /// Folders sort below every file when sorting by size.
    var sortSize: Int64 { isFolder ? -1 : size }

    var displaySize: String {
        isFolder ? "" : ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    static let resourceKeys: [URLResourceKey] = [
        .isDirectoryKey, .isPackageKey, .isHiddenKey, .isSymbolicLinkKey,
        .fileSizeKey, .contentModificationDateKey, .creationDateKey,
        .localizedTypeDescriptionKey, .contentTypeKey, .tagNamesKey, .localizedNameKey,
    ]

    init?(url rawURL: URL) {
        // Read from the URL contentsOfDirectory returned: its values were
        // prefetched in one batch. (A rebuilt URL would re-read every key.)
        guard let v = try? rawURL.resourceValues(forKeys: Set(Self.resourceKeys)) else { return nil }
        let url = rawURL.normalized
        self.url = url
        self.name = v.localizedName ?? url.lastPathComponent
        self.isSymlink = v.isSymbolicLink ?? false
        var isDir = v.isDirectory ?? false
        if isSymlink {
            // Follow links so a link to a folder behaves like a folder.
            isDir = (try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        }
        self.isDirectory = isDir
        self.isPackage = v.isPackage ?? false
        self.isHidden = v.isHidden ?? url.lastPathComponent.hasPrefix(".")
        self.size = Int64(v.fileSize ?? 0)
        self.modified = v.contentModificationDate ?? .distantPast
        self.created = v.creationDate
        self.kind = v.localizedTypeDescription ?? (isDir ? "Folder" : "Document")
        self.contentType = v.contentType
        self.tags = v.tagNames ?? []
    }

    // MARK: Fast folder listing (phase 1) + details (phase 2)
    //
    // Measured on 10,000 files: reading every key above took ~480 ms, but most
    // of that is three keys nothing needs for the first frame:
    // localizedName (+205 ms), localizedTypeDescription (+186 ms) and
    // tagNames (+89 ms). Normalising each URL cost another 76 ms. So a folder
    // is listed with cheap keys only (≈30 ms for 10k, ≈2 ms for 400), shown,
    // and then `details(for:)` fills in names and tags in the background.

    static let fastKeys: [URLResourceKey] = [
        .isDirectoryKey, .isPackageKey, .isHiddenKey, .isSymbolicLinkKey,
        .fileSizeKey, .contentModificationDateKey, .creationDateKey, .contentTypeKey,
    ]

    /// Phase 1: everything needed to draw the rows. `kind` comes from a
    /// per-content-type cache instead of `localizedTypeDescriptionKey`.
    static func contents(of dir: URL, showHidden: Bool) throws -> [FileItem] {
        let urls = try FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: fastKeys,
            options: showHidden ? [] : [.skipsHiddenFiles]
        )
        let base = dir.normalized
        return urls.compactMap { FileItem(fast: $0, in: base) }
    }

    private init?(fast rawURL: URL, in dir: URL) {
        guard let v = try? rawURL.resourceValues(forKeys: Set(Self.fastKeys)) else { return nil }
        let fileName = rawURL.lastPathComponent
        // `dir` is already normalised and a listing entry is a plain name, so
        // this equals `rawURL.normalized` without standardising every URL.
        let url = dir.appendingPathComponent(fileName, isDirectory: false)
        self.url = url
        self.name = fileName
        self.isSymlink = v.isSymbolicLink ?? false
        var isDir = v.isDirectory ?? false
        if isSymlink {
            isDir = (try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        }
        self.isDirectory = isDir
        self.isPackage = v.isPackage ?? false
        self.isHidden = v.isHidden ?? fileName.hasPrefix(".")
        self.size = Int64(v.fileSize ?? 0)
        self.modified = v.contentModificationDate ?? .distantPast
        self.created = v.creationDate
        self.contentType = v.contentType
        self.kind = TypeNames.kind(for: v.contentType, isFolder: isDir && !(v.isPackage ?? false), sample: rawURL)
        self.tags = []
    }

    /// Phase 2 result for one file: only what differs from phase 1.
    struct Details: Sendable, Equatable {
        let url: URL
        let name: String?
        let tags: [String]
    }

    /// Phase 2: localized names and Finder tags, read off the main thread
    /// after the folder is already on screen. Returns only files where
    /// something differs, so applying it is cheap.
    static func details(for items: [FileItem]) -> [Details] {
        let keys: Set<URLResourceKey> = [.localizedNameKey, .tagNamesKey]
        var out: [Details] = []
        for item in items {
            if Task.isCancelled { return [] }
            guard let v = try? item.url.resourceValues(forKeys: keys) else { continue }
            let localized = v.localizedName.flatMap { $0 == item.name ? nil : $0 }
            let tags = v.tagNames ?? []
            if localized != nil || !tags.isEmpty {
                out.append(Details(url: item.url, name: localized, tags: tags))
            }
        }
        return out
    }

    func applying(_ d: Details) -> FileItem {
        var copy = self
        if let name = d.name { copy.name = name }
        copy.tags = d.tags
        return copy
    }
}

/// "Kind" text per content type (what Finder shows in its Kind column),
/// cached per type. The first file of each type reads the real
/// `localizedTypeDescriptionKey` (Finder's wording, e.g. "JSON Document",
/// "Swift Source", which depends on the app that claims the type), and every
/// other file of that type reuses it. `UTType.localizedDescription` would be
/// cheaper but gives different, generic wording ("JSON", "text").
enum TypeNames {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: String] = [:]

    static func kind(for type: UTType?, isFolder: Bool, sample url: URL) -> String {
        // Mount points are folders, but Finder calls them "Volume".
        if isFolder, type?.conforms(to: .volume) != true { return "Folder" }
        guard let type else { return "Document" }
        lock.lock()
        let hit = cache[type.identifier]
        lock.unlock()
        if let hit { return hit }
        let name = (try? url.resourceValues(forKeys: [.localizedTypeDescriptionKey]).localizedTypeDescription)
            ?? type.localizedDescription ?? "Document"
        lock.lock(); cache[type.identifier] = name; lock.unlock()
        return name
    }
}
