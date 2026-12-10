import CArchive
import Foundation

/// Extracts archives with the system libarchive (the library behind bsdtar).
/// Calling it directly, rather than running bsdtar, lets it read every part
/// of a multi-part RAR as one archive. bsdtar only reads the file it's given,
/// so it fails partway through.
enum ArchiveExtractor {

    /// The parts of a RAR set, in order, and the set's name without
    /// ".partN.rar" / ".rar".
    struct Volumes {
        var urls: [URL]
        var baseName: String
    }

    /// Finds all parts of the RAR set `url` belongs to. Handles both naming
    /// styles: `Name.part1.rar`, `Name.part2.rar`… and `Name.rar`, `Name.r00`,
    /// `Name.r01`…. Any part can be given. Throws if a part is missing.
    static func rarVolumes(for url: URL) throws -> Volumes {
        let folder = url.deletingLastPathComponent()
        let name = url.lastPathComponent
        let siblings = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []

        // New style: Name.part1.rar, Name.part2.rar…
        if let m = name.firstMatch(of: #/(?i)^(.+)\.part(\d+)\.rar$/#) {
            let base = String(m.1)
            var parts: [Int: String] = [:]
            for s in siblings {
                if let p = s.firstMatch(of: #/(?i)^(.+)\.part(\d+)\.rar$/#), String(p.1) == base, let n = Int(p.2) {
                    parts[n] = s
                }
            }
            let last = parts.keys.max() ?? 1
            let first = parts[0] != nil ? 0 : 1
            var urls: [URL] = []
            for n in first...max(first, last) {
                guard let file = parts[n] else { throw ExtractError("Part \(n) of “\(base)” is missing.") }
                urls.append(folder.appendingPathComponent(file))
            }
            return Volumes(urls: urls, baseName: base)
        }

        // Old style: Name.rar, Name.r00, Name.r01…
        let base = url.deletingPathExtension().lastPathComponent
        var extra: [Int: String] = [:]
        for s in siblings {
            if let p = s.firstMatch(of: #/(?i)^(.+)\.r(\d\d+)$/#), String(p.1) == base, let n = Int(p.2) {
                extra[n] = s
            }
        }
        guard let rar = siblings.first(where: { $0.caseInsensitiveCompare(base + ".rar") == .orderedSame }) else {
            return Volumes(urls: [url], baseName: base)
        }
        var urls = [folder.appendingPathComponent(rar)]
        if let last = extra.keys.max() {
            for n in 0...last {
                guard let file = extra[n] else {
                    throw ExtractError("“\(base).r\(String(format: "%02d", n))” is missing.")
                }
                urls.append(folder.appendingPathComponent(file))
            }
        }
        return Volumes(urls: urls, baseName: base)
    }

    struct ExtractError: Error, CustomStringConvertible {
        let description: String
        init(_ d: String) { description = d }
    }

    /// Extracts the archive made of `volumes` (one file, or every part of a
    /// split archive in order) into `dest`. Returns an error message, or nil.
    /// Entries can't escape `dest` (no absolute paths, `..` or symlink tricks).
    nonisolated static func extract(_ volumes: [URL], into dest: URL) async -> String? {
        await Task.detached(priority: .userInitiated) { () -> String? in
            guard let reader = archive_read_new(), let writer = archive_write_disk_new() else {
                return "Couldn't start libarchive."
            }
            defer { archive_read_free(reader); archive_write_free(writer) }
            archive_read_support_filter_all(reader)
            archive_read_support_format_all(reader)
            archive_write_disk_set_options(writer, ARCHIVE_EXTRACT_TIME | ARCHIVE_EXTRACT_PERM
                | ARCHIVE_EXTRACT_SECURE_SYMLINKS | ARCHIVE_EXTRACT_SECURE_NODOTDOT)
            archive_write_disk_set_standard_lookup(writer)

            func message(_ a: OpaquePointer) -> String {
                archive_error_string(a).map { String(cString: $0) } ?? "unknown error"
            }

            // archive_read_open_filenames takes a NULL-terminated C string array.
            let paths = volumes.map { strdup($0.path) }
            defer { paths.forEach { free($0) } }
            var cPaths: [UnsafePointer<CChar>?] = paths.map { UnsafePointer($0) } + [nil]
            let opened = cPaths.withUnsafeMutableBufferPointer {
                archive_read_open_filenames(reader, $0.baseAddress, 64 * 1024)
            }
            guard opened == ARCHIVE_OK else { return message(reader) }

            let prefix = dest.path + "/"
            var entry: OpaquePointer?
            while true {
                let r = archive_read_next_header(reader, &entry)
                if r == ARCHIVE_EOF { return nil }
                if r < ARCHIVE_WARN { return message(reader) }
                guard let entry else { return "unreadable entry" }
                // Write under `dest` instead of the current directory. Leading
                // "/" is dropped so absolute entry paths land inside `dest` too
                // ("..", the other way out, is refused by SECURE_NODOTDOT).
                func inDest(_ p: UnsafePointer<CChar>) -> String {
                    prefix + String(String(cString: p).drop(while: { $0 == "/" }))
                }
                if let p = archive_entry_pathname(entry) { archive_entry_copy_pathname(entry, inDest(p)) }
                if let h = archive_entry_hardlink(entry) { archive_entry_copy_hardlink(entry, inDest(h)) }
                if archive_write_header(writer, entry) < ARCHIVE_WARN { return message(writer) }
                var buf: UnsafeRawPointer?
                var size = 0
                var offset: Int64 = 0
                while true {
                    let d = archive_read_data_block(reader, &buf, &size, &offset)
                    if d == ARCHIVE_EOF { break }
                    if d < ARCHIVE_WARN { return message(reader) }
                    if archive_write_data_block(writer, buf, size, offset) < 0 { return message(writer) }
                }
                if archive_write_finish_entry(writer) < ARCHIVE_WARN { return message(writer) }
            }
        }.value
    }
}
