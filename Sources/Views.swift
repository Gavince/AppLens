import SwiftUI
import AppKit

func bucketColor(_ b: UsageBucket) -> Color {
    switch b {
    case .recent: return .blue
    case .week:   return .teal
    case .month:  return .yellow
    case .old:    return .orange
    case .never:  return .red
    }
}

func bucketLabel(_ b: UsageBucket) -> String {
    switch b {
    case .recent: return "一周内用过"
    case .week:   return "7–30 天前"
    case .month:  return "30–60 天前"
    case .old:    return "超过 60 天"
    case .never:  return "从未用过"
    }
}

func relativeDate(_ d: Date?) -> String {
    guard let d = d else { return "无记录" }
    let f = RelativeDateTimeFormatter()
    f.unitsStyle = .short
    f.locale = Locale(identifier: "zh_Hans_CN")
    return f.localizedString(for: d, relativeTo: Date())
}

enum ViewMode: String, CaseIterable { case folders, storageDev, duplicates, smartClean, usage, workspace, development, aiTools, overview, map, list, orphans, largeFiles, projects, models, launch, ports, live, macInfo }
enum SortKey { case total, size, leftover, lastUsed, name }
enum SoftwareIssueFilter: String, CaseIterable, Identifiable {
    case updatable = "可更新"
    case heavyCache = "大缓存 ≥1GB"
    case duplicates = "多副本"
    case intel = "Intel 转译"
    case running = "运行中"
    case neverUsed = "从未打开"
    var id: String { rawValue }
}
enum LiveSortKey { case memory, cpu, procs, name }
enum LiveFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case dev = "开发与 AI"
    case heavyMem = "≥500 MiB"
    case heavyCPU = "CPU ≥10%"
    case multiProc = "多进程 (≥5)"
    var id: String { rawValue }
}
enum LaunchSortKey { case status, memory, scope, name }
enum LaunchFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case running = "运行中"
    case userOnly = "可开关 (用户代理)"
    case stopped = "已停止"
    case disabled = "已禁用"
    case broken = "程序缺失"
    var id: String { rawValue }
}

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    var showTrashButton: Bool = false
    var isWarning: Bool = false
    var undoRecordID: UUID? = nil
    var detail: String? = nil
}

final class UIState: ObservableObject {
    @Published var selection: String?
    @Published var machineTab = 0
    @Published var overviewPrivacy = UserDefaults.standard.bool(forKey: "overviewPrivacyDefault")
    @Published var usagePage: LensPage = .usage
    @Published var usageProject: String?
    @Published var query: String = ""
    @Published var pending: AppInfo?
    @Published var pendingCacheApp: AppInfo?
    @Published var pendingResetApp: AppInfo?
    @Published var confirmDelete: Bool = false
    @Published var confirmCacheCleanup: Bool = false
    @Published var confirmResetApp: Bool = false
    @Published var confirmAllCacheCleanup: Bool = false
    @Published var compareStorageWeek = false
    @Published var deskRevision = 0
    @Published var cleanupPreview: CleanupPreview?
    @Published var showCleanupHistory: Bool = false
    @Published var showCommandPalette: Bool = false
    @Published var showRecap: Bool = false
    @Published var inspectorHidden: Bool = false
    @Published var deleteWithLaunchItems: Bool = false
    @Published var softwareFilter: SoftwareListFilter = .all
    @Published var showSoftwareCoverage = false
    @Published var checkingSoftwareRemoval = false
    @Published var approvedSoftwareRemoval: [AppInfo] = []
    @Published var softwareRemovalReview: SoftwareRemovalReview?
    var queuedSoftwareRemoval: [SoftwareRemovalPlan]?
    @Published var toast: ToastMessage?
    @Published var checked: Set<String> = []
    @Published var frozenProcessOrder = [String:Int]()
    @Published var hovered: String?
    // view & filters
    var didRestoreNavigation = false
    @Published var viewMode: ViewMode = .macInfo
    @Published var bucketFilter: UsageBucket? = nil
    @Published var treemapPage: Int = 0
    @Published var focusedAppID: String? = nil
    @Published var focusedBreakdown: [BreakdownTile] = []
    @Published var orphanKindFilter: LeftoverKind? = nil
    @Published var largeFileKindFilter: LargeFileKind? = nil
    @Published var projectKindFilter: ProjectArtifactKind? = nil
    @Published var projectStaleOnly: Bool = false
    @Published var modelProviderFilter: AIModelProvider? = nil
    @Published var observationDays = ModelObservation.recentDays(UserDefaults.standard.array(forKey:"ollamaObservationDays") as? [Date] ?? [],now:Date())
    @Published var lastLoaded = UserDefaults.standard.dictionary(forKey:"modelLastLoaded") as? [String:Date] ?? [:]
    @Published var runtime: ModelRuntime?
    @Published var runtimeRevision = 0
    @Published var runtimeMessage = "Ollama · 正在检查本机服务…"
    @Published var modelScope = "全部"
    @Published var modelOrder = "占用最大"
    @Published var launchFilter: LaunchFilter = .all
    @Published var portSort = PortSort.number
    @Published var portAscending = true
    @Published var hideSystemServices = false
    @Published var automaticPorts = true
    @Published var portFilter: PortFilter = .all
    @Published var launchSortKey: LaunchSortKey = .status
    @Published var launchSortAscending: Bool = false
    @Published var liveSortKey: LiveSortKey = .memory
    @Published var liveSortAscending: Bool = false
    @Published var individualProcesses = false
    @Published var liveFilter: LiveFilter = .all
    @Published var trainingMode: Bool = false
    @Published var trainingModeUserDisabled = false
    @Published var showProcessPicker = false
    @Published var processPickerQuery = ""
    // context inspector selections
    @Published var selectedOrphanID: String? = nil
    @Published var orphanPreview: [DirChildPreview] = []
    @Published var selectedLargeFileID: String? = nil
    @Published var selectedProjectID: String? = nil
    @Published var selectedModelID: String? = nil
    @Published var selectedLaunchID: String? = nil
    @Published var selectedPortID: String? = nil
    @Published var selectedRunningID: String? = nil
    // list selection & sorting
    @Published var selected: Set<String> = []
    @Published var sortKey: SortKey = .total
    @Published var sortAscending: Bool = false
    @Published var softwareIssueFilter: SoftwareIssueFilter? = nil
    @Published var batchWithLeftovers = true
    @Published var confirmBatch = false
    @Published var fdaBannerDismissed = false
    @Published var showFirstRun = false
    @Published var cleanPrefill = Set<String>()
    @Published var pendingUninstallRecheck = false
    var orphanIDsBeforeUninstall = Set<String>()
}

struct ContentView: View {
    @StateObject var inv: Inventory
    @StateObject var ui = UIState()
    @StateObject var explorer = DiskExplorer()
    @StateObject var workspace = ProjectStore()
    @StateObject var development = DevelopmentStore()
    @StateObject var monitor = SystemMonitor()
    @ObservedObject var appUpdater = AppUpdater.shared
    @ObservedObject var softwareUpdates = SoftwareUpdateChecker.shared
    @AppStorage("observeOllamaInBackground") var observeOllamaInBackground = false
    @AppStorage("treemapLimit") var treemapLimit = 14
    @AppStorage("monitorInterval") var monitorInterval = 2.5
    @AppStorage("suggestionStaleDays") var suggestionStaleDays = 90
    @AppStorage("suggestionMinMB") var suggestionMinMB = 300
    @AppStorage("appLanguage") var appLanguage = AppLanguage.zh.rawValue
    @SceneStorage("subpage") var storedPage = ""
    var language: AppLanguage { AppLanguage(rawValue: appLanguage) ?? .zh }
    @SceneStorage("viewMode") var storedMode = ViewMode.macInfo.rawValue

    init(inventory: Inventory = Inventory()) {
        _inv = StateObject(wrappedValue: inventory)
    }

    var filteredApps: [AppInfo] {
        var list = inv.apps
        if let bf = ui.bucketFilter {
            list = list.filter { bucket(for: $0.lastUsed) == bf }
        }
        if let issue = ui.softwareIssueFilter {
            let copies = Dictionary(grouping: inv.apps.compactMap(\.softwareGroupID), by: { $0 })
            switch issue {
            case .updatable:
                list = list.filter { softwareUpdates.update(for: $0) != nil }
            case .heavyCache:
                list = list.filter { $0.leftoverSize >= 1_000_000_000 }
            case .duplicates:
                list = list.filter { app in (app.softwareGroupID.flatMap { copies[$0]?.count } ?? 0) > 1 }
            case .intel:
                list = list.filter { $0.arch == .intel }
            case .running:
                list = list.filter { inv.softwareRunningPaths.contains($0.id) }
            case .neverUsed:
                list = list.filter { $0.lastUsed == nil }
            }
        }
        let q = ui.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return list }
        return list.filter {
            [$0.name, $0.path.path, $0.bundleID, $0.arch.rawValue, $0.softwareSourceTitle,
             $0.downloadOrigin ?? ""].contains { $0.localizedCaseInsensitiveContains(q) }
        }
    }

    var selectedApp: AppInfo? {
        guard let id = ui.selection else { return nil }
        return inv.apps.first { $0.id == id }
    }

    var totalSize: Int64 { inv.apps.reduce(0) { $0 + $1.size } }

    var sortedApps: [AppInfo] {
        let list = filteredApps
        let asc = ui.sortAscending
        switch ui.sortKey {
        case .total:
            return list.sorted {
                let a = $0.size + $0.leftoverSize, b = $1.size + $1.leftoverSize
                return asc ? a < b : a > b
            }
        case .size:
            return list.sorted { asc ? $0.size < $1.size : $0.size > $1.size }
        case .leftover:
            return list.sorted { asc ? $0.leftoverSize < $1.leftoverSize : $0.leftoverSize > $1.leftoverSize }
        case .lastUsed:
            return list.sorted {
                let a = $0.lastUsed ?? .distantPast
                let b = $1.lastUsed ?? .distantPast
                return asc ? a < b : a > b
            }
        case .name:
            return list.sorted {
                let cmp = $0.name.localizedStandardCompare($1.name)
                return asc ? cmp == .orderedAscending : cmp == .orderedDescending
            }
        }
    }

    var selectedApps: [AppInfo] { inv.apps.filter { ui.selected.contains($0.id) } }

    var selectedSize: Int64 {
        selectedApps.reduce(0) { sum, app in
            sum + app.size + (ui.batchWithLeftovers ? app.leftoverSize : 0)
        }
    }

    struct Suggestion: Identifiable {
        var id: String { app.id }
        let app: AppInfo
        let reasons: [String]
    }

    /// Stale + large + not running + no background item + not ignored = safe to remove.
    var suggestions: [Suggestion] {
        guard !inv.launchItems.isEmpty else { return [] }
        let running = monitor.groups.map { $0.path }
        let launchPrograms = inv.launchItems.map { $0.program }
        let now = Date()
        let minBytes = Int64(max(suggestionMinMB, 50)) * 1024 * 1024
        let minDays = max(suggestionStaleDays, 14)
        return inv.apps.compactMap { app -> Suggestion? in
            guard !app.isSystem, !inv.ignoredSuggestions.contains(app.id) else { return nil }
            let days = app.lastUsed.map {
                Calendar.current.dateComponents([.day], from: $0, to: now).day ?? 0
            }
            let stale = (days == nil) || (days! > minDays)
            guard stale, app.size > minBytes else { return nil }
            if running.contains(where: { $0.hasPrefix(app.path.path) }) { return nil }
            if launchPrograms.contains(where: { !$0.isEmpty && $0.contains(app.path.path) }) { return nil }
            var reasons: [String] = [days == nil ? "从未使用" : "\(days!) 天未用"]
            reasons.append(humanSize(app.size))
            if app.leftoverSize > 100 * 1024 * 1024 {
                reasons.append("残留 \(humanSize(app.leftoverSize))")
            }
            return Suggestion(app: app, reasons: reasons)
        }
        .sorted { $0.app.size > $1.app.size }
    }

    var searchPrompt: String {
        switch ui.viewMode {
        case .folders,.storageDev,.duplicates: return "搜索目录或文件"
        case .smartClean: return "搜索清理项目、缓存或依赖目录"
        case .overview, .map: return "搜索 App、标识符、架构或来源"
        case .list:          return "搜索软件、路径、安装文件或启动项"
        case .orphans:               return "搜索残留目录名或路径"
        case .largeFiles:            return "搜索大文件名或目录"
        case .workspace: return "搜索项目、资产名称或路径"
        case .development: return "搜索环境、路径、依赖或命令行软件"
        case .aiTools: return "搜索 AI 工具、MCP Server 或 Skills"
        case .projects:              return "搜索项目名或依赖目录 (node_modules / .venv)"
        case .models:                return "搜索本地模型或数据集 (Qwen / lerobot)"
        case .launch:                return "搜索启动项标签、程序路径或归属 App"
        case .ports:                 return "搜索端口号、进程名或服务（如 3000 / Ollama）"
        case .usage: return "搜索工具、模型或工作目录"
        case .live:                  return "搜索应用、进程名或 PID"
        case .macInfo:               return "搜索 App（自动跳转列表）"
        }
    }

    private var deleteShortcut: some View {
        Button("移到废纸篓") {
            guard [.list,.map,.overview].contains(ui.viewMode), ui.viewMode != .list || ui.softwareFilter.includesApps else { return }
            if !selectedApps.isEmpty {
                requestAppRemoval(selectedApps)
            } else if let app = selectedApp {
                requestAppRemoval([app])
            }
        }
        .keyboardShortcut(.delete, modifiers: .command)
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    private var contentArea: some View {
        Group {
            switch ui.viewMode {
            case .folders: diskExplorerArea(compare: false)
            case .duplicates: diskExplorerArea(compare: true)
            case .storageDev: developerStorage
            case .smartClean:
                CleaningDesk(inv: inv, query: ui.query, refresh: ui.deskRevision, prefill: ui.cleanPrefill, cache: previewDevCacheBatch, projects: previewProjectsCleanup, leftovers: previewOrphanCleanup, large: previewLargeFilesCleanup, consumePrefill: { ui.cleanPrefill = [] })
            case .overview:   dashboardArea
            case .map:        treemapArea
            case .list:       listArea
            case .orphans:    orphansArea
            case .largeFiles: largeFilesArea
            case .workspace: workspaceArea
            case .development: developmentArea
            case .aiTools:
                ToolDesk(query: ui.query, refresh: ui.deskRevision)
            case .projects:   projectArtifactsArea
            case .models:     localModelsArea
            case .launch:     launchArea
            case .ports:      portsArea
            case .usage:
                VStack(spacing: 0) {
                    if ui.usageProject != nil && ui.usagePage != .accounts {
                        Button("显示所有项目") { ui.usageProject = nil }
                    }
                    UsagePanel(store: .shared, overviewPrivacy:$ui.overviewPrivacy, openProject:{ path in
                        let target = development.snapshot.index.projects.values.map(\.id).filter { path == $0 || path.hasPrefix($0 + "/") }.max { $0.count < $1.count }
                        navigate(.projects)
                        workspace.selection = target
                        ui.query = target ?? path
                    }, query: ui.query, project: ui.usageProject, page: ui.usagePage, navigate: navigate, openRecap: { ui.showRecap = true })
                        .onReceive(TokenStore.shared.$importRevision.dropFirst()) { _ in navigate(.usage) }
                }
            case .live:       liveArea
            case .macInfo:    macProfileArea
            }
        }
    }

    var body: some View {
        splitShell
            .modifier(LifecycleAndDialogs(content: self))
            .onReceive(NotificationCenter.default.publisher(for: MenuDestination.changed)) { _ in applyMenuDestination() }
            .onReceive(inv.$disk) { explorer.record($0) }
            .onReceive(Timer.publish(every: 3600, on: .main, in: .common).autoconnect()) { _ in inv.disk = DiskSpace.current() }
            .task(id: "\(ui.viewMode == .models || ui.viewMode == .workspace)-\(development.snapshot.index.revision)-\(development.scanning)-\(inv.scanningModels)") {
                await updateModelLinks()
            }
            .task(id: "\(ui.viewMode == .models)-\(observeOllamaInBackground)-\(ui.runtimeRevision)") {
                await observeModelRuntime()
            }
    }

    private var splitShell: some View {
        NavigationSplitView {
            sidebarContent
                .navigationSplitViewColumnWidth(min: 176, ideal: 204, max: 280)
        } detail: {
            VStack(spacing: 0) {
                if currentSection == .storage {
                    storageNavigation
                        .padding(.horizontal, 16).padding(.vertical, 9)
                    .background(LensChrome(fallback:T.cardFill.opacity(0.75)))
                    Divider()
                }
                HSplitView {
                    contentArea
                        .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
                    if shouldShowRail {
                        rail
                            .frame(minWidth: 290, idealWidth: 336, maxWidth: 380)
                            .background(LensChrome(fallback:T.layer1))
                            .layoutPriority(1)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
            }
            .background(LensBackdrop().ignoresSafeArea())
            .animation(.snappy(duration: 0.22), value: shouldShowRail)
            .toolbar { toolbar }
            .searchable(text: currentSection == .usage && ui.overviewPrivacy ? .constant("") : $ui.query, placement: .toolbar, prompt: searchPrompt)
            .navigationTitle(language.title(currentSection))
        }
        .frame(minWidth: 1000, minHeight: 680)
        .onKeyPress(.escape) { handleEscape() }
        .sheet(isPresented: $ui.showCleanupHistory) { cleanupHistorySheet }
        .sheet(isPresented: $ui.showCommandPalette) {
            CommandPaletteSheet(items: paletteItems) { ui.showCommandPalette = false }
        }
        .sheet(isPresented: $ui.showRecap) {
            DeveloperRecapSheet(
                store: .shared,
                profile: inv.macProfile,
                localModelCount: inv.localModels.count
            ) { ui.showRecap = false }
        }
        .sheet(isPresented: $appUpdater.showSheet) {
            AppUpdateSheet { appUpdater.showSheet = false }
        }
        .sheet(isPresented: $ui.showFirstRun) {
            FirstRunSheet(inv: inv, store: .shared, language: language) { ui.showFirstRun = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: .macLensNavigate)) { note in
            if let page = note.object as? LensPage { navigate(page) }
        }
        .sheet(item: $ui.cleanupPreview) { cleanupPreviewSheet($0) }
        .sheet(item: $ui.softwareRemovalReview, onDismiss: confirmQueuedSoftwareRemoval) { softwareRemovalSheet($0) }
        .background(deleteShortcut)
        .background(navigationShortcuts)
        .overlay(alignment: .bottom) { toastOverlay }
        .animation(.snappy(duration: 0.22), value: ui.toast?.id)
    }

    private func handleEscape() -> KeyPress.Result {
        if ui.viewMode == .workspace { workspace.selection = nil; return .handled }
        if ui.viewMode == .development, development.selection != nil {
            development.selection = nil
            return .handled
        }
        if ui.focusedAppID != nil {
            ui.focusedAppID = nil
            ui.focusedBreakdown = []
            return .handled
        }
        if ui.treemapPage > 0 {
            ui.treemapPage -= 1
            return .handled
        }
        if ui.selection != nil || ui.selectedOrphanID != nil || ui.selectedLargeFileID != nil
            || ui.selectedProjectID != nil || ui.selectedModelID != nil
            || ui.selectedLaunchID != nil || ui.selectedPortID != nil || ui.selectedRunningID != nil {
            ui.selection = nil
            ui.selectedOrphanID = nil
            ui.selectedLargeFileID = nil
            ui.selectedProjectID = nil
            ui.selectedModelID = nil
            ui.selectedLaunchID = nil
            ui.selectedPortID = nil
            ui.selectedRunningID = nil
            return .handled
        }
        if !ui.selected.isEmpty {
            ui.selected.removeAll()
            return .handled
        }
        return .ignored
    }

    @ViewBuilder
    private var toastOverlay: some View {
        if let t = ui.toast {
            HStack(spacing: 10) {
                Image(systemName: t.isWarning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(t.isWarning ? T.amber : T.green)
                VStack(alignment: .leading, spacing: 3) {
                    Text(t.text)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(T.text1)
                    if let detail = t.detail {
                        Text(detail)
                            .font(.system(size: 10.5))
                            .foregroundStyle(T.text2)
                            .lineLimit(2)
                    }
                }
                if let undoID = t.undoRecordID {
                    Button("一键还原") {
                        performUndo(recordID: undoID)
                    }
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(T.green)
                    .buttonStyle(.plain)
                }
                if t.showTrashButton {
                    Button("打开废纸篓") {
                        NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory() + "/.Trash"))
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(T.accent)
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
            .shadow(color: Color.black.opacity(0.12), radius: 10, x: 0, y: 4)
            .padding(.bottom, 20)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private struct LifecycleAndDialogs: ViewModifier {
        let content: ContentView

        func body(content base: Content) -> some View {
            base
                .onAppear {
                    // Reappearing after navigation must not replay an older saved page.
                    if !content.ui.didRestoreNavigation {
                        content.ui.didRestoreNavigation = true
                        if let page = LensPage(rawValue: content.storedPage), page.mode.rawValue == content.storedMode {
                            content.navigate(page)
                        } else if let mode = ViewMode(rawValue: content.storedMode) { content.ui.viewMode = mode }
                    }
                    content.applyMenuDestination()
                    if [.macInfo, .usage, .workspace].contains(content.ui.viewMode) {
                        TokenStore.shared.ensureLoaded()
                    }
                    if FirstRun.shouldShow() { content.ui.showFirstRun = true }
                    if content.currentSection == .storage || content.ui.viewMode == .orphans {
                        content.inv.scan(includeSpaceSources: content.currentSection == .storage, incremental: true)
                    } else if content.ui.viewMode != .list {
                        content.inv.scheduleInitialInventory()
                    }
                    if content.ui.viewMode == .list { content.inv.enableSoftwareDiscovery() }
                    content.inv.scanLaunchItems()
                    if content.ui.viewMode == .macInfo { content.inv.loadMacProfile() }
                    content.monitor.setTrainingMonitoring(content.ui.trainingMode)
                    content.monitor.tick()
                    content.applyTrainingAutoEnable()
                    content.syncLiveSampling()
                }
                .onChange(of: content.inv.scanning) { _, active in
                    if !active && !content.inv.scanMeter.cancelled && content.ui.viewMode == .overview {
                        content.inv.loadMissingSpaceSources()
                    }
                    if !active && content.ui.pendingUninstallRecheck {
                        content.inv.scanOrphans()
                    }
                }
                .onChange(of: content.inv.scanningOrphans) { _, active in
                    if !active { content.finishUninstallRecheckIfNeeded() }
                }
                .onChange(of: content.currentPage) { _, page in content.storedPage = page.rawValue }
                .onChange(of: content.development.extra) {
                    if content.inv.projectScanRoot == nil { content.inv.scanProjectArtifacts() }
                }
                .onChange(of: content.ui.trainingMode) {
                    content.monitor.setTrainingMonitoring(content.ui.trainingMode)
                    content.syncLiveSampling()
                }
                .onChange(of: content.monitor.computeProcesses) { _, _ in
                    content.applyTrainingAutoEnable()
                }
                .onChange(of: content.monitor.gpu.deviceUtilization) { _, _ in
                    content.applyTrainingAutoEnable()
                }
                .onReceive(Timer.publish(every: 20, tolerance: 2, on: .main, in: .common).autoconnect()) { _ in
                    if !TrainingDetect.shouldKeepSampling(livePage: content.ui.viewMode == .live,
                                                          trainingMode: content.ui.trainingMode) {
                        content.monitor.tick()
                    }
                }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in
                    content.inv.refreshSoftwareRunningPaths()
                }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in
                    content.inv.refreshSoftwareRunningPaths()
                }
                .onReceive(NotificationCenter.default.publisher(for: .ignoreListsDidChange)) { _ in
                    content.inv.reloadIgnoreLists()
                    if content.ui.viewMode == .orphans { content.inv.scanOrphans() }
                }
                .onChange(of: content.ui.viewMode) { _, mode in
                    if [.overview, .map, .smartClean, .storageDev].contains(mode) && !content.inv.scanning && content.inv.inventoryNeedsRefresh {
                        content.inv.scan(includeSpaceSources: true, incremental: true)
                    }
                    if mode == .list { content.inv.enableSoftwareDiscovery() }
                    if mode == .orphans && content.inv.orphans.isEmpty { content.inv.scanOrphans() }
                    if mode == .largeFiles && content.inv.largeFiles.isEmpty { content.inv.scanLargeFiles() }
                    if mode == .projects && content.inv.projectArtifacts.isEmpty { content.inv.scanProjectArtifacts() }
                    if mode == .models && content.inv.localModels.isEmpty { content.inv.scanLocalModels() }
                    if mode == .workspace || mode == .usage || mode == .macInfo { TokenStore.shared.ensureLoaded() }
                    if mode == .smartClean && content.inv.largeFiles.isEmpty { content.inv.scanLargeFiles() }
                    if mode == .launch { content.inv.scanLaunchItems() }
                    if mode == .ports { content.inv.scanPorts() }
                    if mode == .macInfo && content.inv.macProfile.devTools.isEmpty { content.inv.loadMacProfile() }
                    content.syncLiveSampling()
                    if mode != .map {
                        content.ui.treemapPage = 0
                        content.ui.focusedAppID = nil
                        content.ui.focusedBreakdown = []
                    }
                    content.storedMode = mode.rawValue
                }
                .onChange(of: content.ui.bucketFilter) {
                    content.ui.treemapPage = 0
                }
                .onChange(of: content.ui.selection) {
                    content.ui.checked.removeAll()
                }
                .onChange(of: content.ui.selected) { _, newSel in
                    if newSel.count == 1, let only = newSel.first {
                        content.ui.selection = only
                    }
                }
                .onChange(of: content.monitorInterval) { content.syncLiveSampling() }
                .onChange(of: content.monitor.watchedProcess?.identity) { content.syncLiveSampling() }
                .onChange(of: content.ui.query) { _, q in
                    content.ui.treemapPage = 0
                    if !q.isEmpty && (content.ui.viewMode == .overview || content.ui.viewMode == .macInfo) {
                        content.ui.softwareFilter = .all
                        content.ui.viewMode = .list
                    }
                }
                .modifier(DialogsPart1(content: content))
                .modifier(DialogsPart2(content: content))
        }
    }

    private struct DialogsPart1: ViewModifier {
        let content: ContentView

        func body(content base: Content) -> some View {
            base
                .confirmationDialog("一键清理所有应用缓存？", isPresented: content.$ui.confirmAllCacheCleanup,
                                    titleVisibility: .visible) {
                    Button("移到废纸篓 (\(humanSize(content.inv.totalCacheSize)))", role: .destructive) {
                        content.performAllCacheCleanup()
                    }
                    Button("取消", role: .cancel) {}
                } message: {
                    Text("将把 \(content.inv.allCacheURLs.count) 项缓存与日志目录（共 \(humanSize(content.inv.totalCacheSize))）移到废纸篓，命中已知缓存与日志目录。应用可能重新下载缓存或生成日志。")
                }
                .confirmationDialog("卸载「\(content.ui.pending?.name ?? "")」？",
                                    isPresented: content.$ui.confirmDelete,
                                    titleVisibility: .visible, presenting: content.ui.pending) { app in
                    let isRunning = SystemMonitor.isAppRunning(bundlePath: app.path.path)
                    Button(isRunning ? "退出并移到废纸篓" : "移到废纸篓", role: .destructive) {
                        content.performDelete(app)
                    }
                    Button("取消", role: .cancel) {}
                } message: { app in
                    let checkedCount = content.softwareDataToRemove(app, onlyChecked: true).count
                    let userAgents = content.softwareAgentsToRemove(app)
                    let agentNote = (content.ui.deleteWithLaunchItems && !userAgents.isEmpty)
                        ? "，并停用移走 \(userAgents.count) 个关联用户启动项"
                        : ""
                    let runningNote = SystemMonitor.isAppRunning(bundlePath: app.path.path)
                        ? "该应用正在运行，将先为您自动退出，再"
                        : "将"
                    Text("\(runningNote)把「\(app.name)」以及勾选的 \(checkedCount) 项残留数据移到废纸篓\(agentNote)，可从废纸篓恢复。")
                }
        }
    }

    private struct DialogsPart2: ViewModifier {
        let content: ContentView

        func body(content base: Content) -> some View {
            base
                .confirmationDialog("清理「\(content.ui.pendingCacheApp?.name ?? "")」的缓存？",
                                    isPresented: content.$ui.confirmCacheCleanup,
                                    titleVisibility: .visible, presenting: content.ui.pendingCacheApp) { app in
                    Button("清理缓存", role: .destructive) { content.performCacheCleanup(app) }
                    Button("取消", role: .cancel) {}
                } message: { app in
                    Text("将把 \(app.cacheLeftovers.count) 项缓存/日志目录（\(humanSize(app.cacheSize))）移到废纸篓，命中已知缓存与日志目录。重新打开应用时可能需要等待缓存重建。")
                }
                .confirmationDialog("重置「\(content.ui.pendingResetApp?.name ?? "")」的所有配置与数据？",
                                    isPresented: content.$ui.confirmResetApp,
                                    titleVisibility: .visible, presenting: content.ui.pendingResetApp) { app in
                    Button("重置配置（移到废纸篓）", role: .destructive) { content.performResetApp(app) }
                    Button("取消", role: .cancel) {}
                } message: { app in
                    let items = app.leftovers.filter { !$0.restricted && $0.size > 0 }
                    let bytes = items.reduce(0) { $0 + $1.size }
                    Text("将保留「\(app.name)」本体，把 \(items.count) 项配置、数据与缓存（共 \(humanSize(bytes))）移到废纸篓，应用可能重新初始化；本地配置和数据需从清理记录还原。")
                }
                .modifier(DialogsPart3(content: content))
        }
    }

    private struct DialogsPart3: ViewModifier {
        let content: ContentView

        func body(content base: Content) -> some View {
            base
                .confirmationDialog("移除 \(content.ui.approvedSoftwareRemoval.count) 个应用？", isPresented: content.$ui.confirmBatch,
                                    titleVisibility: .visible) {
                    Button("移到废纸篓", role: .destructive) { content.performBatchDelete() }
                    Button("取消", role: .cancel) {}
                } message: {
                    let targets = content.ui.approvedSoftwareRemoval
                    let dataCount = content.ui.batchWithLeftovers
                        ? targets.reduce(0) { $0 + content.softwareDataToRemove($1, onlyChecked: false).count } : 0
                    Text("将移走 \(targets.count) 份应用本体和 \(dataCount) 项关联数据。运行中的应用会先收到退出请求。")
                }
        }
    }

    // MARK: - Sidebar & Toolbar

    private var refreshBusy: Bool {
        switch ui.viewMode {
        case .smartClean: return inv.scanning || inv.scanningDevCaches || inv.scanningProjects || inv.scanningOrphans
        case .aiTools: return false
        case .workspace, .development: return development.scanning
        case .projects: return inv.scanningProjects
        case .ports: return inv.scanningPorts
        case .launch: return inv.scanningLaunch
        case .models: return inv.scanningModels
        case .largeFiles: return inv.scanningLargeFiles
        case .orphans: return inv.scanningOrphans
        case .usage: return false
        case .live: return false
        default: return inv.scanning
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            if inv.scanning {
                ToolbarScanProgress(meter: inv.scanMeter)
            }
        }
        ToolbarItem(placement: .principal) {
            if currentSection != .storage { pageNavigation }
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                if ui.viewMode == .smartClean || ui.viewMode == .aiTools { ui.deskRevision += 1; return }
                if ui.viewMode == .folders || ui.viewMode == .duplicates { explorer.scan(explorer.root, compare: ui.viewMode == .duplicates); return }
                if ui.viewMode == .storageDev { inv.scanSpaceSources(); development.refresh(); return }
                if ui.viewMode == .workspace { refreshWorkspace(); return }
                if ui.viewMode == .ports { inv.scanPorts(); return }
                if ui.viewMode == .projects { inv.scanProjectArtifacts(); return }
                if ui.viewMode == .largeFiles { inv.scanLargeFiles(); return }
                if ui.viewMode == .orphans { inv.scanOrphans(); return }
                if ui.viewMode == .models { inv.scanLocalModels(); return }
                if ui.viewMode == .launch { inv.scanLaunchItems(); return }
                if ui.viewMode == .usage {
                    let store = TokenStore.shared
                    if store.ledger == nil { store.loadTools() } else { store.scan() }
                    return
                }
                if ui.viewMode == .live { monitor.tick(); return }
                if ui.viewMode == .development { development.refresh(); return }
                if ui.viewMode == .overview { development.refresh() }
                inv.scan(includeSpaceSources: true)
                inv.scanLaunchItems()
            } label: {
                Label("刷新", systemImage: "arrow.clockwise")
            }
            .help("重新扫描 (⌘R)")
            .keyboardShortcut("r", modifiers: .command)
            .disabled(refreshBusy)
        }
        if supportsRail {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    withAnimation(.snappy(duration: 0.2)) { ui.inspectorHidden.toggle() }
                } label: {
                    Label(ui.inspectorHidden ? "显示检查器" : "隐藏检查器", systemImage: "sidebar.right")
                }
                .help(ui.inspectorHidden ? "显示右侧详情检查器" : "隐藏右侧详情检查器")
            }
        }
    }

    var scanningPlaceholder: some View {
        ScanningPlaceholder(meter: inv.scanMeter)
    }

    func showToast(_ message: String, showTrashButton: Bool = false, isWarning: Bool = false,
                   undoRecordID: UUID? = nil, detail: String? = nil) {
        let toast = ToastMessage(text: message, showTrashButton: showTrashButton, isWarning: isWarning,
                                 undoRecordID: undoRecordID, detail: detail)
        ui.toast = toast
        let delay: TimeInterval = undoRecordID != nil ? 12 : 4.2
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            if ui.toast?.id == toast.id { ui.toast = nil }
        }
    }

    func performUndo(recordID: UUID) {
        let res = inv.restoreCleanup(recordID: recordID)
        if res.ok > 0 {
            showToast(res.failed == 0
                      ? "已原路还原 \(res.ok) 项文件"
                      : "已还原 \(res.ok) 项，\(res.failed) 项尚未还原",
                      isWarning: res.failed > 0)
            inv.scan()
            development.invalidate()
            if ui.viewMode == .development || ui.viewMode == .workspace { development.refresh() }
            inv.scanDevCaches()
            inv.scanLaunchItems()
            if ui.viewMode == .orphans || !inv.orphans.isEmpty { inv.scanOrphans() }
            if ui.viewMode == .largeFiles || !inv.largeFiles.isEmpty { inv.scanLargeFiles() }
            if ui.viewMode == .projects || !inv.projectArtifacts.isEmpty { inv.scanProjectArtifacts() }
            if ui.viewMode == .models || !inv.localModels.isEmpty { inv.scanLocalModels() }
        } else {
            showToast("还原失败：文件可能已从废纸篓清空或原位置已存在同名项", isWarning: true)
        }
    }

    // MARK: - Cleanup History Sheet

    private var cleanupHistorySheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("最近清理记录")
                        .font(.system(size: 16, weight: .bold))
                    Text("累计移入废纸篓、尚未还原 \(humanSize(inv.totalReclaimedBytes))")
                        .font(.system(size: 11.5)).foregroundStyle(T.text2)
                }
                Spacer()
                Button("完成") { ui.showCleanupHistory = false }
                    .buttonStyle(PrimaryButtonStyle())
            }

            Divider()

            if inv.cleanupRecords.isEmpty {
                ContentUnavailableView("暂无清理记录",
                                       systemImage: "clock.badge.checkmark",
                                       description: Text("你通过 MacLens 移入废纸篓的记录会保存在这里"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(inv.cleanupRecords) { rec in
                    HStack(spacing: 10) {
                        Image(systemName: "trash")
                            .font(.system(size: 12))
                            .foregroundStyle(T.green)
                            .frame(width: 24, height: 24)
                            .background(T.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rec.title)
                                .font(.system(size: 12.5, weight: .medium)).foregroundStyle(T.text1)
                            Text("\(rec.itemCount) 项 · \(relativeDate(rec.date))")
                                .font(.system(size: 10.5)).foregroundStyle(T.text3)
                            if let volumes = rec.volumeSpace {
                                Text(volumes.map { "\($0.name) 当时可用 \(humanSize($0.available))" }.joined(separator: " · "))
                                    .font(.system(size: 10.5)).foregroundStyle(T.text2)
                            }
                            if let count = rec.restoredItemCount, count < rec.itemCount {
                                Text("已还原 \(count)/\(rec.itemCount) 项")
                                    .font(.system(size: 10.5)).foregroundStyle(T.text3)
                            }
                        }
                        Spacer()
                        if rec.restored == true {
                            Text((rec.restoredItemCount ?? rec.itemCount) == rec.itemCount ? "已还原" : "还原结束")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(T.text3)
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(T.layer2, in: Capsule())
                        } else if rec.canRestore {
                            Button("原路还原") {
                                performUndo(recordID: rec.id)
                            }
                            .buttonStyle(GhostButtonStyle())
                        }
                        Text(humanSize(rec.bytes))
                            .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(rec.restored == true ? T.text3 : T.green)
                    }
                    .padding(.vertical, 3)
                }
                .listStyle(.inset)
            }

            HStack {
                Button("打开废纸篓") {
                    NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory() + "/.Trash"))
                }
                .buttonStyle(GhostButtonStyle())
                Spacer()
                if !inv.cleanupRecords.isEmpty {
                    Button("清空记录") { inv.clearCleanupHistory() }
                        .buttonStyle(GhostButtonStyle())
                }
            }
        }
        .padding(18)
        .frame(width: 480, height: 400)
    }

    // MARK: - Actions

    func performCacheCleanup(_ app: AppInfo) {
        let items = app.cacheLeftovers.map { ($0.url, $0.size) }
        let res = Trash.moveToTrash(items)
        showCleanupResult(res, title: "清理「\(app.name)」缓存")
        ui.pendingCacheApp = nil
        inv.refreshAfterCacheCleanup(res)
    }

    func performResetApp(_ app: AppInfo) {
        let targets = app.leftovers.filter { !$0.restricted && $0.size > 0 }
        let items = targets.map { ($0.url, $0.size) }
        SystemMonitor.terminateAndWait(bundlePaths: [app.path.path]) {
            let res = Trash.moveToTrash(items)
            self.showCleanupResult(res, title: "重置「\(app.name)」配置")
            self.ui.pendingResetApp = nil
            self.inv.scan()
        }
    }

    func performAllCacheCleanup() {
        let items = inv.apps.flatMap { $0.cacheLeftovers }.map { ($0.url, $0.size) }
        let res = Trash.moveToTrash(items)
        showCleanupResult(res, title: "清理应用缓存")
        inv.refreshAfterCacheCleanup(res)
    }

    func softwareDataToRemove(_ app: AppInfo, onlyChecked: Bool) -> [Leftover] {
        guard inv.softwareCopies(of: app).isEmpty, SoftwareRegistry.isStandardAppLocation(app.path) else { return [] }
        let others = inv.apps.filter { $0.id != app.id }
        return app.leftovers.filter { item in
            guard !item.restricted, !onlyChecked || ui.checked.contains(item.id) else { return false }
            let path = item.url.path
            return !others.contains { other in
                other.leftovers.contains { related in
                    let otherPath = related.url.path
                    return path == otherPath || path.hasPrefix(otherPath + "/") || otherPath.hasPrefix(path + "/")
                }
            }
        }
    }

    func softwareAgentsToRemove(_ app: AppInfo) -> [LaunchItem] {
        guard inv.softwareCopies(of: app).isEmpty, SoftwareRegistry.isStandardAppLocation(app.path) else { return [] }
        return inv.launchItems(for: app).filter { $0.canToggle && inv.linkedApp(for: $0)?.id == app.id }
    }

    func performBatchDelete() {
        let targets = ui.approvedSoftwareRemoval
        let withLeftovers = ui.batchWithLeftovers
        ui.approvedSoftwareRemoval.removeAll()
        let paths = targets.filter(\.isCurrentSoftwareCopy).map { $0.path.path }
        SystemMonitor.terminateAndWait(bundlePaths: paths) {
            let result = targets.reduce(Trash.Result.empty) { result, app in
                let leftovers = withLeftovers ? self.softwareDataToRemove(app, onlyChecked: false) : []
                return result.combined(with: self.trashSoftwareCopy(app, leftovers: leftovers, agents: []))
            }
            self.showCleanupResult(result, title: "批量移除应用")
            self.ui.selected.removeAll()
            self.ui.checked.removeAll()
            self.beginUninstallRecheck()
            self.inv.scan()
        }
    }

    func performDelete(_ app: AppInfo) {
        guard ui.approvedSoftwareRemoval.contains(where: { $0.id == app.id }) else { return }
        ui.approvedSoftwareRemoval.removeAll()
        let leftovers = softwareDataToRemove(app, onlyChecked: true)
        let agents = ui.deleteWithLaunchItems ? softwareAgentsToRemove(app) : []
        let paths = app.isCurrentSoftwareCopy ? [app.path.path] : []
        SystemMonitor.terminateAndWait(bundlePaths: paths) {
            let result = self.trashSoftwareCopy(app, leftovers: leftovers, agents: agents)
            self.showCleanupResult(result, title: "移除「\(app.name)」")
            self.ui.selection = nil
            self.ui.checked.removeAll()
            self.ui.pending = nil
            self.beginUninstallRecheck()
            self.inv.scan()
            self.inv.scanLaunchItems()
        }
    }

    private func trashSoftwareCopy(_ app: AppInfo, leftovers: [Leftover], agents: [LaunchItem]) -> Trash.Result {
        let appResult = Trash.moveToTrash([(app.path, app.size)]) { _ in
            app.isCurrentSoftwareCopy && !app.isSystem && !SystemMonitor.isAppRunning(bundlePath: app.path.path)
        }
        guard appResult.ok > 0, inv.softwareCopies(of: app).isEmpty else { return appResult }
        var associated = leftovers.map { ($0.url, $0.size) }
        for agent in agents where agent.canToggle {
            Inventory.setLaunchItem(agent, enabled: false)
            associated.append((agent.plist, Inventory.directorySize(agent.plist)))
        }
        return appResult.combined(with: Trash.moveToTrash(associated))
    }

    func beginUninstallRecheck() {
        ui.orphanIDsBeforeUninstall = Set(inv.orphans.map(\.id))
        ui.pendingUninstallRecheck = true
    }

    func finishUninstallRecheckIfNeeded() {
        guard ui.pendingUninstallRecheck, !inv.scanningOrphans else { return }
        ui.pendingUninstallRecheck = false
        let fresh = inv.orphans.filter { !ui.orphanIDsBeforeUninstall.contains($0.id) }
        let bytes = fresh.reduce(Int64(0)) { $0 + $1.size }
        showToast(UninstallRecheck.message(leftoverCount: fresh.count, leftoverBytes: bytes),
                  isWarning: !fresh.isEmpty)
        if !fresh.isEmpty { navigate(.orphans) }
    }

    func sendToSmartClean(_ paths: [String]) {
        ui.cleanPrefill = Set(paths)
        navigate(.smartClean)
    }

    func applyTrainingAutoEnable() {
        let detected = TrainingDetect.shouldStart(
            compute: monitor.computeProcesses,
            gpuUtilization: monitor.gpu.deviceUtilization,
            gpuAvailable: monitor.gpu.available
        )
        if !detected { ui.trainingModeUserDisabled = false }
        if TrainingDetect.shouldAutoEnable(detected: detected,
                                           userDisabled: ui.trainingModeUserDisabled,
                                           currentlyOn: ui.trainingMode) {
            ui.trainingMode = true
        }
    }

    func syncLiveSampling() {
        if TrainingDetect.shouldKeepSampling(livePage: ui.viewMode == .live, trainingMode: ui.trainingMode) {
            monitor.start()
            // Keep the configured cadence for a pinned process and the live view.
            let background = ui.viewMode != .live && monitor.watchedProcess == nil
            monitor.updateInterval(background ? max(10, monitorInterval) : monitorInterval)
        } else if monitor.active {
            monitor.stop()
        }
    }

}

private struct ToolbarScanProgress: View {
    @ObservedObject var meter: ScanMeter

    var body: some View {
        HStack(spacing: 6) {
            ProgressView().controlSize(.small)
            Text("\(meter.scannedApps)/\(max(meter.totalApps, 1))")
                .font(T.Font.micro).foregroundStyle(.secondary)
        }
    }
}

private struct ScanningPlaceholder: View {
    @ObservedObject var meter: ScanMeter

    var body: some View {
        ContentUnavailableView {
            Label("正在读取 App", systemImage: "hourglass")
            ProgressView(value: meter.progress)
                .progressViewStyle(.linear)
                .frame(width: 220)
                .padding(.top, 4)
        } description: {
            Text("\(meter.status) · \(meter.scannedApps)/\(max(meter.totalApps, 1)) 个 · 已用 \(String(format: "%.1f", meter.elapsed)) 秒")
        }
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View { ContentView() }
}
