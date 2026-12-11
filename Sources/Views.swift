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

enum ViewMode: String { case overview, map, list, orphans, largeFiles, launch, ports, live, macInfo }
enum SortKey { case size, leftover, lastUsed, name }
enum LiveSortKey { case memory, cpu, procs, name }
enum LiveFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case heavyMem = "高内存 (>500 MB)"
    case heavyCPU = "高 CPU (>10%)"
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
}

final class UIState: ObservableObject {
    @Published var selection: String?
    @Published var query: String = ""
    @Published var pending: AppInfo?
    @Published var pendingCacheApp: AppInfo?
    @Published var pendingResetApp: AppInfo?
    @Published var pendingDevCache: DevCacheItem?
    @Published var confirmDelete: Bool = false
    @Published var confirmCacheCleanup: Bool = false
    @Published var confirmResetApp: Bool = false
    @Published var confirmAllCacheCleanup: Bool = false
    @Published var confirmDevCache: Bool = false
    @Published var confirmLargeFiles: Bool = false
    @Published var showCleanupHistory: Bool = false
    @Published var deleteWithLaunchItems: Bool = true
    @Published var toast: ToastMessage?
    @Published var checked: Set<String> = []
    @Published var hovered: String?
    // view & filters
    @Published var viewMode: ViewMode = .macInfo
    @Published var bucketFilter: UsageBucket? = nil
    @Published var treemapPage: Int = 0
    @Published var focusedAppID: String? = nil
    @Published var focusedBreakdown: [BreakdownTile] = []
    @Published var orphanKindFilter: LeftoverKind? = nil
    @Published var largeFileKindFilter: LargeFileKind? = nil
    @Published var launchFilter: LaunchFilter = .all
    @Published var portFilter: PortFilter = .all
    @Published var launchSortKey: LaunchSortKey = .status
    @Published var launchSortAscending: Bool = false
    @Published var liveSortKey: LiveSortKey = .memory
    @Published var liveSortAscending: Bool = false
    @Published var liveFilter: LiveFilter = .all
    @Published var trainingMode: Bool = false
    // context inspector selections
    @Published var selectedOrphanID: String? = nil
    @Published var orphanPreview: [DirChildPreview] = []
    @Published var selectedLargeFileID: String? = nil
    @Published var selectedLaunchID: String? = nil
    @Published var selectedPortID: String? = nil
    @Published var selectedRunningID: String? = nil
    // list selection & sorting
    @Published var selected: Set<String> = []
    @Published var sortKey: SortKey = .size
    @Published var sortAscending: Bool = false
    @Published var batchWithLeftovers = true
    @Published var confirmBatch = false
    @Published var confirmOrphans = false
    @Published var fdaBannerDismissed = false
}

struct ContentView: View {
    @StateObject var inv: Inventory
    @StateObject var ui = UIState()
    @StateObject var monitor = SystemMonitor()
    @AppStorage("treemapLimit") var treemapLimit = 14
    @AppStorage("monitorInterval") var monitorInterval = 2.5
    @AppStorage("suggestionStaleDays") var suggestionStaleDays = 90
    @AppStorage("suggestionMinMB") var suggestionMinMB = 300
    @SceneStorage("viewMode") var storedMode = "macInfo"

    init(inventory: Inventory = Inventory()) {
        _inv = StateObject(wrappedValue: inventory)
    }

    var filteredApps: [AppInfo] {
        var list = inv.apps
        if let bf = ui.bucketFilter {
            list = list.filter { bucket(for: $0.lastUsed) == bf }
        }
        guard !ui.query.isEmpty else { return list }
        let q = ui.query.lowercased()
        return list.filter {
            $0.name.lowercased().contains(q)
                || $0.bundleID.lowercased().contains(q)
                || $0.arch.rawValue.lowercased().contains(q)
                || $0.source.rawValue.lowercased().contains(q)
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
        case .overview, .map, .list: return "搜索 App、标识符、架构或来源"
        case .orphans:               return "搜索残留目录名或路径"
        case .largeFiles:            return "搜索大文件名或目录"
        case .launch:                return "搜索启动项标签、程序路径或归属 App"
        case .ports:                 return "搜索端口号、进程名或服务（如 3000 / Ollama）"
        case .live:                  return "搜索运行中的 App"
        case .macInfo:               return "搜索 App（自动跳转列表）"
        }
    }

    private var deleteShortcut: some View {
        Button("移到废纸篓") {
            if !ui.selected.isEmpty {
                ui.confirmBatch = true
            } else if let app = selectedApp {
                ui.pending = app
                ui.confirmDelete = true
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
            case .overview:   dashboardArea
            case .map:        treemapArea
            case .list:       listArea
            case .orphans:    orphansArea
            case .largeFiles: largeFilesArea
            case .launch:     launchArea
            case .ports:      portsArea
            case .live:       liveArea
            case .macInfo:    macProfileArea
            }
        }
    }

    var body: some View {
        splitShell
            .modifier(LifecycleAndDialogs(content: self))
    }

    private var splitShell: some View {
        NavigationSplitView {
            sidebarContent
                .navigationSplitViewColumnWidth(min: 176, ideal: 204, max: 280)
        } detail: {
            HSplitView {
                contentArea
                    .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
                if shouldShowRail {
                    rail
                        .frame(minWidth: 290, idealWidth: 336, maxWidth: 380)
                        .layoutPriority(1)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(.snappy(duration: 0.22), value: shouldShowRail)
            .toolbar { toolbar }
            .searchable(text: $ui.query, placement: .toolbar, prompt: searchPrompt)
            .navigationTitle("应用透视")
        }
        .frame(minWidth: 1000, minHeight: 680)
        .onKeyPress(.escape) { handleEscape() }
        .sheet(isPresented: $ui.showCleanupHistory) { cleanupHistorySheet }
        .background(deleteShortcut)
        .overlay(alignment: .bottom) { toastOverlay }
        .animation(.snappy(duration: 0.22), value: ui.toast?.id)
    }

    private func handleEscape() -> KeyPress.Result {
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
            || ui.selectedLaunchID != nil || ui.selectedPortID != nil || ui.selectedRunningID != nil {
            ui.selection = nil
            ui.selectedOrphanID = nil
            ui.selectedLargeFileID = nil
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
                Text(t.text)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(T.text1)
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
                    if let mode = ViewMode(rawValue: content.storedMode) { content.ui.viewMode = mode }
                    content.inv.scan()
                    content.inv.scanLaunchItems()
                    content.inv.loadMacProfile()
                    content.monitor.tick()
                }
                .onReceive(NotificationCenter.default.publisher(for: .ignoreListsDidChange)) { _ in
                    content.inv.reloadIgnoreLists()
                    if content.ui.viewMode == .orphans { content.inv.scanOrphans() }
                }
                .onChange(of: content.ui.viewMode) { _, mode in
                    if mode == .orphans && content.inv.orphans.isEmpty { content.inv.scanOrphans() }
                    if mode == .largeFiles && content.inv.largeFiles.isEmpty { content.inv.scanLargeFiles() }
                    if mode == .launch { content.inv.scanLaunchItems() }
                    if mode == .ports { content.inv.scanPorts() }
                    if mode == .macInfo && content.inv.macProfile.devTools.isEmpty { content.inv.loadMacProfile() }
                    if mode == .live { content.monitor.start() } else { content.monitor.stop() }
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
                .onChange(of: content.monitorInterval) { _, interval in
                    content.monitor.updateInterval(interval)
                }
                .onChange(of: content.ui.query) { _, q in
                    content.ui.treemapPage = 0
                    if !q.isEmpty && (content.ui.viewMode == .overview || content.ui.viewMode == .macInfo) {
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
                    Text("将把 \(content.inv.allCacheURLs.count) 项缓存与日志目录（共 \(humanSize(content.inv.totalCacheSize))）移到废纸篓，保留所有应用本体、聊天记录与个人配置。")
                }
                .confirmationDialog("清理「\(content.ui.pendingDevCache?.name ?? "")」？",
                                    isPresented: content.$ui.confirmDevCache,
                                    titleVisibility: .visible, presenting: content.ui.pendingDevCache) { item in
                    Button("移到废纸篓 (\(humanSize(item.size)))", role: .destructive) {
                        content.performDevCacheCleanup(item)
                    }
                    Button("取消", role: .cancel) {}
                } message: { item in
                    Text("\(item.note) 文件会移到废纸篓，随时可恢复。")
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
                    let checkedCount = app.leftovers.filter { content.ui.checked.contains($0.id) }.count
                    let userAgents = content.inv.launchItems(for: app).filter { $0.canToggle }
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
                    Text("将把 \(app.cacheLeftovers.count) 项缓存/日志目录（\(humanSize(app.cacheSize))）移到废纸篓，保留 App 本体与用户配置。")
                }
                .confirmationDialog("重置「\(content.ui.pendingResetApp?.name ?? "")」的所有配置与数据？",
                                    isPresented: content.$ui.confirmResetApp,
                                    titleVisibility: .visible, presenting: content.ui.pendingResetApp) { app in
                    Button("重置配置（移到废纸篓）", role: .destructive) { content.performResetApp(app) }
                    Button("取消", role: .cancel) {}
                } message: { app in
                    let items = app.leftovers.filter { !$0.restricted && $0.size > 0 }
                    let bytes = items.reduce(0) { $0 + $1.size }
                    Text("将保留「\(app.name)」本体，把 \(items.count) 项配置、数据与缓存（共 \(humanSize(bytes))）移到废纸篓，下次打开将恢复初始状态。")
                }
                .confirmationDialog("清理选中的大文件？", isPresented: content.$ui.confirmLargeFiles,
                                    titleVisibility: .visible) {
                    Button("移到废纸篓", role: .destructive) { content.performLargeFilesCleanup() }
                    Button("取消", role: .cancel) {}
                } message: {
                    Text("将把选中的 \(content.largeFileSelectionCount) 个大文件（共 \(humanSize(content.largeFileSelectionSize))）移到废纸篓，随时可恢复。")
                }
                .confirmationDialog("清理选中的残留目录？", isPresented: content.$ui.confirmOrphans,
                                    titleVisibility: .visible) {
                    Button("移到废纸篓", role: .destructive) { content.performOrphanCleanup() }
                    Button("取消", role: .cancel) {}
                } message: {
                    Text("将把选中的 \(content.orphanSelectionCount) 项残留目录（\(humanSize(content.orphanSelectionSize))）移到废纸篓。若某个 App 仍在使用这些数据，请先确认。")
                }
                .confirmationDialog("卸载 \(content.ui.selected.count) 个 App？", isPresented: content.$ui.confirmBatch,
                                    titleVisibility: .visible) {
                    Button("移到废纸篓", role: .destructive) { content.performBatchDelete() }
                    Button("取消", role: .cancel) {}
                } message: {
                    Text("共 \(humanSize(content.selectedSize))\(content.ui.batchWithLeftovers ? "，含残留数据" : "，仅 App 本体")。运行中的应用将自动退出，文件会移到废纸篓。")
                }
        }
    }

    // MARK: - Sidebar & Toolbar

    private struct NavSection: Identifiable {
        let id: String
        let title: String
        let entries: [NavEntry]
    }

    private var navSections: [NavSection] {
        [
            NavSection(id: "home", title: "概览", entries: [
                NavEntry(id: "macInfo", mode: .macInfo, icon: "laptopcomputer", title: "本机透视", shortcut: "1"),
                NavEntry(id: "overview", mode: .overview, icon: "gauge.with.dots.needle.33percent", title: "空间总览", shortcut: "2")
            ]),
            NavSection(id: "apps", title: "应用与空间", entries: [
                NavEntry(id: "map", mode: .map, icon: "square.grid.2x2", title: "体积图", shortcut: "3"),
                NavEntry(id: "list", mode: .list, icon: "list.bullet", title: "应用列表", shortcut: "4"),
                NavEntry(id: "orphans", mode: .orphans, icon: "trash.slash", title: "残留清理",
                         badge: inv.orphans.count, tint: T.amber, shortcut: "5"),
                NavEntry(id: "largeFiles", mode: .largeFiles, icon: "externaldrive.badge.timemachine", title: "大文件雷达",
                         badge: inv.largeFiles.count, tint: T.purple, shortcut: "6")
            ]),
            NavSection(id: "system", title: "后台与性能", entries: [
                NavEntry(id: "launch", mode: .launch, icon: "bolt", title: "启动项",
                         badge: inv.launchItems.filter { $0.running }.count, tint: T.green, shortcut: "7"),
                NavEntry(id: "ports", mode: .ports, icon: "network", title: "端口占用",
                         badge: inv.ports.count, tint: T.blue, shortcut: "8"),
                NavEntry(id: "live", mode: .live, icon: "waveform.path.ecg", title: "运行状态", shortcut: "9")
            ])
        ]
    }

    private struct NavEntry: Identifiable {
        let id: String
        let mode: ViewMode
        let icon: String
        let title: String
        var badge: Int = 0
        var tint: Color = T.text3
        var shortcut: Character
    }

    private var sidebarContent: some View {
        List {
            ForEach(navSections) { section in
                Section {
                    ForEach(section.entries) { entry in
                        let isActive = ui.viewMode == entry.mode
                        HStack(spacing: 8) {
                            Image(systemName: entry.icon)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(isActive ? T.accent : .secondary)
                                .frame(width: 18)
                            Text(entry.title)
                                .font(.system(size: 12))
                                .fontWeight(isActive ? .semibold : .regular)
                                .foregroundStyle(isActive ? T.text1 : T.text2)
                            Spacer(minLength: 4)
                            if entry.badge > 0 {
                                Text("\(entry.badge)")
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundStyle(entry.tint)
                                    .padding(.horizontal, 5).padding(.vertical, 1)
                                    .background(entry.tint.opacity(0.14), in: Capsule())
                            }
                        }
                        .padding(.horizontal, 6).padding(.vertical, 4)
                        .background(isActive ? T.accent.opacity(0.11) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .contentShape(Rectangle())
                        .onTapGesture { ui.viewMode = entry.mode }
                        .keyboardShortcut(KeyEquivalent(entry.shortcut), modifiers: .command)
                    }
                } header: {
                    Text(section.title)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(T.text3)
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            let disk = inv.disk
            let barColor: Color = disk.usedRatio > 0.88 ? T.red : (disk.usedRatio > 0.75 ? T.amber : T.blue)
            VStack(alignment: .leading, spacing: 6) {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("可用 \(humanSize(disk.available))")
                            .font(.system(size: 10.5, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(T.text1)
                            .contentTransition(.numericText())
                        Spacer()
                        Text("\(Int(disk.usedRatio * 100))%")
                            .font(.system(size: 9.5)).monospacedDigit()
                            .foregroundStyle(T.text3)
                    }
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(T.layer3.opacity(0.75)).frame(height: 5)
                            Capsule().fill(barColor)
                                .frame(width: max(6, g.size.width * CGFloat(min(disk.usedRatio, 1))), height: 5)
                        }
                    }
                    .frame(height: 5)
                    Text(inv.scanning
                         ? "扫描中 \(Int(inv.progress * 100))%"
                         : "\(inv.apps.count) 个应用 · 共 \(humanSize(totalSize))")
                        .font(.system(size: 9.5)).foregroundStyle(T.text3)
                }
                .padding(.horizontal, 12).padding(.bottom, 8)
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            if inv.scanning {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("\(inv.scannedApps)/\(max(inv.totalApps, 1))")
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                inv.scan()
                inv.scanDevCaches()
                inv.scanLaunchItems()
            } label: {
                Label("刷新", systemImage: "arrow.clockwise")
            }
            .help("重新扫描 (⌘R)")
            .keyboardShortcut("r", modifiers: .command)
            .disabled(inv.scanning)
        }
    }

    var scanningPlaceholder: some View {
        ContentUnavailableView {
            Label("正在读取 App", systemImage: "hourglass")
            ProgressView(value: inv.progress)
                .progressViewStyle(.linear)
                .frame(width: 220)
                .padding(.top, 4)
        } description: {
            Text("\(inv.status) · \(inv.scannedApps)/\(max(inv.totalApps, 1)) 个 · 已用 \(String(format: "%.1f", inv.elapsed)) 秒")
        }
    }

    func showToast(_ message: String, showTrashButton: Bool = false, isWarning: Bool = false) {
        let toast = ToastMessage(text: message, showTrashButton: showTrashButton, isWarning: isWarning)
        ui.toast = toast
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.2) {
            if ui.toast?.id == toast.id { ui.toast = nil }
        }
    }

    // MARK: - Cleanup History Sheet

    private var cleanupHistorySheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("最近清理记录")
                        .font(.system(size: 16, weight: .bold))
                    Text("累计已为这台 Mac 释放 \(humanSize(inv.totalReclaimedBytes)) · 文件均在废纸篓中可恢复")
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
                                       description: Text("你通过应用透视移入废纸篓的记录会保存在这里"))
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
                        }
                        Spacer()
                        Text(humanSize(rec.bytes))
                            .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(T.green)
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

    func performOrphanCleanup() {
        let picked = inv.orphans.filter { $0.checked }
        let urls = picked.map { $0.url }
        let bytes = picked.reduce(0) { $0 + $1.size }
        let res = Trash.moveToTrash(urls)
        if res.ok > 0 {
            inv.recordCleanup(title: "清理残留目录", itemCount: res.ok, bytes: bytes)
        }
        showToast(res.failed == 0
                  ? "已清理 \(res.ok) 项残留（\(humanSize(bytes))）"
                  : "成功 \(res.ok) 项，失败 \(res.failed) 项",
                  showTrashButton: res.ok > 0,
                  isWarning: res.failed > 0)
        inv.scanOrphans()
    }

    func performDevCacheCleanup(_ item: DevCacheItem) {
        let res = Trash.moveToTrash([item.url])
        if res.ok > 0 {
            inv.recordCleanup(title: "清理 \(item.name)", itemCount: 1, bytes: item.size)
        }
        showToast(res.failed == 0
                  ? "已清理 \(item.name)（\(humanSize(item.size))）"
                  : "清理 \(item.name) 失败，可能正被进程占用",
                  showTrashButton: res.ok > 0,
                  isWarning: res.failed > 0)
        ui.pendingDevCache = nil
        inv.scanDevCaches()
    }

    func performCacheCleanup(_ app: AppInfo) {
        let urls = app.cacheLeftovers.map { $0.url }
        let bytes = app.cacheSize
        let res = Trash.moveToTrash(urls)
        if res.ok > 0 {
            inv.recordCleanup(title: "清理「\(app.name)」缓存", itemCount: res.ok, bytes: bytes)
        }
        showToast(res.failed == 0
                  ? "已清理「\(app.name)」缓存：\(humanSize(bytes))"
                  : "成功 \(res.ok) 项，失败 \(res.failed) 项",
                  showTrashButton: res.ok > 0,
                  isWarning: res.failed > 0)
        ui.pendingCacheApp = nil
        inv.scan()
    }

    func performResetApp(_ app: AppInfo) {
        let targets = app.leftovers.filter { !$0.restricted && $0.size > 0 }
        let urls = targets.map { $0.url }
        let bytes = targets.reduce(0) { $0 + $1.size }
        SystemMonitor.terminateAndWait(bundlePaths: [app.path.path]) {
            let res = Trash.moveToTrash(urls)
            if res.ok > 0 {
                self.inv.recordCleanup(title: "重置「\(app.name)」配置", itemCount: res.ok, bytes: bytes)
            }
            self.showToast(res.failed == 0
                           ? "已重置「\(app.name)」配置与数据（\(humanSize(bytes))）"
                           : "成功 \(res.ok) 项，失败 \(res.failed) 项",
                           showTrashButton: res.ok > 0,
                           isWarning: res.failed > 0)
            self.ui.pendingResetApp = nil
            self.inv.scan()
        }
    }

    func performLargeFilesCleanup() {
        let picked = inv.largeFiles.filter { $0.checked }
        let urls = picked.map { $0.url }
        let bytes = picked.reduce(0) { $0 + $1.size }
        let res = Trash.moveToTrash(urls)
        if res.ok > 0 {
            inv.recordCleanup(title: "清理 \(res.ok) 个大文件", itemCount: res.ok, bytes: bytes)
        }
        showToast(res.failed == 0
                  ? "已清理 \(res.ok) 个大文件（\(humanSize(bytes))）"
                  : "成功 \(res.ok) 项，失败 \(res.failed) 项",
                  showTrashButton: res.ok > 0,
                  isWarning: res.failed > 0)
        inv.scanLargeFiles()
    }

    func performAllCacheCleanup() {
        let urls = inv.allCacheURLs
        let size = inv.totalCacheSize
        let res = Trash.moveToTrash(urls)
        if res.ok > 0 {
            inv.recordCleanup(title: "一键清理应用缓存", itemCount: res.ok, bytes: size)
        }
        showToast(res.failed == 0
                  ? "已释放应用缓存：\(humanSize(size))"
                  : "成功 \(res.ok) 项，失败 \(res.failed) 项",
                  showTrashButton: res.ok > 0,
                  isWarning: res.failed > 0)
        inv.scan()
    }

    func performBatchDelete() {
        let targets = selectedApps
        let paths = targets.map { $0.path.path }
        let expectedBytes = selectedSize
        let withLeftovers = ui.batchWithLeftovers
        SystemMonitor.terminateAndWait(bundlePaths: paths) {
            var urls: [URL] = []
            for app in targets {
                urls.append(app.path)
                if withLeftovers { urls += app.leftovers.map { $0.url } }
            }
            let res = Trash.moveToTrash(urls)
            if res.ok > 0 {
                self.inv.recordCleanup(title: "批量卸载 \(targets.count) 个应用", itemCount: res.ok, bytes: expectedBytes)
            }
            self.showToast(res.failed == 0
                           ? "已移到废纸篓：\(res.ok) 项（\(humanSize(expectedBytes))）"
                           : "成功 \(res.ok) 项，失败 \(res.failed) 项",
                           showTrashButton: res.ok > 0,
                           isWarning: res.failed > 0)
            self.ui.selected.removeAll()
            self.ui.checked.removeAll()
            self.inv.scan()
        }
    }

    func performDelete(_ app: AppInfo) {
        let checkedLeftovers = app.leftovers.filter { ui.checked.contains($0.id) }
        let expectedBytes = app.size + checkedLeftovers.reduce(0) { $0 + $1.size }
        let withAgents = ui.deleteWithLaunchItems
        SystemMonitor.terminateAndWait(bundlePaths: [app.path.path]) {
            var urls = [app.path]
            urls += checkedLeftovers.map { $0.url }
            if withAgents {
                let userAgents = self.inv.launchItems(for: app).filter { $0.canToggle }
                for agent in userAgents {
                    Inventory.setLaunchItem(agent, enabled: false)
                    urls.append(agent.plist)
                }
            }
            let res = Trash.moveToTrash(urls)
            if res.ok > 0 {
                self.inv.recordCleanup(title: "卸载「\(app.name)」", itemCount: res.ok, bytes: expectedBytes)
            }
            self.showToast(res.failed == 0
                           ? "已移到废纸篓：\(app.name)（\(humanSize(expectedBytes))）"
                           : "成功 \(res.ok) 项，失败 \(res.failed) 项",
                           showTrashButton: res.ok > 0,
                           isWarning: res.failed > 0)
            self.ui.selection = nil
            self.ui.checked.removeAll()
            self.inv.scan()
            self.inv.scanLaunchItems()
        }
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View { ContentView() }
}
