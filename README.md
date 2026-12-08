<p align="center">
  <img src="docs/images/icon.png" width="128" alt="LemonFile icon">
</p>

<h1 align="center">LemonFile</h1>

A minimal SwiftUI file explorer for macOS 26. It has a clean header bar with a clickable path bar, a striped details list, image thumbnails, a gallery view and a built-in text editor, and it's covered in Liquid Glass. Right-click any folder to **open it in your terminal or code editor**.

> [!NOTE]
> **This app is vibe coded.** It was built by describing what I wanted to an AI coding assistant ([Claude Code](https://claude.com/claude-code)) and iterating on the results. It works and I use it, but expect rough edges, and read the code before trusting it with anything important.

<p align="center">
  <img src="docs/screenshots/lemonfile.png" alt="LemonFile list view" width="860">
</p>

## Features

- **Three views:** a striped details **list** with sortable Name / Date modified / Type / Size columns, a **grid** with Quick Look thumbnails, and a **gallery** with a big preview and a filmstrip (⌘1 / ⌘2 / ⌘3).
- **Open in Terminal:** finds the terminals you have installed (Ghostty, iTerm2, Warp, kitty, Alacritty, WezTerm, Terminal…) and opens them in that folder.
- **Open in your editor:** VS Code, Zed, Cursor, Sublime, JetBrains IDEs and more are found automatically. **Open With ▸** lists every app that can open the file.
- **Header bar:** a clickable path bar (⌘L to type a path), with search that replaces the path bar (⌘F). It never overflows when the window is small.
- **Built-in text editor:** right-click a text file → **Edit** (⌘E) to edit it in a pane at the bottom or on the right, with syntax highlighting for JSON, Markdown, Swift, Rust, JS/TS, Python and more. Nothing is saved until you press **Save** (⌘S). Text files also open in the editor in gallery view.
- **Properties (⌘I):** size and folder totals, dates, permissions, and *all* the metadata: Spotlight, EXIF/GPS and extended attributes.
- **Quick Look (Space)** and **Quick open (⌘P)** to fuzzy-find any file or folder below the current one.
- **Undo everything (⌘Z):** moves, renames, copies, trashing, even replacing a file.
- **Drag onto folders** (list, grid, sidebar, path bar) to move; ⌥ copies. Name clashes ask *Keep Both / Replace / Skip*, and big copies show progress.
- **Compress & extract**, including **RAR** with no `unrar` needed, plus **Share** (AirDrop, Messages…), **Finder tags**, **folder sizes** and **git status badges**.
- **Finder-style touches:** Recents and Trash in the sidebar, inline rename (F2), type-to-select, cut/copy/paste of files, and live updates when files change.

### Built-in text editor

<p align="center">
  <img src="docs/screenshots/editor.png" alt="LemonFile's built-in text editor showing a JSON file with syntax highlighting below the file list" width="860">
</p>

## Install

Requires **macOS 26 (Tahoe)**.

**Download:** grab `LemonFile.dmg` from [Releases](https://github.com/notpolyglot/lemonfile/releases), open it, and drag **LemonFile** onto **Applications**. The app isn't notarized (it's a free side project), so the first time you open it macOS will block it. Go to **System Settings → Privacy & Security** and click **Open Anyway**. On first launch LemonFile helps you grant folder access. Full Disk Access is the one-switch option.

**Build it yourself** (Swift 6.2+; Command Line Tools are enough, no Xcode needed):

```bash
git clone https://github.com/notpolyglot/lemonfile.git
cd lemonfile
scripts/build-app.sh --install   # builds LemonFile.app and copies it to ~/Applications
```

Or `scripts/build-app.sh --dmg` to make an installer disk image, `scripts/build-app.sh --run` to build and launch without installing, or `swift run` for a quick dev run.

## Docs

Everything is documented in [`docs/`](docs/README.md): [features & shortcuts](docs/features.md), [building](docs/building.md), [releasing](docs/releasing.md), [architecture](docs/architecture.md), [how terminals and editors are found](docs/external-apps.md), and [known limitations](docs/roadmap.md).

## License

[MIT](LICENSE): free to use, change and share, including in your own projects.

---

## 🍋 Lemon Mac App Collection

LemonFile is part of a little collection of minimal, slightly goofy macOS apps.

| App | What it is |
|---|---|
| **🍋 LemonFile** | A minimal file explorer for macOS |
| [🍋 LemonSmartNotes](https://github.com/notpolyglot/lemonsmartnotes) | Menu-bar notes with next-morning reminders |
| [🍋 LemonShift](https://github.com/notpolyglot/lemonshift) | Blue light filter |
| [🍋 LemonMusic](https://github.com/notpolyglot/lemonmusic) | Light, fast music player for a folder of music |
