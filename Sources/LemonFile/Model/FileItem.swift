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
    let name: String
    let isDirectory: Bool
    let isPackage: Bool
    let isHidden: Bool
    let isSymlink: Bool
    let size: Int64
    let modified: Date
    let created: Date?
    let kind: String
    let contentType: UTType?
    /// Finder tags ("Red", "Work"…).
    let tags: [String]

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

    static func contents(of dir: URL, showHidden: Bool) throws -> [FileItem] {
        let urls = try FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: resourceKeys,
            options: showHidden ? [] : [.skipsHiddenFiles]
        )
        return urls.compactMap(FileItem.init(url:))
    }
}
