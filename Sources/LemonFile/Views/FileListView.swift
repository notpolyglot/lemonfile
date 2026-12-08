import SwiftUI

/// Windows 10 "Details" style: Name · Date modified · Type · Size,
/// sortable by clicking a column header.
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
                    }
                }
                .opacity(item.isHidden ? 0.55 : 1)
            }
            .width(min: 180, ideal: 340)

            TableColumn("Date modified", value: \.modified) { item in
                Text(item.modified, format: Self.dateStyle)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .width(min: 110, ideal: 150)

            TableColumn("Type", value: \.kind) { item in
                Text(item.kind)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .width(min: 80, ideal: 140)

            TableColumn("Size", value: \.sortSize) { item in
                Text(item.displaySize)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 60, ideal: 90)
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
            model.drop(urls, into: model.currentURL, move: false)
        }
    }
}
