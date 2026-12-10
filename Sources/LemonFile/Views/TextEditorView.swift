import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The gallery's built-in mini text editor. Nothing is written until you
/// click Save or press ⌘S. Leaving a file (or quitting) with unsaved edits
/// asks first. Keeps the file's encoding.
@MainActor
final class TextFileEditor: ObservableObject {
    enum Status: Equatable {
        case loading
        case ready
        case failed(String)
    }

    let url: URL
    let highlighter: SyntaxHighlighter?
    @Published private(set) var status: Status = .loading
    @Published private(set) var isDirty = false
    @Published private(set) var isReadOnly = false
    @Published private(set) var saveError: String?
    /// Set when saving had to switch the file from its old encoding to UTF-8.
    @Published private(set) var convertedToUTF8 = false
    /// Bumped when text is (re)loaded from disk, so the text view replaces its contents.
    @Published private(set) var revision = 0
    @Published private(set) var lastSaved: Date?

    private(set) var text = ""
    /// The text as it is on disk; edits are compared against this.
    private var savedText = ""
    private var encoding: String.Encoding = .utf8

    /// The window this editor is shown in (set as soon as you type).
    weak var window: NSWindow?

    /// Every live editor, so quitting can check for unsaved edits.
    static let all = NSHashTable<TextFileEditor>.weakObjects()
    static var hasUnsavedEdits: Bool { all.allObjects.contains { $0.isDirty } }

    /// What File → Save (⌘S) should save: the editor with unsaved edits in the
    /// front window. Doesn't depend on SwiftUI focus, which isn't reliable for
    /// an AppKit text view inside the gallery.
    static func saveTarget() -> TextFileEditor? {
        let dirty = all.allObjects.filter(\.isDirty)
        if let key = NSApp.keyWindow, let e = dirty.first(where: { $0.window === key }) { return e }
        return dirty.count == 1 ? dirty[0] : nil
    }


    /// Bigger files are previewed, not edited (keeps typing snappy).
    static let maxSize: Int64 = 2_000_000

    private static let extraTextExtensions: Set<String> = [
        "md", "markdown", "txt", "text", "log", "csv", "tsv", "json", "jsonc", "yaml", "yml", "toml", "ini",
        "cfg", "conf", "env", "xml", "plist", "html", "htm", "css", "scss", "less", "js", "mjs", "cjs", "ts",
        "tsx", "jsx", "swift", "rs", "py", "rb", "go", "java", "kt", "c", "h", "cpp", "hpp", "m", "mm", "sh",
        "zsh", "bash", "fish", "sql", "lua", "php", "vue", "svelte", "srt", "vtt", "properties",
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
        self.highlighter = SyntaxHighlighter(url: url)
        Self.all.add(self)
        Task { await load() }
    }

    var fileName: String { url.lastPathComponent }

    /// Reads the file (also used by Revert).
    func load() async {
        let url = self.url
        let result = await Task.detached(priority: .userInitiated) { () -> Result<(String, String.Encoding), Error> in
            Result {
                let data = try Data(contentsOf: url)
                if data.contains(0) { throw CocoaError(.fileReadCorruptFile) } // binary
                if let s = String(data: data, encoding: .utf8) { return (s, .utf8) }
                if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]),
                   let s = String(data: data, encoding: .utf16) {
                    return (s, .utf16)
                }
                let guess = NSString.stringEncoding(for: data, encodingOptions: nil, convertedString: nil,
                                                    usedLossyConversion: nil)
                guard guess != 0, let s = String(data: data, encoding: String.Encoding(rawValue: guess)) else {
                    throw CocoaError(.fileReadInapplicableStringEncoding)
                }
                return (s, String.Encoding(rawValue: guess))
            }
        }.value
        switch result {
        case .success(let (s, enc)):
            text = s
            savedText = s
            encoding = enc
            isReadOnly = !FileManager.default.isWritableFile(atPath: url.path)
            isDirty = false
            saveError = nil
            revision += 1
            status = .ready
        case .failure(let error):
            status = .failed(error.localizedDescription)
        }
    }

    /// Called by the text view on every change. Nothing is written to disk.
    func edited(_ newText: String) {
        guard !isReadOnly else { return }
        text = newText
        isDirty = newText != savedText // typing then undoing back counts as clean
    }

    /// Discard edits and reload from disk.
    func revert() {
        Task { await load() }
    }

    /// Writes in place (not via a temp file), so the file keeps its identity,
    /// tags and other metadata.
    @discardableResult
    func save() -> Bool {
        guard isDirty, !isReadOnly else { return true }
        // Text that no longer fits an old encoding (e.g. an emoji in a Latin-1
        // file) is saved as UTF-8 rather than failing.
        if text.data(using: encoding) == nil {
            encoding = .utf8
            convertedToUTF8 = true
        }
        guard let data = text.data(using: encoding) else {
            saveError = "Can't encode this text."
            return false
        }
        do {
            try data.write(to: url, options: [])
            savedText = text
            isDirty = false
            saveError = nil
            lastSaved = Date()
            return true
        } catch {
            saveError = error.localizedDescription
            return false
        }
    }

    /// Asks Save / Don't Save for unsaved edits (after leaving the file).
    func confirmSaveIfNeeded() {
        guard isDirty else { return }
        let alert = NSAlert()
        alert.messageText = "Save changes to “\(fileName)”?"
        alert.informativeText = "Your edits haven't been saved. If you don't save, they'll be lost."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        if alert.runModal() == .alertFirstButtonReturn {
            if !save() {
                let failed = NSAlert()
                failed.messageText = "Couldn't save “\(fileName)”"
                failed.informativeText = saveError ?? ""
                failed.runModal()
            }
        } else {
            isDirty = false
        }
    }

    /// For quitting: one prompt covering every file with unsaved edits.
    /// Returns false if the user cancels.
    static func confirmBeforeQuit() -> Bool {
        let dirty = all.allObjects.filter(\.isDirty)
        guard !dirty.isEmpty else { return true }
        let alert = NSAlert()
        alert.messageText = dirty.count == 1
            ? "Save changes to “\(dirty[0].fileName)” before quitting?"
            : "Save changes to \(dirty.count) files before quitting?"
        alert.informativeText = "Your edits haven't been saved."
        alert.addButton(withTitle: dirty.count == 1 ? "Save" : "Save All")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return dirty.allSatisfy { $0.save() }
        case .alertSecondButtonReturn: return true
        default: return false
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
                    SaveControls(editor: editor).padding(10)
                }
            }
        }
        .onDisappear {
            // Moved to another file or closed the window with unsaved edits.
            let editor = self.editor
            if editor.isDirty {
                DispatchQueue.main.async { editor.confirmSaveIfNeeded() }
            }
        }
    }

}

/// Unsaved-changes badge plus Revert / Save buttons (or Saved / Read-only),
/// shared by the gallery editor and the editor pane.
struct SaveControls: View {
    @ObservedObject var editor: TextFileEditor
    /// Draw badges on glass (for overlays on top of content).
    var glass = true

    var body: some View {
        HStack(spacing: 8) {
            if editor.isReadOnly {
                badge("Read-only", "lock.fill", .secondary)
                    .help("You don't have permission to change this file")
            } else if let error = editor.saveError {
                badge("Couldn't save: \(error)", "exclamationmark.triangle.fill", .orange)
                Button("Save") { editor.save() }.buttonStyle(.glassProminent)
            } else if editor.isDirty {
                badge("Unsaved changes", "circle.fill", .orange)
                Button("Revert") { editor.revert() }
                    .buttonStyle(.glass)
                    .help("Discard your edits and reload the file")
                Button("Save") { editor.save() }
                    .buttonStyle(.glassProminent)
                    .help("Save changes (⌘S)")
            } else if editor.lastSaved != nil {
                badge(editor.convertedToUTF8 ? "Saved as UTF-8" : "Saved", "checkmark", .secondary)
            }
        }
        .controlSize(.small)
        .animation(.easeOut(duration: 0.15), value: editor.isDirty)
    }

    @ViewBuilder private func badge(_ text: String, _ symbol: String, _ color: Color) -> some View {
        let label = Label(text, systemImage: symbol)
            .font(.caption)
            .foregroundStyle(color)
            .lineLimit(1)
        if glass {
            label.padding(.horizontal, 9).padding(.vertical, 4).glassEffect(.regular, in: .capsule)
        } else {
            label
        }
    }
}

/// NSTextView wrapper: plain text, monospaced, syntax highlighting, undo,
/// find bar (⌘F), no smart substitutions. Esc hands focus back to the gallery.
struct EditorTextView: NSViewRepresentable {
    @ObservedObject var editor: TextFileEditor

    func makeCoordinator() -> Coordinator { Coordinator(editor: editor) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true // long lines scroll sideways instead of wrapping
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder

        let tv = NSTextView(frame: .zero)
        tv.minSize = .zero
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        // No line wrapping: the text container is unlimited in width and the
        // text view grows sideways with the longest line.
        tv.isHorizontallyResizable = true
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = false
        tv.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude,
                                                 height: CGFloat.greatestFiniteMagnitude)
        tv.textContainerInset = NSSize(width: 14, height: 12)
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
        tv.font = SyntaxHighlighter.baseFont
        tv.textColor = .textColor
        tv.typingAttributes = SyntaxHighlighter.baseAttributes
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
        context.coordinator.highlight(tv)
        tv.undoManager?.removeAllActions()
        // Start at the top-left with the cursor at the start. Setting
        // `string` leaves the cursor at the end, and keeping it visible
        // scrolled sideways towards the end of the last line (measured: a
        // file with a long last line opened 19 pt to the right).
        // `scrollToBeginningOfDocument` only fixes the vertical position, and
        // runs before the text view has its final width, so scroll to the
        // origin again after layout.
        tv.setSelectedRange(NSRange(location: 0, length: 0))
        tv.scroll(.zero)
        DispatchQueue.main.async { [weak tv] in tv?.scroll(.zero) }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        let editor: TextFileEditor
        var shownRevision = -1
        private var pending: DispatchWorkItem?

        init(editor: TextFileEditor) { self.editor = editor }

        func highlight(_ tv: NSTextView) {
            MainActor.assumeIsolated {
                guard let storage = tv.textStorage else { return }
                if let h = editor.highlighter {
                    h.highlight(storage)
                } else {
                    storage.setAttributes(SyntaxHighlighter.baseAttributes,
                                          range: NSRange(location: 0, length: storage.length))
                }
                tv.typingAttributes = SyntaxHighlighter.baseAttributes
            }
        }

        func textDidChange(_ note: Notification) {
            guard let tv = note.object as? NSTextView else { return }
            MainActor.assumeIsolated {
                editor.window = tv.window
                editor.edited(tv.string)
            }
            // Re-colour once typing pauses briefly, not on every keystroke.
            pending?.cancel()
            let work = DispatchWorkItem { [weak self, weak tv] in
                if let tv { self?.highlight(tv) }
            }
            pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            // Esc: stop editing so ← / → move through the gallery again.
            if selector == #selector(NSResponder.cancelOperation(_:)) {
                if let scroll = textView.enclosingScrollView, scroll.isFindBarVisible { return false }
                textView.window?.makeFirstResponder(nil)
                return true
            }
            return false
        }
    }
}
