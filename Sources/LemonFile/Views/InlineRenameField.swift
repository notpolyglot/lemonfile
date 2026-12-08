import AppKit
import SwiftUI

/// In-place rename field (Finder style), backed by an AppKit NSTextField
/// because SwiftUI can't reliably focus a field or set its selected range.
///
/// - Focuses itself when it appears and selects the name, without the
///   extension for files ("photo|.jpg") and the whole name for folders.
/// - Return commits, Esc cancels, clicking elsewhere commits.
struct InlineRenameField: NSViewRepresentable {
    @Binding var text: String
    /// Select the whole name (folders) rather than stopping before the extension.
    var selectWholeName: Bool
    var alignment: NSTextAlignment = .left
    var font: NSFont = .systemFont(ofSize: NSFont.systemFontSize)
    let onCommit: () -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: text)
        field.delegate = context.coordinator
        field.font = font
        field.alignment = alignment
        field.isBezeled = false
        field.isBordered = false
        field.drawsBackground = true
        field.backgroundColor = .textBackgroundColor
        field.focusRingType = .exterior
        field.usesSingleLineMode = true
        field.lineBreakMode = .byClipping
        field.cell?.isScrollable = true
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let selectWhole = selectWholeName
        DispatchQueue.main.async { [weak field] in
            guard let field, let window = field.window else { return }
            window.makeFirstResponder(field)
            let name = field.stringValue as NSString
            let ext = name.pathExtension
            let length = (selectWhole || ext.isEmpty) ? name.length : name.length - ext.utf16.count - 1
            field.currentEditor()?.selectedRange = NSRange(location: 0, length: max(0, length))
        }
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if field.currentEditor() == nil, field.stringValue != text {
            field.stringValue = text
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: InlineRenameField
        /// Ensures one rename session ends exactly once (Return also ends editing).
        private var finished = false

        init(_ parent: InlineRenameField) { self.parent = parent }

        func controlTextDidChange(_ note: Notification) {
            if let field = note.object as? NSTextField { parent.text = field.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                finish(commit: true)
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                finish(commit: false)
                return true
            default:
                return false
            }
        }

        /// Focus moved elsewhere (clicked another file, etc.): keep the new name.
        func controlTextDidEndEditing(_ note: Notification) {
            finish(commit: true)
        }

        private func finish(commit: Bool) {
            guard !finished else { return }
            finished = true
            // Defer so we don't mutate SwiftUI state mid-update.
            let parent = parent
            DispatchQueue.main.async { commit ? parent.onCommit() : parent.onCancel() }
        }
    }
}
