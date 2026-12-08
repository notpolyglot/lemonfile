import AppKit
import SwiftUI

/// Menu bar commands. They act on the focused window's BrowserModel.
struct FileCommands: Commands {
    @FocusedObject private var focusedModel: BrowserModel?
    /// SwiftUI's focused browser, or the one in the key window when focus is in
    /// an AppKit view (e.g. typing in the editor) and SwiftUI reports none.
    private var model: BrowserModel? { focusedModel ?? BrowserModel.forKeyWindow() }
    @Environment(\.openWindow) private var openWindow

    /// F2 renames.
    private static let f2 = KeyEquivalent(Character(UnicodeScalar(NSF2FunctionKey)!))

    var body: some Commands {
        CommandGroup(after: .newItem) {
            // ⌘S saves the gallery's text editor; edits are never saved automatically.
            // (Lives here because SwiftUI drops the standard .saveItem slot in
            // non-document apps.)
            Button("Save") {
                if let editor = TextFileEditor.saveTarget() { editor.save() } else { NSSound.beep() }
            }
            .keyboardShortcut("s", modifiers: .command)
            Divider()
            Button("New Folder") { model?.newFolder() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("New File") { model?.newFile() }
                .keyboardShortcut("n", modifiers: [.command, .option])
            Divider()
            Button("Open") { model.map { $0.open($0.selectedItems) } }
                .keyboardShortcut(.downArrow, modifiers: .command)
            Button("Quick Look") { model.map { QuickLookController.shared.toggle(for: $0) } }
                .keyboardShortcut("y", modifiers: .command)
            Button("Edit") { model?.toggleEditSelection() }
                .keyboardShortcut("e", modifiers: .command)
            Button("Open in Terminal") { model?.openInDefaultTerminal() }
                .keyboardShortcut("t", modifiers: [.command, .option])
            Button("Open in Editor") { model?.openInDefaultEditor() }
                .keyboardShortcut("e", modifiers: [.command, .option])
            Divider()
            Button("Rename") { model?.renameSelection() }
                .keyboardShortcut(Self.f2, modifiers: [])
            Button("Duplicate") { model.map { $0.duplicate($0.selectedItems) } }
                .keyboardShortcut("d", modifiers: .command)
            Button("Move to Trash") { model?.trashSelection() }
                .keyboardShortcut(.delete, modifiers: .command)
            Divider()
            Button("Properties") {
                guard let model else { return }
                let urls = model.selectedItems.isEmpty ? [model.currentURL] : model.selectedItems.map(\.url)
                for url in urls.prefix(10) { openWindow(id: WindowID.properties, value: url) }
            }
            .keyboardShortcut("i", modifiers: .command)
            Button("Copy Path") { model.map { $0.copyPaths($0.selectedItems) } }
                .keyboardShortcut("c", modifiers: [.command, .option])
        }

        CommandGroup(before: .toolbar) {
            Button("as List") { model?.viewMode = .list }
                .keyboardShortcut("1", modifiers: .command)
            Button("as Grid") { model?.viewMode = .grid }
                .keyboardShortcut("2", modifiers: .command)
            Button("as Gallery") { model?.viewMode = .gallery }
                .keyboardShortcut("3", modifiers: .command)
            Divider()
            Button(model?.showFolderSizes == true ? "Hide Folder Sizes" : "Show Folder Sizes") {
                model?.showFolderSizes.toggle()
            }
            Button(model?.showGitStatus == true ? "Hide Git Status" : "Show Git Status") {
                model?.showGitStatus.toggle()
            }
            Button(model?.showHidden == true ? "Hide Hidden Files" : "Show Hidden Files") {
                model?.showHidden.toggle()
            }
            .keyboardShortcut(".", modifiers: [.command, .shift])
            Divider()
            Button("Bigger Icons") { model?.zoom(by: 16) }
                .keyboardShortcut("=", modifiers: .command)
            Button("Smaller Icons") { model?.zoom(by: -16) }
                .keyboardShortcut("-", modifiers: .command)
            Button("Reload") { model?.reload() }
                .keyboardShortcut("r", modifiers: .command)
            Divider()
        }

        CommandGroup(after: .textEditing) {
            Button("Search Folder") { model?.beginSearch() }
                .keyboardShortcut("f", modifiers: .command)
        }

        CommandMenu("Go") {
            Button("Back") { model?.goBack() }
                .keyboardShortcut("[", modifiers: .command)
            Button("Forward") { model?.goForward() }
                .keyboardShortcut("]", modifiers: .command)
            Button("Enclosing Folder") { model?.goUp() }
                .keyboardShortcut(.upArrow, modifiers: .command)
            Divider()
            ForEach(Place.standard.prefix(5)) { place in
                Button(place.name) { model?.navigate(to: place.url) }
            }
            Divider()
            Button("Quick Open…") { model?.showQuickOpen = true }
                .keyboardShortcut("p", modifiers: .command)
            Button("Go to Location…") { model?.isEditingLocation = true }
                .keyboardShortcut("l", modifiers: .command)
        }
    }
}
