import SwiftUI

/// ⌘, — choose the default terminal and editor used by shortcuts and toolbar.
struct SettingsView: View {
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
