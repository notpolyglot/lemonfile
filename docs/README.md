# LemonFile documentation

LemonFile is part of the 🍋 Lemon Mac App Collection. See the [main README](../README.md).

| Doc | What's in it |
|---|---|
| [features.md](features.md) | What the app does, view modes, context menus, every keyboard shortcut |
| [releasing.md](releasing.md) | Shipping a new version: bump the version, push, and GitHub publishes the DMG |
| [building.md](building.md) | Building, running, installing, the `.app` bundle and permissions |
| [architecture.md](architecture.md) | Source layout, the data flow, and what each type is for |
| [external-apps.md](external-apps.md) | How terminals and editors are found and launched, and how to add one |
| [roadmap.md](roadmap.md) | Known limitations and ideas for what to build next |

## At a glance

- **SwiftUI app** built as a Swift Package (no Xcode project). `scripts/build-app.sh` wraps the binary into `build/LemonFile.app`.
- **Three view modes:** List (striped details table), Grid (Quick Look thumbnails), Gallery (large preview with a filmstrip).
- **Custom header bar** in place of the macOS titlebar (it never overflows), where search (⌘F) turns the path bar into a search field.
- **Inline rename** (F2, or right after New Folder / New File) with the name selected, like Finder.
- **Right-click → Open in Terminal / Editor:** installed terminals (Ghostty, iTerm2, Warp, kitty, Alacritty, WezTerm, Terminal…) and editors (VS Code, Zed, Cursor, Sublime, JetBrains IDEs…) are found automatically.
- **Open With ▸** lists every app that can open the file, with the default app first.
