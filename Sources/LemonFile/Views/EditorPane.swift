import SwiftUI

/// Where the editor pane opens next to the file list.
enum EditorPosition: String, CaseIterable, Identifiable {
    case bottom, right
    var id: String { rawValue }
    var title: String { self == .bottom ? "Bottom" : "Right" }
    var symbol: String { self == .bottom ? "rectangle.bottomhalf.inset.filled" : "rectangle.righthalf.inset.filled" }

    static let storageKey = "editorPosition"
}

/// The file view plus, when a file is being edited (right-click → Edit / ⌘E),
/// the editor pane at the bottom or on the right with a draggable divider.
/// When there isn't room for a split, or the user maximises it, the editor
/// fills the whole file area.
struct EditableFileArea: View {
    @ObservedObject var model: BrowserModel
    @AppStorage(EditorPosition.storageKey) private var positionRaw = EditorPosition.bottom.rawValue
    @State private var size: CGSize = .zero
    @State private var maximized = false

    private var position: EditorPosition { EditorPosition(rawValue: positionRaw) ?? .bottom }

    /// Below these sizes a split would be cramped, so the editor fills the area.
    static let minWidthForRight: CGFloat = 700
    static let minHeightForBottom: CGFloat = 480

    private var tooSmall: Bool {
        position == .right ? size.width < Self.minWidthForRight : size.height < Self.minHeightForBottom
    }

    var body: some View {
        Group {
            if let url = model.editingURL {
                let pane = EditorPane(
                    model: model,
                    url: url,
                    isFull: maximized || tooSmall,
                    canSplit: !tooSmall,
                    toggleMaximized: { withAnimation(.easeOut(duration: 0.15)) { maximized.toggle() } }
                )
                .id(url)
                if maximized || tooSmall {
                    pane
                } else if position == .right {
                    HSplitView {
                        files.frame(minWidth: 260, maxWidth: .infinity, maxHeight: .infinity)
                        pane.frame(minWidth: 320, idealWidth: size.width * 0.5, maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else {
                    VSplitView {
                        files.frame(minHeight: 140, maxHeight: .infinity)
                        pane.frame(minHeight: 220, idealHeight: size.height * 0.5, maxHeight: .infinity)
                    }
                }
            } else {
                files
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .onChange(of: model.editingURL) { _, url in if url == nil { maximized = false } }
    }

    /// The normal file view with the status bar along its bottom edge.
    private var files: some View {
        VStack(spacing: 0) {
            FileArea(model: model)
            StatusBar(model: model)
        }
    }
}

/// Header (name, save controls, position, maximise, close) + text editor.
struct EditorPane: View {
    @ObservedObject var model: BrowserModel
    @StateObject private var editor: TextFileEditor
    let isFull: Bool
    let canSplit: Bool
    let toggleMaximized: () -> Void
    @AppStorage(EditorPosition.storageKey) private var positionRaw = EditorPosition.bottom.rawValue

    init(model: BrowserModel, url: URL, isFull: Bool, canSplit: Bool, toggleMaximized: @escaping () -> Void) {
        self.model = model
        _editor = StateObject(wrappedValue: TextFileEditor(url: url))
        self.isFull = isFull
        self.canSplit = canSplit
        self.toggleMaximized = toggleMaximized
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
        }
        .background(Color(nsColor: .textBackgroundColor))
        .onDisappear {
            // Closed the pane, opened another file, or closed the window with unsaved edits.
            let editor = self.editor
            if editor.isDirty {
                DispatchQueue.main.async { editor.confirmSaveIfNeeded() }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            FileIcon(url: editor.url).frame(width: 16, height: 16)
            Text(editor.fileName)
                .font(.callout.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.middle)
                .help(editor.url.path)
            if let language = editor.highlighter?.language {
                Text(language.capitalized)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            SaveControls(editor: editor, glass: false)

            Menu {
                Picker("Open Editor At", selection: $positionRaw) {
                    ForEach(EditorPosition.allCases) { p in
                        Label(p.title, systemImage: p.symbol).tag(p.rawValue)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Image(systemName: (EditorPosition(rawValue: positionRaw) ?? .bottom).symbol)
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Show the editor at the bottom or on the right")
            .disabled(isFull && !canSplit)

            Button(action: toggleMaximized) {
                Image(systemName: isFull ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
            }
            .buttonStyle(.borderless)
            .help(isFull ? (canSplit ? "Show files again" : "Window too small to show files alongside") : "Fill the file area")
            .disabled(!canSplit)

            Button { model.closeEditor() } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .help("Close editor (⌘E)")
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
    }

    @ViewBuilder private var content: some View {
        switch editor.status {
        case .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let reason):
            ContentUnavailableView("Can't Edit This File", systemImage: "doc.questionmark",
                                   description: Text(reason))
        case .ready:
            EditorTextView(editor: editor)
        }
    }
}
