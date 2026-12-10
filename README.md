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

## Built-in text editor

Right-click any text file → **Edit** (or ⌘E) to edit it right inside LemonFile, in a pane under your files (or on the right). It has syntax highlighting for JSON, Markdown, Swift, Rust, JS/TS, Python, YAML and more. Nothing is saved until you press **Save** (⌘S).

<p align="center">
  <img src="docs/screenshots/editor.png" alt="LemonFile's built-in text editor showing a JSON file with syntax highlighting below the file list" width="860">
</p>

## Features

- **Click the path bar to type a path**, like Windows (or ⌘L).

  <img src="docs/screenshots/path-bar.png" alt="Typing a path into LemonFile's path bar" width="560">

- **Right-click → Open in Terminal:** finds the terminals you have installed (Ghostty, iTerm2, Warp, kitty, WezTerm…) and opens a new window in that folder. Your default terminal is right in the menu.

  <img src="docs/screenshots/context-menu.png" alt="Right-click menu with Open in Terminal (Ghostty, Terminal) and Open in Zed" width="300">

- **Right-click → Open in VS Code, Zed, Cursor…**, whichever editors you have.
- **Customisable favourites:** drag folders into the sidebar, reorder or remove them, and reset to the defaults any time.
- **AirDrop in the sidebar:** drop files on it to send them.
- **Mouse side buttons** go back and forward, like in a browser.
- **Unrar built in:** extract `.rar` and `.7z` (plus zip and tar) by double-clicking or using right-click → Extract Here, with nothing to install. Finder can't open RAR files.
- **Undo for everything (⌘Z):** moves, renames, copies and trashing, even replacing a file.
- **Quick open (⌘P):** fuzzy-find any file or folder inside the current one.
- **Git status in code folders:** modified, new and untracked files are marked.
- **Folder sizes** in the list, and a **Properties** window (⌘I) with all of a file's metadata.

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

Everything else (Quick Look, tags, drag and drop, all the shortcuts…) is in [`docs/`](docs/README.md): [features & shortcuts](docs/features.md), [building](docs/building.md), [releasing](docs/releasing.md), [architecture](docs/architecture.md), [how terminals and editors are found](docs/external-apps.md), and [known limitations](docs/roadmap.md).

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
