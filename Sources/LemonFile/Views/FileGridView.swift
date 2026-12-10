import SwiftUI

/// Icon grid with live thumbnails. Icon size is adjustable (⌘= / ⌘-, or the
/// slider in the status bar).
struct FileGridView: View {
    @ObservedObject var model: BrowserModel
    let items: [FileItem]

    private static let padding: CGFloat = 14
    private static let spacing: CGFloat = 6
    @State private var marquee = MarqueeFrames()
    @State private var viewportHeight: CGFloat = 0

    var body: some View {
        let size = model.iconSize
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: size + 36, maximum: size + 56), spacing: Self.spacing)],
                    spacing: 10
                ) {
                    ForEach(items) { item in
                        GridCell(model: model, item: item, size: size, selected: model.selection.contains(item.id))
                            .onTapGesture(count: 2) { model.open(item) }
                            .simultaneousGesture(TapGesture().onEnded { model.click(item, in: items) })
                            .contextMenu { FileContextMenu(model: model, items: model.contextTargets(for: item)) }
                            .onDrag { NSItemProvider(object: item.url as NSURL) }
                            .modifier(FolderDropTarget(model: model, item: item))
                            .marqueeItem(item.id, in: marquee, space: "grid")
                            .onHover { model.hover(item.id, $0) }
                            .id(item.id)
                    }
                }
                .padding(Self.padding)
                // Fill the visible height so empty space below the icons is
                // part of the drag-to-select area too.
                .frame(maxWidth: .infinity, minHeight: viewportHeight, alignment: .top)
                .marqueeSelection(model: model, items: items, store: marquee, space: "grid")
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewportHeight = $0 }
            .onChange(of: model.selection) { _, sel in
                // Keyboard navigation and type-to-select scroll into view.
                if sel.count == 1, let id = sel.first {
                    withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id) }
                }
            }
        }
        // How many columns the adaptive grid shows (for ↑ / ↓).
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            let cell = size + 36 + Self.spacing
            model.gridColumns = max(1, Int((width - Self.padding * 2 + Self.spacing) / cell))
        }
        .background(
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { model.selection = [] }
        )
        .contextMenu { FileContextMenu(model: model, items: []) }
        .dropDestination(for: URL.self) { urls, _ in
            model.drop(urls, into: model.currentURL)
        }
    }
}

struct GridCell: View {
    @ObservedObject var model: BrowserModel
    let item: FileItem
    let size: Double
    let selected: Bool

    var body: some View {
        VStack(spacing: 5) {
            ThumbnailView(url: item.url, size: size, framed: item.isImage)
                .frame(width: size, height: size)
                .overlay(alignment: .bottomTrailing) {
                    if let badge = model.gitBadges[item.url] {
                        GitBadgeView(badge: badge)
                            .padding(.horizontal, 3)
                            .background(Capsule().fill(.regularMaterial))
                    }
                }
                .padding(4)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(selected ? Color.accentColor.opacity(0.18) : .clear)
                )
            if model.isRenaming(item) {
                InlineRenameField(
                    text: $model.renameText,
                    selectWholeName: item.isFolder,
                    alignment: .center,
                    font: .systemFont(ofSize: NSFont.systemFontSize(for: .regular) - 1),
                    onCommit: model.commitRename,
                    onCancel: model.cancelRename
                )
                .frame(height: 18)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    TagDots(tags: item.tags)
                    Text(item.name)
                        .font(.callout)
                        .lineLimit(2)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .foregroundStyle(selected ? Color.white : .primary)
                }
                    .background(
                        RoundedRectangle(cornerRadius: 4)
                            .fill(selected ? Color.accentColor : .clear)
                    )
            }
        }
        .frame(width: size + 36)
        .opacity(item.isHidden ? 0.55 : 1)
        .contentShape(Rectangle())
        .help(item.name)
    }
}
