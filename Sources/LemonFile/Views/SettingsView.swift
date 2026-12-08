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
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .onAppear { catalog.refresh() }
    }
}
