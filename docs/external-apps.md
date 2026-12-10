# Terminals, editors & Open With

All of this is in `Sources/LemonFile/Model/AppCatalog.swift`.

## Detection

`AppCatalog` checks a list of known **bundle identifiers** with `NSWorkspace.urlForApplication(withBundleIdentifier:)`. This asks LaunchServices, so apps are found wherever they're installed: `/Applications`, `~/Applications`, Homebrew casks or Setapp. The lists are checked again each time the app becomes active, so newly installed apps show up without restarting.

Each list is in **priority order**. The first installed app is the default unless you pick another in Settings (⌘,). The choice is stored by bundle ID under the `defaultTerminal` and `defaultEditor` keys in UserDefaults.

### Terminals

| App | Bundle ID | How it opens in a folder |
|---|---|---|
| Ghostty | `com.mitchellh.ghostty` | AppleScript `new window with configuration {initial working directory:…}` (Ghostty 1.4+) |
| iTerm2 | `com.googlecode.iterm2` | AppleScript `create window with default profile`, then `cd` into the folder |
| Warp | `dev.warp.Warp-Stable` | `warp://action/new_window?path=…` URL scheme |
| kitty | `net.kovidgoyal.kitty` | new instance with `--directory <dir>` |
| Alacritty | `org.alacritty` / `io.alacritty` | new instance with `--working-directory <dir>` |
| WezTerm | `com.github.wez.wezterm` | new instance with `start --cwd <dir>` |
| Rio | `com.raphaelamorim.rio` | new instance with `--working-dir <dir>` |
| Hyper | `co.zeit.hyper` | `open -a` with the folder |
| Tabby | `org.tabby` | `open -a` with the folder |
| Terminal | `com.apple.Terminal` | `open -a` with the folder |

Every terminal opens a **new window** in the folder, never a tab in an existing window. There are four launch strategies (the `TerminalLaunch` enum):
- `.openFolder`: `NSWorkspace.open([dir], withApplicationAt:)`. This works for terminals that open a window when a folder is opened with them or dropped on their Dock icon.
- `.arguments([...])`: `NSWorkspace.openApplication(at:configuration:)` with `createsNewApplicationInstance = true` and the given arguments. `{dir}` is replaced with the path. This is for terminals that only take a working directory on the command line.
- `.warpURL`: Warp's URL scheme.
- `.appleScript(source)`: runs the script with `/usr/bin/osascript -e <source> <dir>`, so the folder is `item 1 of argv` and doesn't need quoting. It runs off the main thread, so the first-time Automation prompt ("LemonFile wants to control Ghostty", worded by `NSAppleEventsUsageDescription` in `Info.plist`) doesn't block the UI. If the script fails (you clicked Don't Allow, or the app is too old to have the command), it falls back to `.openFolder`. You can re-allow it in System Settings → Privacy & Security → Automation. Ghostty and iTerm2 use this, because `open -a` adds a *tab* to an existing window (for Ghostty, that follows its `macos-dock-drop-behavior` setting).

If you right-click a **file**, the terminal opens in the folder that contains it.

### Editors

VS Code, VS Code Insiders, VSCodium, Zed, Zed Preview, Cursor, Windsurf, Sublime Text 3/4, Nova, BBEdit, TextMate, Xcode, IntelliJ IDEA (Ultimate/CE), PyCharm (Pro/CE), WebStorm, GoLand, CLion, Rider, RustRover, Fleet and Android Studio.

Editors are opened with `NSWorkspace.open(urls, withApplicationAt:)`, which passes the folder or files the same way dropping them on the app would. All the editors listed open folders as projects this way.

In context menus, if you have **3 or fewer** editors, each gets its own *Open in X* item. With more, they go in an *Open in Editor ▸* submenu. The **default terminal** always gets its own top-level *Open in X* item, and any other installed terminals go in an *Open in Other Terminal ▸* submenu.

## Adding an app

1. Find its bundle ID: `osascript -e 'id of app "AppName"'`.
2. Add it to `knownEditors`, or to `knownTerminals` with a launch strategy, in the position that sets its priority.
3. Rebuild. You don't need to change anything else.

## Open With

`handlers(for:)` combines:
- `NSWorkspace.urlForApplication(toOpen:)`, the default app, listed first and marked "(default)";
- `NSWorkspace.urlsForApplications(toOpen:)`, every other app that claims the type, sorted by name.

The results are cached per content type for the life of the app. *Other…* opens an `NSOpenPanel` limited to applications.
