import AppKit
import Combine
import SwiftUI

/// The list view's table, in plain AppKit.
///
/// Why not SwiftUI's `Table`: profiling a folder switch showed ~80 ms of
/// main-thread work even for 400 rows, all inside SwiftUI (diffing every row,
/// building SwiftUI cells, measuring row heights, re-laying out the window).
/// Here a folder switch is one `reloadData()`: AppKit asks only for the ~35
/// visible rows, cells are plain AppKit views laid out by hand and reused.
///
/// Features carried over from the SwiftUI table: sortable columns (Name, Date
/// modified, Type, Size), multi-selection synced with `model.selection`,
/// double-click to open, the shared right-click menu (`FileContextMenu`, via
/// `NSHostingMenu`), drag out, drop onto folders or the folder itself,
/// inline rename, Finder tags, git badges, lazy folder sizes, striped rows,
/// overlay scroll bars, files scrolling under the header bar.
struct FileTable: NSViewRepresentable {
    @ObservedObject var model: BrowserModel
    let items: [FileItem]
    /// Height of the header bar the files scroll under.
    let topInset: CGFloat
    let openWindow: OpenWindowAction

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> NSScrollView {
        let table = FileTableView()
        table.coordinator = context.coordinator
        table.style = .inset
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = 24
        table.usesAutomaticRowHeights = false
        table.allowsMultipleSelection = true
        table.allowsEmptySelection = true
        table.allowsColumnReordering = false
        table.allowsTypeSelect = false          // KeyboardController does type-to-select
        table.focusRingType = .none
        // AppKit fits the total width (last column absorbs the change), then
        // FileTableView.setFrameSize re-splits it so every column keeps its
        // share. See there.
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.target = context.coordinator
        table.doubleAction = #selector(Coordinator.doubleClicked(_:))
        table.registerForDraggedTypes([.fileURL])
        table.setDraggingSourceOperationMask([.copy, .move, .generic], forLocal: false)
        table.setDraggingSourceOperationMask([.copy, .move, .generic], forLocal: true)
        table.draggingDestinationFeedbackStyle = .regular

        for col in Column.allCases {
            let c = NSTableColumn(identifier: col.id)
            c.title = col.title
            c.minWidth = col.minWidth
            c.width = col.width
            c.sortDescriptorPrototype = NSSortDescriptor(key: col.sortKey, ascending: true)
            if col == .size { c.headerCell.alignment = .right }
            table.addTableColumn(c)
        }
        table.autosaveName = "LemonFile.list"
        table.autosaveTableColumns = true

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: topInset, left: 0, bottom: 0, right: 0)
        ScrollerPin.pin(scroll)

        context.coordinator.table = table
        context.coordinator.update(items: items, model: model, openWindow: openWindow)
        // Shares from the saved widths (or the defaults), then fit them.
        table.recordColumnShares()
        DispatchQueue.main.async {
            table.sizeLastColumnToFit()
            table.fitColumnsToShares()
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        if scroll.contentInsets.top != topInset {
            scroll.contentInsets = NSEdgeInsets(top: topInset, left: 0, bottom: 0, right: 0)
        }
        context.coordinator.update(items: items, model: model, openWindow: openWindow)
    }

    // MARK: Columns

    enum Column: String, CaseIterable {
        case name, modified, kind, size
        var id: NSUserInterfaceItemIdentifier { NSUserInterfaceItemIdentifier(rawValue) }
        var sortKey: String { rawValue }
        var title: String {
            switch self {
            case .name: "Name"
            case .modified: "Date modified"
            case .kind: "Type"
            case .size: "Size"
            }
        }
        var minWidth: CGFloat {
            switch self { case .name: 120; case .modified: 70; case .kind: 50; case .size: 44 }
        }
        var width: CGFloat {
            switch self { case .name: 340; case .modified: 150; case .kind: 140; case .size: 90 }
        }

        func comparator(ascending: Bool) -> KeyPathComparator<FileItem> {
            let order: SortOrder = ascending ? .forward : .reverse
            switch self {
            case .name: return KeyPathComparator(\FileItem.name, comparator: .localizedStandard, order: order)
            case .modified: return KeyPathComparator(\FileItem.modified, order: order)
            case .kind: return KeyPathComparator(\FileItem.kind, comparator: .localizedStandard, order: order)
            case .size: return KeyPathComparator(\FileItem.sortSize, order: order)
            }
        }

        static func from(_ c: KeyPathComparator<FileItem>) -> (Column, Bool)? {
            let asc = c.order == .forward
            switch c.keyPath {
            case \FileItem.name: return (.name, asc)
            case \FileItem.modified: return (.modified, asc)
            case \FileItem.kind: return (.kind, asc)
            case \FileItem.sortSize: return (.size, asc)
            default: return nil
            }
        }
    }

    // MARK: Coordinator

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        weak var table: FileTableView?
        private(set) var model: BrowserModel
        private(set) var items: [FileItem] = []
        private var openWindow: OpenWindowAction?
        private var shownURL: URL?
        private var gitBadges: [URL: GitBadge] = [:]
        private var renaming: URL?
        private var showFolderSizes = true
        /// True while we change the table's selection/sort to match the model,
        /// so the delegate callbacks don't write back.
        private var syncing = false
        private var sizesSub: AnyCancellable?

        static let dateStyle = Date.FormatStyle()
            .day(.twoDigits).month(.twoDigits).year()
            .hour(.defaultDigits(amPM: .abbreviated)).minute(.twoDigits)

        init(model: BrowserModel) {
            self.model = model
            super.init()
            // Folder sizes arrive one by one in the background: refresh just
            // the Size cells that are on screen.
            sizesSub = FolderSizes.shared.$sizes
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in
                    MainActor.assumeIsolated { self?.reloadVisible(.size) }
                }
        }

        func update(items newItems: [FileItem], model: BrowserModel, openWindow: OpenWindowAction) {
            self.model = model
            self.openWindow = openWindow
            guard let table else { return }

            if newItems != items {
                let oldCount = items.count
                let folderChanged = model.currentURL != shownURL
                items = newItems
                shownURL = model.currentURL
                gitBadges = model.gitBadges
                renaming = model.renameTarget?.url
                showFolderSizes = model.showFolderSizes
                table.reloadData()
                if folderChanged, !items.isEmpty { table.scrollRowToVisible(0) }
                // The empty-area stripes continue the alternation after the
                // last row; AppKit doesn't always repaint them when the count
                // changes parity (see docs/architecture.md).
                if oldCount % 2 != items.count % 2 { table.redrawEmptyAreaStripes() }
            } else {
                if model.gitBadges != gitBadges {
                    gitBadges = model.gitBadges
                    reloadVisible(.name)
                }
                if model.showFolderSizes != showFolderSizes {
                    showFolderSizes = model.showFolderSizes
                    reloadVisible(.size)
                }
                let target = model.renameTarget?.url
                if target != renaming {
                    let old = renaming
                    renaming = target
                    for url in [old, target].compactMap({ $0 }) {
                        if let row = items.firstIndex(where: { $0.url == url }) {
                            table.reloadData(forRowIndexes: [row], columnIndexes: [0])
                            if url == target { table.scrollRowToVisible(row) }
                        }
                    }
                }
            }
            syncSort(table)
            syncSelection(table)
        }

        private func reloadVisible(_ column: Column) {
            guard let table, let col = Column.allCases.firstIndex(of: column) else { return }
            let range = table.rows(in: table.visibleRect)
            guard range.length > 0 else { return }
            table.reloadData(forRowIndexes: IndexSet(integersIn: range.location..<(range.location + range.length)),
                             columnIndexes: [col])
        }

        private func syncSelection(_ table: NSTableView) {
            let wanted = model.selection
            var rows = IndexSet()
            if !wanted.isEmpty {
                for (i, item) in items.enumerated() where wanted.contains(item.id) { rows.insert(i) }
            }
            guard rows != table.selectedRowIndexes else { return }
            syncing = true
            table.selectRowIndexes(rows, byExtendingSelection: false)
            syncing = false
            // Selection changed from outside the table (type-to-select, Quick
            // Look arrows, "reveal"): bring it into view.
            if rows.count == 1, let row = rows.first { table.scrollRowToVisible(row) }
        }

        private func syncSort(_ table: NSTableView) {
            guard let first = model.sortOrder.first, let (col, asc) = Column.from(first) else { return }
            let wanted = [NSSortDescriptor(key: col.sortKey, ascending: asc)]
            guard table.sortDescriptors != wanted else { return }
            syncing = true
            table.sortDescriptors = wanted
            syncing = false
        }

        // MARK: Data source

        func numberOfRows(in tableView: NSTableView) -> Int { items.count }

        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            guard !syncing, let d = tableView.sortDescriptors.first, let key = d.key,
                  let col = Column(rawValue: key) else { return }
            model.sortOrder = [col.comparator(ascending: d.ascending)]
        }

        // MARK: Cells

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let id = tableColumn?.identifier, let col = Column(rawValue: id.rawValue), row < items.count else { return nil }
            let item = items[row]
            switch col {
            case .name:
                let cell = (tableView.makeView(withIdentifier: id, owner: nil) as? NameCell) ?? NameCell(id: id)
                cell.configure(item, badge: gitBadges[item.url], renaming: renaming == item.url, coordinator: self)
                return cell
            case .modified:
                let cell = (tableView.makeView(withIdentifier: id, owner: nil) as? TextCell) ?? TextCell(id: id, digits: true)
                cell.set(item.modified.formatted(Self.dateStyle), hidden: item.isHidden)
                return cell
            case .kind:
                let cell = (tableView.makeView(withIdentifier: id, owner: nil) as? TextCell) ?? TextCell(id: id)
                cell.set(item.kind, hidden: item.isHidden)
                return cell
            case .size:
                let cell = (tableView.makeView(withIdentifier: id, owner: nil) as? TextCell) ?? TextCell(id: id, digits: true, alignment: .right)
                cell.set(sizeText(for: item), hidden: item.isHidden)
                return cell
            }
        }

        /// File size, or a folder's total once calculated ("—" until then).
        /// Requesting it here means only rows that are actually shown ask.
        private func sizeText(for item: FileItem) -> String {
            guard item.isDirectory else { return item.displaySize }
            guard showFolderSizes else { return item.isFolder ? "—" : "" }
            if let bytes = FolderSizes.shared.size(of: item.url) {
                return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            }
            FolderSizes.shared.request(item.url)
            return item.isFolder ? "—" : ""
        }

        // MARK: Selection & opening

        /// Dragging a column divider sets new proportions for window resizes.
        func tableViewColumnDidResize(_ notification: Notification) {
            guard let table, let header = table.headerView, header.resizedColumn >= 0 else { return }
            table.recordColumnShares()
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !syncing, let table else { return }
            let ids = Set(table.selectedRowIndexes.compactMap { $0 < items.count ? items[$0].id : nil })
            if ids != model.selection { model.selection = ids }
        }

        @objc func doubleClicked(_ sender: NSTableView) {
            let row = sender.clickedRow
            guard row >= 0, row < items.count else { return }
            let item = items[row]
            model.open(model.selection.contains(item.id) ? model.selectedItems : [item])
        }

        /// Right-click menu: the shared SwiftUI menu, rendered by AppKit.
        func menu(forRow row: Int) -> NSMenu {
            let targets = row >= 0 && row < items.count ? model.contextTargets(for: items[row]) : []
            return NSHostingMenu(rootView: FileContextMenu(model: model, items: targets, openWindowOverride: openWindow))
        }

        // MARK: Drag out

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
            guard row < items.count, model.renameTarget == nil else { return nil }
            return items[row].url as NSURL
        }

        // MARK: Drop in

        private func droppedURLs(_ info: any NSDraggingInfo) -> [URL] {
            (info.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                 options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        }

        /// The folder row actually under the pointer, if any. NSTableView's
        /// own proposal can't be trusted for this: over the empty space below
        /// the files it proposes a drop *onto the last row*, which would have
        /// moved the dragged item into that folder.
        private func folderRowUnderPointer(_ tableView: NSTableView, _ info: any NSDraggingInfo) -> Int? {
            let point = tableView.convert(info.draggingLocation, from: nil)
            let row = tableView.row(at: point)
            guard row >= 0, row < items.count, items[row].isFolder else { return nil }
            return row
        }

        func tableView(_ tableView: NSTableView, validateDrop info: any NSDraggingInfo,
                       proposedRow row: Int, proposedDropOperation op: NSTableView.DropOperation) -> NSDragOperation {
            let urls = droppedURLs(info).map(\.normalized)
            guard !urls.isEmpty, !model.isVirtual else { return [] }
            let copy = NSEvent.modifierFlags.contains(.option)
            // Onto a folder row: drop into that folder (the row highlights).
            if let target = folderRowUnderPointer(tableView, info), !urls.contains(items[target].url) {
                tableView.setDropRow(target, dropOperation: .on)
                return copy ? .copy : .move
            }
            // Anywhere else: into the folder being shown (the whole list highlights).
            let here = model.currentURL
            guard !urls.allSatisfy({ $0.deletingLastPathComponent().normalized == here }) else { return [] }
            tableView.setDropRow(-1, dropOperation: .on)
            return copy ? .copy : .move
        }

        func tableView(_ tableView: NSTableView, acceptDrop info: any NSDraggingInfo,
                       row: Int, dropOperation op: NSTableView.DropOperation) -> Bool {
            let urls = droppedURLs(info)
            // Same rule as validateDrop: a folder only if the pointer is on it.
            let dest = folderRowUnderPointer(tableView, info).map { items[$0].url } ?? model.currentURL
            return model.drop(urls, into: dest)
        }

        // MARK: Rename

        func finishRename(_ text: String, commit: Bool) {
            if commit {
                model.renameText = text
                model.commitRename()
            } else {
                model.cancelRename()
            }
        }
    }
}

// MARK: - Table view

/// NSTableView with the shared right-click menu.
final class FileTableView: NSTableView {
    weak var coordinator: FileTable.Coordinator?

    /// Columns follow the window width proportionally: each keeps its share
    /// of the total (Name stays the widest), within its minimum width, and
    /// together they fill the width exactly. AppKit's "uniform" style instead
    /// adds the same number of points to every column (measured: Size grew to
    /// 209 pt at 1400 pt while Date shrank to 85 pt at 800 pt).
    ///
    /// The shares are remembered rather than read at resize time, because
    /// AppKit has already resized the columns (last column absorbing the
    /// change) by the time the table's frame changes. They're set up from the
    /// saved widths and updated when you drag a column divider.
    var columnShares: [CGFloat] = []
    private var fittingColumns = false

    func recordColumnShares() {
        guard !fittingColumns else { return }
        let widths = tableColumns.map(\.width)
        let total = widths.reduce(0, +)
        guard total > 0 else { return }
        columnShares = widths.map { $0 / total }
    }

    override func tile() {
        super.tile()   // fits the total width (last column absorbs the change)
        fitColumnsToShares()
    }

    /// Re-splits the current total column width by `columnShares`.
    func fitColumnsToShares() {
        let cols = tableColumns
        guard !fittingColumns, cols.count > 1, columnShares.count == cols.count,
              let visible = enclosingScrollView?.contentView.bounds.width, visible > 0 else { return }
        // Width the columns should add up to: the visible width minus the
        // table's side margins (inset style) and the spacing between columns.
        // (Not the current total: when shrinking, AppKit can only take width
        // from the last column, so the table stayed wider than the window.)
        let first = rect(ofColumn: 0), last = rect(ofColumn: cols.count - 1)
        let margins = first.minX + (frame.width - last.maxX)
        let spacing = (last.maxX - first.minX) - cols.reduce(0) { $0 + $1.width }
        let target = max(cols.reduce(0) { $0 + $1.minWidth }, (visible - margins - spacing).rounded(.down))
        guard target > 0 else { return }
        // Proportional widths; columns that would go below their minimum
        // are pinned there and the rest share what's left.
        var pinned = Set<Int>()
        var result = columnShares.map { $0 * target }
        for _ in 0..<cols.count {
            let free = target - pinned.reduce(0) { $0 + cols[$1].minWidth }
            let freeShare = cols.indices.filter { !pinned.contains($0) }.reduce(0) { $0 + columnShares[$1] }
            guard freeShare > 0 else { break }
            var changed = false
            for i in cols.indices where !pinned.contains(i) {
                let w = columnShares[i] / freeShare * free
                if w < cols[i].minWidth { pinned.insert(i); changed = true }
                result[i] = max(w, cols[i].minWidth)
            }
            if !changed { break }
        }
        for i in pinned { result[i] = cols[i].minWidth }
        // Rounding: the last column takes the remainder so the total is exact.
        var rounded = result.map { $0.rounded() }
        rounded[rounded.count - 1] = max(cols[cols.count - 1].minWidth, target - rounded.dropLast().reduce(0, +))
        fittingColumns = true
        for (i, c) in cols.enumerated() where abs(c.width - rounded[i]) > 0.25 { c.width = rounded[i] }
        fittingColumns = false
    }

    /// Right-click (or ⌃-click) on a row that isn't selected selects it
    /// first, like Finder, so the highlight matches what the menu acts on.
    /// On a row that's already part of the selection, the selection stays.
    override func menu(for event: NSEvent) -> NSMenu? {
        let row = row(at: convert(event.locationInWindow, from: nil))
        if row >= 0, !selectedRowIndexes.contains(row) {
            selectRowIndexes([row], byExtendingSelection: false)
        }
        return coordinator?.menu(forRow: row)
    }

    /// Drag-to-select from empty space, like Finder: a rectangle follows the
    /// mouse and every row it touches is selected (⌘/⇧ adds to the current
    /// selection). Autoscrolls at the edges. A click on empty space without
    /// dragging clears the selection. Mouse-downs on a row go to AppKit as
    /// usual (select, ⌘/⇧-click, drag files out).
    override func mouseDown(with event: NSEvent) {
        let start = convert(event.locationInWindow, from: nil)
        guard row(at: start) < 0, event.clickCount == 1, let window else {
            super.mouseDown(with: event)
            return
        }
        window.makeFirstResponder(self)
        let mods = event.modifierFlags
        let base: IndexSet = mods.contains(.command) || mods.contains(.shift) ? selectedRowIndexes : []
        let box = MarqueeBoxView()
        var dragging = false
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp { break }
            autoscroll(with: next)
            let p = convert(next.locationInWindow, from: nil)
            if !dragging {
                guard hypot(p.x - start.x, p.y - start.y) > 3 else { continue }
                dragging = true
                addSubview(box)
            }
            let rect = NSRect(x: min(start.x, p.x), y: min(start.y, p.y),
                              width: abs(p.x - start.x), height: abs(p.y - start.y))
            box.frame = rect
            var rows = base
            let hit = self.rows(in: rect)
            if hit.length > 0 { rows.formUnion(IndexSet(integersIn: hit.location..<(hit.location + hit.length))) }
            if rows != selectedRowIndexes { selectRowIndexes(rows, byExtendingSelection: false) }
        }
        box.removeFromSuperview()
        if !dragging, base.isEmpty, !selectedRowIndexes.isEmpty { deselectAll(nil) }
    }

    /// The stripes below the last row are drawn by AppKit's private
    /// `NSTableBackgroundView`, which is moved and resized when the row count
    /// changes but not always repainted, leaving the old stripes one row out
    /// of step. Force a full redraw, and redraw on later resizes too.
    func redrawEmptyAreaStripes() {
        for view in subviews where !(view is NSTableRowView) {
            view.layerContentsRedrawPolicy = .duringViewResize
            view.needsDisplay = true
        }
    }
}

/// The drag-to-select rectangle in the list: translucent grey with a thin
/// border, like Finder (and `MarqueeRectangle` in the grid).
final class MarqueeBoxView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.borderWidth = 1
    }
    required init?(coder: NSCoder) { fatalError() }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.12).cgColor
        layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.45).cgColor
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

// MARK: - Cells (plain AppKit, laid out by hand: no Auto Layout, no SwiftUI)

private func makeLabel(font: NSFont, color: NSColor, alignment: NSTextAlignment = .left,
                       truncation: NSLineBreakMode = .byTruncatingTail) -> NSTextField {
    let f = NSTextField(labelWithString: "")
    f.font = font
    f.textColor = color
    f.alignment = alignment
    f.lineBreakMode = truncation
    f.maximumNumberOfLines = 1
    f.cell?.truncatesLastVisibleLine = true
    return f
}

private let cellFont = NSFont.systemFont(ofSize: NSFont.systemFontSize)
/// One line of `cellFont` in a label (fixed, so layout never measures text).
private let lineHeight: CGFloat = ceil(NSTextField(labelWithString: "Ag").cell?.cellSize.height ?? 16)
private let digitsFont = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)

/// Date / Type / Size: one secondary-coloured label.
final class TextCell: NSTableCellView {
    private let label: NSTextField

    init(id: NSUserInterfaceItemIdentifier, digits: Bool = false, alignment: NSTextAlignment = .left) {
        label = makeLabel(font: digits ? digitsFont : cellFont, color: .secondaryLabelColor, alignment: alignment)
        super.init(frame: .zero)
        identifier = id
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError() }

    func set(_ text: String, hidden: Bool) {
        if label.stringValue != text { label.stringValue = text }
        alphaValue = hidden ? 0.55 : 1
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { label.textColor = backgroundStyle == .emphasized ? .alternateSelectedControlTextColor : .secondaryLabelColor }
    }

    override func layout() {
        super.layout()
        let h = lineHeight
        label.frame = NSRect(x: 2, y: (bounds.height - h) / 2, width: bounds.width - 4, height: h)
    }
}

/// Name column: icon, name (or the rename field), tag dots, git badge.
final class NameCell: NSTableCellView, NSTextFieldDelegate {
    private let icon = NSImageView()
    private let label = makeLabel(font: cellFont, color: .labelColor, truncation: .byTruncatingMiddle)
    private let dots = TagDotsView()
    private let badge = makeLabel(font: NSFont.systemFont(ofSize: 10, weight: .bold).rounded, color: .systemOrange, alignment: .center)
    private var field: NSTextField?
    private weak var coordinator: FileTable.Coordinator?
    private var finished = false

    init(id: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        identifier = id
        icon.imageScaling = .scaleProportionallyUpOrDown
        for v in [icon, label, dots, badge] as [NSView] { addSubview(v) }
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(_ item: FileItem, badge gitBadge: GitBadge?, renaming: Bool, coordinator: FileTable.Coordinator) {
        self.coordinator = coordinator
        icon.image = IconCache.shared.listIcon(for: item.url)
        if label.stringValue != item.name { label.stringValue = item.name }
        dots.tags = item.tags
        if let gitBadge {
            badge.stringValue = gitBadge.rawValue
            badge.textColor = NSColor(gitBadge.color)
            badge.toolTip = gitBadge.help
            badge.isHidden = false
        } else {
            badge.isHidden = true
        }
        alphaValue = item.isHidden ? 0.55 : 1
        if renaming { beginRename(item) } else { endRenameUI() }
        needsLayout = true
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { label.textColor = backgroundStyle == .emphasized ? .alternateSelectedControlTextColor : .labelColor }
    }

    override func layout() {
        super.layout()
        let h = bounds.height
        icon.frame = NSRect(x: 2, y: (h - 16) / 2, width: 16, height: 16)
        var right = bounds.width - 2
        if !badge.isHidden {
            badge.frame = NSRect(x: right - 12, y: (h - 14) / 2, width: 12, height: 14)
            right -= 18
        }
        let x: CGFloat = 24
        if let field {
            field.frame = NSRect(x: x - 2, y: (h - 20) / 2, width: max(40, right - x + 2), height: 20)
            return
        }
        // Not intrinsicContentSize: on reused cells it came back far too
        // small, so names were cut off ("P…lic") with plenty of room.
        let textH = lineHeight
        let available = max(0, right - x)
        if dots.tags.isEmpty {
            label.frame = NSRect(x: x, y: (h - textH) / 2, width: available, height: textH)
            dots.isHidden = true
        } else {
            // Tag dots sit right after the name, so measure the text itself.
            let dotsW = dots.intrinsicContentSize.width
            let needed = ceil(label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: 10_000, height: textH)).width ?? available)
            let textW = min(needed, max(0, available - dotsW - 6))
            label.frame = NSRect(x: x, y: (h - textH) / 2, width: textW, height: textH)
            dots.frame = NSRect(x: x + textW + 6, y: (h - 9) / 2, width: dotsW, height: 9)
            dots.isHidden = false
        }
    }

    // Inline rename: an editable field over the name. Selects the name
    // without the extension (whole name for folders). Return commits, Esc
    // cancels, clicking elsewhere commits.

    private func beginRename(_ item: FileItem) {
        guard field == nil else { return }
        finished = false
        let f = NSTextField(string: item.url.lastPathComponent)
        f.font = cellFont
        f.isBezeled = false
        f.isBordered = false
        f.drawsBackground = true
        f.backgroundColor = .textBackgroundColor
        f.focusRingType = .exterior
        f.usesSingleLineMode = true
        f.lineBreakMode = .byClipping
        f.cell?.isScrollable = true
        f.delegate = self
        field = f
        addSubview(f)
        label.isHidden = true
        dots.isHidden = true
        needsLayout = true
        let selectWhole = item.isFolder
        DispatchQueue.main.async { [weak f] in
            guard let f, let window = f.window else { return }
            window.makeFirstResponder(f)
            let name = f.stringValue as NSString
            let ext = name.pathExtension
            let length = (selectWhole || ext.isEmpty) ? name.length : name.length - ext.utf16.count - 1
            f.currentEditor()?.selectedRange = NSRange(location: 0, length: max(0, length))
        }
    }

    private func endRenameUI() {
        guard let f = field else { return }
        field = nil
        f.delegate = nil
        f.removeFromSuperview()
        label.isHidden = false
        needsLayout = true
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): finish(commit: true); return true
        case #selector(NSResponder.cancelOperation(_:)): finish(commit: false); return true
        default: return false
        }
    }

    func controlTextDidEndEditing(_ obj: Notification) { finish(commit: true) }

    private func finish(commit: Bool) {
        guard !finished, let f = field else { return }
        finished = true
        let text = f.stringValue
        let coordinator = coordinator
        DispatchQueue.main.async { coordinator?.finishRename(text, commit: commit) }
    }
}

/// Up to three overlapping Finder tag dots.
final class TagDotsView: NSView {
    var tags: [String] = [] {
        didSet { if tags != oldValue { needsDisplay = true; invalidateIntrinsicContentSize() } }
    }

    override var intrinsicContentSize: NSSize {
        let n = min(tags.count, 3)
        return NSSize(width: n == 0 ? 0 : CGFloat(9 + (n - 1) * 5), height: 9)
    }

    override func draw(_ dirtyRect: NSRect) {
        for (i, tag) in tags.prefix(3).enumerated() {
            let r = NSRect(x: CGFloat(i * 5), y: 0, width: 9, height: 9)
            if let c = TagColors.color(for: tag) {
                NSColor(c).setFill()
                NSBezierPath(ovalIn: r).fill()
                NSColor.controlBackgroundColor.setStroke()
                let p = NSBezierPath(ovalIn: r.insetBy(dx: 0.5, dy: 0.5)); p.lineWidth = 1; p.stroke()
            } else {
                NSColor.secondaryLabelColor.setStroke()
                let p = NSBezierPath(ovalIn: r.insetBy(dx: 0.75, dy: 0.75)); p.lineWidth = 1.5; p.stroke()
            }
        }
    }
}

private extension NSFont {
    /// SF Rounded variant, for the git badge letter.
    var rounded: NSFont {
        guard let d = fontDescriptor.withDesign(.rounded) else { return self }
        return NSFont(descriptor: d, size: pointSize) ?? self
    }
}
