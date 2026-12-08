import SwiftUI

/// One browser window: sidebar | file view (+ optional preview pane).
struct ContentView: View {
    @StateObject private var model: BrowserModel
    @State private var columns: NavigationSplitViewVisibility = .all
    @State private var showPermissions = false
    /// Only the first window of a launch shows the first-run permissions sheet.
    private static var didOfferPermissions = false

    /// Space the close/minimise/zoom buttons need when the sidebar is hidden.
    static let trafficLightsWidth: CGFloat = 70

    init(startURL: URL?) {
        let start = DemoMode.demoFolder ?? startURL ?? FileManager.default.homeDirectoryForCurrentUser
        _model = StateObject(wrappedValue: BrowserModel(url: start))
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            SidebarView(model: model)
                .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 320)
                .toolbar(removing: .sidebarToggle)
        } detail: {
            EditableFileArea(model: model)
                .safeAreaInset(edge: .top, spacing: 0) {
                    HeaderBar(
                        model: model,
                        // Sidebar hidden → the traffic lights sit over the file area.
                        leadingInset: columns == .detailOnly ? Self.trafficLightsWidth : 0,
                        toggleSidebar: {
                            withAnimation { columns = columns == .detailOnly ? .all : .detailOnly }
                        }
                    )
                }
                // Let the header (and the content scrolling under it) reach the
                // top of the window, into the transparent titlebar.
                .ignoresSafeArea(.container, edges: .top)
                // (The floating status bar is attached to the file view inside
                // EditableFileArea, so it never covers the editor pane.)
        }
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

/// Picks the right file view for the current mode and handles empty/error states.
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
            } else if items.isEmpty && model.isLoaded {
                ContentUnavailableView(
                    !model.searchText.isEmpty ? "No Results"
                        : model.isRecents ? "No Recent Files" : model.isTrash ? "Trash Is Empty" : "Folder Is Empty",
                    systemImage: !model.searchText.isEmpty ? "magnifyingglass"
                        : model.isRecents ? "clock" : model.isTrash ? "trash" : "folder"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .contextMenu { FileContextMenu(model: model, items: []) }
            } else {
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
