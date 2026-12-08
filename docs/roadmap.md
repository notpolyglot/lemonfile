# Known limitations & roadmap

## Known limitations

- **No Quick Look panel (Space).** Use the gallery view instead. The real `QLPreviewPanel` needs an AppKit responder-chain bridge.
- **Arrow-key navigation in the grid** isn't implemented. The list (native `Table`) and gallery (←/→) support it.
- **Dropping onto a folder row or cell** isn't supported. Drops onto the view copy files from *other* folders into the current one; dragging within the same folder does nothing. Drops onto a path bar crumb move into that folder.
- **No undo** for rename, move or paste. Trashed files can be put back from the Trash.
- **Large copies show no progress.** They run in the background, and the view refreshes when they finish.
- **Search covers only the current folder** and doesn't search subfolders or use Spotlight.
- **Ghostty folder opening** relies on Ghostty handling "open folder with app". If your version doesn't, change its entry in `AppCatalog.knownTerminals` to `.arguments(["--working-directory={dir}"])`.
- **The terminal list is fixed.** Terminals not in the list aren't found. See [external-apps.md](external-apps.md) to add one.
- **Sidebar keyboard navigation and bookmark reordering** were dropped when the sidebar moved to custom Finder-style rows.

## Ideas

- Tabs (`NSWindow` tabbing works for free with ⌘T if a "New Tab" command is wired up)
- Space for Quick Look via `QLPreviewPanel`
- Recursive or Spotlight search (`NSMetadataQuery`)
- Recent files and a Trash entry in the sidebar
- Column view
- Git status badges in the list for repos
- Drag-and-drop onto folders, plus spring-loaded folders
- Undo through `UndoManager`
- "Open in Terminal" from the Dock menu or Services menu
- A user-editable custom app list in Settings
