import AppKit
import Quartz

// MARK: - Quick Look

/// Space shows the selection in the system Quick Look panel; ← / → (or ↑ / ↓)
/// move through the folder while it's open. The panel is driven by the app
/// delegate (see `AppDelegate`), which sits in the responder chain.
@MainActor
final class QuickLookController: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = QuickLookController()

    private weak var model: BrowserModel?
    private var urls: [URL] = []

    var isVisible: Bool { QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible }

    func toggle(for model: BrowserModel) {
        if isVisible {
            QLPreviewPanel.shared().orderOut(nil)
            return
        }
        self.model = model
        urls = Self.previewURLs(model)
        guard !urls.isEmpty else { NSSound.beep(); return }
        QLPreviewPanel.shared().makeKeyAndOrderFront(nil)
    }

    /// Keeps the panel in step with the selection while it's open.
    func selectionChanged(in model: BrowserModel) {
        guard isVisible, model === self.model else { return }
        urls = Self.previewURLs(model)
        let panel = QLPreviewPanel.shared()!
        panel.reloadData()
        panel.currentPreviewItemIndex = 0
    }

    private static func previewURLs(_ model: BrowserModel) -> [URL] {
        let order = model.displayItems
        let selected = order.filter { model.selection.contains($0.id) }
        return selected.map(\.url)
    }

    // Called by the app delegate's responder-chain hooks.
    func beginControl(_ panel: QLPreviewPanel) {
        panel.dataSource = self
        panel.delegate = self
    }

    func endControl(_ panel: QLPreviewPanel) {
        panel.dataSource = nil
        panel.delegate = nil
    }

    // MARK: Data source & delegate

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { urls.count }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        MainActor.assumeIsolated { urls[index] as NSURL }
    }

    /// Arrow keys while the panel is key: move the selection in the browser.
    nonisolated func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard event.type == .keyDown else { return false }
        return MainActor.assumeIsolated {
            guard let model, model.selection.count <= 1 else { return false }
            switch event.keyCode {
            case 123, 126: model.moveSelection(by: -1); return true   // ← ↑
            case 124, 125: model.moveSelection(by: 1); return true    // → ↓
            default: return false
            }
        }
    }
}

// MARK: - Mouse side buttons

/// Mouse back/forward side buttons, like Finder and browsers. macOS reports
/// them as "other" mouse buttons 3 (back) and 4 (forward). They act on the
/// browser window the click landed in, which needn't be the key window.
/// (Mice whose driver maps the side buttons to ⌘[ / ⌘] already work through
/// the Go menu.)
@MainActor
enum MouseButtonController {
    private static var monitor: Any?

    static func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.otherMouseDown, .rightMouseDown, .leftMouseDown]) { event in
            switch event.type {
            case .rightMouseDown:
                selectUnderPointer(event)
                return event
            case .leftMouseDown:
                // ⌃-click opens the context menu too.
                if event.modifierFlags.contains(.control) { selectUnderPointer(event) }
                return event
            default:
                return handle(event) ? nil : event
            }
        }
    }

    /// Right-click in the grid or gallery selects the item under the pointer
    /// first (the list does this in `FileTableView.menu(for:)`). The event
    /// still goes on to open the menu.
    private static func selectUnderPointer(_ event: NSEvent) {
        guard let window = event.window,
              let model = BrowserModel.all.allObjects.first(where: { $0.window === window }),
              model.viewMode != .list, let id = model.hoveredItem,
              model.displayItems.contains(where: { $0.id == id })
        else { return }
        model.selectForContextMenu(id)
    }

    private static func handle(_ event: NSEvent) -> Bool {
        guard event.buttonNumber == 3 || event.buttonNumber == 4,
              let window = event.window,
              window.attachedSheet == nil,
              let model = BrowserModel.all.allObjects.first(where: { $0.window === window })
        else { return false }
        if event.buttonNumber == 3 { model.goBack() } else { model.goForward() }
        return true
    }
}

// MARK: - Keyboard

/// App-wide key handling for the file views, only when you're not typing in a
/// text field and a browser window is in front:
/// - Space: Quick Look
/// - letters/digits: type-to-select (jump to a matching name)
/// - grid view: arrow keys move the selection; Return opens (list/grid)
/// - Delete / forward delete: move the selection to the Trash (like ⌘⌫;
///   never a permanent delete, and ⌘Z undoes it)
@MainActor
enum KeyboardController {
    private static var monitor: Any?

    static func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handle(event) ? nil : event
        }
    }

    private static func handle(_ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .control, .option])
        guard mods.isEmpty,
              let window = NSApp.keyWindow,
              !(window.firstResponder is NSText),           // typing in a field or the editor
              window.attachedSheet == nil,
              let model = BrowserModel.forKeyWindow(),
              model.renameTarget == nil
        else { return false }

        switch event.keyCode {
        case 49: // Space
            QuickLookController.shared.toggle(for: model)
            return true
        case 36, 76: // Return / Enter: open (gallery handles its own)
            guard model.viewMode != .gallery, !model.selection.isEmpty else { return false }
            model.open(model.selectedItems)
            return true
        case 51, 117: // Delete / forward delete (fn⌫): move to Trash
            guard !model.selection.isEmpty, !model.isVirtual else { return false }
            model.trashSelection()
            return true
        case 123, 124, 125, 126: // arrows: grid only (list and gallery handle their own)
            guard model.viewMode == .grid else { return false }
            let cols = max(model.gridColumns, 1)
            let delta = [123: -1, 124: 1, 125: cols, 126: -cols][Int(event.keyCode)] ?? 0
            model.moveSelection(by: delta)
            return true
        default:
            guard model.viewMode != .gallery,
                  let chars = event.charactersIgnoringModifiers, chars.count == 1,
                  let scalar = chars.unicodeScalars.first,
                  CharacterSet.alphanumerics.contains(scalar) || CharacterSet.punctuationCharacters.contains(scalar)
            else { return false }
            model.typeSelect(chars)
            return true
        }
    }
}
