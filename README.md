# AppLens · 应用透视

A lightweight, native macOS utility that shows **what is installed on your Mac, how much space it really takes, when you last used it, what caches or leftovers it left behind, and what is running right now** — then lets you clean up safely via the Trash.

Built with SwiftUI, zero third-party dependencies, single `swiftc` build.

![AppLens icon](Assets/icon-1024.png)

## Download

Prebuilt disk images are attached to [Releases](https://github.com/Gavince/AppLens/releases).
They are built by GitHub Actions on a macOS runner (`.github/workflows/release.yml`) whenever a `v*` tag is pushed.

The app is **ad-hoc signed, not notarized**, so the first launch will be blocked by Gatekeeper: right-click the app → **Open**, or run
`xattr -dr com.apple.quarantine /Applications/AppLens.app`.

Build the disk image yourself:

```bash
./make-dmg.sh                 # native architecture
./make-dmg.sh 1.1.0 --universal  # arm64 + x86_64 Universal Binary
```

## Features

**Space overview (`⌘1`)** — Apple-native storage dashboard showing real Macintosh HD capacity with a segmented storage bar, one-click safe cache cleanup, stale-app suggestions, uninstalled leftovers, a dedicated **developer & large-cache inspector** (Xcode DerivedData, iOS DeviceSupport, CoreSimulator, Homebrew, npm/pnpm, pip/uv, HuggingFace, Docker), and cumulative cleanup history.

**Volume map (`⌘2`)** — a squarified treemap with adaptive card density, app icons, hover focus dimming, context menus, and multi-level pagination drill-down for long-tail apps.

**App list (`⌘3`)** — two-line cards with Mach-O architecture detection (`Apple Silicon` / `Intel` / `Universal`), install source badges (`App Store` / `Homebrew` / manual), cache-only cleanup, bidirectional sorting across all columns, native multi-selection (`⌘A`, `⌘`-click, `⇧`-range), and automatic graceful quit before trashing running apps.

**Leftover cleanup (`⌘4`)** — scans `~/Library` (Application Support, Caches, Containers, Group Containers, Preferences …) for directories that no longer belong to an installed app, classified as *app leftover*, *dev tool*, *shared vendor*, or *unknown*, with directory content previews, risk explanations, and an ignore whitelist. Nothing is pre-selected.

**Launch items (`⌘5`)** — reads `~/Library/LaunchAgents`, `/Library/LaunchAgents`, and `/Library/LaunchDaemons`, links each item back to its parent app, explains its behavior in plain language, toggles user-level agents (`launchctl`), and optionally disables/removes user agents when uninstalling an app.

**Live monitor (`⌘6`)** — plain-language CPU & memory health assessment, load/memory/swap sparklines, and running apps aggregated per bundle with **instantaneous** CPU (delta of cumulative CPU time between samples) plus Quit / Force Quit actions.

**Optional menu bar monitor** — toggleable in Settings (`⌘,`) via native `MenuBarExtra` to glance at Macintosh HD free space, memory/CPU health, and top active apps from the menu bar.

## Requirements

- macOS 14 (Sonoma) or later
- Xcode Command Line Tools (`xcode-select --install`)

## Build & run

```bash
./build.sh              # native architecture
./build.sh --universal  # arm64 + x86_64 Universal Binary
open AppLens.app
```

Install system-wide:

```bash
cp -R AppLens.app /Applications/
```

The bundle is ad-hoc signed, so the first launch after copying may need **right-click → Open**.

## Permissions

`~/Library/Containers` is protected by TCC. Without **Full Disk Access**, container sizes cannot be read; the app detects this and shows a banner with shortcuts to System Settings and live re-checking.

macOS may also ask for **App Management** / automation permissions when moving apps to the Trash — AppLens always uses the Trash, never `rm`.

## Keyboard shortcuts

| Key | Action |
|---|---|
| `⌘1`–`⌘7` | My Mac / Space overview / Volume map / App list / Leftovers / Launch items / Live monitor |
| `⌘R` | Rescan apps, caches, and launch items |
| `⌘F` | Search current view |
| `⌘B` | Toggle sidebar |
| `⌘⌫` | Move selection to Trash |
| `Esc` | Step back in Treemap / close inspector / clear selection |
| `⌘,` | Settings |

## Layout

```
Sources/
  Main.swift               app entry, window, settings scene, optional MenuBarExtra
  Model.swift              inventory scanning, Mach-O arch & Homebrew detection, leftovers, dev caches
  Storage.swift            icon cache, DiskSpace, cleanup history, ignore lists, Trash helpers
  SystemMonitor.swift      live process/CPU/memory/swap sampling & graceful app termination
  Views.swift              navigation shell, global search, dialogs, toast, cleanup history sheet
  DashboardView.swift      space overview dashboard & developer cache section
  TreemapView.swift        paginated squarified treemap with focus dimming
  AppListView.swift        two-line sortable app list & batch actions
  OrphansView.swift        uninstalled leftover scanner & category filters
  LaunchItemsView.swift    launch agents/daemons list & status filters
  LiveMonitorView.swift    live monitor & native SwiftUI sparklines
  InspectorView.swift      app detail, batch summary, and overview rail
  ContextInspectors.swift  context-aware inspector panels for orphans, launch items, and live monitor
  Layout.swift             squarified treemap algorithm
  Theme.swift              semantic Apple-native colors, SurfaceCard, SegmentedStorageBar, button styles
  Settings.swift           preferences window (thresholds, menu bar toggle, whitelist management)
Assets/
  AppLens.icns             app icon
```

## Notes & limits

- "Last used" comes from Spotlight metadata (`kMDItemLastUsedDate`); a few apps have no record.
- App sizes are allocated size; APFS clones and hard links can make totals slightly overlap.
- Leftover matching is name/bundle-ID based — false positives are possible, which is why nothing is pre-selected and everything goes to the Trash.
- System apps (`/System/Applications`) are neither scanned nor removable.

## License

MIT
