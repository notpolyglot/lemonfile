import SwiftUI

/// Explains folder permissions and lets the user grant them: Full Disk
/// Access (one switch, recommended) or the per-folder prompts. Shown once on
/// first launch, and in Settings → Permissions.
struct PermissionsPanel: View {
    @ObservedObject private var permissions = PermissionsManager.shared
    /// Re-check Full Disk Access while the panel is visible, so the ✓ appears
    /// as soon as the user flips the switch in System Settings.
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            optionCard(
                title: "Full Disk Access",
                badge: "Recommended",
                text: "One switch covers everything: Desktop, Documents, Downloads, external and network drives, and protected folders like Mail. No more prompts.",
                status: permissions.hasFullDiskAccess ? "Granted" : "Not granted",
                granted: permissions.hasFullDiskAccess
            ) {
                Button("Open System Settings") { permissions.openFullDiskAccessSettings() }
                    .buttonStyle(.glassProminent)
                Button("Show LemonFile in Finder") { permissions.revealApp() }
                    .buttonStyle(.glass)
                    .help("If LemonFile isn't in the list, drag it in or click + and choose it")
            }

            optionCard(
                title: "Ask for each folder",
                badge: nil,
                text: "Shows the standard macOS prompts for Desktop, Documents and Downloads now, one after another, so you aren't interrupted later.",
                status: nil,
                granted: false
            ) {
                Button(permissions.isAsking ? "Asking…" : "Ask Now") { permissions.askForFolders() }
                    .buttonStyle(.glass)
                    .disabled(permissions.isAsking || permissions.hasFullDiskAccess)
                HStack(spacing: 12) {
                    ForEach(PermissionsManager.folders) { folder in
                        folderBadge(folder)
                    }
                }
            }

            if permissions.folderStatus.values.contains(.denied) {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                    Text("A folder was denied. Turn it back on in System Settings → Privacy & Security → Files & Folders.")
                        .font(.callout)
                    Button("Open") { permissions.openFilesAndFoldersSettings() }
                        .buttonStyle(.link)
                }
            }
        }
        .onAppear { permissions.refresh() }
        .onReceive(timer) { _ in permissions.refresh() }
    }

    private func optionCard<Actions: View>(
        title: String, badge: String?, text: String, status: String?, granted: Bool,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(title).font(.headline)
                if let badge {
                    Text(badge)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.accentColor.opacity(0.18)))
                        .foregroundStyle(Color.accentColor)
                }
                Spacer()
                if let status {
                    Label(status, systemImage: granted ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(granted ? Color.green : Color.secondary)
                        .font(.callout)
                }
            }
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) { actions() }
                .padding(.top, 2)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.05)))
    }

    private func folderBadge(_ folder: PermissionsManager.ProtectedFolder) -> some View {
        let status = permissions.folderStatus[folder.name] ?? .unknown
        let (symbol, color): (String, Color) = switch status {
        case .granted: ("checkmark.circle.fill", .green)
        case .denied: ("xmark.circle.fill", .red)
        case .unknown: ("circle.dashed", .secondary)
        }
        return Label(folder.name, systemImage: symbol)
            .font(.callout)
            .foregroundStyle(color)
    }
}

/// First-launch sheet wrapping the panel.
struct PermissionsOnboarding: View {
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Welcome to LemonFile").font(.title2.weight(.semibold))
                    Text("macOS protects some of your folders. Choose how LemonFile can open them.")
                        .foregroundStyle(.secondary)
                }
            }
            PermissionsPanel()
            HStack {
                Text("You can change this any time in Settings (⌘,).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Continue", action: onDone)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 560)
    }
}
