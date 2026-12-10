# Features

## Window layout

```
┌──────────────┬───────────────────────────────────────────────────────┐
│ ● ● ●        │              macos-file-explorer                      │  title strip (drag here)
│              │ [‹ ›] [ ⌂ Home / code / macos-file-explorer ] [🔍 ≡ ▦ ▣ ⋯] │  header bar
│ Favourites   │ Name             Date modified   Type     Size        │
│  Home        │ 📁 Sources       08/12/2026 …    Folder               │
│  Desktop     │ 📁 docs          …               Folder               │
│  …           │ 📄 Package.swift …               Swift    1 KB        │
│ Devices      │                                                       │
│ Trash        │ 7 items, 1 selected (1 KB)          412 GB free  ─○─  │  status bar
└──────────────┴───────────────────────────────────────────────────────┘
```

- **Title strip:** a thin strip across the top, level with the traffic lights, showing the folder name. All of it is for dragging the window (double-click to zoom), so there's always an easy place to grab.
- **Header bar:** a custom bar below the title strip. Left to right: back/forward, the **path bar**, then search, the list/grid/gallery buttons and the ⋯ menu, all on Liquid Glass capsules. Empty parts of the bar also drag the window. **It never overflows:** below 520pt the view buttons move into the ⋯ menu, and the path bar shows fewer folders. Back/forward are always there, and the **back/forward side buttons on your mouse** work too. They act on the window under the pointer.
- **Path bar:** click a segment to jump to that folder. Paths under Home start with a ⌂ Home crumb, and volumes start with a drive crumb. Leading folders collapse into `…` to fit the space, down to just the current folder. Click `…` for a menu of every folder above the current one. **Click the empty part of it (like Windows) or press ⌘L** to type a path; `~`, absolute and relative paths all work. Typing a file's path opens its folder and selects the file. You can drop files on a crumb to move them there.
- **Sidebar**: a solid, full-height column (not the floating panel macOS 26 gives SwiftUI sidebars). Like Finder, it turns a lighter grey when the window isn't focused. Drag its right edge to resize it (200–320pt, remembered). Rows use Finder's colours: the selected row is a grey pill with a bright blue icon and label (grey when the window isn't focused), and other rows get a faint highlight on hover.
  - **Recents** (on its own at the top): files you've opened in the last 30 days, newest first, from Spotlight.
  - **AirDrop** (under Recents): click to open the system AirDrop window, where you can see nearby devices and set who can find you. **Drop files on it** to send them with the AirDrop share sheet (it beeps if AirDrop isn't available, e.g. Wi-Fi or Bluetooth is off). Finder's built-in AirDrop page uses private APIs, so it can't be shown inside the app.
  - *Favourites*: starts as Home, Desktop, Documents, Downloads, Pictures, Music, Movies, Applications, and is fully customisable. **Add** a folder by dragging it onto the section (the *Favourites* heading or the space between favourites), right-clicking it → *Add to Favourites*, or right-clicking the *Favourites* header → *Add Folder…*. Right-click a favourite to **Move Up / Move Down** or **Remove** it. **Reset Favourites to Default…** (right-click the header or a favourite, or in Settings → General) brings back the original list after asking. Folders saved by the old *Bookmarks* section are added to the end of Favourites the first time this version runs.
  - *Devices*: mounted volumes, with an eject button on removable drives. Ejecting happens in the background (the button shows a small spinner) and never freezes the app. Any window showing the drive goes back to Home first. If macOS can't eject it (for example a file is still open), an alert says why.
  - **Trash** (on its own at the bottom): right-click → *Empty Trash…*. Viewing the Trash needs Full Disk Access, which macOS protects.
  - Drop files onto any sidebar folder to move them there (onto Trash to trash them). Moves by drag and drop ask first ("Move “X” to “Folder”?"), so an accidental drag can't move anything; there's a "Don't ask again" checkbox and a switch in Settings → General. Copies (⌥-drag, another disk) don't ask.
- **Status bar:** a plain strip along the bottom of the file view. Shows item count, selection count and size, free space, and an icon-size slider in grid mode. If a folder takes a while to read (a network drive or a huge folder), a small spinner shows here. The file view itself never shows a loading spinner: the folder opens straight away and fills in.
- **Search** (🔍 or ⌘F): the path bar turns into a search field that filters the current folder as you type. Esc closes it and clears the filter, and so does navigating to another folder.

## View modes (⌘1 / ⌘2 / ⌘3)

| Mode | Description |
|---|---|
| **List** | A details table with Name, Date modified, Type and Size columns, with **striped rows** that keep the same size in every folder (the scroll bar floats over them). Click a header to sort; folders always come first. Columns resize with the window and keep their proportions; drag a divider to change them. Supports multi-select (⇧/⌘-click), double-click to open, and dragging rows out to other apps. Built on AppKit's `NSTableView`, so opening even very large folders (10,000+ files) is near-instant. |
| **Grid** | Icons with live **Quick Look thumbnails** for images, PDFs, videos, fonts and more. Change the size with ⌘= / ⌘- or the status bar slider (32–256 pt). ⌘-click to toggle, ⇧-click for a range. |
| **Gallery** | A large preview of the selected file, with a Finder-style filmstrip underneath (a plain row of thumbnails; the selected one has a soft grey frame). The file name only appears while renaming (F2). ← / → steps through files, Return opens. The next few previews load in the background so stepping feels instant. **Text files open in a built-in mini editor** (see below). |

Empty folders (and searches with no matches) keep the same view, such as the striped list, just with no files in it. There's no separate "Folder Is Empty" screen.

**Drag to select** works in every view mode, like Finder: drag from empty space and a grey rectangle follows the mouse. Everything it touches is selected as you drag. Hold ⌘ or ⇧ to add to the current selection; a plain click on empty space clears it. In the list, the selection rectangle scrolls the list when you reach the top or bottom edge; dragging from a file still drags the file out. In the gallery, every selected thumbnail in the filmstrip is highlighted.

The view mode, hidden files setting and icon size are saved between launches.

## Editor pane (list and grid views)

**Right-click a text file → Edit**, or press **⌘E**, to open it in a built-in editor pane next to your files. It's the same editor as the gallery's (explicit Save/⌘S, Revert, syntax highlighting, prompts for unsaved changes).

- **Bottom or right:** opens at the **bottom** by default. Switch with the position button in the pane's header, or in Settings → General → *Open text editor at*. The choice is remembered. Drag the divider to resize.
- **Fills the area when there's no room:** if the file area is under about 700pt wide (right) or 480pt tall (bottom), the editor takes the whole file area. The **⤢** button does that on demand, and pressing it again shows the files.
- **Keep browsing:** the file stays open while you select other files or change folders.
- **Close** with **✕** or **⌘E**. You're asked about unsaved changes.

## Mini text editor (gallery)

In gallery view, text files (plain text, Markdown, code, JSON/YAML/config and similar, up to 2 MB) appear in an **editable page** instead of a static preview. Click in and type:

- **Nothing is saved until you say so.** Click **Save** or press **⌘S** (File → Save). While you have unsaved edits, a bar shows *Unsaved changes* with **Revert** (reload from disk) and **Save**. Undoing back to the original clears it. This is deliberate, so a stray keystroke never changes a file.
- **Leaving with unsaved edits asks first:** switching to another file or closing the window prompts *Save* / *Don't Save*. Quitting shows one prompt for all unsaved files (*Save All* / *Don't Save* / *Cancel*).
- **Syntax highlighting** (Xcode-style colours, light and dark) for JSON, Markdown, YAML, TOML/INI/.env, HTML/XML/plist, CSS, Swift, Rust, JavaScript/TypeScript, Python, Go, C/C++/Objective-C, Java/Kotlin, shell, SQL, Ruby/PHP/Lua, plus .gitignore, Dockerfile and Makefile. Plain `.txt` stays plain. Files over 400 KB are editable but not highlighted, which keeps typing smooth.
- **No line wrapping:** long lines stay on one line and the editor scrolls sideways, like a code editor. Files always open at the top-left with the cursor at the start.
- **Editing:** monospaced text with undo/redo and ⌘F find. Smart quotes, dashes and autocorrect are off, so code and Markdown stay exactly as typed.
- **Esc** leaves the editor, so ← / → move through files again. While you're typing, arrows and Return stay in the editor.
- **Keeps the file intact:** saves in place, so tags, creation date and file identity are kept, in the file's original text encoding. If an edit adds characters that encoding can't store (for example an emoji in a Latin-1 file), the file is saved as UTF-8 and the badge says *Saved as UTF-8*.
- **Read-only** files can be read but not edited. Binary files, or anything that isn't really text, fall back to the normal preview.

## Renaming

**New Folder / New File, F2, or right-click → Rename** edits the name **in place**, like Finder: the name turns into a text field with the text selected. Files have just the name selected (`photo` of `photo.jpg`), so typing keeps the extension. Folders have the whole name selected. **Return** saves, **Esc** cancels, and clicking elsewhere saves. This works in list, grid and gallery.

## Properties (⌘I)

**Right-click → Properties** (or ⌘I) opens a Properties window for each selected item, or for the current folder if nothing is selected (up to 10 at once). Opening the same item again brings its window to the front.

| Tab | Shows |
|---|---|
| **General** | Kind, size (and exact byte count), size on disk, location, symlink target, type identifier, dimensions (images), duration (audio/video), hidden, default app. For folders, **contents and total size** are counted in the background with a live total. Dates: created, modified, last opened, added, attributes changed. *Show in Finder* and *Copy Path* buttons. |
| **Permissions** | Owner, group, locked, a read/write/execute grid for owner/group/everyone, mode as `rwxr-xr-x (755)`. Advanced: volume, file system, inode, hard links. |
| **Metadata** | **All** Spotlight metadata with macOS's own readable names, ImageIO sections for images (EXIF, TIFF, GPS, JFIF…), and extended attributes (quarantine, where-from, tags…). Has a filter field. Right-click any value to copy it. |

## Quick Look (Space)

Press **Space** (or ⌘Y, or right-click → Quick Look) to preview the selection in the system Quick Look panel. Images, PDFs, video, audio, documents and code all work. While it's open, the arrow keys move through the folder and the preview follows. Space closes it.

## Undo (⌘Z)

Every file operation can be undone with **⌘Z** and redone with **⇧⌘Z**, from Edit → Undo / Redo:

- rename, move (cut/paste, drag and drop), copy, duplicate
- Move to Trash (puts the items back where they were)
- New Folder / New File, Compress, Extract
- Replace: the item that was replaced comes back

Emptying the Trash can't be undone, and the app asks first.

## Copying, moving and name clashes

- **Drag and drop onto folders:** drop files on a folder in the list or grid, on a sidebar folder, or on a path bar crumb. Like Finder, on the same disk it **moves**, to another disk it **copies**, and holding **⌥** always copies. Each target highlights while you drag over it.
- **Name clashes:** if an item with the same name is already there, you're asked: **Keep Both** (adds " 2"), **Replace** (the old one goes to the Trash, so ⌘Z brings it back), **Skip** or **Stop**. *Apply to all* answers for the rest.
- **Progress:** anything that takes more than a moment shows its progress ("Copying 12 items… 4 of 12") in the status bar.

## Quick open (⌘P)

Press **⌘P** and type part of a name to find any file or folder **below the current folder**, including subfolders. It uses fuzzy matching, so `lmnstd` finds `lemonade-stand.json`, and matches at the start of a name or word rank highest. ↑ / ↓ choose and Return opens: folders open, and files are shown selected in their folder. It skips `node_modules`, `.git`, `~/Library` and package contents, and searches up to 60,000 items.

## Keyboard

- **Type to select:** start typing a name to jump to the first match. Letters typed within a second build up the name.
- **Grid view:** the arrow keys move the selection, ↑ / ↓ by a whole row.
- **Return** opens the selection.

None of these apply while you're typing in a text field or the editor.

## Compress & extract

- **Compress:** right-click → *Compress “name”* makes `name.zip`, and several items make `Archive.zip`. A folder keeps its folder inside the zip, the same as Finder.
- **Extract Here:** for `.zip`, `.rar`, `.7z`, `.tar`, `.tar.gz`/`.tgz`, `.tar.bz2`, `.tar.xz`, `.gz`, `.bz2` and `.xz`. A single top-level item lands next to the archive, and several go into a folder named after the archive, like Archive Utility. `__MACOSX` clutter is dropped.
- **RAR works without `unrar`:** extraction uses the `bsdtar` (libarchive) built into macOS, which reads RAR4 and RAR5. Finder's Archive Utility can't. **Multi-part RARs** work too (`Name.part1.rar`, `Name.part2.rar`… or `Name.rar`, `Name.r00`…): open any part and LemonFile finds the rest, starts from the first, and says which part is missing if one is. Opening several parts at once extracts the set once. Password-protected RARs aren't supported.
- **Double-click a `.rar` or `.7z`** to extract it right there, since macOS can't open them itself. On many Macs `.rar` is claimed by VLC, so LemonFile also shows the generic archive icon for them instead of VLC's.

## Tags, folder sizes & git

- **Finder tags:** coloured dots next to names (up to three, like Finder). Right-click → **Tags ▸** to add or remove Red, Orange, Yellow, Green, Blue, Purple or Gray on all selected items. Custom tags show as a grey ring.
- **Folder sizes:** the list's Size column shows each folder's total size, calculated in the background (two at a time, cached for a minute) and shown as "—" until ready. Turn it off with View → *Hide Folder Sizes*.
- **Git status:** inside a git repository, files get a coloured letter: **M** modified, **A** added, **U** untracked, **D** deleted, **R** renamed, **!** conflict. Folders with changes inside get a **•**. It only uses a real git install (Homebrew or the Xcode tools), so it never triggers the "install developer tools" popup. View → *Hide Git Status* turns it off.

## Right-click menu

**On a file or selection:**
- Open · Open With ▸ (default app first, then every app that can open the file, then *Other…*)
- Open in New Window (folders)
- **Show Package Contents** (apps and other bundles such as `.app`, `.bundle` or `.photoslibrary`): browse inside the bundle, like Finder. Double-clicking a bundle still opens it.
- **Open in ‹default terminal›** (e.g. *Open in Ghostty*): opens in the folder, or for a file, in the folder that contains it. The default is set in Settings → General. Other installed terminals are under **Open in Other Terminal ▸**
- **Open in VS Code / Zed / …**: one item per editor, or a submenu if you have more than 3
- **Quick Look** (or Space)
- Cut · Copy · Paste Into Folder · Duplicate · Rename · Move to Trash
- **Compress** (one item → `Name.zip`, several → `Archive.zip`) · **Extract Here** (archives) · **Share…** (AirDrop, Messages, Mail…) · **Tags ▸**
- Copy Path(s) · Show in Finder · Add to Sidebar
- **Properties**

**On empty space:**
- Empty Trash… (when viewing the Trash)
- New Folder · New File · Paste
- Open the current folder in a terminal or editor
- Show Hidden Files · View As ▸
- Copy Path · Show in Finder · Add to Sidebar
- **Properties** (of the current folder)

Sidebar items also have *Open in ‹terminal›*, *Open in ‹editor›* and *Copy Path*.

## Keyboard shortcuts

| Action | Shortcut |
|---|---|
| Back / Forward | ⌘[ / ⌘], or the **mouse side buttons** |
| Enclosing folder | ⌘↑ |
| Open selection | Return, ⌘↓ or double-click |
| Quick Look | Space or ⌘Y (← → / ↑ ↓ move through files while it's open) |
| Quick open (find any file or folder below this one) | ⌘P |
| Undo / Redo file operations | ⌘Z / ⇧⌘Z |
| Jump to a file by name | just start typing its name |
| Move the selection in grid view | arrow keys |
| Go to location | ⌘L |
| Search folder | ⌘F (Esc closes) |
| New window | ⌘N |
| New folder / New file | ⇧⌘N / ⌥⌘N |
| Rename (in place) | F2 |
| Edit text file in the editor pane / close it | ⌘E |
| Save (text editor) | ⌘S |
| Duplicate | ⌘D |
| Delete (to Trash) | ⌘⌫, or just ⌫ / fn⌫, or right-click → **Delete**. Always moves to the Trash, never a permanent delete; ⌘Z undoes it. Asks first (“Delete “X”?”), with a “Don't ask again” checkbox; turn the question back on in Settings → General. Does nothing while you're typing in a text field |
| Cut / Copy / Paste files | ⌘X / ⌘C / ⌘V |
| Copy path | ⌥⌘C |
| Properties | ⌘I |
| Open in default terminal | ⌥⌘T |
| Open in default editor | ⌥⌘E |
| List / Grid / Gallery | ⌘1 / ⌘2 / ⌘3 |
| Toggle hidden files | ⇧⌘. |
| Bigger / smaller icons | ⌘= / ⌘- |
| Reload | ⌘R |
| Settings | ⌘, |

## Liquid Glass

The app targets macOS 26. The sidebar column gets Liquid Glass from the system, and the custom parts use it explicitly:
- Header bar: each group (back/forward · path bar or search · actions) is a `.glassEffect` capsule inside a `GlassEffectContainer`, in a top `safeAreaInset`, so files scroll beneath it.
- The status bar and the gallery filmstrip are deliberately plain, Finder-style, with no glass cards.

## Permissions (first launch)

macOS has no single "allow all files" prompt. On first launch, LemonFile shows a **Welcome** sheet with two options:

- **Full Disk Access (recommended):** one switch in System Settings covers Desktop, Documents, Downloads, external and network drives, and protected folders. Apps can't prompt for it, so the button opens the right System Settings page and a ✓ appears as soon as it's on. LemonFile checks this by trying to read a file that only Full Disk Access can open, which never shows a prompt. *Show LemonFile in Finder* helps if you need to drag the app into the list.
- **Ask for each folder:** triggers the standard Desktop, Documents and Downloads prompts one after another, now rather than later.

The same panel is in **Settings → Permissions**.

**Note:** the app is ad-hoc signed, so macOS ties permissions to that exact build. After installing a new version you may need to turn Full Disk Access off and on again, or answer the folder prompts again.

## Settings (⌘,)

**General:** choose the **default terminal** and **default editor**, and where the editor pane opens (bottom or right) used by ⌥⌘T, ⌥⌘E, the ⋯ menu and the sidebar menu. *Automatic* picks the first one found, in the priority order listed in [external-apps.md](external-apps.md).

## Live updates

The current folder is watched with a kqueue `DispatchSource`. Files created, deleted or renamed by other apps (or a terminal) show up within about 150 ms, and the selection is kept.
