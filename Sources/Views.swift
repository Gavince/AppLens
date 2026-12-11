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

enum ViewMode: String { case map, list, orphans, launch, live }
enum SortKey { case size, lastUsed, name }

final class UIState: ObservableObject {
    @Published var selection: String?
    @Published var query: String = ""
    @Published var pending: AppInfo?
    @Published var confirmDelete: Bool = false
    @Published var toast: String?
    @Published var checked: Set<String> = []
    @Published var hovered: String?
    // batch selection
    @Published var viewMode: ViewMode = .map
    @Published var selected: Set<String> = []
    @Published var sortKey: SortKey = .size
    @Published var batchWithLeftovers = true
    @Published var confirmBatch = false
    @Published var confirmOrphans = false
    @Published var sidebarCollapsed = false
}

struct ContentView: View {
    @StateObject private var inv: Inventory
    @StateObject private var ui = UIState()
    @StateObject private var monitor = SystemMonitor()
    @AppStorage("treemapLimit") private var treemapLimit = 14
    @SceneStorage("viewMode") private var storedMode = "map"

    init(inventory: Inventory = Inventory()) {
        _inv = StateObject(wrappedValue: inventory)
    }

    private var filtered: [AppInfo] {
        guard !ui.query.isEmpty else { return inv.apps }
        let q = ui.query.lowercased()
        return inv.apps.filter { $0.name.lowercased().contains(q) || $0.bundleID.lowercased().contains(q) }
    }

    private var selectedApp: AppInfo? {
        guard let id = ui.selection else { return nil }
        return inv.apps.first { $0.id == id }
    }

    private var totalSize: Int64 { inv.apps.reduce(0) { $0 + $1.size } }

    private var sortedApps: [AppInfo] {
        let list = filtered
        switch ui.sortKey {
        case .size:     return list.sorted { $0.size > $1.size }
        case .lastUsed: return list.sorted { ($0.lastUsed ?? .distantPast) > ($1.lastUsed ?? .distantPast) }
        case .name:     return list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    private var selectedApps: [AppInfo] { inv.apps.filter { ui.selected.contains($0.id) } }

    private var selectedSize: Int64 {
        selectedApps.reduce(0) { sum, app in
            sum + app.size + (ui.batchWithLeftovers ? app.leftoverSize : 0)
        }
    }

    private struct Suggestion: Identifiable {
        var id: String { app.id }
        let app: AppInfo
        let reasons: [String]
    }

    /// Stale + large + not running + no background item = safe to remove.
    private var suggestions: [Suggestion] {
        guard !inv.launchItems.isEmpty else { return [] }
        let running = monitor.groups.map { $0.path }
        let launchPrograms = inv.launchItems.map { $0.program }
        let now = Date()
        return inv.apps.compactMap { app -> Suggestion? in
            guard !app.isSystem else { return nil }
            let days = app.lastUsed.map {
                Calendar.current.dateComponents([.day], from: $0, to: now).day ?? 0
            }
            let stale = (days == nil) || (days! > 90)
            guard stale, app.size > 300 * 1024 * 1024 else { return nil }
            if running.contains(where: { $0.hasPrefix(app.path.path) }) { return nil }
            if launchPrograms.contains(where: { !$0.isEmpty && $0.contains(app.path.path) }) { return nil }
            var reasons: [String] = [days == nil ? "从未使用" : "(days!) 天未用"]
            reasons.append(humanSize(app.size))
            if app.leftoverSize > 100 * 1024 * 1024 {
                reasons.append("残留 (humanSize(app.leftoverSize))")
            }
            return Suggestion(app: app, reasons: reasons)
        }
        .sorted { $0.app.size > $1.app.size }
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
            case .map:     treemapArea
            case .list:    listArea
            case .orphans: orphansArea
            case .launch:  launchArea
            case .live:    liveArea
            }
        }
    }

    var body: some View {
        NavigationSplitView {
            sidebarContent
                .navigationSplitViewColumnWidth(min: 168, ideal: 198, max: 280)
        } detail: {
            HSplitView {
                contentArea
                    .frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity)
                rail
                    .frame(width: 366)
                    .layoutPriority(1)
            }
            .toolbar { toolbar }
            .searchable(text: $ui.query, placement: .toolbar, prompt: "搜索 App")
            .navigationTitle("应用透视")
        }
        .frame(minWidth: 1000, minHeight: 680)
        .onAppear {
            if let mode = ViewMode(rawValue: storedMode) { ui.viewMode = mode }
            if inv.apps.isEmpty { inv.scan() }
            inv.scanLaunchItems()
            monitor.tick()
        }
        .onChange(of: ui.viewMode) { mode in
            if mode == .orphans && inv.orphans.isEmpty { inv.scanOrphans() }
            if mode == .launch { inv.scanLaunchItems() }
            if mode == .live { monitor.start() } else { monitor.stop() }
            storedMode = mode.rawValue
        }
        .confirmationDialog("卸载「\(ui.pending?.name ?? "")」？", isPresented: $ui.confirmDelete,
                            titleVisibility: .visible, presenting: ui.pending) { app in
            Button("移到废纸篓", role: .destructive) { performDelete(app) }
            Button("取消", role: .cancel) {}
        } message: { app in
            Text("将把「\(app.name)」以及勾选的 \(ui.checked.count) 项残留数据移到废纸篓，可从废纸篓恢复。")
        }
        .confirmationDialog("清理选中的残留目录？", isPresented: $ui.confirmOrphans,
                            titleVisibility: .visible) {
            Button("移到废纸篓", role: .destructive) { performOrphanCleanup() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将把选中的 \(orphanSelectionCount) 项残留目录（\(humanSize(orphanSelectionSize))）移到废纸篓。若某个 App 仍在使用这些数据，请先确认。")
        }
        .confirmationDialog("卸载 \(ui.selected.count) 个 App？", isPresented: $ui.confirmBatch,
                            titleVisibility: .visible) {
            Button("移到废纸篓", role: .destructive) { performBatchDelete() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("共 \(humanSize(selectedSize))\(ui.batchWithLeftovers ? "，含残留数据" : "，仅 App 本体")。文件会移到废纸篓，可恢复。")
        }
        .background(deleteShortcut)
        .overlay(alignment: .bottom) {
            if let t = ui.toast {
                Text(t)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(T.text1)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(T.layer3, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(T.border2, lineWidth: 1))
                    .padding(.bottom, 20)
                    .transition(.opacity)
            }
        }
    }

    // MARK: - sidebar

    private struct NavEntry: Identifiable {
        let id: String
        let mode: ViewMode
        let icon: String
        let title: String
        var badge: Int = 0
        var tint: Color = T.text3
    }

    private var navEntries: [NavEntry] {
        [
            NavEntry(id: "map", mode: .map, icon: "square.grid.2x2", title: "体积图"),
            NavEntry(id: "list", mode: .list, icon: "list.bullet", title: "列表"),
            NavEntry(id: "orphans", mode: .orphans, icon: "trash.slash", title: "残留清理",
                     badge: inv.orphans.count, tint: T.amber),
            NavEntry(id: "launch", mode: .launch, icon: "bolt", title: "启动项",
                     badge: inv.launchItems.filter { $0.running }.count, tint: T.green),
            NavEntry(id: "live", mode: .live, icon: "waveform.path.ecg", title: "运行状态")
        ]
    }

    private var sidebarContent: some View {
        List {
            ForEach(Array(navEntries.enumerated()), id: \.element.id) { idx, entry in
                HStack(spacing: 8) {
                    Image(systemName: entry.icon)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ui.viewMode == entry.mode ? T.accent : .secondary)
                        .frame(width: 18)
                    Text(entry.title)
                        .font(.system(size: 12))
                    Spacer(minLength: 4)
                    if entry.badge > 0 {
                        Text("\(entry.badge)")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(entry.tint)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(entry.tint.opacity(0.14), in: Capsule())
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { ui.viewMode = entry.mode }
                .keyboardShortcut(KeyEquivalent(Character("\(idx + 1)")), modifiers: .command)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 3) {
                Divider()
                Text("\(inv.apps.count) 个 App · \(humanSize(totalSize))")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
                Text(inv.scanning ? "扫描中 \(Int(inv.progress * 100))%" : "⌘B 折叠边栏")
                    .font(.system(size: 9)).foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 6)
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
            } label: {
                Label("刷新", systemImage: "arrow.clockwise")
            }
            .help("重新扫描 (⌘R)")
            .keyboardShortcut("r", modifiers: .command)
            .disabled(inv.scanning)
        }
    }
    // MARK: - treemap

    private struct Tile: Identifiable {
        let id: String
        let name: String
        let size: Int64
        let app: AppInfo?
        let aggregate: Bool
        var usage: UsageBucket { app.map { bucket(for: $0.lastUsed) } ?? .never }
    }

    /// Top tiles stay individually readable; the long tail becomes one muted tile.
    private var tiles: [Tile] {
        let apps = filtered
        let limit = max(6, treemapLimit)
        guard apps.count > limit + 3 else {
            return apps.map { Tile(id: $0.id, name: $0.name, size: $0.size, app: $0, aggregate: false) }
        }
        var out: [Tile] = apps.prefix(limit).map {
            Tile(id: $0.id, name: $0.name, size: $0.size, app: $0, aggregate: false)
        }
        let tail = apps.dropFirst(limit)
        out.append(Tile(id: "__rest",
                        name: "其他 \(tail.count) 个",
                        size: tail.reduce(0) { $0 + $1.size },
                        app: nil,
                        aggregate: true))
        return out
    }

    private var treemapArea: some View {
        GeometryReader { geo in
            let items = tiles
            let bounds = CGRect(origin: .zero, size: geo.size).insetBy(dx: 14, dy: 14)
            let rects = squarify(values: items.map { Double(max($0.size, 1)) }, in: bounds)
            ZStack(alignment: .topLeading) {
                ForEach(Array(items.enumerated()), id: \.element.id) { i, tile in
                    cell(tile, rects[i].insetBy(dx: 2, dy: 2))
                }
                if items.isEmpty {
                    if inv.scanning {
                        scanningPlaceholder
                    } else {
                        ContentUnavailableView(ui.query.isEmpty ? "还没有读到 App" : "没有匹配的 App",
                                               systemImage: ui.query.isEmpty ? "square.grid.2x2" : "magnifyingglass",
                                               description: Text(ui.query.isEmpty
                                                                 ? "点右上角刷新重新扫描"
                                                                 : "换个关键词试试"))
                    }
                }
            }
        }
        .frame(minWidth: 520)
        .background(T.bgBase)
    }

    private func cell(_ tile: Tile, _ r: CGRect) -> some View {
        let isSel = tile.app.map { ui.selection == $0.id } ?? false
        let isHover = ui.hovered == tile.id
        let surface = tile.aggregate ? T.layer3 : (isHover ? T.layer3 : T.layer2)
        let accent = bucketColor(tile.usage)
        return RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(surface)
            .overlay(alignment: .topLeading) {
                if !tile.aggregate && r.width > 64 {
                    Capsule()
                        .fill(accent)
                        .frame(width: 18, height: 3)
                        .padding(12)
                }
            }
            .overlay(alignment: .center) { cellLabel(tile, r) }
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSel ? T.accent : Color.clear, lineWidth: 2)
            )
            .frame(width: max(r.width, 0), height: max(r.height, 0))
            .position(x: r.midX, y: r.midY)
            .onHover { h in
                ui.hovered = h ? tile.id : (ui.hovered == tile.id ? nil : ui.hovered)
            }
            .onTapGesture {
                if let app = tile.app {
                    ui.selection = (ui.selection == app.id) ? nil : app.id
                } else {
                    ui.viewMode = .list
                }
            }
            .help(tile.aggregate
                  ? "\(tile.name) · 点击切换到列表查看"
                  : "\(tile.name)\n\(humanSize(tile.size)) · \(bucketLabel(tile.usage))")
    }

    @ViewBuilder
    private func cellLabel(_ tile: Tile, _ r: CGRect) -> some View {
        if r.width > 76 && r.height > 32 {
            VStack(spacing: 3) {
                Text(tile.name)
                    .font(.system(size: min(13, max(9.5, r.width / 11)), weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(tile.aggregate ? T.text2 : T.text1)
                if r.height > 70 {
                    Text(humanSize(tile.size))
                        .font(.system(size: 10))
                        .foregroundStyle(T.text3)
                }
            }
            .padding(.horizontal, 6)
        }
    }

    private var scanningPlaceholder: some View {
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

    private var loadingPanel: some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.small)
            Text(inv.leftoverDone > 0 ? "正在统计残留数据" : "正在读取 App")
                .font(.system(size: 13, weight: .medium)).foregroundStyle(T.text1)
            Text("\(inv.status) · \(inv.scannedApps)/\(max(inv.totalApps, 1)) 个 App")
                .font(.system(size: 11)).foregroundStyle(T.text3)
                .lineLimit(1).frame(width: 320)
            ProgressView(value: inv.progress)
                .progressViewStyle(.linear)
                .frame(width: 260)
            Text(String(format: "已用 %.1f 秒 · 首次扫描需要遍历每个 App 的内部文件", inv.elapsed))
                .font(.system(size: 10)).foregroundStyle(T.text3)
        }
        .padding(28)
        .background(T.layer2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(T.border1, lineWidth: 1))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }


    // MARK: - list view

    private var listArea: some View {
        VStack(spacing: 0) {
            listHeader
            Divider().overlay(T.border1)
            if sortedApps.isEmpty {
                if inv.scanning {
                    scanningPlaceholder
                } else {
                    ContentUnavailableView(ui.query.isEmpty ? "还没有读到 App" : "没有匹配的 App",
                                           systemImage: ui.query.isEmpty ? "list.bullet" : "magnifyingglass",
                                           description: Text(ui.query.isEmpty
                                                             ? "点右上角刷新重新扫描"
                                                             : "换个关键词试试"))
                }
            } else {
                List(selection: $ui.selected) {
                    ForEach(sortedApps) { app in
                        listRow(app)
                            .tag(app.id)
                            .listRowInsets(EdgeInsets(top: 3, leading: 10, bottom: 3, trailing: 10))
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
            if !ui.selected.isEmpty { batchBar }
        }
        .frame(minWidth: 560)
        .background(T.bgBase)
    }

    private var listHeader: some View {
        let allOn = !sortedApps.isEmpty && sortedApps.allSatisfy { ui.selected.contains($0.id) }
        return HStack(spacing: 8) {
            Button {
                if allOn {
                    ui.selected.subtract(sortedApps.map { $0.id })
                } else {
                    ui.selected.formUnion(sortedApps.map { $0.id })
                }
            } label: {
                Image(systemName: allOn ? "checkmark.square.fill" : "square")
                    .font(.system(size: 12))
                    .foregroundStyle(allOn ? T.accent : T.text3)
            }
            .buttonStyle(.plain)
            .help("全选 / 取消全选")

            sortButton("App", .name, width: 90, alignment: .leading)
            Spacer(minLength: 6)
            Text("残留")
                .font(.system(size: 10)).foregroundStyle(T.text3)
                .frame(width: 56, alignment: .trailing)
            sortButton("体积", .size, width: 64)
            sortButton("最后使用", .lastUsed, width: 88)
            Color.clear.frame(width: 14)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(T.layer1)
    }

    private func sortButton(_ title: String, _ key: SortKey,
                            width: CGFloat? = nil,
                            alignment: Alignment = .trailing) -> some View {
        Button { ui.sortKey = key } label: {
            HStack(spacing: 2) {
                Text(title)
                if ui.sortKey == key {
                    Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold))
                }
            }
            .font(.system(size: 10, weight: ui.sortKey == key ? .medium : .regular))
            .foregroundStyle(ui.sortKey == key ? T.text1 : T.text3)
            .frame(width: width, alignment: alignment)
        }
        .buttonStyle(.plain)
    }

    private func listRow(_ app: AppInfo) -> some View {
        let isOpen = ui.selection == app.id
        return HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path.path))
                .resizable().frame(width: 17, height: 17)
            Circle().fill(bucketColor(bucket(for: app.lastUsed))).frame(width: 6, height: 6)
            Text(app.name)
                .font(.system(size: 12)).foregroundStyle(T.text1)
                .lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            Text(app.leftoverSize > 0 ? humanSize(app.leftoverSize) : "—")
                .font(.system(size: 10.5)).monospacedDigit().foregroundStyle(T.text3)
                .frame(width: 56, alignment: .trailing)
            Text(humanSize(app.size))
                .font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(T.text2)
                .frame(width: 64, alignment: .trailing)
            Text(relativeDate(app.lastUsed))
                .font(.system(size: 10.5)).foregroundStyle(T.text3)
                .frame(width: 88, alignment: .trailing)
            Color.clear.frame(width: 14)
        }
        .padding(.horizontal, 4).padding(.vertical, 3)
        .background(isOpen ? T.layer2 : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { ui.selection = app.id }
        .contextMenu {
            Button("查看详情") { ui.selection = app.id }
            Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([app.path]) }
            Divider()
            Button("移到废纸篓") {
                ui.selected = [app.id]
                ui.confirmBatch = true
            }
        }
        .help("\(app.name) · \(humanSize(app.size)) · \(bucketLabel(bucket(for: app.lastUsed)))")
    }

    private func toggle(_ id: String) {
        if ui.selected.contains(id) { ui.selected.remove(id) } else { ui.selected.insert(id) }
    }

    private var batchBar: some View {
        HStack(spacing: 10) {
            Text("已选 \(ui.selected.count) 个 · \(humanSize(selectedSize))")
                .font(.system(size: 11.5, weight: .medium)).foregroundStyle(T.text1)
            Toggle("含残留", isOn: $ui.batchWithLeftovers)
                .toggleStyle(.checkbox).controlSize(.mini)
                .font(.system(size: 10.5)).foregroundStyle(T.text3)
            Spacer()
            Button("取消") { ui.selected.removeAll() }
                .buttonStyle(GhostButtonStyle())
            Button("移到废纸篓") { ui.confirmBatch = true }
                .buttonStyle(GhostButtonStyle(destructive: true))
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(T.layer1)
        .overlay(alignment: .top) { Divider().overlay(T.border1) }
    }

    // MARK: - orphan cleanup

    private var orphanSelectionCount: Int { inv.orphans.filter { $0.checked }.count }
    private var orphanSelectionSize: Int64 { inv.orphans.filter { $0.checked }.reduce(0) { $0 + $1.size } }

    private var orphansArea: some View {
        VStack(spacing: 0) {
            orphanHeader
            Divider().overlay(T.border1)
            if inv.orphans.isEmpty {
                VStack(spacing: 9) {
                    if inv.scanningOrphans { ProgressView().controlSize(.small) }
                    Text(inv.scanningOrphans
                         ? (inv.orphanStatus.isEmpty ? "扫描残留目录…" : inv.orphanStatus)
                         : "没有发现可清理的残留目录")
                        .font(.system(size: 12)).foregroundStyle(T.text3)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(inv.orphans) { item in
                    orphanRow(item)
                        .listRowInsets(EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10))
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
            if orphanSelectionCount > 0 { orphanBar }
        }
        .frame(minWidth: 560)
        .background(T.bgBase)
    }

    private var orphanHeader: some View {
        HStack(spacing: 9) {
            Text("残留目录").font(.system(size: 11, weight: .medium)).foregroundStyle(T.text3)
            Text("\(inv.orphans.count) 项 · \(humanSize(inv.orphans.reduce(0) { $0 + $1.size }))")
                .font(.system(size: 10.5)).foregroundStyle(T.text3)
            Spacer(minLength: 6)
            Button("只选应用残留") {
                for i in inv.orphans.indices where inv.orphans[i].kind == .app {
                    inv.orphans[i].checked = true
                }
            }
            .buttonStyle(GhostButtonStyle())
            Button { inv.scanOrphans() } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(GhostButtonStyle())
            .disabled(inv.scanningOrphans)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(T.layer1)
    }

    private func orphanRow(_ item: OrphanItem) -> some View {
        let tint = Color(nsColor: nsColor(item.kind.tint))
        return HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { item.checked },
                set: { v in
                    if let i = inv.orphans.firstIndex(where: { $0.id == item.id }) {
                        inv.orphans[i].checked = v
                    }
                }))
            .toggleStyle(.checkbox).labelsHidden().controlSize(.mini)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.name).font(.system(size: 12)).foregroundStyle(T.text1)
                    .lineLimit(1).truncationMode(.middle)
                Text(item.parent).font(.system(size: 9.5)).foregroundStyle(T.text3).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(item.kind.rawValue)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(tint)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(tint.opacity(0.12), in: Capsule())
            Text(humanSize(item.size))
                .font(.system(size: 11, weight: .medium)).foregroundStyle(T.text2)
                .frame(width: 64, alignment: .trailing)
        }
        .padding(.horizontal, 4).padding(.vertical, 3)
        .background(item.checked ? T.accent.opacity(0.05) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture {
            if let i = inv.orphans.firstIndex(where: { $0.id == item.id }) {
                inv.orphans[i].checked.toggle()
            }
        }
        .contextMenu {
            Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
        }
        .help(item.url.path)
    }

    private var orphanBar: some View {
        HStack(spacing: 10) {
            Text("已选 \(orphanSelectionCount) 项 · \(humanSize(orphanSelectionSize))")
                .font(.system(size: 11.5, weight: .medium)).foregroundStyle(T.text1)
            Spacer()
            Button("取消") { for i in inv.orphans.indices { inv.orphans[i].checked = false } }
                .buttonStyle(GhostButtonStyle())
            Button("清理") { ui.confirmOrphans = true }
                .buttonStyle(GhostButtonStyle(destructive: true))
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(T.layer1)
        .overlay(alignment: .top) { Divider().overlay(T.border1) }
    }

    // MARK: - live monitor

    private var liveArea: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Text("运行状态").font(.system(size: 11, weight: .medium)).foregroundStyle(T.text3)
                Text("每 2.5 秒刷新 · 按 CPU 排序").font(.system(size: 10)).foregroundStyle(T.text3)
                Spacer(minLength: 6)
                if monitor.active { ProgressView().controlSize(.mini) }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(T.layer1)

            HStack(spacing: 8) {
                liveMetric("负载 (1/5/15 分钟)",
                           String(format: "%.1f · %.1f · %.1f", monitor.load1, monitor.load5, monitor.load15),
                           T.text1)
                liveMetric("内存",
                           "\(humanSize(monitor.memUsed)) / \(humanSize(monitor.memTotal))",
                           ratioColor(monitor.memUsed, monitor.memTotal, 0.85))
                liveMetric("Swap",
                           "\(humanSize(monitor.swapUsed)) / \(humanSize(monitor.swapTotal))",
                           ratioColor(monitor.swapUsed, monitor.swapTotal, 0.6))
            }
            .padding(12)

            Divider().overlay(T.border1)

            if monitor.groups.isEmpty {
                Text("采样中…").font(.system(size: 12)).foregroundStyle(T.text3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(monitor.groups) { g in
                    liveRow(g)
                        .listRowInsets(EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10))
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
        }
        .frame(minWidth: 560)
        .background(T.bgBase)
    }

    private func ratioColor(_ used: Int64, _ total: Int64, _ threshold: Double) -> Color {
        guard total > 0 else { return T.text1 }
        return Double(used) / Double(total) > threshold ? T.red : T.text1
    }

    private func liveMetric(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 10)).foregroundStyle(T.text3)
            Text(value).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 11).padding(.vertical, 8)
        .background(T.layer2, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(T.border1, lineWidth: 1))
    }

    private func liveRow(_ g: RunningGroup) -> some View {
        let cpuColor: Color = g.cpu > 50 ? T.red : (g.cpu > 20 ? T.amber : T.accent)
        return HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: g.path))
                .resizable().frame(width: 17, height: 17)
            Text(g.name).font(.system(size: 12)).foregroundStyle(T.text1)
                .lineLimit(1).truncationMode(.middle)
            Text("\(g.procs) 进程").font(.system(size: 9.5)).foregroundStyle(T.text3)
            Spacer(minLength: 8)
            ZStack(alignment: .leading) {
                Capsule().fill(T.layer3).frame(width: 70, height: 4)
                Capsule().fill(cpuColor)
                    .frame(width: max(2, 70 * min(CGFloat(g.cpu) / 100, 1)), height: 4)
            }
            Text(String(format: "%.1f%%", g.cpu))
                .font(.system(size: 10.5, weight: .medium)).monospacedDigit().foregroundStyle(cpuColor)
                .frame(width: 48, alignment: .trailing)
            Text(humanSize(g.rss))
                .font(.system(size: 10.5)).monospacedDigit().foregroundStyle(T.text2)
                .frame(width: 62, alignment: .trailing)
        }
        .padding(.horizontal, 4).padding(.vertical, 3)
        .contextMenu {
            Button("在访达中显示") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: g.path)])
            }
        }
    }

    // MARK: - launch items

    private var launchArea: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Text("启动项").font(.system(size: 11, weight: .medium)).foregroundStyle(T.text3)
                Text("\(inv.launchItems.count) 个 · 运行中 \(inv.launchItems.filter { $0.running }.count)")
                    .font(.system(size: 10.5)).foregroundStyle(T.text3)
                Spacer(minLength: 6)
                if inv.scanningLaunch {
                    ProgressView().controlSize(.mini)
                }
                Button { inv.scanLaunchItems() } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(GhostButtonStyle())
                .disabled(inv.scanningLaunch)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(T.layer1)

            Divider().overlay(T.border1)

            List(inv.launchItems) { item in
                launchRow(item)
                    .listRowInsets(EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10))
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)

            Text("只读项需要管理员权限；用户代理可直接开关。关闭会把启动项从当前会话卸载并标记为禁用。")
                .font(.system(size: 10)).foregroundStyle(T.text3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(T.layer1)
                .overlay(alignment: .top) { Divider().overlay(T.border1) }
        }
        .frame(minWidth: 560)
        .background(T.bgBase)
    }

    private func launchRow(_ item: LaunchItem) -> some View {
        let statusColor = item.disabled ? T.text3 : (item.running ? T.green : T.text3)
        let statusText = item.disabled ? "已禁用" : (item.running ? "运行中" : "已停止")
        return HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { !item.disabled },
                set: { v in
                    if let i = inv.launchItems.firstIndex(where: { $0.id == item.id }) {
                        inv.launchItems[i].disabled = !v
                    }
                    Inventory.setLaunchItem(item, enabled: v)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { inv.scanLaunchItems() }
                }))
            .toggleStyle(.switch)
            .controlSize(.mini)
            .labelsHidden()
            .disabled(!item.canToggle)
            .opacity(item.canToggle ? 1 : 0.35)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.label)
                    .font(.system(size: 12)).foregroundStyle(T.text1)
                    .lineLimit(1).truncationMode(.middle)
                Text(item.program.isEmpty ? item.plist.lastPathComponent : item.program)
                    .font(.system(size: 9.5)).foregroundStyle(T.text3)
                    .lineLimit(1).truncationMode(.middle)
            }

            Spacer(minLength: 8)

            Text(item.scope.rawValue)
                .font(.system(size: 9.5, weight: .medium)).foregroundStyle(T.text3)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(T.layer2, in: Capsule())

            HStack(spacing: 5) {
                Circle().fill(statusColor).frame(width: 6, height: 6)
                Text(statusText).font(.system(size: 10)).foregroundStyle(statusColor)
                    .frame(width: 42, alignment: .leading)
            }

            Text(item.rss > 0 ? humanSize(item.rss) : "—")
                .font(.system(size: 10.5)).foregroundStyle(T.text2)
                .frame(width: 58, alignment: .trailing)
        }
        .padding(.horizontal, 4).padding(.vertical, 3)
        .contextMenu {
            Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([item.plist]) }
        }
        .help(item.plist.path)
    }

    // MARK: - right rail

    private var rail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let app = selectedApp { detail(app) } else { overview }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 366)
        .background(T.layer1)
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 18) {
            sectionTitle("概览")

            HStack(spacing: 8) {
                metric("App 总数", "\(inv.apps.count)")
                metric("占用空间", humanSize(totalSize))
            }
            HStack(spacing: 8) {
                metric("残留数据", humanSize(inv.apps.reduce(0) { $0 + $1.leftoverSize }))
                metric("从未用过", "\(inv.apps.filter { $0.lastUsed == nil }.count)")
            }

            VStack(alignment: .leading, spacing: 9) {
                sectionTitle("按最后使用时间着色")
                ForEach([UsageBucket.recent, .week, .month, .old, .never], id: \.rawValue) { b in
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(bucketColor(b)).frame(width: 10, height: 10)
                        Text(bucketLabel(b)).font(.system(size: 11.5)).foregroundStyle(T.text2)
                        Spacer()
                        Text("\(inv.apps.filter { bucket(for: $0.lastUsed) == b }.count)")
                            .font(.system(size: 11, weight: .medium)).foregroundStyle(T.text3)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                sectionTitle("占用最多")
                ForEach(Array(inv.apps.prefix(7))) { app in
                    Button { ui.selection = app.id } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 8) {
                                Text(app.name).font(.system(size: 11.5)).foregroundStyle(T.text1).lineLimit(1)
                                Spacer(minLength: 6)
                                Text(humanSize(app.size)).font(.system(size: 10.5)).foregroundStyle(T.text3)
                            }
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(T.layer3).frame(height: 4)
                                    Capsule().fill(T.accent.opacity(0.65))
                                        .frame(width: max(3, g.size.width * CGFloat(app.size) / CGFloat(max(inv.apps.first?.size ?? 1, 1))), height: 4)
                                }
                            }
                            .frame(height: 4)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            if !suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 6) {
                        sectionTitle("建议清理")
                        Text("(suggestions.count) 个 · (humanSize(suggestions.reduce(0) { $0 + $1.app.size }))")
                            .font(.system(size: 10)).foregroundStyle(T.text3)
                        Spacer(minLength: 4)
                        Button("全选并查看") {
                            ui.selected = Set(suggestions.map { $0.app.id })
                            ui.viewMode = .list
                        }
                        .buttonStyle(GhostButtonStyle())
                    }
                    ForEach(suggestions.prefix(5)) { s in
                        Button {
                            ui.selection = s.app.id
                            ui.viewMode = .list
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(s.app.name)
                                        .font(.system(size: 11.5)).foregroundStyle(T.text1)
                                        .lineLimit(1).truncationMode(.middle)
                                    Spacer(minLength: 4)
                                    Text(humanSize(s.app.size))
                                        .font(.system(size: 10.5)).foregroundStyle(T.text3)
                                }
                                HStack(spacing: 4) {
                                    ForEach(s.reasons, id: \.self) { r in
                                        Text(r)
                                            .font(.system(size: 9))
                                            .foregroundStyle(T.text3)
                                            .padding(.horizontal, 5).padding(.vertical, 1)
                                            .background(T.layer3, in: Capsule())
                                    }
                                    Spacer(minLength: 0)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                Divider().overlay(T.border1)
            }

            Text("点击左侧色块查看 App 详情，可卸载并清走残留数据。")
                .font(.system(size: 10.5)).foregroundStyle(T.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func detail(_ app: AppInfo) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.path.path))
                    .resizable().frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(T.text1)
                        .lineLimit(1)
                    Text("v\(app.version) · \(humanSize(app.size))")
                        .font(.system(size: 11)).foregroundStyle(T.text3)
                }
                Spacer(minLength: 4)
                Button { ui.selection = nil } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(GhostButtonStyle())
            }

            VStack(alignment: .leading, spacing: 8) {
                metaRow("最后使用", relativeDate(app.lastUsed))
                metaRow("占用空间", humanSize(app.size))
                metaRow("标识符", app.bundleID.isEmpty ? "未知" : app.bundleID)
            }

            HStack(spacing: 6) {
                Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([app.path]) }
                    .buttonStyle(GhostButtonStyle())
                Button("打开") { NSWorkspace.shared.open(app.path) }
                    .buttonStyle(GhostButtonStyle())
            }

            Divider().overlay(T.border1)

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    sectionTitle("残留数据")
                    Spacer()
                    Text(humanSize(app.leftoverSize))
                        .font(.system(size: 10.5)).foregroundStyle(T.text3)
                }
                if app.leftovers.isEmpty {
                    Text("没有发现可清理的残留目录").font(.system(size: 11)).foregroundStyle(T.text3)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(app.leftovers.enumerated()), id: \.element.id) { idx, lo in
                            leftoverRow(lo)
                            if idx != app.leftovers.count - 1 {
                                Divider().overlay(T.border1).padding(.leading, 22)
                            }
                        }
                    }
                }
            }

            Button {
                ui.pending = app
                ui.confirmDelete = true
            } label: {
                Label("移到废纸篓", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(GhostButtonStyle(destructive: true))
            .disabled(app.isSystem)

            if !inv.fullDiskAccess {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "lock.shield").font(.system(size: 12)).foregroundStyle(T.amber)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("容器体积未统计").font(.system(size: 11, weight: .medium)).foregroundStyle(T.text1)
                        Text("读取 ~/Library/Containers 需要「完全磁盘访问权限」。")
                            .font(.system(size: 10.5)).foregroundStyle(T.text3)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("打开隐私设置") {
                            if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                                NSWorkspace.shared.open(u)
                            }
                        }
                        .buttonStyle(GhostButtonStyle())
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
                .background(T.amber.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(T.amber.opacity(0.20), lineWidth: 1))
            }

            Text("操作会先把文件放进废纸篓，可随时恢复。")
                .font(.system(size: 10)).foregroundStyle(T.text3)
        }
    }

    private func leftoverRow(_ lo: Leftover) -> some View {
        HStack(spacing: 9) {
            Toggle("", isOn: Binding(
                get: { ui.checked.contains(lo.id) },
                set: { v in if v { ui.checked.insert(lo.id) } else { ui.checked.remove(lo.id) } }))
            .toggleStyle(.checkbox).labelsHidden().controlSize(.mini)
            VStack(alignment: .leading, spacing: 1) {
                Text(lo.name).font(.system(size: 11)).foregroundStyle(T.text1)
                    .lineLimit(1).truncationMode(.middle)
                Text(lo.url.deletingLastPathComponent().lastPathComponent)
                    .font(.system(size: 9.5)).foregroundStyle(T.text3)
            }
            Spacer(minLength: 4)
            Text(lo.size == 0 ? "需授权" : humanSize(lo.size))
                .font(.system(size: 10.5)).foregroundStyle(T.text3)
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .onTapGesture {
            if ui.checked.contains(lo.id) { ui.checked.remove(lo.id) } else { ui.checked.insert(lo.id) }
        }
    }

    private func sectionTitle(_ s: String) -> some View {
        Text(s).font(.system(size: 11, weight: .medium)).foregroundStyle(T.text3)
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 10)).foregroundStyle(T.text3)
            Text(value).font(.system(size: 16, weight: .semibold)).foregroundStyle(T.text1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 11).padding(.vertical, 9)
        .background(T.layer2, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(T.border1, lineWidth: 1))
    }

    private func metaRow(_ k: String, _ v: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(k).font(.system(size: 10.5)).foregroundStyle(T.text3)
                .frame(width: 52, alignment: .leading)
            Text(v).font(.system(size: 11.5)).foregroundStyle(T.text2)
                .textSelection(.enabled).lineLimit(2)
            Spacer(minLength: 0)
        }
    }

    // MARK: - actions

    private func performOrphanCleanup() {
        let urls = inv.orphans.filter { $0.checked }.map { $0.url }
        let res = Trash.moveToTrash(urls)
        ui.toast = res.failed == 0
            ? "已清理：\(res.ok) 项"
            : "成功 \(res.ok) 项，失败 \(res.failed) 项"
        inv.scanOrphans()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.6) { ui.toast = nil }
    }

    private func performBatchDelete() {
        var urls: [URL] = []
        for app in selectedApps {
            urls.append(app.path)
            if ui.batchWithLeftovers { urls += app.leftovers.map { $0.url } }
        }
        let res = Trash.moveToTrash(urls)
        ui.toast = res.failed == 0
            ? "已移到废纸篓：\(res.ok) 项"
            : "成功 \(res.ok) 项，失败 \(res.failed) 项（App 可能正在运行）"
        ui.selected.removeAll()
        ui.checked.removeAll()
        inv.scan()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.6) { ui.toast = nil }
    }

    private func performDelete(_ app: AppInfo) {
        var urls = [app.path]
        urls += app.leftovers.filter { ui.checked.contains($0.id) }.map { $0.url }
        let res = Trash.moveToTrash(urls)
        ui.toast = res.failed == 0
            ? "已移到废纸篓：\(res.ok) 项"
            : "成功 \(res.ok) 项，失败 \(res.failed) 项（App 可能正在运行）"
        ui.selection = nil
        ui.checked.removeAll()
        inv.scan()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.6) { ui.toast = nil }
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View { ContentView() }
}
