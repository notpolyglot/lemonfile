import SwiftUI

/// One browser window: sidebar | file view (+ optional preview pane).
struct ContentView: View {
    @StateObject private var model: BrowserModel
    @AppStorage("sidebarWidth") private var sidebarWidth: Double = 220
    @State private var showPermissions = false
    /// Only the first window of a launch shows the first-run permissions sheet.
    private static var didOfferPermissions = false

    init(startURL: URL?) {
        let start = DemoMode.demoFolder ?? startURL ?? FileManager.default.homeDirectoryForCurrentUser
        _model = StateObject(wrappedValue: BrowserModel(url: start))
    }

    var body: some View {
        // A plain HStack instead of NavigationSplitView: on macOS 26 the split
        // view draws the sidebar as a floating inset glass panel. This gives a
        // solid, full-height sidebar with a 1px divider (see SidebarView).
        HStack(spacing: 0) {
            SidebarView(model: model)
                .frame(width: SidebarResizeHandle.clamp(sidebarWidth))
            Rectangle()
                .fill(Color(nsColor: .separatorColor))
                .frame(width: 1)
                .overlay { SidebarResizeHandle(width: $sidebarWidth) }
                .zIndex(1)
            EditableFileArea(model: model)
                .safeAreaInset(edge: .top, spacing: 0) {
                    VStack(spacing: 0) {
                        // Its own row for dragging the window.
                        TitleStrip(title: model.title)
                        HeaderBar(model: model)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // (The floating status bar is attached to the file view inside
                // EditableFileArea, so it never covers the editor pane.)
        }
        // Let the sidebar and title strip reach the top of the window, into
        // the transparent titlebar.
        .ignoresSafeArea(.container, edges: .top)
        .toolbar(removing: .title)
        .navigationTitle(model.title)
        .focusedSceneObject(model)
        .background(WindowChrome { [weak model] in model?.window = $0 })
        .task { if DemoMode.isOn { await DemoMode.run(model) } }
        .onAppear {
            if !Self.didOfferPermissions, PermissionsManager.shared.shouldShowOnboarding {
                Self.didOfferPermissions = true
                showPermissions = true
            }
        }
        .sheet(isPresented: $model.showQuickOpen) { QuickOpenView(model: model) }
        .sheet(isPresented: $showPermissions, onDismiss: {
            PermissionsManager.shared.markOnboardingShown()
            model.reload()
        }) {
            PermissionsOnboarding { showPermissions = false }
        }
        .onCopyCommand { model.selectedItems.map { NSItemProvider(object: $0.url as NSURL) } }
        .onCutCommand {
            model.copyToPasteboard(model.selectedItems, cut: true)
            return model.selectedItems.map { NSItemProvider(object: $0.url as NSURL) }
        }
        .onPasteCommand(of: [.fileURL]) { _ in model.paste() }
        .alert("Something went wrong", isPresented: Binding(
            get: { model.alertMessage != nil },
            set: { if !$0 { model.alertMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.alertMessage ?? "")
        }
    }
}

/// Picks the right file view for the current mode and handles error/loading states.
struct FileArea: View {
    @ObservedObject var model: BrowserModel

    var body: some View {
        let items = model.displayItems
        Group {
            if let error = model.loadError {
                ContentUnavailableView {
                    Label(model.isTrash ? "Can't Open the Trash" : "Can't Open Folder", systemImage: "lock")
                } description: {
                    Text(model.isTrash || error.localizedCaseInsensitiveContains("permission")
                         ? "macOS needs Full Disk Access to show this. Turn it on in Settings → Permissions."
                         : error)
                } actions: {
                    if model.isTrash || error.localizedCaseInsensitiveContains("permission") {
                        SettingsLink { Text("Open Settings…") }
                    }
                }
            } else if model.isSlowLoading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // Empty folders use the same view (e.g. the striped list) with no rows.
                switch model.viewMode {
                case .list: FileListView(model: model, items: items)
                case .grid: FileGridView(model: model, items: items)
                case .gallery: GalleryView(model: model, items: items)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
