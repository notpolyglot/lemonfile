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

/// The sidebar's Favourites: starts as `Place.standard`, then the user can add,
/// remove and reorder folders. Shared across windows and saved in UserDefaults.
/// `nil` in UserDefaults means "use the defaults", so new standard folders
/// show up until the user customises the list.
@MainActor
final class Favorites: ObservableObject {
    static let shared = Favorites()
    private let key = "favorites"
    private let legacyBookmarksKey = "bookmarks"

    @Published private(set) var places: [Place]
    /// True once the user has changed the list (enables "Reset to Default").
    @Published private(set) var isCustomized: Bool

    private init() {
        let defaults = UserDefaults.standard
        if let saved = defaults.array(forKey: key) as? [[String: String]] {
            places = saved.compactMap(Favorites.decode)
            isCustomized = true
        } else {
            places = Place.standard
            isCustomized = false
            // Bookmarks used to be a separate sidebar section: fold them in.
            let old = defaults.stringArray(forKey: legacyBookmarksKey) ?? []
            if !old.isEmpty {
                for path in old { insert(URL(fileURLWithPath: path)) }
                save()
            }
            defaults.removeObject(forKey: legacyBookmarksKey)
        }
    }

    func contains(_ url: URL) -> Bool { places.contains { $0.url == url.normalized } }

    func add(_ url: URL) {
        guard !contains(url) else { return }
        insert(url)
        save()
    }

    func remove(_ url: URL) {
        places.removeAll { $0.url == url.normalized }
        save()
    }

    func canMove(_ url: URL, by offset: Int) -> Bool {
        guard let i = places.firstIndex(where: { $0.url == url }) else { return false }
        return places.indices.contains(i + offset)
    }

    func move(_ url: URL, by offset: Int) {
        guard canMove(url, by: offset), let i = places.firstIndex(where: { $0.url == url }) else { return }
        places.swapAt(i, i + offset)
        save()
    }

    func resetToDefault() {
        UserDefaults.standard.removeObject(forKey: key)
        places = Place.standard
        isCustomized = false
    }

    /// Asks first, since it throws away any folders the user added.
    static func confirmReset() {
        let alert = NSAlert()
        alert.messageText = "Reset Favourites to default?"
        alert.informativeText = "Folders you added will be removed, and Home, Desktop, Documents, Downloads, Pictures, Music, Movies and Applications will come back in their usual order."
        alert.addButton(withTitle: "Reset")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { shared.resetToDefault() }
    }

    private func insert(_ url: URL) {
        let url = url.normalized
        // Re-adding a standard folder brings back its own name and icon.
        let place = Place.standard.first { $0.url == url }
            ?? Place(name: url.displayName, symbol: "folder", url: url)
        places.append(place)
    }

    private func save() {
        UserDefaults.standard.set(places.map { ["path": $0.url.path, "name": $0.name, "symbol": $0.symbol] }, forKey: key)
        isCustomized = true
    }

    private static func decode(_ d: [String: String]) -> Place? {
        guard let path = d["path"] else { return nil }
        let url = URL(fileURLWithPath: path).normalized
        return Place(name: d["name"] ?? url.displayName, symbol: d["symbol"] ?? "folder", url: url)
    }
}

extension URL {
    var isDirectoryOnDisk: Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }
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
    /// Drives being ejected right now (their eject button shows a spinner).
    @Published private(set) var ejecting: Set<URL> = []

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

    /// Ejects without blocking the UI. (`NSWorkspace.unmountAndEjectDevice`
    /// is synchronous: it froze the app for the whole unmount, often a
    /// second or more.) Windows showing the drive go Home first and pending
    /// folder-size scans are dropped, so LemonFile itself doesn't keep the
    /// drive busy. If macOS refuses (e.g. a file is open), it says why.
    func eject(_ volume: Volume) {
        let url = volume.url
        guard !ejecting.contains(url) else { return }
        ejecting.insert(url)
        let prefix = url.path.hasSuffix("/") ? url.path : url.path + "/"
        let home = FileManager.default.homeDirectoryForCurrentUser
        for model in BrowserModel.all.allObjects
        where model.currentURL == url || model.currentURL.path.hasPrefix(prefix) {
            model.navigate(to: home)
        }
        FolderSizes.shared.cancelPending()
        FileManager.default.unmountVolume(at: url, options: [.allPartitionsAndEjectDisk]) { error in
            let message = error?.localizedDescription
            Task { @MainActor in
                let monitor = VolumeMonitor.shared
                monitor.ejecting.remove(url)
                monitor.refresh()
                if let message {
                    let alert = NSAlert()
                    alert.messageText = "Couldn't eject “\(volume.name)”"
                    alert.informativeText = message
                    alert.alertStyle = .warning
                    if let window = NSApp.keyWindow {
                        alert.beginSheetModal(for: window)
                    } else {
                        alert.runModal()
                    }
                }
            }
        }
    }
}
