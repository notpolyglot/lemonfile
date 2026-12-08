import AppKit
import CoreServices
import ImageIO
import UniformTypeIdentifiers

/// Gathers everything shown in the Properties window for one file or folder:
/// file system info, permissions, Spotlight metadata, image EXIF/GPS and
/// extended attributes. Folder sizes are counted in the background.
@MainActor
final class PropertiesModel: ObservableObject {
    struct Field: Identifiable, Hashable {
        let label: String
        let value: String
        var id: String { label }
    }

    struct MetadataSection: Identifiable {
        let title: String
        let fields: [Field]
        var id: String { title }
    }

    struct FolderStats: Sendable {
        var files = 0
        var folders = 0
        var bytes: Int64 = 0
        var allocated: Int64 = 0
        var done = false
    }

    struct Permissions {
        var owner = "—"
        var group = "—"
        var mode: Int = 0
        var locked = false

        func has(_ bit: Int) -> Bool { mode & bit != 0 }
        var octal: String { String(mode & 0o7777, radix: 8) }
        var symbolic: String {
            let chars = ["r", "w", "x"]
            return (0..<9).map { i in has(1 << (8 - i)) ? chars[i % 3] : "-" }.joined()
        }
    }

    let url: URL
    @Published private(set) var name = ""
    @Published private(set) var general: [Field] = []
    @Published private(set) var dates: [Field] = []
    @Published private(set) var advanced: [Field] = []
    @Published private(set) var permissions = Permissions()
    @Published private(set) var metadata: [MetadataSection] = []
    @Published private(set) var folderStats: FolderStats?
    @Published private(set) var defaultApp: ExternalApp?
    @Published private(set) var isFolder = false
    @Published private(set) var loadError: String?

    private var folderTask: Task<Void, Never>?

    init(url: URL) {
        self.url = url.normalized
        load()
    }

    deinit { folderTask?.cancel() }

    // MARK: Loading

    func load() {
        let keys: Set<URLResourceKey> = [
            .fileSizeKey, .fileAllocatedSizeKey, .totalFileAllocatedSizeKey,
            .creationDateKey, .contentModificationDateKey, .contentAccessDateKey,
            .addedToDirectoryDateKey, .attributeModificationDateKey,
            .localizedTypeDescriptionKey, .contentTypeKey,
            .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .isHiddenKey,
            .linkCountKey, .isUserImmutableKey,
            .volumeLocalizedNameKey, .volumeLocalizedFormatDescriptionKey,
        ]
        let v: URLResourceValues
        do { v = try url.resourceValues(forKeys: keys) } catch {
            loadError = error.localizedDescription
            return
        }
        let attrs = (try? FileManager.default.attributesOfItem(atPath: url.path)) ?? [:]
        let isDir = (v.isDirectory ?? false) && !(v.isPackage ?? false)
        isFolder = isDir
        name = FileManager.default.displayName(atPath: url.path)

        // General
        var g: [Field] = [Field(label: "Kind", value: v.localizedTypeDescription ?? "—")]
        if !isDir {
            g.append(Field(label: "Size", value: Self.bytes(Int64(v.fileSize ?? 0), exact: true)))
            if let alloc = v.totalFileAllocatedSize ?? v.fileAllocatedSize {
                g.append(Field(label: "Size on disk", value: Self.bytes(Int64(alloc), exact: true)))
            }
        }
        g.append(Field(label: "Location", value: url.deletingLastPathComponent().path))
        if v.isSymbolicLink == true,
           let target = try? FileManager.default.destinationOfSymbolicLink(atPath: url.path) {
            g.append(Field(label: "Link target", value: target))
        }
        if let type = v.contentType {
            g.append(Field(label: "Type identifier", value: type.identifier))
        }
        let md = Self.spotlight(url)
        if let (w, h) = Self.pixelSize(url, spotlight: md.raw) {
            g.append(Field(label: "Dimensions", value: "\(w) × \(h)"))
        }
        if let d = md.raw["kMDItemDurationSeconds"] as? Double {
            g.append(Field(label: "Duration", value: Self.duration(d)))
        }
        g.append(Field(label: "Hidden", value: (v.isHidden ?? false) ? "Yes" : "No"))
        general = g

        // Dates
        var d: [Field] = []
        func add(_ label: String, _ date: Date?) {
            if let date { d.append(Field(label: label, value: date.formatted(date: .long, time: .standard))) }
        }
        add("Created", v.creationDate)
        add("Modified", v.contentModificationDate)
        add("Last opened", (md.raw["kMDItemLastUsedDate"] as? Date) ?? v.contentAccessDate)
        add("Added", v.addedToDirectoryDate)
        add("Attributes changed", v.attributeModificationDate)
        dates = d

        // Permissions
        var p = Permissions()
        p.owner = (attrs[.ownerAccountName] as? String) ?? "—"
        p.group = (attrs[.groupOwnerAccountName] as? String) ?? "—"
        p.mode = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
        p.locked = v.isUserImmutable ?? false
        permissions = p

        // Advanced
        var a: [Field] = []
        if let vol = v.volumeLocalizedName { a.append(Field(label: "Volume", value: vol)) }
        if let fs = v.volumeLocalizedFormatDescription { a.append(Field(label: "File system", value: fs)) }
        if let inode = attrs[.systemFileNumber] as? NSNumber { a.append(Field(label: "Inode", value: inode.stringValue)) }
        if let links = v.linkCount { a.append(Field(label: "Hard links", value: "\(links)")) }
        advanced = a

        // Metadata: Spotlight, image properties, extended attributes
        var sections: [MetadataSection] = []
        if !md.fields.isEmpty { sections.append(MetadataSection(title: "Spotlight", fields: md.fields)) }
        sections += Self.imageSections(url)
        let x = Self.extendedAttributes(url)
        if !x.isEmpty { sections.append(MetadataSection(title: "Extended Attributes", fields: x)) }
        metadata = sections

        if let app = NSWorkspace.shared.urlForApplication(toOpen: url), !isDir {
            defaultApp = ExternalApp(bundleID: Bundle(url: app)?.bundleIdentifier ?? "",
                                     name: AppCatalog.appName(app), url: app)
        }
        if isDir { countFolder() }
    }

    /// Walks the folder off the main thread, publishing running totals.
    /// Closing the window cancels the walk (via the stream's termination).
    private func countFolder() {
        folderTask?.cancel()
        folderStats = FolderStats()
        let root = url
        folderTask = Task { [weak self] in
            for await stats in Self.walk(root) {
                self?.folderStats = stats
            }
        }
    }

    private nonisolated static func walk(_ root: URL) -> AsyncStream<FolderStats> {
        AsyncStream { continuation in
            let worker = Task.detached(priority: .utility) {
                var stats = FolderStats()
                let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .totalFileAllocatedSizeKey]
                let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                                                       options: [], errorHandler: { _, _ in true })
                var n = 0
                while let u = e?.nextObject() as? URL {
                    if Task.isCancelled { break }
                    let rv = try? u.resourceValues(forKeys: Set(keys))
                    if rv?.isDirectory == true {
                        stats.folders += 1
                    } else {
                        stats.files += 1
                        stats.bytes += Int64(rv?.fileSize ?? 0)
                        stats.allocated += Int64(rv?.totalFileAllocatedSize ?? 0)
                    }
                    n += 1
                    if n % 400 == 0 { continuation.yield(stats) }
                }
                stats.done = !Task.isCancelled
                continuation.yield(stats)
                continuation.finish()
            }
            continuation.onTermination = { _ in worker.cancel() }
        }
    }

    // MARK: Sources

    /// From Spotlight if indexed, otherwise read straight from the image
    /// (new files may not be indexed yet).
    private static func pixelSize(_ url: URL, spotlight: [String: Any]) -> (Int, Int)? {
        if let w = spotlight["kMDItemPixelWidth"] as? Int, let h = spotlight["kMDItemPixelHeight"] as? Int {
            return (w, h)
        }
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        return (w, h)
    }

    /// Every Spotlight attribute for the file, with macOS's display names.
    private static func spotlight(_ url: URL) -> (fields: [Field], raw: [String: Any]) {
        guard let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL),
              let names = MDItemCopyAttributeNames(item) as? [String],
              let values = MDItemCopyAttributes(item, names as CFArray) as? [String: Any]
        else { return ([], [:]) }
        let fields = values.compactMap { key, value -> Field? in
            let display = (MDSchemaCopyDisplayNameForAttribute(key as CFString) as String?) ?? prettify(key)
            let text = format(value, key: key)
            return text.isEmpty ? nil : Field(label: display, value: text)
        }
        // Several keys can share a display name; keep the first.
        var seen = Set<String>()
        let unique = fields
            .sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
            .filter { seen.insert($0.label).inserted }
        return (unique, values)
    }

    /// EXIF / TIFF / GPS / etc. from ImageIO, one section per dictionary.
    private static func imageSections(_ url: URL) -> [MetadataSection] {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any]
        else { return [] }
        var top: [Field] = []
        var sections: [MetadataSection] = []
        for (key, value) in props {
            if let dict = value as? [String: Any] {
                let fields = dict.map { Field(label: prettify($0.key), value: format($0.value, key: $0.key)) }
                    .filter { !$0.value.isEmpty }
                    .sorted { $0.label < $1.label }
                let title = key.trimmingCharacters(in: CharacterSet(charactersIn: "{}"))
                if !fields.isEmpty { sections.append(MetadataSection(title: "Image · \(title)", fields: fields)) }
            } else {
                let text = format(value, key: key)
                if !text.isEmpty { top.append(Field(label: prettify(key), value: text)) }
            }
        }
        if !top.isEmpty {
            sections.insert(MetadataSection(title: "Image", fields: top.sorted { $0.label < $1.label }), at: 0)
        }
        return sections
    }

    /// Names and sizes of extended attributes (quarantine, where-from, tags…).
    private static func extendedAttributes(_ url: URL) -> [Field] {
        let path = url.path
        let size = listxattr(path, nil, 0, XATTR_NOFOLLOW)
        guard size > 0 else { return [] }
        var buffer = [CChar](repeating: 0, count: size)
        guard listxattr(path, &buffer, size, XATTR_NOFOLLOW) == size else { return [] }
        let names = buffer.split(separator: 0).map { String(cString: Array($0) + [0]) }
        return names.map { name in
            let len = getxattr(path, name, nil, 0, 0, XATTR_NOFOLLOW)
            return Field(label: name, value: len >= 0 ? bytes(Int64(len), exact: false) : "—")
        }
    }

    // MARK: Formatting

    static func bytes(_ n: Int64, exact: Bool) -> String {
        let short = ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
        guard exact, n >= 1000 else { return short }
        return "\(short) (\(n.formatted()) bytes)"
    }

    static func duration(_ seconds: Double) -> String {
        let f = DateComponentsFormatter()
        f.allowedUnits = seconds >= 3600 ? [.hour, .minute, .second] : [.minute, .second]
        f.zeroFormattingBehavior = .pad
        return f.string(from: seconds) ?? "\(Int(seconds))s"
    }

    /// "kMDItemPixelWidth" / "PixelXDimension" → "Pixel Width" / "Pixel X Dimension".
    static func prettify(_ key: String) -> String {
        var k = key
        for prefix in ["kMDItem", "kMD", "kCGImageProperty"] where k.hasPrefix(prefix) {
            k.removeFirst(prefix.count)
        }
        var out = ""
        var prev: Character?
        for c in k {
            if let p = prev, c.isUppercase, p.isLowercase || p.isNumber { out.append(" ") }
            if c == "_" { out.append(" ") } else { out.append(c) }
            prev = c
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    static func format(_ value: Any, key: String) -> String {
        switch value {
        case let d as Date:
            return d.formatted(date: .abbreviated, time: .standard)
        case let s as String:
            return s
        case let n as NSNumber:
            if key.lowercased().contains("size"), n.int64Value > 1024 { return bytes(n.int64Value, exact: true) }
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue ? "Yes" : "No" }
            return n.stringValue
        case let a as [Any]:
            return a.map { format($0, key: key) }.filter { !$0.isEmpty }.joined(separator: ", ")
        case let d as [String: Any]:
            return d.map { "\($0.key): \(format($0.value, key: $0.key))" }.sorted().joined(separator: "; ")
        case let data as Data:
            return "\(data.count) bytes"
        default:
            return String(describing: value)
        }
    }
}
