# AppLens · 应用透视

A small native macOS utility that shows **what is installed on your Mac, how much space it really takes, when you last used it, what it left behind, and what is running right now** — then lets you remove things safely.

Built with SwiftUI, no third-party dependencies, single `swiftc` build.

![AppLens icon](Assets/icon-1024.png)

## Download

Prebuilt disk images are attached to [Releases](https://github.com/Gavince/AppLens/releases).
They are built by GitHub Actions on a macOS runner (`.github/workflows/release.yml`) whenever a `v*` tag is pushed.

The app is **ad-hoc signed, not notarized**, so the first launch will be blocked by Gatekeeper: right-click the app → **Open**, or run
`xattr -dr com.apple.quarantine /Applications/AppLens.app`.

Latest DMG: **[AppLens-1.0.3.dmg](https://github.com/Gavince/AppLens/releases/latest)** — open it and drag `AppLens.app` onto the `Applications` shortcut.

Build the disk image yourself with `./make-dmg.sh` (writes `build/AppLens-<version>.dmg` plus a SHA-256 file).

## Releasing

```bash
./release.sh 1.2.0               # bump, build, commit, tag, push → CI publishes the DMG
./release.sh 1.2.0 --dry-run     # same checks and build, but nothing is pushed
```

The script refuses to run on a dirty tree or a version that already has a tag.

## Features

**Volume map** — a squarified treemap of your installed apps. Only the largest 14 get their own tile; the rest collapse into one "others" tile, so the view stays readable. Each tile has a small colored bar for recency.

**List view** — sortable by name / size / last used, with native multi-selection (`⌘A`, `⌘`-click, `⇧`-range) and batch removal.

**Leftover cleanup** — scans `~/Library` (Application Support, Caches, Containers, Group Containers, Preferences …) for directories that no longer belong to an installed app, classified as *app leftover*, *dev tool*, *shared vendor* or *unknown*. Nothing is pre-selected.

**Launch items** — reads `~/Library/LaunchAgents`, `/Library/LaunchAgents` and `/Library/LaunchDaemons`, shows whether each agent is running and how much memory it holds, and can toggle user-level agents (`launchctl enable/disable` + `bootstrap/bootout`).

**Live monitor** — load average, memory and swap, plus running apps aggregated per bundle with **instantaneous** CPU (delta of cumulative CPU time between samples, not `ps`'s lifetime average).

**Smart suggestions** — stale + large + not running + no background item ⇒ safe-to-remove candidates, each with its reasons listed.

## Requirements

- macOS 14 (Sonoma) or later
- Xcode Command Line Tools (`xcode-select --install`)

## Build & run

```bash
./build.sh
open AppLens.app
```

Install system-wide:

```bash
cp -R AppLens.app /Applications/
```

The bundle is ad-hoc signed, so the first launch after copying may need **right-click → Open**.

## Permissions

`~/Library/Containers` is protected by TCC. Without **Full Disk Access**, container sizes cannot be read; the app detects this and shows a hint with a shortcut to System Settings.

macOS may also ask for **App Management** / automation permissions when the app moves something to the trash — it always uses the Trash, never `rm`.

## Keyboard shortcuts

| Key | Action |
|---|---|
| `⌘1`–`⌘5` | Volume map / List / Leftovers / Launch items / Live monitor |
| `⌘R` | Rescan |
| `⌘F` | Search |
| `⌘B` | Toggle sidebar |
| `⌘⌫` | Move selection to Trash |
| `⌘,` | Settings |

## Layout

```
Sources/
  Main.swift      app entry, window, settings scene
  Model.swift     scanning, leftover matching, launch items, live sampling
  Views.swift     all screens
  Layout.swift    squarified treemap algorithm
  Theme.swift     semantic colors and button styles
  Settings.swift  preferences window
Assets/
  AppLens.icns    app icon
```

## Notes & limits

- "Last used" comes from Spotlight metadata (`kMDItemLastUsedDate`); a few apps have no record.
- App sizes are allocated size; APFS clones and hard links can make totals slightly overlap.
- Leftover matching is name/bundle-ID based — false positives are possible, which is why nothing is pre-selected and everything goes to the Trash.
- System apps (`/System/Applications`) are neither scanned nor removable.

## License

MIT

