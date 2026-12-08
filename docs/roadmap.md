# Known limitations & roadmap

## Known limitations

- **Spring-loaded folders** (folders that open while you hover a drag over them) aren't implemented. Drop onto the folder instead.
- **The Trash needs Full Disk Access** to be viewed or emptied, because macOS protects it. Items trashed by other apps can't be "put back"; LemonFile's own trashes can be undone with ⌘Z.
- **Encrypted or multi-part archives** (password-protected zips and RARs, `.part1.rar`) can't be extracted. That's a limit of the built-in `bsdtar` and `ditto`.
- **Ghostty folder opening** relies on Ghostty handling "open folder with app". If your version doesn't, change its entry in `AppCatalog.knownTerminals` to `.arguments(["--working-directory={dir}"])`.
- **The terminal list is fixed.** Terminals not in the list aren't found. See [external-apps.md](external-apps.md) to add one.
- **Sidebar keyboard navigation and bookmark reordering** were dropped when the sidebar moved to custom Finder-style rows.

## Ideas

- Column view
- Spring-loaded folders while dragging
- Batch rename
- "Open in Terminal" from the Dock menu or Services menu
- A user-editable custom app list in Settings
