# Terminals, editors & Open With

All of this is in `Sources/LemonFile/Model/AppCatalog.swift`.

## Detection

`AppCatalog` checks a list of known **bundle identifiers** with `NSWorkspace.urlForApplication(withBundleIdentifier:)`. This asks LaunchServices, so apps are found wherever they're installed: `/Applications`, `~/Applications`, Homebrew casks or Setapp. The lists are checked again each time the app becomes active, so newly installed apps show up without restarting.

Each list is in **priority order**. The first installed app is the default unless you pick another in Settings (⌘,). The choice is stored by bundle ID under the `defaultTerminal` and `defaultEditor` keys in UserDefaults.

### Terminals

| App | Bundle ID | How it opens in a folder |
|---|---|---|
| Ghostty | `com.mitchellh.ghostty` | `open -a` with the folder |
| iTerm2 | `com.googlecode.iterm2` | `open -a` with the folder |
| Warp | `dev.warp.Warp-Stable` | `warp://action/new_tab?path=…` URL scheme |
| kitty | `net.kovidgoyal.kitty` | new instance with `--directory <dir>` |
| Alacritty | `org.alacritty` / `io.alacritty` | new instance with `--working-directory <dir>` |
| WezTerm | `com.github.wez.wezterm` | new instance with `start --cwd <dir>` |
| Rio | `com.raphaelamorim.rio` | new instance with `--working-dir <dir>` |
| Hyper | `co.zeit.hyper` | `open -a` with the folder |
| Tabby | `org.tabby` | `open -a` with the folder |
| Terminal | `com.apple.Terminal` | `open -a` with the folder |

There are three launch strategies (the `TerminalLaunch` enum):
- `.openFolder`: `NSWorkspace.open([dir], withApplicationAt:)`. This works for terminals that open a window when a folder is opened with them or dropped on their Dock icon.
- `.arguments([...])`: `NSWorkspace.openApplication(at:configuration:)` with `createsNewApplicationInstance = true` and the given arguments. `{dir}` is replaced with the path. This is for terminals that only take a working directory on the command line.
- `.warpURL`: Warp's URL scheme.

If you right-click a **file**, the terminal opens in the folder that contains it.

### Editors

VS Code, VS Code Insiders, VSCodium, Zed, Zed Preview, Cursor, Windsurf, Sublime Text 3/4, Nova, BBEdit, TextMate, Xcode, IntelliJ IDEA (Ultimate/CE), PyCharm (Pro/CE), WebStorm, GoLand, CLion, Rider, RustRover, Fleet and Android Studio.

Editors are opened with `NSWorkspace.open(urls, withApplicationAt:)`, which passes the folder or files the same way dropping them on the app would. All the editors listed open folders as projects this way.

In context menus, if you have **3 or fewer** editors, each gets its own *Open in X* item. With more, they go in an *Open in Editor ▸* submenu. Terminals are inline when only one is installed and in a submenu otherwise.

## Adding an app

1. Find its bundle ID: `osascript -e 'id of app "AppName"'`.
2. Add it to `knownEditors`, or to `knownTerminals` with a launch strategy, in the position that sets its priority.
3. Rebuild. You don't need to change anything else.

## Open With

`handlers(for:)` combines:
- `NSWorkspace.urlForApplication(toOpen:)`, the default app, listed first and marked "(default)";
- `NSWorkspace.urlsForApplications(toOpen:)`, every other app that claims the type, sorted by name.

The results are cached per content type for the life of the app. *Other…* opens an `NSOpenPanel` limited to applications.
