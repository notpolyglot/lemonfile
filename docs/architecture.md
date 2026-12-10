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
    PathBar.swift             Breadcrumb path bar with an editable location field
    InlineRenameField.swift   AppKit NSTextField for in-place rename (focus + selected range)
    SidebarView.swift         Recents / Favourites / Devices / Trash (custom Finder-style rows)
    FileListView.swift        Table (details view)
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

### Sorting
The `Table` binds `sortOrder: [KeyPathComparator<FileItem>]`. The grid and gallery reuse the same order. `displayItems` sorts, then splits the result into folders followed by files. Size sorting uses `sortSize`, which is -1 for folders. On appear, `FileListView` finds the underlying `NSTableView` and sets `lastColumnOnlyAutoresizingStyle` + `sizeLastColumnToFit()`, so the Size column runs to the right edge. Otherwise the header shows a stray divider after Size with an empty strip beside it. It also forces **overlay scroll bars** on the table's `NSScrollView`. With a mouse connected macOS uses legacy scroll bars, which take 17pt but only appear in folders long enough to scroll. Measured: the visible width went 535 → 518pt, so the stripes changed width from folder to folder. With overlay scroll bars it stays 535pt either way. These settings are **pinned with KVO** (`ScrollerPin`). SwiftUI's `Table` re-applies its own scroll view settings on every update. Measured: selecting a row flipped `scrollerStyle` back to legacy, and `hasHorizontalScroller` came back on right after setup. AppKit also resets them when the system style changes. So setting them once, or on certain events, always lost and the bar flickered. `ScrollerPin` observes both properties and undoes any change synchronously, before drawing. It's attached to the scroll view as an associated object, so it lives exactly as long as the scroll view. The **horizontal** scroll bar is turned off (`hasHorizontalScroller = false`). The columns always fill the width, and with overlay style AppKit otherwise drew an empty, unscrollable grey bar along the bottom.

### Selection
Selection is a `Set<URL>` on the model, used by all three views. The list's `Table` manages it natively. The grid and gallery call `model.click(_:in:)`, which reads `NSEvent.modifierFlags` to handle ⌘-click toggling and ⇧-click ranges. Right-clicking uses `contextTargets(for:)`: the whole selection if the clicked item is part of it, otherwise only that item. Building the menu doesn't change the selection.

### Thumbnails
`ThumbnailLoader` wraps `QLThumbnailGenerator.generateBestRepresentation`, so anything Quick Look can preview gets a real thumbnail. Results go in an `NSCache` keyed by path, size and modification time, so edited files don't show stale previews. `ThumbnailView` shows the file's icon until the thumbnail arrives, and it reloads through `.task(id:)` when the URL or size changes. The list view uses plain `NSWorkspace` icons (`FileIcon`) to keep scrolling fast.

### Context menus
`FileContextMenu` is a single view used by every mode. In the list it's attached with `.contextMenu(forSelectionType:primaryAction:)`, which also handles double-click. In the grid and gallery it's attached per cell. An empty `items` array means the menu is for the folder background. `OpenWithMenu` gets its app list from `AppCatalog.handlers(for:)`, which caches by content type so redrawing menus doesn't query LaunchServices over and over.

### File operations
Copy, move, duplicate and paste run in a `Task.detached` and choose clash-free names with `uniqueURL(named:in:copySuffix:)`, giving `name 2` or `name copy 2`. Delete uses `trashItem`, so it can be undone from the Trash. Drag-and-drop goes through `drop(_:into:move:)`. It skips items already in the destination folder, so dragging a file around its own folder does nothing instead of duplicating it. It also refuses to drop a folder into itself or one of its subfolders. *Cut* only remembers the URLs it cut. A paste whose pasteboard contents match those URLs exactly becomes a move.

### Sidebar
The sidebar uses a `ScrollView` of custom `SidebarRow`s, not `List(selection:)`, because the system list selection draws a solid accent fill. A row is selected when its URL equals `model.currentURL`. **Layout:** `ContentView` is a plain `HStack` (sidebar · 1px divider · file area), not a `NavigationSplitView`. On macOS 26 the split view draws its sidebar as a floating, inset glass panel, which looked odd under the title strip. The sidebar is a solid full-height column (`SidebarBackground`), and its colour follows `@Environment(\.appearsActive)` like Finder: #232323 when focused and #2C2C2C when not, in dark mode. The selected row uses Finder's colours, sampled from a screenshot: a solid #363636 pill with a #07A3FF label in dark mode. The label turns grey when the window isn't focused. **Width:** `SidebarResizeHandle` is an 8pt invisible grab area over the divider (`.pointerStyle(.columnResize)`). It drags the width between 200 and 320pt and saves it as `sidebarWidth`. The sidebar can't be hidden; the toggle button was removed. One side effect: you can't move through the sidebar with arrow keys, and favourites can't be dragged to reorder (use *Move Up / Move Down* in their context menu). **Favourites storage:** `Favorites` saves `[{path, name, symbol}]` under the `favorites` UserDefaults key. No key means "use `Place.standard`", so *Reset to Default* just deletes the key. On first launch it folds the old `bookmarks` key into the list and removes it.

### Header bar (no NSToolbar)
An earlier version put the header controls in a SwiftUI `.toolbar`. NSToolbar lays items out at their ideal width and doesn't stretch or shrink SwiftUI-hosted items. A narrow window therefore sent items into a » overflow menu, and the workarounds (resetting item priorities, feeding measured widths back into the toolbar) were glitchy. We measured that even a single flexible toolbar item stayed at about 210–330pt instead of filling the bar. So the toolbar was dropped:

- **`FilesApp`** uses `.windowStyle(.hiddenTitleBar)`, and SwiftUI adds no toolbar items. There's no sidebar toggle; the sidebar is always shown.
- **`WindowChrome`** runs once per window. It sets a transparent titlebar with `fullSizeContentView` and **no** `NSToolbar`, so the titlebar keeps its short default height. (An earlier version added an empty unified toolbar to make the titlebar 52pt, putting the traffic lights inside the header bar. But then the header was almost all controls, so it was hard to find a spot to drag the window.)
- **`TitleStrip`** (32pt) fills the titlebar row above the file area. It shows the folder name, centred, and the whole strip drags the window. The traffic lights sit in this row, so `HeaderBar` sits below it on its own row and never needs to dodge them, even with the sidebar hidden.
- **`HeaderBar`** is a plain SwiftUI `HStack` in a top `safeAreaInset` of the file area. The file area uses `.ignoresSafeArea(.container, edges: .top)`, so the bar reaches the top of the window. The path bar has `maxWidth: .infinity` and uses `ViewThatFits` to drop leading folders. Below `HeaderBar.compactWidth` (520pt), the view-mode buttons move into the ⋯ menu. That switch depends on the bar's width, which comes from the window, so it can't feed back into the layout.
- **Window dragging** uses `WindowDragGesture()` on the whole `TitleStrip` and on the header bar's empty background. Double-clicking either calls `zoom`.
- **Search** is `model.isSearching`: the path bar is replaced by a search field. `beginSearch()` and `endSearch()` handle it, and ⌘F is wired up in `FileCommands`.

### Inline rename
`model.renameTarget` holds the item being renamed, and each view swaps that item's name label for `InlineRenameField`. That field is an `NSViewRepresentable` around `NSTextField`, because SwiftUI's `TextField` can't reliably take focus or set a selected range inside a `Table` cell. On appearing, it makes itself first responder and selects the name up to the extension (the whole name for folders). Return commits (`insertNewline`), Esc cancels (`cancelOperation`), and losing focus commits. A `finished` flag stops Return and end-of-editing from committing twice. A probe verified this end to end: `untitled.txt` was selected as `{0, 8}`, typing plus Return gave `notes.txt`, a folder was selected whole, and Esc cancelled.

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

### Loading speed (no flicker)
Opening a folder should feel instant, and showing an empty view while a folder is still loading counts as a bug. Measured costs and what fixed them:

- **No empty flash:** `navigate(to:)` doesn't clear `items`. The previous listing stays on screen until the new folder's items arrive (a few ms). There's no separate "Folder Is Empty" screen: an empty folder (or search with no matches) shows the normal view, such as the striped list, with no rows. A spinner (`isSlowLoading`) appears only if loading takes more than 250 ms, for example on network drives.
- **Prefetched values:** `contentsOfDirectory(includingPropertiesForKeys:)` caches the requested values on the URLs it returns. `FileItem.init` reads from those URLs, then normalises. Normalising first threw the cache away and re-read every key from disk: 45 ms vs 0.2 ms for the home folder, and 21.6 vs 3.9 ms for 305 items. The display name comes from `.localizedNameKey` instead of a separate lookup.
- **Free space off the main thread:** `volumeAvailableCapacityForImportantUsage` includes purgeable space and can take tens of milliseconds, so `updateFreeSpace(for:)` runs it in a detached task after the files are already showing.
- **Cached display list:** `displayItems` is stored and recomputed only when `items`, `searchText` or `sortOrder` change, not on every SwiftUI redraw.
- **Icons per type:** ordinary files share one `NSWorkspace.icon(for: UTType)` per content type. Folders, apps and files with a custom icon (the Finder-info flag) are still looked up per file.
