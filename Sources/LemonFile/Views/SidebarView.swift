import SwiftUI

/// Recents, customisable favourite folders, mounted drives and Trash, drawn with custom rows in the
/// macOS 26 Finder style: the selected row gets a soft grey pill with an
/// accent-coloured icon and label, not a solid accent fill. The sidebar is a
/// solid full-height column (not NavigationSplitView's floating panel) whose
/// shade changes when the window loses focus.
struct SidebarView: View {
    @ObservedObject var model: BrowserModel
    @ObservedObject private var favorites = Favorites.shared
    @ObservedObject private var volumes = VolumeMonitor.shared
    @State private var favoritesDropTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            // The traffic lights sit in this row; it drags the window like the
            // TitleStrip next to it.
            Color.clear
                .frame(height: TitleStrip.height)
                .contentShape(Rectangle())
                .gesture(WindowDragGesture())
                .onTapGesture(count: 2) { NSApp.keyWindow?.zoom(nil) }
            list
        }
        .frame(maxHeight: .infinity)
        .background(SidebarBackground())
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 1) {
                // Recents sits on its own above the folders.
                row("Recents", symbol: "clock", url: BrowserModel.recentsURL, acceptsDrops: false)
                    .padding(.top, 8)
                AirDropRow()

                // The heading is part of the drop area, so folders can be dropped on it too.
                VStack(alignment: .leading, spacing: 1) {
                    SidebarHeader("Favourites")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .contextMenu { favoritesMenu }
                    ForEach(DemoMode.isOn ? DemoMode.demoFavorites : favorites.places) { place in
                        row(place.name, symbol: place.symbol, url: place.url)
                            .contextMenu {
                                folderMenu(place.url)
                                Divider()
                                Button("Move Up") { favorites.move(place.url, by: -1) }
                                    .disabled(!favorites.canMove(place.url, by: -1))
                                Button("Move Down") { favorites.move(place.url, by: 1) }
                                    .disabled(!favorites.canMove(place.url, by: 1))
                                Button("Remove from Favourites") { favorites.remove(place.url) }
                                Divider()
                                favoritesMenu
                            }
                    }
                    if !DemoMode.isOn && favorites.places.isEmpty {
                        Text("Drag folders here")
                            .font(.callout)
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Color.accentColor, lineWidth: 2)
                        .opacity(favoritesDropTargeted ? 1 : 0)
                )
                .dropDestination(for: URL.self) { urls, _ in
                    for url in urls where url.isDirectoryOnDisk { favorites.add(url) }
                    return true
                } isTargeted: { favoritesDropTargeted = $0 }

                SidebarHeader("Devices")
                ForEach(DemoMode.isOn ? Self.demoVolumes : volumes.volumes) { vol in
                    row(vol.name, symbol: vol.isInternal ? "internaldrive" : "externaldrive", url: vol.url) {
                        if volumes.ejecting.contains(vol.url) {
                            ProgressView()
                                .controlSize(.small)
                                .help("Ejecting \(vol.name)…")
                        } else if vol.isEjectable {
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

    /// Add / reset actions for the Favourites section (header and row menus).
    @ViewBuilder
    private var favoritesMenu: some View {
        Button("Add Folder…") { chooseFavorite() }
        Button("Reset Favourites to Default…") { Favorites.confirmReset() }
            .disabled(!favorites.isCustomized)
    }

    private func chooseFavorite() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Add to Favourites"
        guard panel.runModal() == .OK else { return }
        panel.urls.forEach(favorites.add)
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

private enum SidebarColors {
    /// Finder's selected-row colours, sampled from a macOS 26 Finder window.
    /// Dark: #07A3FF label on a solid #363636 pill. Light: system accent on a
    /// light grey pill. When the window isn't focused the label goes grey, like Finder.
    static let selectedTint = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 7/255, green: 163/255, blue: 255/255, alpha: 1)
            : .controlAccentColor
    }
    static let selectedFill = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 54/255, green: 54/255, blue: 54/255, alpha: 1)
            : NSColor(srgbRed: 214/255, green: 214/255, blue: 214/255, alpha: 1)
    }
}

private struct SidebarRow<Trailing: View>: View {
    let title: String
    let symbol: String
    let isSelected: Bool
    let trailing: Trailing
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.appearsActive) private var appearsActive

    private var labelColor: Color {
        guard isSelected else { return .primary }
        return appearsActive ? Color(nsColor: SidebarColors.selectedTint) : .secondary
    }

    private var rowFill: Color {
        if isSelected { return Color(nsColor: SidebarColors.selectedFill) }
        return Color.primary.opacity(hovering ? 0.05 : 0)
    }

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .frame(width: 22)
                .foregroundStyle(labelColor)
            Text(title)
                .font(.system(size: 13.5))
                .foregroundStyle(labelColor)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            trailing
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(rowFill)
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

/// Solid sidebar fill. Like Finder, it changes shade when the window isn't
/// focused. Active matches Finder's sidebar (#232323 in dark mode).
private struct SidebarBackground: View {
    @Environment(\.appearsActive) private var appearsActive

    private static let active = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 35/255, green: 35/255, blue: 35/255, alpha: 1)
            : NSColor(srgbRed: 232/255, green: 232/255, blue: 232/255, alpha: 1)
    }
    private static let inactive = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 44/255, green: 44/255, blue: 44/255, alpha: 1)
            : NSColor(srgbRed: 244/255, green: 244/255, blue: 244/255, alpha: 1)
    }

    var body: some View {
        Rectangle()
            .fill(Color(nsColor: appearsActive ? Self.active : Self.inactive))
            .ignoresSafeArea()
    }
}

/// Invisible grab area over the sidebar's 1px divider: drag to resize the
/// sidebar (200–320pt, saved as `sidebarWidth`).
struct SidebarResizeHandle: View {
    @Binding var width: Double
    @State private var startWidth: Double?

    static let minWidth: Double = 200
    static let maxWidth: Double = 320
    static func clamp(_ w: Double) -> Double { min(max(w, minWidth), maxWidth) }

    var body: some View {
        Color.clear
            .frame(width: 8)
            .contentShape(Rectangle())
            .pointerStyle(.columnResize)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        let start = startWidth ?? Self.clamp(width)
                        startWidth = start
                        width = Self.clamp(start + value.translation.width)
                    }
                    .onEnded { _ in startWidth = nil }
            )
    }
}

/// AirDrop, like Finder's sidebar. Finder's AirDrop page is private, so
/// clicking opens the system AirDrop window (the same one Finder's Go → AirDrop
/// shows), and dropping files on the row sends them with the AirDrop share sheet.
private struct AirDropRow: View {
    @State private var targeted = false

    static let airDropApp = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app/Contents/Applications/AirDrop.app")

    var body: some View {
        SidebarRow(title: "AirDrop", symbol: "dot.radiowaves.up.forward", isSelected: false, trailing: EmptyView()) {
            Self.openAirDropWindow()
        }
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.accentColor.opacity(targeted ? 0.25 : 0))
        )
        .dropDestination(for: URL.self) { urls, _ in
            Self.send(urls)
        } isTargeted: { targeted = $0 }
        .contextMenu {
            Button("Open AirDrop Window") { Self.openAirDropWindow() }
        }
    }

    static func openAirDropWindow() {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: airDropApp, configuration: config) { _, error in
            if error != nil {
                Task { @MainActor in NSSound.beep() }
            }
        }
    }

    /// Sends files with the system AirDrop sheet. Returns false if AirDrop is
    /// unavailable (e.g. Wi-Fi or Bluetooth is off).
    @discardableResult
    static func send(_ urls: [URL]) -> Bool {
        let files = urls.filter(\.isFileURL)
        guard !files.isEmpty,
              let service = NSSharingService(named: .sendViaAirDrop),
              service.canPerform(withItems: files) else {
            NSSound.beep()
            return false
        }
        service.perform(withItems: files)
        return true
    }
}
