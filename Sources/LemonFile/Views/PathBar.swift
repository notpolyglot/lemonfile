import SwiftUI

/// Clickable breadcrumb of the current location.
/// Click the empty part of the bar (or ⌘L) to type a path instead.
struct PathBar: View {
    @ObservedObject var model: BrowserModel
    @State private var text = ""
    @FocusState private var focused: Bool

    private struct Segment: Identifiable {
        /// Stable across navigation (going into a subfolder keeps the
        /// parents' crumb views instead of rebuilding them).
        var id: URL { url }
        let url: URL
        let name: String
        let symbol: String?
    }

    private static let maxVisible = 6

    private var segments: [Segment] {
        if model.isRecents {
            return [Segment(url: BrowserModel.recentsURL, name: "Recents", symbol: "clock")]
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
        return chain.map { url in
            let parts = url.pathComponents
            if url == BrowserModel.trashURL {
                return Segment(url: url, name: "Trash", symbol: "trash")
            } else if url == home {
                return Segment(url: url, name: "Home", symbol: "house")
            } else if url.path == "/" {
                return Segment(url: url, name: url.displayName, symbol: "internaldrive")
            } else if parts.count == 3 && parts[1] == "Volumes" {
                return Segment(url: url, name: url.displayName, symbol: "externaldrive")
            }
            return Segment(url: url, name: url.displayName, symbol: nil)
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
                // One set of crumbs; CrumbLayout shows as many trailing
                // folders as fit and collapses the rest into "…". (This used to
                // be a ViewThatFits with six candidate rows, rebuilt on every
                // folder change: each with its own buttons and drop targets.)
                let all = segments
                HStack(spacing: 0) {
                    CrumbLayout(maxVisible: Self.maxVisible) {
                        parentsMenu(all)
                        ForEach(all) { seg in
                            HStack(spacing: 0) {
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

    /// "…": shown when leading folders don't fit. Lists every folder above
    /// the current one, so you can jump to any of them.
    private func parentsMenu(_ all: [Segment]) -> some View {
        HStack(spacing: 0) {
            Menu {
                ForEach(all.dropLast().reversed()) { seg in
                    Button(seg.name) { model.navigate(to: seg.url) }
                }
            } label: {
                Text("…").foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Folders above this one")
            separator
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

/// Lays out path crumbs in one pass: subview 0 is the "…" menu, the rest are
/// crumbs (each with its trailing separator). Shows as many trailing crumbs as
/// fit (at most `maxVisible`), with "…" in front when any are hidden. If even
/// the current folder alone doesn't fit, its name is truncated. Hidden
/// subviews are placed off-screen at zero size (the bar clips).
struct CrumbLayout: Layout {
    var maxVisible = 6

    private struct Plan {
        var showEllipsis = false
        var firstVisible = 0
        var lastWidth: CGFloat? = nil
        var width: CGFloat = 0
    }

    private func plan(_ available: CGFloat, _ subviews: Subviews) -> Plan {
        guard subviews.count > 1 else { return Plan() }
        let crumbs = subviews.dropFirst()
        let widths = crumbs.map { $0.sizeThatFits(.unspecified).width }
        let n = widths.count
        let total = widths.reduce(0, +)
        if n <= maxVisible, total <= available {
            return Plan(showEllipsis: false, firstVisible: 0, width: total)
        }
        let ellipsis = subviews[subviews.startIndex].sizeThatFits(.unspecified).width
        var used = ellipsis
        var first = n
        while first > 0, n - first < maxVisible, used + widths[first - 1] <= available {
            first -= 1
            used += widths[first]
        }
        if first == n {
            // Not even the current folder fits: truncate it.
            let last = max(0, available - (n > 1 ? ellipsis : 0))
            return Plan(showEllipsis: n > 1, firstVisible: n - 1, lastWidth: last, width: available)
        }
        return Plan(showEllipsis: first > 0, firstVisible: first,
                    width: first > 0 ? used : used - ellipsis)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let p = plan(proposal.width ?? .infinity, subviews)
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        return CGSize(width: p.width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let p = plan(bounds.width, subviews)
        let hidden = CGPoint(x: -100_000, y: bounds.midY)
        var x = bounds.minX
        for (i, sub) in subviews.enumerated() {
            let crumbIndex = i - 1
            let visible = i == 0 ? p.showEllipsis : crumbIndex >= p.firstVisible
            guard visible else {
                sub.place(at: hidden, anchor: .leading, proposal: .zero)
                continue
            }
            var size = sub.sizeThatFits(.unspecified)
            if crumbIndex == subviews.count - 2, let w = p.lastWidth { size.width = w }
            sub.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading,
                      proposal: ProposedViewSize(width: size.width, height: size.height))
            x += size.width
        }
    }
}
