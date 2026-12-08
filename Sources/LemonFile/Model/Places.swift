import AppKit
import SwiftUI

/// A fixed sidebar location.
struct Place: Identifiable, Hashable {
    let name: String
    let symbol: String
    let url: URL
    var id: URL { url }

    static var standard: [Place] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        func dir(_ d: FileManager.SearchPathDirectory) -> URL? {
            fm.urls(for: d, in: .userDomainMask).first
        }
        let candidates: [(String, String, URL?)] = [
            ("Home", "house", home),
            ("Desktop", "menubar.dock.rectangle", dir(.desktopDirectory)),
            ("Documents", "doc", dir(.documentDirectory)),
            ("Downloads", "arrow.down.circle", dir(.downloadsDirectory)),
            ("Pictures", "photo", dir(.picturesDirectory)),
            ("Music", "music.note", dir(.musicDirectory)),
            ("Movies", "film", dir(.moviesDirectory)),
            ("Applications", "square.grid.3x3", URL(fileURLWithPath: "/Applications")),
        ]
        return candidates.compactMap { name, symbol, url in
            guard let url, fm.fileExists(atPath: url.path) else { return nil }
            return Place(name: name, symbol: symbol, url: url.normalized)
        }
    }
}

/// User-pinned folders in the sidebar, shared across windows.
@MainActor
final class Bookmarks: ObservableObject {
    static let shared = Bookmarks()
    private let key = "bookmarks"

    @Published var urls: [URL] {
        didSet { UserDefaults.standard.set(urls.map(\.path), forKey: key) }
    }

    private init() {
        let paths = UserDefaults.standard.stringArray(forKey: key) ?? []
        urls = paths.map { URL(fileURLWithPath: $0).normalized }
    }

    func add(_ url: URL) {
        let url = url.normalized
        if !urls.contains(url) { urls.append(url) }
    }

    func remove(_ url: URL) { urls.removeAll { $0 == url.normalized } }
}

/// Mounted volumes, updated on mount/unmount.
@MainActor
final class VolumeMonitor: ObservableObject {
    struct Volume: Identifiable, Hashable {
        let name: String
        let url: URL
        let isEjectable: Bool
        let isInternal: Bool
        var id: URL { url }
    }

    static let shared = VolumeMonitor()
    @Published private(set) var volumes: [Volume] = []

    private init() {
        refresh()
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in VolumeMonitor.shared.refresh() }
            }
        }
    }

    func refresh() {
        let keys: [URLResourceKey] = [.volumeLocalizedNameKey, .volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsInternalKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        volumes = urls.compactMap { url in
            let v = try? url.resourceValues(forKeys: Set(keys))
            return Volume(
                name: v?.volumeLocalizedName ?? url.lastPathComponent,
                url: url.normalized,
                isEjectable: (v?.volumeIsEjectable ?? false) || (v?.volumeIsRemovable ?? false),
                isInternal: v?.volumeIsInternal ?? false
            )
        }
    }

    func eject(_ volume: Volume) {
        do { try NSWorkspace.shared.unmountAndEjectDevice(at: volume.url) }
        catch { NSSound.beep() }
    }
}
