# Releasing & versioning

Releases are **automatic**. When the version in `Resources/Info.plist` changes and reaches `main`, GitHub Actions builds `LemonFile.dmg` and publishes a GitHub Release for it. You never upload anything by hand.

## Ship a new version

```bash
scripts/bump-version.sh patch            # or minor / major / an exact x.y.z
git commit -am "Release v1.0.1"
git push
```

That's all. In a few minutes [Releases](https://github.com/notpolyglot/lemonfile/releases) shows **LemonFile 1.0.1** with `LemonFile.dmg` attached and release notes generated from the commits since the last release. Follow it under the repo's **Actions → Build** tab.

Pushes that don't change the version still build (as a check) but publish nothing, so you can push fixes freely and release when you're ready.

## Which number to bump

Versions look like `MAJOR.MINOR.PATCH` ([semantic versioning](https://semver.org)):

| Bump | When | Example |
|---|---|---|
| `patch` | Bug fixes and small tweaks, nothing new to learn | sidebar width fix: `1.2.3 → 1.2.4` |
| `minor` | New features; everything that worked still works | adds the Properties window: `1.2.4 → 1.3.0` |
| `major` | Big redesigns, or changes that break something people rely on (settings reset, removed features, new minimum macOS) | `1.3.0 → 2.0.0` |

Tips:
- **When in doubt, use `patch`.** Version numbers are cheap.
- **Versions only go up.** The script refuses a version that isn't higher than the current one, or one that already has a tag. The workflow won't re-release an existing version either.
- **Don't reuse or delete a published version** to "fix" a release. Ship the next patch instead, because people may already have downloaded the old one.
- **Batch small changes.** Push as often as you like, and bump the version only when there's something worth downloading.
- **Raising the minimum macOS version** (`LSMinimumSystemVersion` / `Package.swift`) counts as a `major` bump.

## The two numbers in Info.plist

| Key | What it is | Who changes it |
|---|---|---|
| `CFBundleShortVersionString` | The version people see (`1.3.0`), shown in About and used for the release tag `v1.3.0` | `bump-version.sh` (from your choice) |
| `CFBundleVersion` | Internal build number, +1 on every bump (`7`, `8`, …), which macOS uses to tell builds apart | `bump-version.sh` (automatically) |

You can edit them by hand too. Just keep both increasing.

## What the workflow does

See `.github/workflows/build.yml`:

1. Reads `CFBundleShortVersionString` and checks whether release `v<version>` exists.
2. Builds the app and DMG on a clean `macos-26` GitHub runner (`scripts/build-app.sh --dmg`).
3. Fails if the binary contains any `/Users/` path, as a safeguard against leaked local paths.
4. If the version is new: `gh release create v<version> LemonFile.dmg --generate-notes`.

## Fixing a release

- **Release notes:** edit them on the release page on GitHub. That's safe at any time.
- **Broken DMG or build:** fix it, run `scripts/bump-version.sh patch`, and push. You can mark the broken release as a *pre-release*, or delete it, on GitHub.
- **Rebuild without changing anything:** use Actions → Build → **Run workflow** for a test build (kept as an artifact, not published).

## Things to know

- **Not notarized:** builds are ad-hoc signed. People who download the app click **Open Anyway** in System Settings → Privacy & Security the first time. Notarization needs a paid Apple Developer account, and it would put a developer name in the signature.
- **Permissions after updating:** macOS ties privacy permissions to the exact build. After installing a new version, you may need to toggle Full Disk Access again, or re-answer the Desktop, Documents and Downloads prompts.
