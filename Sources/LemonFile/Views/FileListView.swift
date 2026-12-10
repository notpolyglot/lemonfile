import AppKit
import SwiftUI

/// Details list: Name · Date modified · Type · Size, sortable by clicking a
/// column header. Folders accept drops; names show Finder tags and git status;
/// folder sizes fill in in the background.
struct FileListView: View {
    @ObservedObject var model: BrowserModel
    let items: [FileItem]

    private static let dateStyle = Date.FormatStyle()
        .day(.twoDigits).month(.twoDigits).year()
        .hour(.defaultDigits(amPM: .abbreviated)).minute(.twoDigits)

    var body: some View {
        Table(of: FileItem.self, selection: $model.selection, sortOrder: $model.sortOrder) {
            TableColumn("Name", value: \.name) { item in
                HStack(spacing: 6) {
                    FileIcon(url: item.url)
                        .frame(width: 16, height: 16)
                    if model.isRenaming(item) {
                        InlineRenameField(
                            text: $model.renameText,
                            selectWholeName: item.isFolder,
                            onCommit: model.commitRename,
                            onCancel: model.cancelRename
                        )
                    } else {
                        Text(item.name)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        TagDots(tags: item.tags)
                        Spacer(minLength: 0)
                        if let badge = model.gitBadges[item.url] { GitBadgeView(badge: badge) }
                    }
                }
                .opacity(item.isHidden ? 0.55 : 1)
                .modifier(FolderDropTarget(model: model, item: item))
            }
            .width(min: 120, ideal: 340)

            TableColumn("Date modified", value: \.modified) { item in
                Text(item.modified, format: Self.dateStyle)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .width(min: 70, ideal: 150)

            TableColumn("Type", value: \.kind) { item in
                Text(item.kind)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .width(min: 50, ideal: 140)

            TableColumn("Size", value: \.sortSize) { item in
                SizeCell(item: item, folderSizes: model.showFolderSizes)
            }
            .width(min: 44, ideal: 90)
        } rows: {
            ForEach(items) { item in
                TableRow(item)
                    .itemProvider { NSItemProvider(object: item.url as NSURL) }
            }
        }
        .tableStyle(.inset(alternatesRowBackgrounds: true))
        .contextMenu(forSelectionType: URL.self) { ids in
            FileContextMenu(model: model, items: model.items(for: ids))
        } primaryAction: { ids in
            model.open(ids)
        }
        .dropDestination(for: URL.self) { urls, _ in
            model.drop(urls, into: model.currentURL)
        }
        .onChange(of: model.selection) { _, _ in scrollToSelection() }
        .onAppear { configureTable() }
    }

    /// One-time AppKit tweaks to the table behind SwiftUI's `Table`:
    /// - The last column takes up the slack, so the columns reach the right
    ///   edge (no stray header divider after "Size" with an empty strip
    ///   beside it), now and whenever the window resizes.
    /// - Overlay scroll bars, vertical only, pinned by `ScrollerPin` (see there).
    private func configureTable() {
        DispatchQueue.main.async {
            guard let table: NSTableView = model.window?.contentView?.firstDescendant() else { return }
            table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
            if let scrollView = table.enclosingScrollView { ScrollerPin.pin(scrollView) }
            table.sizeLastColumnToFit()
        }
    }

    /// Keyboard selection (type-to-select, Quick Look arrows) scrolls into view.
    private func scrollToSelection() {
        guard model.selection.count == 1, let id = model.selection.first,
              let row = items.firstIndex(where: { $0.id == id }),
              let table: NSTableView = model.window?.contentView?.firstDescendant()
        else { return }
        DispatchQueue.main.async { table.scrollRowToVisible(row) }
    }
}

/// Size column: file size, or the folder's total once calculated ("—" until then).
struct SizeCell: View {
    let item: FileItem
    let folderSizes: Bool
    @ObservedObject private var sizes = FolderSizes.shared

    var body: some View {
        Text(text)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .frame(maxWidth: .infinity, alignment: .trailing)
            .onAppear {
                if item.isDirectory, folderSizes { sizes.request(item.url) }
            }
    }

    private var text: String {
        guard item.isDirectory else { return item.displaySize }
        guard folderSizes, let bytes = sizes.size(of: item.url) else { return item.isFolder ? "—" : "" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// Lets a folder accept dropped files (moves; ⌥ copies; other disks copy),
/// with a highlight while something is dragged over it.
struct FolderDropTarget: ViewModifier {
    @ObservedObject var model: BrowserModel
    let item: FileItem
    @State private var targeted = false

    func body(content: Content) -> some View {
        if item.isFolder {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color.accentColor.opacity(targeted ? 0.25 : 0))
                        .padding(.horizontal, -4)
                )
                .dropDestination(for: URL.self) { urls, _ in
                    model.drop(urls, into: item.url)
                } isTargeted: { targeted = $0 }
        } else {
            content
        }
    }
}

/// Keeps a scroll view on overlay scroll bars with no horizontal scroller.
///
/// Why: with a mouse connected macOS uses classic (legacy) scroll bars. The
/// vertical one takes 17pt, but only in folders long enough to scroll, so the
/// list's stripes changed width from folder to folder. The horizontal one
/// showed up as an empty grey bar, because the columns always fill the width.
///
/// Why KVO: SwiftUI's `Table` re-applies its own scroll view settings on
/// every update (measured: selecting a row flipped `scrollerStyle` back to
/// legacy, and `hasHorizontalScroller` was back on right after setup), and
/// AppKit resets it when the system style changes. Setting them once, or on
/// particular events, always loses. Observing the two properties and undoing
/// any change synchronously means it's corrected before anything is drawn.
@MainActor
final class ScrollerPin: NSObject {
    private var observations: [NSKeyValueObservation] = []
    nonisolated(unsafe) private static var key: UInt8 = 0

    static func pin(_ scrollView: NSScrollView) {
        enforce(scrollView)
        guard objc_getAssociatedObject(scrollView, &key) == nil else { return }
        let pin = ScrollerPin()
        pin.observations = [
            scrollView.observe(\.scrollerStyle) { sv, _ in
                MainActor.assumeIsolated { enforce(sv) }
            },
            scrollView.observe(\.hasHorizontalScroller) { sv, _ in
                MainActor.assumeIsolated { enforce(sv) }
            },
        ]
        // Lives as long as the scroll view does.
        objc_setAssociatedObject(scrollView, &key, pin, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    private static func enforce(_ sv: NSScrollView) {
        if sv.hasHorizontalScroller { sv.hasHorizontalScroller = false }
        if sv.scrollerStyle != .overlay { sv.scrollerStyle = .overlay }
    }
}

extension NSView {
    /// First descendant of the given type (depth-first).
    func firstDescendant<T: NSView>() -> T? {
        for sub in subviews {
            if let match = sub as? T { return match }
            if let match: T = sub.firstDescendant() { return match }
        }
        return nil
    }
}
