import SwiftUI

/// "Properties" window (⌘I or right-click → Properties), modelled on
/// GNOME / Windows: General · Permissions · Metadata tabs.
struct PropertiesView: View {
    @StateObject private var model: PropertiesModel

    init(url: URL) {
        _model = StateObject(wrappedValue: PropertiesModel(url: url))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let error = model.loadError {
                ContentUnavailableView("Can't Read Properties", systemImage: "exclamationmark.triangle",
                                       description: Text(error))
            } else {
                TabView {
                    GeneralTab(model: model).tabItem { Text("General") }
                    PermissionsTab(model: model).tabItem { Text("Permissions") }
                    MetadataTab(model: model).tabItem { Text("Metadata") }
                }
                .padding([.horizontal, .bottom], 12)
            }
        }
        // Fixed size + DialogWindowStyle → floats in tiling window managers.
        .frame(width: 480, height: 620)
        .navigationTitle("\(model.name) Properties")
        .background(DialogWindowStyle())
    }

    private var header: some View {
        HStack(spacing: 14) {
            ThumbnailView(url: model.url, size: 128, framed: false)
                .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text(model.name)
                    .font(.title3.weight(.semibold))
                    .textSelection(.enabled)
                    .lineLimit(2)
                Text(model.general.first?.value ?? "")
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(16)
    }
}

// MARK: - General

private struct GeneralTab: View {
    @ObservedObject var model: PropertiesModel

    var body: some View {
        Form {
            Section {
                ForEach(model.general.dropFirst()) { FieldRow(field: $0) }
                if let stats = model.folderStats { folderRows(stats) }
                if let app = model.defaultApp {
                    LabeledContent("Opens with") {
                        HStack(spacing: 6) {
                            Image(nsImage: app.menuIcon)
                            Text(app.name)
                        }
                    }
                }
            }
            Section("Dates") {
                ForEach(model.dates) { FieldRow(field: $0) }
            }
            Section {
                HStack {
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([model.url])
                    }
                    Button("Copy Path") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(model.url.path, forType: .string)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private func folderRows(_ s: PropertiesModel.FolderStats) -> some View {
        LabeledContent("Contents") {
            HStack(spacing: 6) {
                if !s.done { ProgressView().controlSize(.small) }
                Text("\(s.files.formatted()) files, \(s.folders.formatted()) folders")
                    .textSelection(.enabled)
            }
        }
        LabeledContent("Size") {
            Text(PropertiesModel.bytes(s.bytes, exact: true) + (s.done ? "" : "…"))
                .textSelection(.enabled)
        }
        LabeledContent("Size on disk") {
            Text(PropertiesModel.bytes(s.allocated, exact: true) + (s.done ? "" : "…"))
                .textSelection(.enabled)
        }
    }
}

// MARK: - Permissions

private struct PermissionsTab: View {
    @ObservedObject var model: PropertiesModel

    var body: some View {
        let p = model.permissions
        Form {
            Section {
                LabeledContent("Owner", value: p.owner)
                LabeledContent("Group", value: p.group)
                LabeledContent("Locked", value: p.locked ? "Yes" : "No")
            }
            Section("Access") {
                Grid(alignment: .center, horizontalSpacing: 24, verticalSpacing: 8) {
                    GridRow {
                        Text("").gridColumnAlignment(.leading)
                        Text("Read").foregroundStyle(.secondary)
                        Text("Write").foregroundStyle(.secondary)
                        Text("Execute").foregroundStyle(.secondary)
                    }
                    accessRow("Owner", p, shift: 6)
                    accessRow("Group", p, shift: 3)
                    accessRow("Everyone", p, shift: 0)
                }
                .frame(maxWidth: .infinity)
                LabeledContent("Mode") {
                    Text("\(p.symbolic)  (\(p.octal))")
                        .font(.body.monospaced())
                        .textSelection(.enabled)
                }
            }
            if !model.advanced.isEmpty {
                Section("Advanced") {
                    ForEach(model.advanced) { FieldRow(field: $0) }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func accessRow(_ who: String, _ p: PropertiesModel.Permissions, shift: Int) -> some View {
        GridRow {
            Text(who).gridColumnAlignment(.leading)
            check(p.has(0o4 << shift))
            check(p.has(0o2 << shift))
            check(p.has(0o1 << shift))
        }
    }

    private func check(_ on: Bool) -> some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(on ? Color.accentColor : Color.secondary.opacity(0.5))
    }
}

// MARK: - Metadata

private struct MetadataTab: View {
    @ObservedObject var model: PropertiesModel
    @State private var filter = ""

    private var sections: [PropertiesModel.MetadataSection] {
        guard !filter.isEmpty else { return model.metadata }
        return model.metadata.compactMap { s in
            let f = s.fields.filter {
                $0.label.localizedCaseInsensitiveContains(filter) || $0.value.localizedCaseInsensitiveContains(filter)
            }
            return f.isEmpty ? nil : PropertiesModel.MetadataSection(title: s.title, fields: f)
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            TextField("Filter metadata", text: $filter)
                .textFieldStyle(.roundedBorder)
                .padding(.top, 8)
            if model.metadata.isEmpty {
                ContentUnavailableView("No Metadata", systemImage: "tag",
                                       description: Text("Spotlight has nothing indexed for this item."))
            } else {
                Form {
                    ForEach(sections) { section in
                        Section(section.title) {
                            ForEach(section.fields) { FieldRow(field: $0) }
                        }
                    }
                }
                .formStyle(.grouped)
            }
        }
    }
}

/// Label/value row with selectable text and a "Copy" context menu.
private struct FieldRow: View {
    let field: PropertiesModel.Field

    var body: some View {
        LabeledContent(field.label) {
            Text(field.value)
                .textSelection(.enabled)
                .multilineTextAlignment(.trailing)
                .lineLimit(6)
        }
        .contextMenu {
            Button("Copy Value") { copy(field.value) }
            Button("Copy “\(field.label): …”") { copy("\(field.label): \(field.value)") }
        }
    }

    private func copy(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }
}
