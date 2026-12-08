import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The gallery's built-in mini text editor: loads a text file, autosaves
/// edits shortly after typing stops (⌘S saves now), keeps the file's encoding.
@MainActor
final class TextFileEditor: ObservableObject {
    enum Status: Equatable {
        case loading
        case ready
        case failed(String)
    }

    let url: URL
    @Published private(set) var status: Status = .loading
    @Published private(set) var isDirty = false
    @Published private(set) var isReadOnly = false
    @Published private(set) var saveError: String?
    /// Set when saving had to switch the file from its old encoding to UTF-8.
    @Published private(set) var convertedToUTF8 = false
    /// Bumped when new text is loaded, so the text view knows to replace its contents.
    @Published private(set) var revision = 0
    private(set) var text = ""

    private var encoding: String.Encoding = .utf8
    private var saveTask: Task<Void, Never>?

    /// Bigger files are previewed, not edited (keeps typing snappy).
    static let maxSize: Int64 = 2_000_000

    private static let extraTextExtensions: Set<String> = [
        "md", "markdown", "txt", "text", "log", "csv", "tsv", "json", "yaml", "yml", "toml", "ini", "cfg",
        "conf", "env", "xml", "plist", "html", "htm", "css", "scss", "js", "mjs", "ts", "tsx", "jsx",
        "swift", "rs", "py", "rb", "go", "java", "kt", "c", "h", "cpp", "hpp", "m", "mm", "sh", "zsh",
        "bash", "fish", "sql", "lua", "php", "vue", "svelte", "gitignore", "editorconfig", "srt", "vtt",
    ]

    /// Whether the gallery should show the editor for this item.
    static func canEdit(_ item: FileItem) -> Bool {
        guard !item.isDirectory, item.size <= maxSize else { return false }
        if let type = item.contentType,
           type.conforms(to: .text) || type.conforms(to: .sourceCode) || type.conforms(to: .json)
            || type.conforms(to: .xml) || type.conforms(to: .propertyList) {
            // Binary property lists also conform to .propertyList; load() rejects them.
            return true
        }
        let ext = item.url.pathExtension.lowercased()
        return extraTextExtensions.contains(ext) || (ext.isEmpty && item.name.hasPrefix("."))
    }

    init(url: URL) {
        self.url = url
        Task { await load() }
    }

    func load() async {
        let url = self.url
        let result = await Task.detached(priority: .userInitiated) { () -> Result<(String, String.Encoding), Error> in
            Result {
                let data = try Data(contentsOf: url)
                if data.contains(0) { throw CocoaError(.fileReadCorruptFile) } // binary
                if let s = String(data: data, encoding: .utf8) { return (s, .utf8) }
                var used: UInt = 0
                if let s = NSString(data: data, encoding: String.Encoding.utf16.rawValue) as String?,
                   data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
                    return (s, .utf16)
                }
                let guess = NSString.stringEncoding(for: data, encodingOptions: nil, convertedString: nil,
                                                    usedLossyConversion: nil)
                used = guess
                guard used != 0, let s = String(data: data, encoding: String.Encoding(rawValue: used)) else {
                    throw CocoaError(.fileReadInapplicableStringEncoding)
                }
                return (s, String.Encoding(rawValue: used))
            }
        }.value
        switch result {
        case .success(let (s, enc)):
            text = s
            encoding = enc
            isReadOnly = !FileManager.default.isWritableFile(atPath: url.path)
            isDirty = false
            revision += 1
            status = .ready
        case .failure(let error):
            status = .failed(error.localizedDescription)
        }
    }

    /// Called by the text view on every change.
    func edited(_ newText: String) {
        guard !isReadOnly else { return }
        text = newText
        isDirty = true
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    /// Writes in place (not via a temp file), so the file keeps its identity,
    /// tags and other metadata.
    func save() {
        saveTask?.cancel()
        guard isDirty, !isReadOnly else { return }
        // Text that no longer fits an old encoding (e.g. an emoji in a Latin-1
        // file) is saved as UTF-8 rather than losing the edit.
        if text.data(using: encoding) == nil {
            encoding = .utf8
            convertedToUTF8 = true
        }
        guard let data = text.data(using: encoding) else {
            saveError = "Can't encode this text."
            return
        }
        do {
            try data.write(to: url, options: [])
            isDirty = false
            saveError = nil
        } catch {
            saveError = error.localizedDescription
        }
    }
}

/// Page-style editor card shown in the gallery for text files.
struct TextEditorStage: View {
    @StateObject private var editor: TextFileEditor

    init(url: URL) {
        _editor = StateObject(wrappedValue: TextFileEditor(url: url))
    }

    var body: some View {
        Group {
            switch editor.status {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed:
                // Not really text (or unreadable): fall back to the normal preview.
                ThumbnailView(url: editor.url, size: 1600)
            case .ready:
                ZStack(alignment: .bottomTrailing) {
                    EditorTextView(editor: editor)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color(nsColor: .textBackgroundColor))
                                .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    statusBadge.padding(10)
                }
            }
        }
        .onDisappear { editor.save() }
    }

    @ViewBuilder private var statusBadge: some View {
        let (text, symbol, color): (String, String, Color) =
            if editor.isReadOnly { ("Read-only", "lock.fill", .secondary) }
            else if let error = editor.saveError { ("Couldn't save: \(error)", "exclamationmark.triangle.fill", .orange) }
            else if editor.isDirty { ("Edited", "pencil", .secondary) }
            else if editor.convertedToUTF8 { ("Saved as UTF-8", "checkmark", .secondary) }
            else { ("Saved", "checkmark", .secondary) }
        Label(text, systemImage: symbol)
            .font(.caption)
            .foregroundStyle(color)
            .lineLimit(1)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .glassEffect(.regular, in: .capsule)
            .help(editor.isReadOnly ? "You don't have permission to change this file" : "Changes save automatically (⌘S to save now)")
    }
}

/// NSTextView wrapper: plain text, monospaced, undo, find bar (⌘F), no smart
/// substitutions. ⌘S saves; Esc hands focus back to the gallery.
struct EditorTextView: NSViewRepresentable {
    @ObservedObject var editor: TextFileEditor

    func makeCoordinator() -> Coordinator { Coordinator(editor: editor) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder

        let tv = SavingTextView(frame: .zero)
        tv.onSave = { [weak editor] in editor?.save() }
        tv.minSize = .zero
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.textContainerInset = NSSize(width: 28, height: 24)
        tv.drawsBackground = false
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.usesFindBar = true
        tv.isIncrementalSearchingEnabled = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        tv.textColor = .textColor
        tv.delegate = context.coordinator
        scroll.documentView = tv
        apply(to: tv, context: context)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let tv = scroll.documentView as? NSTextView else { return }
        apply(to: tv, context: context)
    }

    /// Replace the text only when the editor (re)loaded the file.
    private func apply(to tv: NSTextView, context: Context) {
        tv.isEditable = !editor.isReadOnly
        guard context.coordinator.shownRevision != editor.revision else { return }
        context.coordinator.shownRevision = editor.revision
        tv.string = editor.text
        tv.undoManager?.removeAllActions()
        tv.scrollToBeginningOfDocument(nil)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        let editor: TextFileEditor
        var shownRevision = -1

        init(editor: TextFileEditor) { self.editor = editor }

        func textDidChange(_ note: Notification) {
            guard let tv = note.object as? NSTextView else { return }
            MainActor.assumeIsolated { editor.edited(tv.string) }
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            // Esc: stop editing so ← / → move through the gallery again.
            if selector == #selector(NSResponder.cancelOperation(_:)) {
                if let finder = textView.enclosingScrollView, finder.isFindBarVisible { return false }
                MainActor.assumeIsolated { editor.save() }
                textView.window?.makeFirstResponder(nil)
                return true
            }
            return false
        }
    }
}

/// NSTextView that handles ⌘S itself (the app has no Save menu item).
final class SavingTextView: NSTextView {
    var onSave: (() -> Void)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "s", window?.firstResponder === self {
            onSave?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
