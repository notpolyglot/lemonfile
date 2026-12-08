import SwiftUI

/// Recents, favourite folders, user bookmarks, mounted drives and Trash, drawn with custom rows in the
/// macOS 26 Finder style: the selected row gets a soft grey pill with an
/// accent-coloured icon and label, not a solid accent fill.
struct SidebarView: View {
    @ObservedObject var model: BrowserModel
    @ObservedObject private var bookmarks = Bookmarks.shared
    @ObservedObject private var volumes = VolumeMonitor.shared
    @State private var bookmarkDropTargeted = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 1) {
                // Recents sits on its own above the folders.
                row("Recents", symbol: "clock", url: BrowserModel.recentsURL, acceptsDrops: false)
                    .padding(.top, 8)

                SidebarHeader("Favourites")
                ForEach(Place.standard) { place in
                    row(place.name, symbol: place.symbol, url: place.url)
                        .contextMenu { folderMenu(place.url) }
                }

                SidebarHeader("Bookmarks")
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(DemoMode.isOn ? DemoMode.demoBookmarks : bookmarks.urls, id: \.self) { url in
                        row(url.displayName, symbol: "folder", url: url)
                            .contextMenu {
                                folderMenu(url)
                                Divider()
                                Button("Remove from Sidebar") { bookmarks.remove(url) }
                            }
                    }
                    if !DemoMode.isOn && bookmarks.urls.isEmpty {
                        Text("Drag folders here")
                            .font(.callout)
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Color.accentColor, lineWidth: 2)
                        .opacity(bookmarkDropTargeted ? 1 : 0)
                )
                .dropDestination(for: URL.self) { urls, _ in
                    for url in urls {
                        var isDir: ObjCBool = false
                        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                            bookmarks.add(url)
                        }
                    }
                    return true
                } isTargeted: { bookmarkDropTargeted = $0 }

                SidebarHeader("Devices")
                ForEach(DemoMode.isOn ? Self.demoVolumes : volumes.volumes) { vol in
                    row(vol.name, symbol: vol.isInternal ? "internaldrive" : "externaldrive", url: vol.url) {
                        if vol.isEjectable {
                            Button { volumes.eject(vol) } label: { Image(systemName: "eject") }
                                .buttonStyle(.borderless)
                                .help("Eject \(vol.name)")
                        }
                    }
                    .contextMenu { folderMenu(vol.url) }
                }
            
                // Trash on its own at the bottom.
                Divider().padding(.vertical, 8).padding(.horizontal, 10)
                row("Trash", symbol: "trash", url: BrowserModel.trashURL)
                    .contextMenu {
                        Button("Empty Trash…") { model.emptyTrash() }
                    }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
        .scrollIndicators(.never)
    }

    /// Generic drive list for screenshots (hides the user's real volume names).
    private static let demoVolumes = [
        VolumeMonitor.Volume(name: "Macintosh HD", url: URL(fileURLWithPath: "/"), isEjectable: false, isInternal: true)
    ]

    private func row(_ title: String, symbol: String, url: URL, acceptsDrops: Bool = true,
                     @ViewBuilder trailing: () -> some View = { EmptyView() }) -> some View {
        SidebarRow(title: title, symbol: symbol, isSelected: model.currentURL == url, trailing: trailing()) {
            model.navigate(to: url)
        }
        // Drop files on a sidebar folder to move them there (Trash = move to Trash).
        .modifier(SidebarDropTarget(model: model, url: url, enabled: acceptsDrops))
    }

    @ViewBuilder
    private func folderMenu(_ url: URL) -> some View {
        if let term = AppCatalog.shared.defaultTerminal {
            Button("Open in \(term.name)") { AppCatalog.openTerminal(term, at: url) }
        }
        if let editor = AppCatalog.shared.defaultEditor {
            Button("Open in \(editor.name)") { AppCatalog.open([url], with: editor) }
        }
        Button("Copy Path") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url.path, forType: .string)
        }
    }
}

private struct SidebarHeader: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.top, 14)
            .padding(.bottom, 4)
    }
}

private struct SidebarRow<Trailing: View>: View {
    let title: String
    let symbol: String
    let isSelected: Bool
    let trailing: Trailing
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .frame(width: 22)
                .foregroundStyle(isSelected ? Color.accentColor : .primary)
            Text(title)
                .font(.system(size: 13.5))
                .foregroundStyle(isSelected ? Color.accentColor : .primary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            trailing
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(isSelected ? 0.10 : hovering ? 0.05 : 0))
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .onHover { hovering = $0 }
        .help(title)
    }
}

/// Drop target for a sidebar row, with a highlight while dragging over it.
private struct SidebarDropTarget: ViewModifier {
    @ObservedObject var model: BrowserModel
    let url: URL
    let enabled: Bool
    @State private var targeted = false

    func body(content: Content) -> some View {
        if enabled {
            content
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.accentColor.opacity(targeted ? 0.25 : 0))
                )
                .dropDestination(for: URL.self) { urls, _ in
                    model.drop(urls, into: url)
                } isTargeted: { targeted = $0 }
        } else {
            content
        }
    }
}
