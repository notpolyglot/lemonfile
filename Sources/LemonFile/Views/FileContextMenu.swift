import SwiftUI

/// Right-click menu shared by every view mode. With no items it acts on the
/// current folder (background click).
struct FileContextMenu: View {
    @ObservedObject var model: BrowserModel
    @ObservedObject private var catalog = AppCatalog.shared
    let items: [FileItem]
    /// Set when the menu is shown outside the SwiftUI hierarchy (the list's
    /// AppKit table, via NSHostingMenu), where there's no scene environment.
    var openWindowOverride: OpenWindowAction? = nil
    @Environment(\.openWindow) private var environmentOpenWindow
    private var openWindow: OpenWindowAction { openWindowOverride ?? environmentOpenWindow }

    var body: some View {
        if items.isEmpty { backgroundMenu } else { itemMenu }
    }

    // MARK: Item menu

    @ViewBuilder private var itemMenu: some View {
        Button("Open") { model.open(items) }
        Button("Quick Look") {
            model.selection = Set(items.map(\.id))
            QuickLookController.shared.toggle(for: model)
        }
        if items.count == 1 {
            OpenWithMenu(urls: [items[0].url])
        }
        if items.count == 1, items[0].isFolder {
            Button("Open in New Window") { openWindow(id: WindowID.browser, value: items[0].url) }
        }
        if items.count == 1, TextFileEditor.canEdit(items[0]), model.viewMode != .gallery {
            Button("Edit") { model.edit(items[0]) }
        }
        // Bundles (.app, .bundle, .photoslibrary…) open like files; this browses inside.
        if items.count == 1, items[0].isPackage {
            Button("Show Package Contents") { model.navigate(to: items[0].url) }
        }

        Divider()
        terminalItems(dir: model.workingDirectory(for: items))
        editorItems(targets: items.map(\.url))

        Divider()
        Button("Cut") { model.copyToPasteboard(items, cut: true) }
        Button("Copy") { model.copyToPasteboard(items) }
        if items.count == 1, items[0].isFolder {
            Button("Paste Into Folder") { model.paste(into: items[0].url) }
                .disabled(!model.canPaste)
        }
        Button("Duplicate") { model.duplicate(items) }
        if items.count == 1 {
            Button("Rename") { model.beginRename(items[0]) }
        }
        // "Delete" moves to the Trash (never a permanent delete; ⌘Z undoes it).
        Button("Delete", role: .destructive) { model.trash(items) }
            .keyboardShortcut(.delete, modifiers: .command)

        Divider()
        Button(items.count == 1 ? "Compress “\(items[0].name)”" : "Compress \(items.count) Items") {
            model.compress(items)
        }
        if items.count == 1, BrowserModel.isArchive(items[0]) {
            Button("Extract Here") { model.extract(items[0]) }
        }
        ShareLink(items: items.map(\.url)) {
            Label("Share…", systemImage: "square.and.arrow.up")
        }
        tagsMenu

        Divider()
        Button(items.count == 1 ? "Copy Path" : "Copy Paths") { model.copyPaths(items) }
        Button("Show in Finder") { model.revealInFinder(items) }
        if items.count == 1, items[0].isFolder {
            Button("Add to Favourites") { Favorites.shared.add(items[0].url) }
                .disabled(Favorites.shared.contains(items[0].url))
        }
        Divider()
        Button("Properties") {
            for item in items.prefix(10) { openWindow(id: WindowID.properties, value: item.url) }
        }
    }

    // MARK: Background menu

    @ViewBuilder private var backgroundMenu: some View {
        if model.isTrash {
            Button("Empty Trash…") { model.emptyTrash() }
            Divider()
        }
        Button("New Folder") { model.newFolder() }
            .disabled(model.isVirtual)
        Button("New File") { model.newFile() }
            .disabled(model.isVirtual)
        Button("Paste") { model.paste() }
            .disabled(!model.canPaste)

        Divider()
        terminalItems(dir: model.currentURL)
        editorItems(targets: [model.currentURL])

        Divider()
        Toggle("Show Hidden Files", isOn: $model.showHidden)
        Menu("View As") {
            Picker("View As", selection: $model.viewMode) {
                ForEach(BrowserModel.ViewMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
        }
        Divider()
        Button("Copy Path") { model.copyPaths([]) }
        Button("Show in Finder") { model.revealInFinder([]) }
        Button("Add to Favourites") { Favorites.shared.add(model.currentURL) }
            .disabled(model.isVirtual || Favorites.shared.contains(model.currentURL))
        Divider()
        Button("Properties") { openWindow(id: WindowID.properties, value: model.currentURL) }
    }

    // MARK: Tags

    /// Finder tags: tick to add or remove a colour on every selected item.
    @ViewBuilder private var tagsMenu: some View {
        Menu("Tags") {
            ForEach(TagColors.standard, id: \.self) { tag in
                let all = items.allSatisfy { $0.tags.contains(tag) }
                Button {
                    model.setTag(tag, on: !all, for: items)
                } label: {
                    Label {
                        Text(tag)
                    } icon: {
                        Image(systemName: all ? "checkmark.circle.fill" : "circle.fill")
                    }
                }
                .tint(TagColors.color(for: tag))
            }
        }
    }

    // MARK: Terminals & editors
    // One installed app → inline "Open in X"; several → a submenu.

    @ViewBuilder private func terminalItems(dir: URL) -> some View {
        // The default terminal (Settings → General) sits at the top level;
        // any other installed terminals go in a submenu under it.
        if let def = catalog.defaultTerminal {
            appButton("Open in \(def.name)", def) { AppCatalog.openTerminal(def, at: dir) }
            let others = catalog.terminals.filter { $0 != def }
            if !others.isEmpty {
                Menu("Open in Other Terminal") {
                    ForEach(others) { t in
                        appButton(t.name, t) { AppCatalog.openTerminal(t, at: dir) }
                    }
                }
            }
        }
    }

    @ViewBuilder private func editorItems(targets: [URL]) -> some View {
        let editors = catalog.editors
        if editors.count <= 3 {
            ForEach(editors) { e in
                appButton("Open in \(e.name)", e) { AppCatalog.open(targets, with: e) }
            }
        } else {
            Menu("Open in Editor") {
                ForEach(editors) { e in
                    appButton(e.name, e) { AppCatalog.open(targets, with: e) }
                }
            }
        }
    }

    private func appButton(_ title: String, _ app: ExternalApp, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label { Text(title) } icon: { Image(nsImage: app.menuIcon) }
        }
    }
}

/// "Open With ▸" submenu listing every app that claims the file type.
struct OpenWithMenu: View {
    let urls: [URL]

    var body: some View {
        Menu("Open With") {
            if let first = urls.first {
                let apps = AppCatalog.shared.handlers(for: first)
                ForEach(apps) { app in
                    Button {
                        AppCatalog.open(urls, with: app)
                    } label: {
                        Label { Text(app.isDefault ? "\(app.name) (default)" : app.name) }
                            icon: { Image(nsImage: app.menuIcon) }
                    }
                    if app.isDefault && apps.count > 1 { Divider() }
                }
            }
            Divider()
            Button("Other…") { AppCatalog.chooseOtherApp(for: urls) }
        }
    }
}
