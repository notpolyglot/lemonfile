# Known limitations & roadmap

## Known limitations

- **Spring-loaded folders** (folders that open while you hover a drag over them) aren't implemented. Drop onto the folder instead.
- **The Trash needs Full Disk Access** to be viewed or emptied, because macOS protects it. Items trashed by other apps can't be "put back"; LemonFile's own trashes can be undone with ⌘Z.
- **Encrypted archives** (password-protected zips and RARs) can't be extracted. That's a limit of the built-in libarchive and `ditto`. Bundling the official unrar source (for example the Unrar.swift package) would add RAR passwords. Multi-part RARs do work.
- **New terminal windows for Ghostty and iTerm2 use AppleScript**, so macOS asks once for Automation permission. Ghostty needs 1.4 or later for this. Older versions, or a denied permission, fall back to `open -a`, which opens a tab. The iTerm2 script hasn't been tested on a real install yet.
- **The terminal list is fixed.** Terminals not in the list aren't found. See [external-apps.md](external-apps.md) to add one.
- **Sidebar keyboard navigation and drag-to-reorder favourites** were dropped when the sidebar moved to custom Finder-style rows.

## Ideas

- Column view
- Spring-loaded folders while dragging
- Batch rename
- "Open in Terminal" from the Dock menu or Services menu
- A user-editable custom app list in Settings
