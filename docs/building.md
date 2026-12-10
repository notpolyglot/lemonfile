# Building & running

## Requirements

- **macOS 26 (Tahoe) or later.** The app uses Liquid Glass APIs (`glassEffect`, `GlassEffectContainer`, `ToolbarSpacer`, `.glass` button styles) without availability checks.
- Swift 6.2+ toolchain with the macOS 26 SDK. **Xcode is not needed**; Command Line Tools are enough.

## Commands

```bash
swift build                      # debug build
swift run                        # run the debug binary directly (no .app bundle)
scripts/build-app.sh             # release build → build/LemonFile.app
scripts/build-app.sh --run       # …and launch it
scripts/build-app.sh --install   # …and copy to ~/Applications/LemonFile.app
scripts/build-app.sh --dmg       # …and package build/LemonFile.dmg (drag-to-Applications installer)
```

`swift run` works because `AppDelegate` sets the activation policy to `.regular`. Use the `.app` for everyday use: it has a proper icon, bundle ID and privacy prompts.

## What `build-app.sh` does

1. Runs `swift build -c release`.
2. Creates `build/LemonFile.app/Contents/{MacOS,Resources}`, then copies in the binary and `Resources/Info.plist`.
3. On the first run, generates the app icon with `scripts/make-icon.swift`, which draws a lemon-yellow folder with a leaf and a lemon-slice emblem on a Mediterranean-blue tile into an `.iconset`. Run `swift scripts/make-icon.swift <dir> --preview` to also get a 1024px PNG. It converts that to `build/AppIcon.icns` with `iconutil`. To regenerate the icon, delete `build/AppIcon.icns`.
4. Strips local symbol names (`strip -x`) and removes all extended attributes (`xattr -cr`).
5. Ad-hoc signs the app (`codesign --sign -`), with no signing identity or team ID.
6. With `--dmg`, builds a compressed disk image (`hdiutil`, UDZO) containing `LemonFile.app` and an `Applications` shortcut. The app is staged with `ditto --norsrc --noextattr --noqtn`, so the image has no resource forks, extended attributes or quarantine flags.

## Package settings

`Package.swift` uses tools version 6.2 (needed for `.macOS(.v26)`) with **Swift 5 language mode** (`swiftLanguageModes: [.v5]`). Strict Swift 6 concurrency checking flags many AppKit types (`NSImage`, `NSWorkspace` callbacks) that this app uses safely on the main actor. Moving to Swift 6 mode is a possible future cleanup.

## Privacy permissions

The app is not sandboxed. macOS still asks the first time you open Desktop, Documents, Downloads, removable drives or network drives. The prompt text comes from the `NS*UsageDescription` keys in `Resources/Info.plist`.

Some folders, such as `~/Library/Mail` and `~/.Trash`, need **Full Disk Access**. Grant it in System Settings → Privacy & Security → Full Disk Access. Without it, those folders show a "Can't Open Folder" message.

Because the app is ad-hoc signed, rebuilding gives it a new code signature, and macOS may ask for these permissions again.

## Screenshots

`scripts/screenshots.sh` regenerates `docs/screenshots/*.png`, in dark and light, for the README. The screenshots never show anything personal:

- It creates a throwaway `~/LemonFile Demo` folder with generated sample photos and files, and deletes it afterwards, even if the script fails.
- It runs a **debug** build in screenshot mode (`Sources/LemonFile/DemoMode.swift`, only active in debug builds when `LEMONFILE_SCREENSHOTS` is set). That mode opens the demo folder and shows the default favourites plus demo folders and a generic "Macintosh HD" instead of your real favourites and drive names. It doesn't save view settings.
- For each view, the app writes `docs/screenshots/.ready` with its window ID, and the script captures **only that window** with `screencapture -l <id>`, so the desktop and other apps never appear.

This needs Screen Recording permission for your terminal (System Settings → Privacy & Security → Screen Recording).

## Automatic builds and releases (GitHub Actions)

`.github/workflows/build.yml` runs on GitHub's `macos-26` runner:

- **Every push to `main`** builds the app, which checks that it compiles and that the binary has no personal paths.
- **Releases are automatic.** If the version in `Resources/Info.plist` (`CFBundleShortVersionString`) has no release yet, the workflow publishes one, tagged `v<version>`, with `LemonFile.dmg` attached and generated release notes.
- **To ship a new version**, run `scripts/bump-version.sh patch|minor|major`, then commit and push. Pushes that don't change the version publish nothing. See **[releasing.md](releasing.md)** for versioning tips.
- **Manual runs** (Actions → Build → Run workflow) build a test DMG and keep it as a workflow artifact. Nothing is published.

**No personal metadata:** CI builds run on a clean GitHub machine, so no local paths, usernames or hostnames can end up in them. On top of that, the build script strips and cleans the binary (see above), and the workflow **fails** if the binary contains any `/Users/` path. A local release build was checked too: zero personal paths, and an ad-hoc signature with no identity.

The one attribute that can't be removed is `com.apple.provenance`. macOS stamps it on files created by apps such as Terminal, and it's protected by the system: `xattr -cr` can't remove it, even inside a writable disk image. Its content is 3 bytes (a format version and a small local counter, e.g. `01 02 0a`). There's no name, path, user or device ID in it, and it means nothing on another Mac. Every app built on a current Mac carries one.

The app is ad-hoc signed, not notarized, so people who download it have to allow it once in System Settings → Privacy & Security → Open Anyway. Notarization would need a paid Apple Developer account, and the release would then carry your developer name.
