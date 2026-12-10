import SwiftUI

/// ⌘, — General (default terminal/editor) and Permissions tabs.
struct SettingsView: View {
    var body: some View {
        TabView {
            AppsSettings()
                .tabItem { Label("General", systemImage: "gearshape") }
            PermissionsPanel()
                .padding(20)
                .frame(width: 560)
                .tabItem { Label("Permissions", systemImage: "lock.shield") }
        }
    }
}

/// Default terminal and editor used by shortcuts and the ⋯ menu.
private struct AppsSettings: View {
    @ObservedObject private var catalog = AppCatalog.shared
    @AppStorage("defaultTerminal") private var terminal = ""
    @AppStorage("defaultEditor") private var editor = ""
    @AppStorage(EditorPosition.storageKey) private var editorPosition = EditorPosition.bottom.rawValue
    @ObservedObject private var favorites = Favorites.shared
    @AppStorage(BrowserModel.confirmTrashKey) private var confirmTrash = true
    @AppStorage(BrowserModel.confirmMoveKey) private var confirmMove = true

    var body: some View {
        Form {
            Section {
                Picker("Default terminal", selection: $terminal) {
                    Text("Automatic").tag("")
                    ForEach(catalog.terminals) { Text($0.name).tag($0.bundleID) }
                }
                Picker("Default editor", selection: $editor) {
                    Text("Automatic").tag("")
                    ForEach(catalog.editors) { Text($0.name).tag($0.bundleID) }
                }
            } footer: {
                Text("Found \(catalog.terminals.count) terminal(s) and \(catalog.editors.count) editor(s). “Automatic” uses the first one found.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Picker("Open text editor at", selection: $editorPosition) {
                    ForEach(EditorPosition.allCases) { Text($0.title).tag($0.rawValue) }
                }
            } footer: {
                Text("Right-click a text file → Edit (⌘E) opens it in a pane next to your files. It fills the file area when the window is too small to split.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Ask before deleting", isOn: $confirmTrash)
                Toggle("Ask before moving dragged files", isOn: $confirmMove)
            } footer: {
                Text("Deleting applies to ⌫, ⌘⌫, “Delete” and dropping onto the Trash; deleted items go to the Trash. Moving applies to drag and drop (copies, ⌥-drags and Cut/Paste don't ask). Both can be undone with ⌘Z.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("Sidebar favourites") {
                    Button("Reset to Default…") { Favorites.confirmReset() }
                        .disabled(!favorites.isCustomized)
                }
            } footer: {
                Text("Drag folders into Favourites or right-click a folder → Add to Favourites. Right-click a favourite to move or remove it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .onAppear { catalog.refresh() }
    }
}
