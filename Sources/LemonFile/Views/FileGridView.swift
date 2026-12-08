import SwiftUI

/// Icon grid with live thumbnails. Icon size is adjustable (⌘= / ⌘-, or the
/// slider in the status bar).
struct FileGridView: View {
    @ObservedObject var model: BrowserModel
    let items: [FileItem]

    var body: some View {
        let size = model.iconSize
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: size + 36, maximum: size + 56), spacing: 6)],
                spacing: 10
            ) {
                ForEach(items) { item in
                    GridCell(model: model, item: item, size: size, selected: model.selection.contains(item.id))
                        .onTapGesture(count: 2) { model.open(item) }
                        .simultaneousGesture(TapGesture().onEnded { model.click(item, in: items) })
                        .contextMenu { FileContextMenu(model: model, items: model.contextTargets(for: item)) }
                        .onDrag { NSItemProvider(object: item.url as NSURL) }
                }
            }
            .padding(14)
        }
        .background(
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { model.selection = [] }
        )
        .contextMenu { FileContextMenu(model: model, items: []) }
        .dropDestination(for: URL.self) { urls, _ in
            model.drop(urls, into: model.currentURL, move: false)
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
                Text(item.name)
                    .font(.callout)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .foregroundStyle(selected ? Color.white : .primary)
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
