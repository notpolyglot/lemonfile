import SwiftUI

/// Bottom strip: item count, selection size, free space, icon-size slider.
struct StatusBar: View {
    @ObservedObject var model: BrowserModel

    private var summary: String {
        let count = model.displayItems.count
        var text = count == 1 ? "1 item" : "\(count) items"
        let selected = model.selectedItems
        if !selected.isEmpty {
            text += ", \(selected.count) selected"
            let bytes = selected.filter { !$0.isFolder }.reduce(Int64(0)) { $0 + $1.size }
            if bytes > 0 {
                text += " (\(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)))"
            }
        }
        return text
    }

    var body: some View {
        HStack(spacing: 12) {
            if let op = model.operation {
                // A copy/move/compress/extract is running.
                ProgressView()
                    .controlSize(.mini)
                Text(op.total > 0 ? "\(op.title) \(op.done) of \(op.total)" : op.title)
                if op.total > 0 {
                    ProgressView(value: op.fraction)
                        .frame(width: 120)
                        .controlSize(.mini)
                }
            } else {
                Text(summary)
            }
            if model.isSlowListing {
                // Slow folder still being read (the list fills in when done).
                ProgressView()
                    .controlSize(.mini)
                    .help("Reading folder…")
            }
            Spacer()
            if let free = model.freeSpace {
                Text("\(ByteCountFormatter.string(fromByteCount: free, countStyle: .file)) free")
            }
            if model.viewMode == .grid {
                Image(systemName: "photo").imageScale(.small)
                Slider(value: $model.iconSize, in: 32...256)
                    .controlSize(.mini)
                    .frame(width: 100)
                Image(systemName: "photo").imageScale(.large)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .frame(height: 26)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}
