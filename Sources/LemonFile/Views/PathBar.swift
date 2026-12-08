import SwiftUI

/// Clickable breadcrumb of the current location.
/// Click the empty part of the bar (or ⌘L) to type a path instead.
struct PathBar: View {
    @ObservedObject var model: BrowserModel
    @State private var text = ""
    @FocusState private var focused: Bool

    private struct Segment: Identifiable {
        let id: Int
        let url: URL
        let name: String
        let symbol: String?
    }

    private static let maxVisible = 6

    private var segments: [Segment] {
        if model.isRecents {
            return [Segment(id: 0, url: BrowserModel.recentsURL, name: "Recents", symbol: "clock")]
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.normalized
        var chain: [URL] = []
        var u = model.currentURL
        while true {
            chain.insert(u, at: 0)
            let parts = u.pathComponents
            let isVolumeRoot = parts.count == 3 && parts[1] == "Volumes"
            if u.path == "/" || u == home || isVolumeRoot { break }
            u = u.deletingLastPathComponent().normalized
        }
        return chain.enumerated().map { i, url in
            let parts = url.pathComponents
            if url == BrowserModel.trashURL {
                return Segment(id: i, url: url, name: "Trash", symbol: "trash")
            } else if url == home {
                return Segment(id: i, url: url, name: "Home", symbol: "house")
            } else if url.path == "/" {
                return Segment(id: i, url: url, name: url.displayName, symbol: "internaldrive")
            } else if parts.count == 3 && parts[1] == "Volumes" {
                return Segment(id: i, url: url, name: url.displayName, symbol: "externaldrive")
            }
            return Segment(id: i, url: url, name: url.displayName, symbol: nil)
        }
    }

    var body: some View {
        Group {
            if model.isEditingLocation {
                TextField("Location", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onSubmit { model.go(toPath: text) }
                    .onExitCommand { model.isEditingLocation = false }
                    .onAppear {
                        text = model.currentURL.path
                        focused = true
                    }
                    .onChange(of: focused) { _, isFocused in
                        if !isFocused { model.isEditingLocation = false }
                    }
            } else {
                // Show as many trailing folders as fit the width the header bar
                // gives us; the rest collapse into "…".
                HStack(spacing: 0) {
                    ViewThatFits(in: .horizontal) {
                        ForEach([Self.maxVisible, 4, 3, 2, 1], id: \.self) { n in
                            crumbs(maxVisible: n)
                        }
                        // Even the current folder alone doesn't fit (very long
                        // name): let its name truncate instead of overflowing.
                        crumbs(maxVisible: 1, truncating: true)
                    }
                    Spacer(minLength: 0)
                }
                .clipped()
                .padding(.horizontal, 4)
                .frame(height: 26)
                .contentShape(Rectangle())
                // Like Windows: click the empty part of the bar to type a path.
                // (Clicking a folder name still goes to that folder.)
                .onTapGesture { model.isEditingLocation = true }
                .help("Click to type a location (⌘L)")
            }
        }
        .frame(minWidth: 60, maxWidth: .infinity)
    }

    @ViewBuilder
    private func crumbs(maxVisible: Int, truncating: Bool = false) -> some View {
        if truncating {
            crumbRow(maxVisible: maxVisible)
        } else {
            crumbRow(maxVisible: maxVisible).fixedSize()
        }
    }

    private func crumbRow(maxVisible: Int) -> some View {
        let all = segments
        let visible = all.suffix(maxVisible)
        let hidden = all.dropLast(visible.count)
        return HStack(spacing: 0) {
            if let lastHidden = hidden.last {
                CrumbButton(title: "…", symbol: nil, isCurrent: false) {
                    model.navigate(to: lastHidden.url)
                }
                .help(lastHidden.url.path)
                separator
            }
            ForEach(visible) { seg in
                CrumbButton(title: seg.name, symbol: seg.symbol, isCurrent: seg.id == all.last?.id) {
                    model.navigate(to: seg.url)
                }
                .dropDestination(for: URL.self) { urls, _ in
                    model.drop(urls, into: seg.url)
                }
                if seg.id != all.last?.id { separator }
            }
        }
    }

    private var separator: some View {
        Text("/")
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 1)
    }
}

private struct CrumbButton: View {
    let title: String
    let symbol: String?
    let isCurrent: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
                    .fontWeight(isCurrent ? .semibold : .regular)
                    .lineLimit(1)
            }
            .foregroundStyle(isCurrent ? .primary : .secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(hovering ? Color.primary.opacity(0.08) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
