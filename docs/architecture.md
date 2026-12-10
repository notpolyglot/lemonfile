# Architecture

## Source layout

```
Package.swift                 SwiftPM manifest (macOS 26, Swift 5 mode)
Resources/Info.plist          Bundle metadata + privacy usage strings
scripts/
  build-app.sh                Builds and signs build/LemonFile.app (--dmg for the installer)
  bump-version.sh             Bumps the version in Info.plist (patch/minor/major)
  make-icon.swift             Draws the app icon (lemon folder on Mediterranean blue)
  screenshots.sh              Regenerates the README screenshots (window-only captures)
  make-demo-images.swift      Sample "photos" for the screenshot demo folder
Sources/CArchive/               Declarations for the system libarchive (macOS ships the library, not its headers)
Sources/LemonFile/
  LemonFileApp.swift          @main App: WindowGroup(for: URL), hidden titlebar, Settings, commands
  DemoMode.swift              Debug-only screenshot mode (demo folder, hides personal sidebar data)
  Model/
    FileItem.swift            One directory entry (incl. Finder tags) + URL.normalized helper
    FileOperations.swift      Copy/move/trash/rename/create with undo, name-clash prompts, progress,
                              compress/extract, tags, Empty Trash
    ArchiveExtractor.swift    RAR extraction through libarchive; finds every part of a multi-part RAR
    QuickLookAndKeys.swift    Quick Look panel controller + app-wide keys (Space, type-to-select, grid arrows)
    Extras.swift              Recents (Spotlight), GitStatus, FolderSizes, tag colours, badge views
    BrowserModel.swift        Per-window state: location, history, listing, selection, file ops
    DirectoryWatcher.swift    kqueue watcher that reloads on changes
    AppCatalog.swift          Finds and launches terminals, editors and "Open With" apps
    Places.swift              Default sidebar Places, Favorites (customisable, persisted), VolumeMonitor
    PermissionsManager.swift  Full Disk Access check, per-folder prompts, first-launch flag
    SyntaxHighlighter.swift   Regex-based syntax highlighting for the gallery editor
    PropertiesModel.swift     Gathers file info, permissions, Spotlight/EXIF metadata, xattrs; counts folders
    Thumbnails.swift          IconCache, ThumbnailLoader (Quick Look), ThumbnailView, FileIcon
  Views/
    ContentView.swift         Window layout, error alert, FileArea (picks the view mode)
    EditorPane.swift          EditableFileArea (files + editor split) and the EditorPane
    HeaderBar.swift           TitleStrip (drag strip with the title) + custom header bar below it + HeaderButton
    WindowChrome.swift        One-time AppKit window setup: transparent titlebar, sidebar width
    PathBar.swift             Breadcrumb path bar (CrumbLayout) with an editable location field
    InlineRenameField.swift   AppKit NSTextField for in-place rename (focus + selected range)
    SidebarView.swift         Recents / Favourites / Devices / Trash (custom Finder-style rows)
    FileListView.swift        List view wrapper + ScrollerPin
    FileTable.swift           The list's table in plain AppKit (NSTableView, data source, cells, drag-to-select)
    MarqueeSelection.swift    Drag-to-select rectangle for the grid and gallery filmstrip
    FileGridView.swift        Thumbnail grid
    GalleryView.swift         Large preview + Finder-style filmstrip
    TextEditorView.swift      Gallery mini text editor (TextFileEditor model + NSTextView wrapper)
    FileContextMenu.swift     Shared right-click menu + OpenWithMenu
    StatusBar.swift           Plain bottom bar: item counts, free space, zoom slider
    Commands.swift            Menu bar commands and keyboard shortcuts
    SettingsView.swift        Default terminal and editor pickers
    QuickOpenView.swift       ⌘P fuzzy finder (index + search)
    PermissionsView.swift     Permissions panel (first-launch sheet + Settings tab)
    PropertiesView.swift      Properties window: General · Permissions · Metadata tabs
```

## Data flow

```
          WindowGroup(for: URL)
                  │  (one per window)
                  ▼
   ContentView ── @StateObject BrowserModel ──► .focusedSceneObject
     │                    ▲     │                       │
     │ passes model       │     │ load()                ▼
     ▼                    │     ▼               FileCommands (@FocusedObject)
 Sidebar / HeaderBar /    │  Task.detached → FileItem.contents(of:)
 List / Grid / Gallery /  │     │
 StatusBar                │     ▼
     │ user actions ──────┘  items ─► displayItems (filter → sort → folders first)
     │                                  ▲
     └─ DirectoryWatcher ── change ─────┘ reload(keepSelection)
```

- **`BrowserModel`** (`@MainActor ObservableObject`) is the only source of truth for a window. Views get it as `@ObservedObject` and never keep their own copy of the listing.
- **Each window has its own model.** `WindowGroup(for: URL.self)` lets *Open in New Window* call `openWindow(value: url)`. ⌘N opens Home.
- **Menu commands** reach the frontmost window's model through `.focusedSceneObject(model)` in the view and `@FocusedObject` in `FileCommands`. SwiftUI reports no focused object while an AppKit view such as the editor's `NSTextView` has focus, so `FileCommands.model` falls back to `BrowserModel.forKeyWindow()`. That's a weak registry of models, each told its window by `WindowChrome`. Without the fallback, ⌘E and other shortcuts silently did nothing while typing in the editor.
- **Shared singletons** hold data that isn't tied to a window: `AppCatalog.shared`, `Favorites.shared`, `VolumeMonitor.shared`, `IconCache.shared` and `ThumbnailLoader.shared`.

## Key decisions

### URL normalisation
The same folder can come back from different APIs as different URLs: with or without a trailing slash, with `..`, or as a `file://` reference. `URL.normalized` (in `FileItem.swift`) turns every URL into a standardised, slash-free URL. All URLs stored in the model, selection, history, favourites and sidebar tags are normalised, so `==` works as expected.

### Listing
`FileItem.contents(of:showHidden:)` reads all metadata in one `contentsOfDirectory(includingPropertiesForKeys:)` call, off the main thread. A load is dropped if the user has navigated elsewhere before it finishes (the `url == currentURL` check). Symlinks to folders count as folders. Packages such as `.app` are directories, but `isFolder` is false for them, so they open instead of being navigated into. *Show Package Contents* calls `navigate(to:)` on the bundle directly.

### List view (AppKit table)
The list is a plain AppKit `NSTableView` (`FileTable`, an `NSViewRepresentable`), not SwiftUI's `Table`. Profiling a folder switch showed SwiftUI's `Table` costing ~80 ms of main-thread work even for 400 rows: it diffed every row, built SwiftUI cells, measured each visible row's height and re-laid out the window. With `NSTableView` a folder switch is one `reloadData()`. AppKit asks only for the ~35 visible rows, and the cells (`NameCell`, `TextCell`) are plain AppKit views, laid out by hand and reused.

- **Columns & sorting:** each column has a `sortDescriptorPrototype`. Clicking a header sets `model.sortOrder` (`KeyPathComparator`: name and type use `.localizedStandard`; size uses `sortSize`, which is -1 for folders). The table's sort indicator follows `model.sortOrder`. The grid and gallery use the same order. **Column widths follow the window proportionally:** `FileTableView` remembers each column's share of the total (`columnShares`, from the saved widths and updated when you drag a divider). After AppKit tiles the table, `fitColumnsToShares()` re-splits the visible width by those shares, within each column's minimum. The visible width is the scroll view's width minus the side margins and column spacing, measured from `rect(ofColumn:)`. So the columns always fill the width exactly: no stray divider after Size, and no overflow when shrinking. AppKit's own styles don't do this. `uniformColumnAutoresizingStyle` adds the same number of points to every column (measured: Size grew to 209 pt at 1400 pt, Date shrank to 85 pt at 800 pt), and `lastColumnOnlyAutoresizingStyle` only changes Size, leaving the table wider than the window when shrinking. Verified at 650/800/1100/1400 pt: the widths kept their ratios and always fit. Column widths and the sort direction are saved between launches (`autosaveName`; on launch the restored sort is passed to `model.sortOrder`).
- **Selection** syncs both ways with `model.selection`. A `syncing` flag stops programmatic changes from writing back. A selection change from outside the table (type-to-select, reveal) scrolls it into view.
- **Right-click** uses the same SwiftUI `FileContextMenu` as the grid and gallery, turned into an `NSMenu` by `NSHostingMenu`. There's no scene environment there, so `openWindow` is passed in (`openWindowOverride`).
- **Drag & drop:** rows drag out as file URLs. Dropping onto a folder row drops into that folder (the row highlights). Dropping anywhere else retargets to the whole table and drops into the current folder. Both go through `model.drop`. Whether the pointer is on a folder is decided by hit-testing the drag location (`folderRowUnderPointer`), not by NSTableView's proposed row. Over the empty space below the files, NSTableView proposes a drop *onto the last row*, which would have moved a dragged item into that folder. Dragging an item over empty space in its own folder shows no highlight and does nothing on release, like Finder.
- **Lazy extras:** the Size cell asks `FolderSizes` for a folder's size only when the cell is configured, so only on-screen rows ask. When a size arrives, only the visible Size cells reload. Git badges, rename state and the folder-sizes setting likewise reload just the affected cells.
- **Fixed 24 pt rows** (`usesAutomaticRowHeights = false`).
- **Icons** come from `IconCache.listIcon(for:)`: a 16 pt bitmap rendered once per path. The lazy IconServices images were re-rendered from a placeholder each time a cell showed them.
- **Files scroll under the header bar:** `FileListView` reads the top safe-area inset with a `GeometryReader`, the table ignores the top safe area, and the inset becomes the scroll view's `contentInsets.top`.
- **Overlay scroll bars** are pinned with KVO (`ScrollerPin`). With a mouse connected macOS uses legacy scroll bars, which take 17 pt but only appear in folders long enough to scroll. Measured: the visible width went 535 → 518 pt, so the stripes changed width from folder to folder. AppKit resets every scroll view when the system style changes, so `ScrollerPin` observes `scrollerStyle` and `hasHorizontalScroller` and undoes any change synchronously, before drawing. (SwiftUI's old `Table` also re-applied them on every update: selecting a row flipped the style back to legacy.) The **horizontal** scroll bar is off, because the columns always fill the width and AppKit otherwise drew an empty grey bar.
- **Stripe seam:** the stripes below the last row are drawn by AppKit's private `NSTableBackgroundView`, which is moved and resized when the row count changes but not always repainted. Measured: its frame went 125 → 101 pt for 5 → 4 rows with `needsDisplay` still false, which left the old stripes one row out of step. When the row count changes parity, `redrawEmptyAreaStripes()` forces a redraw and sets `layerContentsRedrawPolicy = .duringViewResize`.

### Selection
Selection is a `Set<URL>` on the model, used by all three views. The list's `NSTableView` syncs with it both ways (see above). The grid and gallery call `model.click(_:in:)`, which reads `NSEvent.modifierFlags` to handle ⌘-click toggling and ⇧-click ranges. Right-clicking uses `contextTargets(for:)`: the whole selection if the clicked item is part of it, otherwise only that item. Like Finder, right-clicking (or ⌃-clicking) an item that isn't selected **selects it**, so the highlight matches what the menu acts on. Right-clicking inside a multi-selection keeps it. The list does this in `FileTableView.menu(for:)`. SwiftUI's `.contextMenu` doesn't say which item was clicked, so grid cells and filmstrip thumbnails record the item under the pointer (`model.hoveredItem`, deliberately not `@Published`), and `MouseButtonController`'s local monitor calls `selectForContextMenu` on `rightMouseDown` / ⌃-`leftMouseDown` before the menu opens. Verified with synthesized events: a right-click on an unselected row selected it, and one inside a two-item selection kept both.

**Delete confirmation.** Every way of trashing (⌫ / fn⌫ / ⌘⌫, right-click → Delete, dropping onto the sidebar's Trash) goes through `trash(_:)`. It asks with a sheet on the window ("Delete “X”?", buttons Delete / Cancel, plus a "Don't ask again" suppression checkbox), then calls `performTrash`. It's a sheet rather than an app-modal alert so a drop isn't blocked. The setting is `confirmTrash` in UserDefaults (default on), and Settings → General has a toggle for it. Verified with a real ⌫ key event and clicks on the sheet's buttons: Cancel left the file in place, and Delete moved it to the Trash.

**Move confirmation.** Drag-and-drop *moves* (`drop(_:into:)` with `move == true`) ask first with a sheet ("Move “X” to “Folder”?", Move / Cancel, "Don't ask again"), because an accidental drag can move a file somewhere unexpected. It's shown on the next run-loop turn, after the drag session ends. Copies (⌥, another disk) don't ask, since nothing leaves its place, and neither does Cut + Paste (deliberate). The setting is `confirmMove` (default on), with a toggle in Settings → General. Verified by calling `drop` and clicking the sheet's buttons: Cancel left the file in place, and Move moved it.

**Drag to select (marquee).** In the list, `FileTableView.mouseDown` handles mouse-downs that land on no row. It runs a tracking loop (`nextEvent` for dragged/up events), draws a `MarqueeBoxView` and selects `rows(in:)` the rectangle, plus the previous selection when ⌘/⇧ is held. It also calls `autoscroll(with:)`. Mouse-downs on a row go to AppKit (selection, ⌘/⇧-click, drag out). Verified with posted mouse events: dragging from below the last row into row 2 selected rows 2–5, and a click on empty space cleared the selection. The grid and gallery filmstrip use `.marqueeSelection` / `.marqueeItem` (`MarqueeSelection.swift`). Each item reports its frame in a named coordinate space into `MarqueeFrames`, a plain non-observed store, so scrolling doesn't cause extra SwiftUI updates. A `DragGesture` on the content's background builds the rectangle and selects the items whose frames intersect it. The content is stretched to fill the visible area, so empty space below or beside the items works too.

### Thumbnails
`ThumbnailLoader` wraps `QLThumbnailGenerator.generateBestRepresentation`, so anything Quick Look can preview gets a real thumbnail. Results go in an `NSCache` keyed by path, size and modification time, so edited files don't show stale previews. `ThumbnailView` shows the file's icon until the thumbnail arrives, and it reloads through `.task(id:)` when the URL or size changes. The list view uses plain `NSWorkspace` icons (`FileIcon`) to keep scrolling fast.

### Context menus
`FileContextMenu` is a single view used by every mode. In the list it's attached with `.contextMenu(forSelectionType:primaryAction:)`, which also handles double-click. In the grid and gallery it's attached per cell. An empty `items` array means the menu is for the folder background. `OpenWithMenu` gets its app list from `AppCatalog.handlers(for:)`, which caches by content type so redrawing menus doesn't query LaunchServices over and over.

### File operations
Copy, move, duplicate and paste run in a `Task.detached` and choose clash-free names with `uniqueURL(named:in:copySuffix:)`, giving `name 2` or `name copy 2`. Delete uses `trashItem`, so it can be undone from the Trash. Drag-and-drop goes through `drop(_:into:move:)`. It skips items already in the destination folder, so dragging a file around its own folder does nothing instead of duplicating it. It also refuses to drop a folder into itself or one of its subfolders. *Cut* only remembers the URLs it cut. A paste whose pasteboard contents match those URLs exactly becomes a move.

### Sidebar
The sidebar uses a `ScrollView` of custom `SidebarRow`s, not `List(selection:)`, because the system list selection draws a solid accent fill. A row is selected when its URL equals `model.currentURL`. **Layout:** `ContentView` is a plain `HStack` (sidebar · 1px divider · file area), not a `NavigationSplitView`. On macOS 26 the split view draws its sidebar as a floating, inset glass panel, which looked odd under the title strip. The sidebar is a solid full-height column (`SidebarBackground`), and its colour follows `@Environment(\.appearsActive)` like Finder: #232323 when focused and #2C2C2C when not, in dark mode. The selected row uses Finder's colours, sampled from a screenshot: a solid #363636 pill with a #07A3FF label in dark mode. The label turns grey when the window isn't focused. **Width:** `SidebarResizeHandle` is an 8pt invisible grab area over the divider (`.pointerStyle(.columnResize)`). It drags the width between 200 and 320pt and saves it as `sidebarWidth`. The sidebar can't be hidden; the toggle button was removed. One side effect: you can't move through the sidebar with arrow keys, and favourites can't be dragged to reorder (use *Move Up / Move Down* in their context menu). **Favourites storage:** `Favorites` saves `[{path, name, symbol}]` under the `favorites` UserDefaults key. No key means "use `Place.standard`", so *Reset to Default* just deletes the key. On first launch it folds the old `bookmarks` key into the list and removes it. **Ejecting:** `VolumeMonitor.eject` uses `FileManager.unmountVolume(at:options: .allPartitionsAndEjectDisk)`, which is asynchronous. The old `NSWorkspace.unmountAndEjectDevice` is synchronous and froze the app for the whole unmount. Windows showing the drive navigate Home first and pending folder-size scans are dropped, so LemonFile doesn't keep the drive busy. `ejecting` drives show a spinner instead of the eject button, and an error is shown in an alert.

### Header bar (no NSToolbar)
An earlier version put the header controls in a SwiftUI `.toolbar`. NSToolbar lays items out at their ideal width and doesn't stretch or shrink SwiftUI-hosted items. A narrow window therefore sent items into a » overflow menu, and the workarounds (resetting item priorities, feeding measured widths back into the toolbar) were glitchy. We measured that even a single flexible toolbar item stayed at about 210–330pt instead of filling the bar. So the toolbar was dropped:

- **`FilesApp`** uses `.windowStyle(.hiddenTitleBar)`, and SwiftUI adds no toolbar items. There's no sidebar toggle; the sidebar is always shown.
- **`WindowChrome`** runs once per window. It sets a transparent titlebar with `fullSizeContentView` and **no** `NSToolbar`, so the titlebar keeps its short default height. (An earlier version added an empty unified toolbar to make the titlebar 52pt, putting the traffic lights inside the header bar. But then the header was almost all controls, so it was hard to find a spot to drag the window.)
- **`TitleStrip`** (32pt) fills the titlebar row above the file area. It shows the folder name, centred, and the whole strip drags the window. The traffic lights sit in this row, so `HeaderBar` sits below it on its own row and never needs to dodge them, even with the sidebar hidden.
- **`HeaderBar`** is a plain SwiftUI `HStack` in a top `safeAreaInset` of the file area. The file area uses `.ignoresSafeArea(.container, edges: .top)`, so the bar reaches the top of the window. The path bar has `maxWidth: .infinity` and uses `ViewThatFits` to drop leading folders. Below `HeaderBar.compactWidth` (520pt), the view-mode buttons move into the ⋯ menu. That switch depends on the bar's width, which comes from the window, so it can't feed back into the layout.
- **Window dragging** uses `WindowDragGesture()` on the whole `TitleStrip` and on the header bar's empty background. Double-clicking either calls `zoom`.
- **Search** is `model.isSearching`: the path bar is replaced by a search field. `beginSearch()` and `endSearch()` handle it, and ⌘F is wired up in `FileCommands`.

### Inline rename
`model.renameTarget` holds the item being renamed. The grid and gallery swap that item's name label for `InlineRenameField`, an `NSViewRepresentable` around `NSTextField` (SwiftUI's `TextField` can't reliably take focus or set a selected range). The list's `NameCell` puts the same kind of `NSTextField` over the name itself, with the same rules. On appearing, it makes itself first responder and selects the name up to the extension (the whole name for folders). Return commits (`insertNewline`), Esc cancels (`cancelOperation`), and losing focus commits. A `finished` flag stops Return and end-of-editing from committing twice. A probe verified this end to end: `untitled.txt` was selected as `{0, 8}`, typing plus Return gave `notes.txt`, a folder was selected whole, and Esc cancelled.

### Properties window
`LemonFileApp` has two `WindowGroup`s that both take a `URL`: the browser (`WindowID.browser`) and Properties (`WindowID.properties`). Because their types match, every `openWindow` call names the ID. `PropertiesModel` collects everything when the window opens:

- **`URLResourceValues`**: sizes, dates, type, flags and volume.
- **`FileManager.attributesOfItem`**: owner, group, POSIX mode and inode.
- **Spotlight** (`MDItemCopyAttributes`, with `MDSchemaCopyDisplayNameForAttribute` for readable labels).
- **ImageIO** (`CGImageSourceCopyPropertiesAtIndex`, one section per sub-dictionary).
- **`listxattr`/`getxattr`**: extended attribute names and sizes.

Image dimensions come from Spotlight, falling back to ImageIO when the file isn't indexed yet. Folder totals come from an `AsyncStream` fed by a detached `FileManager.enumerator` walk, which reports every 400 items. Closing the window ends the stream, and that cancels the walk.

### Gallery text editor
`GalleryView` shows `TextEditorStage` instead of a Quick Look preview when `TextFileEditor.canEdit` matches. That means the content type conforms to text, source code, JSON, XML or property list, or the extension is in a list of common text formats, and the file is at most 2 MB.

- **Loading:** `TextFileEditor` loads off the main thread. It rejects data containing NUL bytes (binary) and decodes as UTF-8, then UTF-16 when there's a byte-order mark, then the encoding `NSString` detects.
- **Explicit save only:** `edited()` just compares the text with what's on disk (`isDirty`). `save()` writes with `Data.write(options: [])`, in place rather than through a temp file and rename, so extended attributes such as Finder tags and the file's identity survive. Revert re-runs `load()`.
- **Unsaved edits:** when the stage disappears (another file selected, window closed) with unsaved edits, `confirmSaveIfNeeded()` shows a Save / Don't Save alert. `AppDelegate.applicationShouldTerminate` calls `confirmBeforeQuit()` across all live editors, which are tracked in a weak `NSHashTable`.
- **⌘S:** a normal *File → Save* menu item. It sits in the `.newItem` group because SwiftUI drops the standard `.saveItem` slot in non-document apps. It saves `TextFileEditor.saveTarget()`, the editor with unsaved edits in the key window, which is recorded when you type. SwiftUI focused values aren't used here because they didn't reliably reach the menu from an AppKit text view. A UI probe verified it: type in the gallery editor, the file on disk is unchanged, a synthetic ⌘S through the main menu writes it.
- **Highlighting:** `SyntaxHighlighter` (`Model/SyntaxHighlighter.swift`) maps the file extension to a list of token rules, joins them into one regex alternation and scans left to right, so the earliest token wins. A `//` inside a string stays a string. It sets attributes only (no undo entries) and re-runs 120 ms after typing pauses. Colours are dynamic `NSColor`s with light and dark variants.
- **Keys:** the gallery's ← / → / Return handlers return `.ignored` while an `NSText` is first responder, so typing isn't hijacked. Esc in the editor resigns first responder.

### Editor pane
`EditableFileArea` wraps the file view. When `model.editingURL` is set (Edit / ⌘E), it shows an `EditorPane`. The pane appears in a `VSplitView` (bottom) or `HSplitView` (right), depending on the `editorPosition` user default, or on its own when it's maximised or when the area is below 700pt wide (right) or 480pt tall (bottom). It measures the area with `onGeometryChange`. The pane reuses `TextFileEditor`, `EditorTextView` and the shared `SaveControls`. It's keyed with `.id(url)`, so opening another file creates a fresh editor, and the old one's `onDisappear` asks about unsaved edits. The status bar sits under the file view only, so it never covers the editor.

A UI probe verified it in a real window:
- With the editor at the bottom, the files sit above it.
- With the editor on the right in a window too narrow to split, the editor fills the file area.
- ⌘S saved to disk.
- ⌘E closed the pane while the text view had focus (after the key-window fallback).

### Undo
File operations reduce to *moves* and *created items*, recorded in a `FileChange`:
- **Moves:** rename, move, trash (a move into the Trash), and Replace (trashing the old item first).
- **Created items:** copies, new items, archives, extracted files.

`record(_:as:)` registers an undo on the window's `UndoManager`. Undo trashes the created items and moves everything back in reverse order. Redo moves forward again and restores the created items from where undo left them in the Trash. A closure that re-registers itself with undo and redo swapped gives redo for free, because registrations made while undoing go on the redo stack. Edit → Undo reaches it through the responder chain (the window's `undoManager`), so text fields still get their own text undo.

### Transfers and name clashes
`transfer(_:into:move:name:)` resolves clashes up front on the main thread (`NSAlert`: Keep Both / Replace / Skip / Stop, with *Apply to all*), trashes items being replaced, then runs the copies or moves in a detached task. It reports progress to `model.operation` if the work takes more than 400 ms. `drop(_:into:)` decides move or copy like Finder: it compares `volumeIdentifier`, and ⌥ forces a copy.

### Quick Look and keys
`AppDelegate` is an `NSResponder` and implements `acceptsPreviewPanelControl` / `begin…` / `endPreviewPanelControl`. `QLPreviewPanel` finds its controller in the responder chain, which includes the app delegate. `QuickLookController` is the data source, and its `handle event` delegate turns arrow keys into `moveSelection`. `KeyboardController` is a local `NSEvent` key-down monitor that handles Space (Quick Look), Return (open), grid arrows (using `model.gridColumns`, measured by the grid) and type-to-select. It acts only when the key window is a browser with no sheet, no rename in progress, and no text view or field as first responder. `MouseButtonController` is a local `.otherMouseDown` monitor for the mouse side buttons: button 3 is back and button 4 is forward. It finds the browser whose `window` is `event.window` (via `BrowserModel.all`), so it works on the window under the pointer. Sheets block it.

### Recents, git and folder sizes
- **Recents** is a virtual location (`BrowserModel.recentsURL`), filled by a synchronous `MDQuery` (last used in the last 30 days, `public.content`, scoped to Home) on a background thread. New / Paste / Go Up are disabled there.
- **Git status** finds the repo root by walking up to a `.git`, runs `git status --porcelain=v1 -z -unormal` from a real git binary (never the `/usr/bin/git` stub), and maps the results to the items shown. That includes "contains changes" for folders and "untracked" for items inside an untracked folder.
- **FolderSizes** is a shared queue: two walks at a time at background priority, cached for 60 s, with queued work dropped on navigation.

All of this was exercised by a probe in the real app:
- undo and redo of rename, trash, duplicate and new folder
- Keep Both, Replace, and undoing a Replace
- a drag-move and its undo
- compress and extract, including a fix so single-file zips don't store the parent folder
- RAR4 and RAR5 extraction with the built-in `bsdtar`
- multi-part RAR extraction (`.part1.rar`… and `.rar` + `.r00`…) through libarchive, tested on libarchive's own 4-part RAR4 and 8-part RAR5 test sets

### Why RAR goes through libarchive directly

`bsdtar` only reads the one file it's given, so a multi-part RAR fails at the end of part 1. `ArchiveExtractor` calls the same libarchive that `bsdtar` uses (`/usr/lib/libarchive.2.dylib`, linked as `-larchive`) and passes every part to `archive_read_open_filenames`, so the parts are read as one archive. macOS ships the library but not `archive.h`, so `Sources/CArchive` declares the few functions used. Entries are written under a staging folder with `SECURE_NODOTDOT` and `SECURE_SYMLINKS`, and leading `/` is stripped, so nothing lands outside it. Zip still uses `ditto`, and the other formats still use `bsdtar`.
- tags, folder size, type-to-select, the quick-open search, and git badges (M, U, •)
- Quick Look opened by a queued Space key

### Loading speed (folder switches should be instant)
Opening a folder should feel instant. There's never a spinner in the file view, and showing an empty view while a folder is still loading counts as a bug. Measured with a benchmark that opens folders inside the running app (release build) and records the time until the table shows every row, plus the longest main-thread freeze:

| Folder | Items | Before (click → rows / longest freeze) | After |
|---|---|---|---|
| node_modules | 407 | 164–179 ms / 86–100 ms | 49–60 ms / 36–48 ms |
| /usr/bin | 924 | 196–206 ms / 148–160 ms | 66–73 ms / 36–43 ms |
| PrivateFrameworks | 2,232 | 298–303 ms / 130–190 ms | 110–120 ms / 37–45 ms |
| synthetic | 10,000 | ~1,000 ms / 284–304 ms | 117–121 ms / 30–37 ms |

For large folders the remaining time is reading the folder off the main thread, so the UI stays responsive. What fixed it, in order of impact:

- **AppKit table** instead of SwiftUI's `Table` (see *List view*).
- **One UI update per navigation:** `navigate(to:history:select:)` reads the folder first, then changes history, path, rows, selection and search state in one synchronous commit. Before, there were 15–16 separate model changes per folder switch, spread over several run-loop turns, and each re-rendered the whole window. Writes that don't change a value are skipped. If reading takes longer than `commitDeadline` (100 ms), the switch happens anyway with an empty list that fills in when the files arrive, and the status bar shows a small spinner in its corner (`isSlowListing`).
- **Most important data first:** the listing reads only cheap keys (`FileItem.fastKeys`). On 10,000 files, three keys cost most of the time and aren't needed for the first frame: `localizedName` (+205 ms), `localizedTypeDescription` (+186 ms) and `tagNames` (+89 ms). Display names and tags are read afterwards by `FileItem.details(for:)`, off the main thread. Usually nothing differs, so that causes no extra update. Then come git status and free space. Folder sizes are requested only by visible rows.
- **Type column from a cache:** `TypeNames` reads the real `localizedTypeDescriptionKey` for the first file of each content type and reuses it, so it's Finder's wording ("JSON Document", "Swift Source") at a fraction of the cost. Checked against 13,642 files: every label matched (volumes are special-cased as "Volume").
- **No URL normalising per file:** a listing entry is `dir.appendingPathComponent(name)`. That's identical to `normalized` for a normalised `dir`, with 0 mismatches across 13,642 files, and saves 76 ms per 10,000.
- **Sorting off the main thread:** `BrowserModel.listing(of:showHidden:order:)` returns items already in display order. `updateDisplayItems` only sorts when the sort order changes or items were changed in place (`itemsSortedBy`). Sorting 10,000 names with the locale-aware comparison took ~150 ms on the main thread.
- **Path bar layout:** `CrumbLayout` (a custom `Layout`) replaced a `ViewThatFits` with six candidate rows. SwiftUI measured all six on every update, and each rebuilt its buttons and drop targets on every folder change. Crumbs are identified by URL, so the parents' views are reused when going into a subfolder.
- **Free space off the main thread:** `volumeAvailableCapacityForImportantUsage` includes purgeable space and can take tens of milliseconds, so it runs in a detached task after the files are showing.
- **Icons:** ordinary files share one `NSWorkspace.icon(for: UTType)` per content type. The list caches a ready-made 16 pt bitmap per path.
