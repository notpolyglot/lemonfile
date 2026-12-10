import AppKit
import QuickLookThumbnailing
import SwiftUI

/// File icons from NSWorkspace, cached by path.
final class IconCache: @unchecked Sendable {
    static let shared = IconCache()
    private let icons = NSCache<NSString, NSImage>()
    private let menuIcons = NSCache<NSString, NSImage>()

    /// Finder's "custom icon" flag (set when you paste an icon onto a file).
    private static func hasCustomIcon(_ url: URL) -> Bool {
        var info = [UInt8](repeating: 0, count: 32)
        let n = getxattr(url.path, "com.apple.FinderInfo", &info, 32, 0, 0)
        return n >= 10 && (info[8] & 0x04) != 0
    }

    /// Archives LemonFile opens itself (RAR, 7z). macOS shows the icon of
    /// whichever app claims them (often VLC), so use the generic archive icon.
    static func usesArchiveIcon(_ url: URL) -> Bool {
        BrowserModel.extractsOnOpen.contains(url.pathExtension.lowercased())
    }

    func icon(for url: URL) -> NSImage {
        if Self.usesArchiveIcon(url) {
            let key = "lemonfile.archive-icon" as NSString
            if let img = icons.object(forKey: key) { return img }
            let img = NSWorkspace.shared.icon(for: .archive)
            icons.setObject(img, forKey: key)
            return img
        }
        let key = url.path as NSString
        if let img = icons.object(forKey: key) { return img }
        // Ordinary files share one icon per type (much cheaper than asking
        // for each file). Folders, apps and custom icons are looked up per file.
        if let v = try? url.resourceValues(forKeys: [.isRegularFileKey, .contentTypeKey, .hasHiddenExtensionKey]),
           v.isRegularFile == true, let type = v.contentType,
           !FileManager.default.fileExists(atPath: url.path + "/..namedfork/rsrc") || !Self.hasCustomIcon(url) {
            let typeKey = "type:\(type.identifier)" as NSString
            if let img = icons.object(forKey: typeKey) { return img }
            let img = NSWorkspace.shared.icon(for: type)
            icons.setObject(img, forKey: typeKey)
            return img
        }
        let img = NSWorkspace.shared.icon(forFile: url.path)
        icons.setObject(img, forKey: key)
        return img
    }

    private let listIcons = NSCache<NSString, NSImage>()

    /// 16pt icon for the list view, cached per path as a ready-made bitmap.
    /// `icon(for:)` returns lazy IconServices images that NSImageView renders
    /// from a placeholder every time a cell shows them, and it re-checks the
    /// file's type on each call; profiling a folder switch showed both.
    func listIcon(for url: URL) -> NSImage {
        let key = url.path as NSString
        if let img = listIcons.object(forKey: key) { return img }
        let source = icon(for: url)
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let px = Int(16 * scale)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return source }
        rep.size = NSSize(width: 16, height: 16)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        source.draw(in: NSRect(x: 0, y: 0, width: 16, height: 16), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        let img = NSImage(size: NSSize(width: 16, height: 16))
        img.addRepresentation(rep)
        listIcons.setObject(img, forKey: key)
        return img
    }

    /// A 16pt copy, sized for menus.
    func menuIcon(for url: URL) -> NSImage {
        let key = url.path as NSString
        if let img = menuIcons.object(forKey: key) { return img }
        let img = (NSWorkspace.shared.icon(forFile: url.path).copy() as? NSImage) ?? NSImage()
        img.size = NSSize(width: 16, height: 16)
        menuIcons.setObject(img, forKey: key)
        return img
    }
}

/// Quick Look thumbnails (images, PDFs, video, fonts, documents…), cached
/// by path + size + modification date.
final class ThumbnailLoader: @unchecked Sendable {
    static let shared = ThumbnailLoader()
    private let cache = NSCache<NSString, NSImage>()

    init() { cache.countLimit = 2000 }

    private func key(_ url: URL, _ size: CGFloat) -> NSString {
        let mod = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?
            .timeIntervalSince1970 ?? 0
        return "\(url.path)|\(Int(size))|\(Int(mod))" as NSString
    }

    func cached(for url: URL, size: CGFloat) -> NSImage? {
        cache.object(forKey: key(url, size))
    }

    func thumbnail(for url: URL, size: CGFloat, scale: CGFloat = 2) async -> NSImage? {
        let k = key(url, size)
        if let img = cache.object(forKey: k) { return img }
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: size, height: size),
            scale: scale,
            representationTypes: .all
        )
        guard let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else {
            return nil
        }
        let img = rep.nsImage
        cache.setObject(img, forKey: k)
        return img
    }
}

/// Shows a Quick Look thumbnail, falling back to the file's icon while
/// loading or when no preview exists. Fills whatever frame it's given.
struct ThumbnailView: View {
    let url: URL
    /// Pixel size requested from Quick Look (points; scaled for Retina).
    let size: CGFloat
    var framed = false

    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .shadow(color: framed ? .black.opacity(0.18) : .clear, radius: 2, y: 1)
            } else {
                Image(nsImage: IconCache.shared.icon(for: url))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            }
        }
        .task(id: "\(url.path)|\(size)") {
            // No Quick Look thumbnail for RAR/7z: it would show another app's icon.
            if IconCache.usesArchiveIcon(url) { image = nil; return }
            if let hit = ThumbnailLoader.shared.cached(for: url, size: size) {
                image = hit
                return
            }
            image = nil
            image = await ThumbnailLoader.shared.thumbnail(for: url, size: size)
        }
    }
}

/// Small static icon used in the list view.
struct FileIcon: View {
    let url: URL
    var body: some View {
        Image(nsImage: IconCache.shared.icon(for: url))
            .resizable()
            .aspectRatio(contentMode: .fit)
    }
}
