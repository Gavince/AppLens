# MacLens

[简体中文](README.md) · **English**

**Know your Mac. Track your AI. Control your costs.**

MacLens brings Mac resource monitoring and AI cost management into one window for AI developers.

## Key features

- **Know your Mac.** Find memory-intensive processes, growing project folders, and developer caches you can clean up.
- **Track your AI.** Explore token usage by tool, model, or working directory. Check remaining subscription quotas and reset times.
- **Control your costs.** Compare estimated API costs by model and project, and see what share of tokens has pricing data. Estimates may differ from your actual bill.

Built with SwiftUI, zero third-party dependencies, single `swiftc` build.

<img src="Assets/icon-1024.png" alt="MacLens" width="128">

## Download

[Product site](https://gavince.github.io/AppLens/) · [Latest release](https://github.com/Gavince/AppLens/releases/latest) · [All releases](https://github.com/Gavince/AppLens/releases)

Requires **macOS 14 or later**. This README describes the source tree. Choose **MacLens-1.3.1.dmg** for Apple silicon and Intel Macs. Check the release notes for signing and notarization status. The older AppLens 1.0.4 lacks newer features. Alternatively, [build MacLens from source](#build--run).

Release builds can be signed with Developer ID and notarized. Local builds use an ad-hoc signature unless a signing identity is configured.

Build the disk image yourself:

```bash
./make-dmg.sh                 # native architecture
./make-dmg.sh --universal  # arm64 + x86_64 Universal Binary
```

## Features

The sidebar has eight destinations. Use the tabs above the content to switch views. Existing number shortcuts still open the corresponding pages directly.

| Group | Destination | Views |
|---|---|---|
| My Mac | My Mac | Hardware and system information |
| My Mac | Live Monitor | System and processes, services and ports |
| My Mac | Storage | Overview (including app treemap), smart cleanup, file analysis (directory explorer, large files, duplicates), dev & AI |
| My Mac | Software Management | All, installed apps, installers, launch items, leftovers |
| Development & AI | Development Environments | Environments, interpreters, command-line tools, AI tools & extensions (MCP / Skills) |
| Development & AI | Development Projects | Project overview (disk / env / ports / tokens), AI assets, project cleanup |
| Development & AI | Model Management | Library, memory estimates, inference benchmark |
| Development & AI | Token Management | Overview, developer tools, model analysis, account management |

Development Projects and Development Environments share scan results for up to 60 seconds when switching views. Press ⌘R for a fresh snapshot. Project cleanup uses the same default roots, validates dependency markers independently and supports a single-folder override.

**My Mac (`⌘1`)** — start with the chip, memory, storage, macOS version and detected development tools. Open Space Overview, Live Monitor, Training Monitor or Local Models directly from this screen.

**Space overview (`⌘2`)** — shows available disk space, recent changes across project artifacts, developer caches and local models, and the directories each scan could read. Compare with the previous scan or a roughly one-week baseline. History stays on your Mac. Cleanup results show the measured size moved to the Trash and the available capacity of the affected volumes.

**Volume map (`⌘3`)** — a squarified treemap with adaptive card density, app icons, hover focus dimming, context menus, and multi-level pagination drill-down for long-tail apps.

**Large files (`⌘6`)** — locate large files in common personal folders and review their paths before cleanup.

**Software Management (`⌘4`)** — search applications, downloaded installers and launch items together. See each application’s path, running state and copies with the same bundle identifier. The scan covers the Applications folders, Downloads and folders you add. Installing from a disk image does not automatically remove the downloaded file; software management shows each separately.

**Uninstall review** — MacLens can move individual removable app copies to the Trash. It shows the Homebrew command when an exact Caskroom link confirms the copy, locates named vendor uninstall tools, and shows macOS package receipt IDs when found. Review the remaining items after using the appropriate uninstall method. Download sites are shown when local metadata supplies a host.

**Leftover cleanup (`⌘5`)** — scans `~/Library` (Application Support, Caches, Containers, Group Containers, Preferences …) for directories that no longer belong to an installed app, classified as *app leftover*, *dev tool*, *shared vendor*, or *unknown*, with directory content previews, risk explanations, and an ignore whitelist. Nothing is pre-selected.

**Launch items (`⌘9`)** — reads `~/Library/LaunchAgents`, `/Library/LaunchAgents`, and `/Library/LaunchDaemons`, links each item back to its parent app, explains its behavior in plain language, toggles user-level agents (`launchctl`), and optionally disables/removes user agents when uninstalling an app.

**AI services and ports** — open 运行状态 → 服务与端口 and filter AI 服务 to find local listeners. Process names and default ports are clues. Select a candidate to check its loopback HTTP endpoint manually. Checks skip redirects and show up to 30 model names. Ollama reports loaded models, while OpenAI-compatible endpoints list available models. Press ⌘R to rescan. Stopping a process affects all its services and requires confirmation.

**Live monitor (`⌘0`)** — plain-language CPU & memory health assessment, load/memory/swap sparklines, GUI apps aggregated per bundle, and command-line training or compute processes listed on their own with the script name, such as `lerobot-train`. CPU is **instantaneous** (delta of cumulative CPU time between samples). Quit / Force Quit actions apply to apps.

Pin a process by name or PID to see its CPU usage and resident memory alongside the Mac’s physical memory and Swap from the same sample. You can also pin a process from the app inspector or the training process list. When it exits, MacLens retains the last valid sample until you clear the pin or select another process.

On first launch, MacLens walks through Full Disk Access, reading local usage, and connecting signed-in tool accounts. Opening Token management or Projects then loads local logs automatically. Settings can switch Simplified Chinese or English, and groups notifications, sync, and privacy.

**Token management** — open 开发与 AI → Token 管理 to load local records, or press ⌘R to refresh. Filter by today, the last seven days, this month or all time. Group by tool, model or working directory. The overview lists each tool as counted, quota only, or not attributable to a project. Project lists show this month's usage after the ledger loads. Estimates are not bills. The menu bar shows Click to read until usage is loaded, and jumps to the matching page when disk space or quota is low. You can also set an optional monthly USD reference budget guardrail and generate 2× PNG AI Developer Recap cards.

- Pick an inclusive local date range with the calendar. Select a bar to inspect tools, models, directories and sessions. Focus the chart and use the arrow keys to move or Escape to clear. Quotas stay independent of time filters.
- Sort models and expand trends. Price coverage is measured in tokens. CSV exports include working paths and file-local identifiers for the filtered events. Review paths before sharing.
- Enable spike alerts under the heatmap. A scan of all loaded sources can notify once a day at one million tokens or more and at least twice yesterday’s positive total by the same local time.
- Codex and Antigravity retain up to 288 quota readings per tool in memory until exit. The menu panel shows the lowest unexpired remaining quota from the latest sample.

- MacLens reads local logs under `~/.codex/sessions`, `~/.codex/archived_sessions`, `~/.claude/projects`, `~/.dsh/sessions`, `~/.gemini/antigravity*/conversations` and `~/.grok/sessions`, plus Grok Build desktop token lines in `~/.grok/agent-host-daemon/daemon.log`. Missing logs limit coverage. The active usage view refreshes every minute and reuses unchanged files in memory.
- Codex prefers per-call usage, ignores unchanged cumulative counters, and falls back to session deltas. Cached reads are separated from input. Claude Code records are deduplicated by message ID. Reasoning tokens are not counted twice. Log-based Codex quota windows reflect the most recent local snapshot and may be stale.
- Enter four USD rates per million tokens for each tool and model to estimate API costs. Unknown and unpriced models are listed with their token counts and excluded from cost totals. These estimates do not represent actual charges or subscription costs.
- Statistics stay in memory. MacLens does not store conversation text. Clear the in-memory summary to stop refreshing without modifying logs. Custom prices persist locally and can be cleared per model.

**Overview** — compare tools, APIs or directories, inspect the share of cached reads and review cost estimates. Click a tool to see its details. Current account limits are independent of the date filter.

**Model analysis** — compare usage by model ID or family across sources. 可用模型 lists models accessible to linked API keys independently of usage history.

**Developer tools** — open Token 管理 → 开发工具, load local records and select Codex, Claude Code, DeepSeek Harness, Antigravity or Grok Build. Compare session counts, models, cache usage and working directories for the selected period. Standalone API imports appear in the overview and model analysis.

Harness reads session logs from `~/.dsh/sessions` or an absolute `DSH_HOME` available to the app. Compressed `.jsonl.zstd` files require a local `zstd` executable (e.g. `brew install zstd`). Messages are deduplicated by ID, cache reads and writes count separately, and Harness credentials are never read.

**Antigravity** — choose Token 管理 → 账户管理 → 本机已登录账号 → 接入本机 Antigravity. The signed-in agy CLI supplies quota groups and reset times via `agy usage --json`. Automatic refresh runs while the overview or local accounts tab is visible. The desktop account can differ from the CLI account.

Local usage is independent of quota queries. MacLens reads SQLite metadata under `~/.gemini/antigravity/conversations` and `~/.gemini/antigravity-cli/conversations`, deduplicating by conversation filename and step index. Cache reads count separately. Output includes thinking. The metadata format can change, and unresolved models retain numeric IDs. Local history is not attributed to an account or project.

**DeepSeek Harness account** — choose Token 管理 → 账户管理 → 本机已登录账号 → 接入本机 DeepSeek. Sign in to the desktop app installed in /Applications first. MacLens creates a temporary standalone profile under the Harness profiles directory, queries the bundled dsh account service for a display name, paid balance and bonus balances, then removes that profile. Harness manages login. Results stay in memory and can refresh while the overview or accounts tab is open. Disconnecting leaves Harness signed in. The paid balance is not a lifetime top-up total.

**Local accounts** — in Token 管理 → 账户管理 → 本机已登录账号, select 接入已登录账号 for Codex or Claude Code. MacLens queries Codex App Server for the current account and limits, or Claude Code auth status for login and available plan information. Refresh after switching accounts. MacLens does not copy login credentials. Gemini links to its dashboard. Select 接入本机 Grok to query the plan, prepaid balance, usage percentage and period end reported by Grok Build CLI. Browser sign-in updates the CLI account. Automatic refresh runs while the overview or local accounts tab is visible. Balance and period information remain visible when the usage percentage is missing. API keys and files have separate tabs.

**Codex subscription** — read current limits or sign in through the browser to update the local Codex CLI account. MacLens queries Codex App Server for available windows and reset times. After a successful read, automatic refresh runs while this view is open. Optional alerts trigger at 10% remaining or less. Stopping sync leaves the CLI signed in.

**Grok** — use Token 管理 → 账户管理 → 本机已登录账号 → Grok Build to sign in to the [Grok dashboard](https://grok.com/dashboard) and open Usage. MacLens does not read web sessions. Link an xAI API key for models or a Management Key and Team ID for prepaid team balances. Estimates for Grok Build 0.1, 4.3, 4.5, 4.6 and 4.7 use global rates, with long-context pricing at 200,000 input tokens per request including cached tokens.

**Gemini** — link an API key for model discovery. Check project limits in [AI Studio](https://aistudio.google.com/rate-limit). Native JSON and JSONL imports require responseId, modelVersion, createTime and usageMetadata. MacLens deduplicates requests, separates cache reads and counts thoughts as output.

**Top-ups** — choose 汇总充值 CSV under a linked account. Use UTF-8 CSV up to 1 MiB with header `订单号,币种,金额,状态` and rows such as `A001,CNY,50.00,成功`. Only successful entries marked 成功 count. Totals are grouped by currency (CNY or USD), deduplicated by order ID and shown for this window only. Refunds are excluded.

**Provider accounts** — open 开发与 AI → Token 管理 → 账户管理 → API 密钥 and select DeepSeek, Grok, OpenAI, Anthropic or Gemini. Sign in on the official website in your browser for billing and usage. Website sign-in does not authorize MacLens.

Verify and link stores the validated credential in the macOS Keychain. Account names, purpose and team IDs are local preferences. Multiple accounts per vendor are supported. One-time queries do not persist credentials. Unlinking deletes the local credential without revoking it at the provider.

Regular API keys list available models and also retrieve balances for DeepSeek. Separate billing connections support xAI team prepaid balances with a Management Key and Team ID, OpenAI organization costs with an Admin Key, and Anthropic organization costs with an authorized Admin or Analytics Key. Monthly costs use UTC. Other personal subscription quotas remain on the provider website.

Automatic refresh runs on launch, when the usage view opens with stale results, and while MacLens runs at a configurable interval of 5, 15 (default), 30 or 60 minutes. Manual refresh and optional low-balance alerts are available. Network failures keep the last successful result in memory. Authorization errors pause automatic retries. Requests use provider HTTPS endpoints, reject redirects and do not upload local logs.

**DeepSeek and Grok** — group by 模型系列 or use 导入 API to load local JSON objects, arrays or JSONL (64 MiB per file). Each response needs `id`, `model`, a Unix timestamp in seconds (`created` or `created_at`) and complete `usage`. Importing alone does not read coding tool logs. IDs are deduplicated across imports per provider, not against coding tool logs. File selection is session-only.

Built-in text estimates use the 2026-12-12 snapshots for [DeepSeek Flash and V4 Pro](https://api-docs.deepseek.com/quick_start/pricing), [Grok](https://docs.x.ai/developers/pricing) and [Grok 4.20](https://docs.x.ai/developers/models/grok-4.20). DeepSeek estimates span off-peak to peak rates. Historical rates, reseller markups and extra tool fees are excluded. Manual prices take precedence. Unpriced versions still contribute to token totals.

**Training monitor** — a mode in Live Monitor for checking detected compute processes and watching GPU utilization, swap growth and thermal state during local training. MacLens turns it on when an active training process appears or GPU utilization reaches 30%. If you turn it off, it stays off until that training load ends. Sampling continues while the training monitor is on, even after you leave Live Monitor. If a process is pinned, the training monitor follows it.

**Projects and AI assets** — open 开发项目 to switch between projects and assets. The views share custom folders with Development Environments. Select a project to see its measured size by category, matching Python environments and any listeners matched by environment process paths. Use 查看项目资产 to isolate its assets. Nested projects are listed separately. The asset view classifies likely weights, datasets, checkpoints, adapters and logs by name and metadata markers. Recognized asset folders are counted as units. This view is read-only. Sizes exclude skipped paths and may count shared storage more than once. Use ⌘R to refresh.

**Development environments** — open 开发环境 to inspect Python environments, interpreters and globally installed command-line tools. Search by package, project, path or tool. Add project folders with the folder button. Project discovery descends five levels and can continue deeper inside recognized projects. Common locations for Conda, venv, pyenv, uv, Poetry, Homebrew formulae, npm, pipx and uv tools are checked on demand. ⌘R refreshes this snapshot.

MacLens reads local metadata without running discovered interpreters or activation scripts. Python package labels come from dist-info directories and do not verify hardware acceleration. PATH order belongs to MacLens and can differ from a terminal or IDE. Only absolute process paths can be matched, so stop related tasks before reviewing removal of a project venv. Shared files may count toward multiple directory sizes. Managed tools offer commands for manual review only.

**Project artifacts (`⌘7`)** — checks project manifests to identify dependency and build directories. The default scan covers common development folders. Use the directory picker for other locations, including Desktop or Documents. Each preview shows the path, the reason it was selected, and how to rebuild it.

**Local models (`⌘8`)** — inventories Hugging Face Hub models and datasets, Ollama models, and LM Studio models. Use the Model Directories menu to choose a library on another volume or in a custom cache. Hugging Face and Ollama also use cache variables available in the app process. Ollama's total counts shared blobs once, and the model inspector estimates how much removing one tag could release.

**Inference estimates** — select a local model to compare single-stream text inference against current memory headroom. Choose a weight file and context length. The estimate uses logical file size, full-length FP16 KV cache and an illustrative overhead range (10–25%, with floors of 0.5 and 1.5 GiB). Missing architecture data switches to a manual cache scenario. This does not test compatibility, performance or training capacity. Supported inputs include single GGUF files, Ollama GGUF model layers and Safetensors with standard shard indexes.

**Before downloading** — open 下载前评估 in Local Models, even with an empty library. Enter total parameters in billions and nominal bit width, or enter the weight file size in decimal GB. Compare 2K–128K contexts in GiB. The default KV cache cost is an editable example, not a detected model property.

**Local Ollama benchmark** — select an Ollama model and explicitly start a single benchmark. MacLens checks the tag and manifest digest against the loopback service on port 11434, then submits a fixed synthetic prompt with a 2048-token context and up to 128 generated tokens. It reports server timings and throughput. This can load a model into memory. Cache state, concurrent workloads and runtime settings affect results.

**Optional menu bar monitor** — toggleable in Settings (`⌘,`) via native `MenuBarExtra` to glance at Macintosh HD free space, memory/CPU health, and top active apps from the menu bar.

## Requirements

- macOS 14 (Sonoma) or later
- For source builds only, Xcode Command Line Tools (`xcode-select --install`)

## Build & run

The first build uses Python 3 and network access to fetch and verify Lobe Icons 2.13.0. Subsequent builds reuse cached assets. Icons work offline in the app.

```bash
git clone https://github.com/Gavince/AppLens.git
cd AppLens
./test.sh
./build.sh
open MacLens.app
```

Build and install locally with `./install-local.sh` or install an existing build with `./install-local.sh --built`. The script verifies the copy, keeps the previous bundle in `.build/backups`, and opens the installed app if no instance is running. Quit existing instances first when monitoring is finished. Replacing files on disk does not update running processes.

For testing on other Macs, use a Developer ID-signed, notarized disk image.

## Permissions

`~/Library/Containers` is protected by TCC. Without **Full Disk Access**, container sizes cannot be read; the app detects this and shows a banner with shortcuts to System Settings and live re-checking.

macOS may also ask for **App Management** / automation permissions when moving apps to the Trash — MacLens always uses the Trash, never `rm`. Review findings on each page, then preview and restore from Smart clean. Space returns after the Trash is emptied.

## Signed distribution

For a local signed build, set `APPLENS_SIGN_IDENTITY` to a Developer ID Application identity in your keychain. To notarize a DMG, create a `notarytool` keychain profile, set `APPLENS_NOTARY_PROFILE` to its name, and run `./make-dmg.sh --universal`.

For GitHub Actions, set the repository variables `APPLENS_NOTARIZE=true` and `APPLENS_SIGN_IDENTITY`. Add the following repository secrets.

| Secret | Value |
|---|---|
| `APPLENS_CERTIFICATE` | Base64-encoded Developer ID Application certificate and private key exported as a P12 |
| `APPLENS_CERTIFICATE_PASSWORD` | P12 export password |
| `APPLENS_APPLE_ID` | Apple ID for notarization |
| `APPLENS_APPLE_PASSWORD` | App-specific password for that Apple ID |
| `APPLENS_TEAM_ID` | Apple Developer Team ID |

A manual workflow run from a branch produces a downloadable preview in Actions. Use it to check the signed installer before tagging a release.

## First-run acceptance

On a Mac with real project and model data, give a first-time tester one minute to identify the chip and memory from My Mac, then show where they would check a running Python or MLX workload and find their local model library. Note where they first hesitate. From Space Overview, ask them to locate a large item and explain what moving it would affect. With a disposable fixture, check the cleanup result and restore the item to its original path. Rescan after changing a fixture and check that scan coverage shows the custom model directory and any unreadable paths.

## Keyboard shortcuts

| Key | Action |
|---|---|
| `⌘1`–`⌘5` | My Mac, Space overview, Volume map, Software Management, Leftover cleanup |
| `⌘6`–`⌘9` | Large files, Project artifacts, Local models, Launch items |
| `⌘0` | Live monitor |
| `⌘K` | Quick jump (pages, projects, local models, apps, ports, and quick actions) |
| `⌘R` | Refresh the current view or rescan the inventory, depending on the view |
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
  Navigation.swift         sidebar groups, tabs and keyboard shortcuts
  Views.swift              window shell, global search, dialogs, toast, cleanup history sheet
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
  icon-1024.png            high-resolution app icon
```

## Notes & limits

- "Last used" comes from Spotlight metadata (`kMDItemLastUsedDate`); a few apps have no record.
- App sizes are allocated size; APFS clones and hard links can make totals slightly overlap.
- Leftover matching is name/bundle-ID based — false positives are possible, which is why nothing is pre-selected and everything goes to the Trash.
- System apps (`/System/Applications`) are neither scanned nor removable.

## License

MIT
