import SwiftUI

/// Large preview of the selected file, with a filmstrip and caption floating
/// on Liquid Glass above it. ← / → move through the folder.
struct GalleryView: View {
    @ObservedObject var model: BrowserModel
    let items: [FileItem]
    @FocusState private var focused: Bool

    private var current: FileItem? {
        items.first { model.selection.contains($0.id) } ?? items.first
    }

    var body: some View {
        stage
            .safeAreaInset(edge: .bottom, spacing: 0) {
                GlassEffectContainer(spacing: 10) {
                    VStack(spacing: 10) {
                        if let current { caption(current) }
                        filmstrip
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
            .focusable()
            .focusEffectDisabled()
            .focused($focused)
            .onAppear { focused = true }
            // While typing in the text editor, keys belong to the editor.
            .onKeyPress(.leftArrow) {
                if Self.isEditingText { return .ignored }
                step(-1); return .handled
            }
            .onKeyPress(.rightArrow) {
                if Self.isEditingText { return .ignored }
                step(1); return .handled
            }
            .onKeyPress(.return) {
                if Self.isEditingText { return .ignored }
                if let current { model.open(current) }
                return .handled
            }
    }

    private var stage: some View {
        ZStack {
            if let current {
                if TextFileEditor.canEdit(current) {
                    // Text files get the built-in mini editor (autosaves).
                    TextEditorStage(url: current.url)
                        .id(current.url)
                        .padding(.horizontal, 28)
                        .padding(.top, 20)
                        .padding(.bottom, 8)
                } else {
                    ThumbnailView(url: current.url, size: 1600, framed: current.isImage)
                        .padding(.horizontal, 28)
                        .padding(.top, 20)
                        .padding(.bottom, 8)
                        .onTapGesture(count: 2) { model.open(current) }
                        .contextMenu { FileContextMenu(model: model, items: [current]) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func caption(_ item: FileItem) -> some View {
        VStack(spacing: 2) {
            if model.isRenaming(item) {
                InlineRenameField(
                    text: $model.renameText,
                    selectWholeName: item.isFolder,
                    alignment: .center,
                    font: .boldSystemFont(ofSize: NSFont.systemFontSize),
                    onCommit: model.commitRename,
                    onCancel: model.cancelRename
                )
                .frame(minWidth: 200, maxWidth: 360)
                .frame(height: 18)
            } else {
                Text(item.name).font(.headline).lineLimit(1).truncationMode(.middle)
            }
            Text(details(item)).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .glassEffect(.regular, in: .capsule)
    }

    private var filmstrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 6) {
                    ForEach(items) { item in
                        let isCurrent = item.id == current?.id
                        ThumbnailView(url: item.url, size: 72, framed: item.isImage)
                            .frame(width: 56, height: 56)
                            .padding(5)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(isCurrent ? Color.accentColor.opacity(0.25) : .clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(isCurrent ? Color.accentColor : .clear, lineWidth: 2)
                            )
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) { model.open(item) }
                            .simultaneousGesture(TapGesture().onEnded {
                                model.selection = [item.id]
                                focused = true
                            })
                            .contextMenu { FileContextMenu(model: model, items: [item]) }
                            .onDrag { NSItemProvider(object: item.url as NSURL) }
                            .help(item.name)
                            .id(item.id)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
            }
            .frame(height: 80)
            .glassEffect(.regular, in: .rect(cornerRadius: 20))
            .onChange(of: current?.id) { _, id in
                guard let id else { return }
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .center) }
                prefetchNeighbours()
            }
        }
    }

    private static var isEditingText: Bool {
        NSApp.keyWindow?.firstResponder is NSText
    }

    private func step(_ delta: Int) {
        guard !items.isEmpty else { return }
        let idx = current.flatMap { items.firstIndex(of: $0) } ?? 0
        let next = min(max(idx + delta, 0), items.count - 1)
        model.selection = [items[next].id]
    }

    /// Warm the cache so arrowing through photos feels instant.
    private func prefetchNeighbours() {
        guard let current, let idx = items.firstIndex(of: current) else { return }
        for i in [idx - 1, idx + 1, idx + 2] where items.indices.contains(i) {
            let url = items[i].url
            Task.detached(priority: .utility) {
                _ = await ThumbnailLoader.shared.thumbnail(for: url, size: 1600)
            }
        }
    }

    private func details(_ item: FileItem) -> String {
        var parts = [item.kind]
        if !item.isFolder { parts.append(item.displaySize) }
        parts.append(item.modified.formatted(date: .abbreviated, time: .shortened))
        return parts.joined(separator: " · ")
    }
}
