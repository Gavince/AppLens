import SwiftUI
import AppKit

extension ContentView {
    var filteredLaunchItems: [LaunchItem] {
        var list = inv.launchItems
        switch ui.launchFilter {
        case .all:      break
        case .running:  list = list.filter { !$0.disabled && $0.running }
        case .userOnly: list = list.filter { $0.canToggle }
        case .stopped:  list = list.filter { !$0.disabled && !$0.running }
        case .disabled: list = list.filter { $0.disabled }
        case .broken:   list = list.filter { !$0.programExists }
        }
        if !ui.query.isEmpty {
            let q = ui.query.lowercased()
            list = list.filter { item in
                item.label.lowercased().contains(q)
                    || item.program.lowercased().contains(q)
                    || item.plist.lastPathComponent.lowercased().contains(q)
                    || (inv.linkedApp(for: item)?.name.lowercased().contains(q) ?? false)
            }
        }
        let asc = ui.launchSortAscending
        switch ui.launchSortKey {
        case .status:
            return list.sorted {
                let a = $0.disabled ? 0 : ($0.running ? 2 : 1)
                let b = $1.disabled ? 0 : ($1.running ? 2 : 1)
                if a != b { return asc ? a < b : a > b }
                return $0.rss > $1.rss
            }
        case .memory:
            return list.sorted {
                if $0.rss != $1.rss { return asc ? $0.rss < $1.rss : $0.rss > $1.rss }
                return $0.label < $1.label
            }
        case .scope:
            return list.sorted {
                if $0.scope.rawValue != $1.scope.rawValue {
                    return asc ? $0.scope.rawValue < $1.scope.rawValue : $0.scope.rawValue > $1.scope.rawValue
                }
                return $0.rss > $1.rss
            }
        case .name:
            return list.sorted {
                let a = inv.linkedApp(for: $0)?.name ?? $0.label
                let b = inv.linkedApp(for: $1)?.name ?? $1.label
                let cmp = a.localizedStandardCompare(b)
                return asc ? cmp == .orderedAscending : cmp == .orderedDescending
            }
        }
    }

    var selectedLaunchItem: LaunchItem? {
        guard let id = ui.selectedLaunchID else { return nil }
        return inv.launchItems.first { $0.id == id }
    }

    func toggleLaunchItem(_ item: LaunchItem, enabled: Bool) {
        if let i = inv.launchItems.firstIndex(where: { $0.id == item.id }) {
            inv.launchItems[i].disabled = !enabled
        }
        Inventory.setLaunchItem(item, enabled: enabled)
        showToast(enabled ? "已启用「\(item.label)」" : "已停用并禁用「\(item.label)」")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { inv.scanLaunchItems() }
    }

    func trashUserLaunchItem(_ item: LaunchItem) {
        guard item.canToggle else { return }
        let row = CleanupPreviewItem(url: item.plist, name: item.label, bytes: Inventory.directorySize(item.plist),
                                     reason: "当前用户的启动项配置。",
                                     impact: "将尝试停用启动项并移走配置。还原文件后可在启动项页面重新启用。")
        ui.cleanupPreview = CleanupPreview(title: "确认移除启动项", items: [row]) {
            Inventory.setLaunchItem(item, enabled: false)
            let result = Trash.moveToTrash([(item.plist, row.bytes)])
            showCleanupResult(result, title: "移除启动项「\(item.label)」")
            if ui.selectedLaunchID == item.id { ui.selectedLaunchID = nil }
            inv.scanLaunchItems()
        }
    }

    var launchArea: some View {
        let maxRss = max(filteredLaunchItems.map(\.rss).max() ?? 1, 1)
        return VStack(spacing: 0) {
            launchTopBar
            Divider().overlay(T.border1)
            launchSummaryCards
            Divider().overlay(T.border1)
            launchFilterBar
            Divider().overlay(T.border1)
            launchColumnHeader
            Divider().overlay(T.border1)

            if filteredLaunchItems.isEmpty {
                ContentUnavailableView(
                    inv.launchItems.isEmpty ? "没有发现第三方启动项" : "当前筛选下没有匹配的启动项",
                    systemImage: "bolt.slash",
                    description: Text(inv.launchItems.isEmpty ? "当前目录下无第三方启动配置" : "换个关键词或状态筛选试试"))
            } else {
                List(filteredLaunchItems) { item in
                    launchRow(item, maxRss: maxRss)
                        .listRowInsets(EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10))
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
        }
        .frame(minWidth: 520)
        .background(T.bgBase)
    }

    private var launchTopBar: some View {
        HStack(spacing: 9) {
            Text("后台启动项").font(.system(size: 12, weight: .semibold)).foregroundStyle(T.text1)
            Text("共 \(inv.launchItems.count) 个 · 运行中 \(inv.launchItems.filter { $0.running }.count) 个")
                .font(.system(size: 11)).foregroundStyle(T.text3)
            Spacer(minLength: 6)
            if inv.scanningLaunch {
                ProgressView().controlSize(.mini)
            }
            Button { inv.scanLaunchItems() } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(GhostButtonStyle())
            .disabled(inv.scanningLaunch)
            .help("重新扫描启动项")
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(T.layer1)
    }

    private var launchSummaryCards: some View {
        let running = inv.launchItems.filter { $0.running }
        let totalMem = running.reduce(0) { $0 + $1.rss }
        let autoStart = inv.launchItems.filter { $0.runAtLoad && !$0.disabled }.count
        let keepAlive = inv.launchItems.filter { $0.keepAlive && !$0.disabled }.count
        let userCount = inv.launchItems.filter { $0.canToggle }.count
        let brokenCount = inv.launchItems.filter { !$0.programExists }.count

        return HStack(spacing: 10) {
            launchMetricCard(
                icon: "bolt.fill",
                tint: T.green,
                title: "运行中服务",
                value: "\(running.count) / \(inv.launchItems.count)",
                subtitle: totalMem > 0 ? "共占后台内存 \(humanSize(totalMem))" : "当前无明显内存占用"
            )
            launchMetricCard(
                icon: "power",
                tint: T.blue,
                title: "开机自启与常驻",
                value: "\(autoStart) 个自启",
                subtitle: "其中 \(keepAlive) 个为退出自动拉起的常驻守护"
            )
            launchMetricCard(
                icon: brokenCount > 0 ? "exclamationmark.triangle.fill" : "slider.horizontal.3",
                tint: brokenCount > 0 ? T.red : T.amber,
                title: brokenCount > 0 ? "发现失效启动项" : "可直接开关",
                value: brokenCount > 0 ? "\(brokenCount) 个程序缺失" : "\(userCount) 个用户代理",
                subtitle: brokenCount > 0 ? "对应可执行文件已不存在，建议清理" : "其余为系统级只读服务，需管理员权限"
            )
        }
        .padding(12)
    }

    private func launchMetricCard(icon: String, tint: Color, title: String, value: String, subtitle: String) -> some View {
        SurfaceCard(padding: 12, cornerRadius: 10) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(tint)
                        .frame(width: 20, height: 20)
                        .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    Text(title)
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(T.text2)
                }
                Text(value)
                    .font(.system(size: 16, weight: .bold)).monospacedDigit()
                    .foregroundStyle(T.text1)
                    .contentTransition(.numericText())
                Text(subtitle)
                    .font(.system(size: 10)).foregroundStyle(T.text3)
                    .lineLimit(1)
            }
        }
    }

    private var launchFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(LaunchFilter.allCases) { f in
                    let count = launchFilterCount(f)
                    if f != .broken || count > 0 {
                        let active = ui.launchFilter == f
                        let tint: Color = f == .running ? T.green : (f == .broken ? T.red : (f == .disabled ? T.text3 : T.accent))
                        Button { ui.launchFilter = f } label: {
                            Text(f == .all ? "全部 (\(count))" : "\(f.rawValue) \(count)")
                                .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                                .foregroundStyle(active ? tint : T.text2)
                                .padding(.horizontal, 9).padding(.vertical, 4)
                                .background(active ? tint.opacity(0.14) : T.layer2, in: Capsule())
                                .overlay(Capsule().strokeBorder(active ? tint.opacity(0.35) : T.border1, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 7)
        }
        .background(T.layer1)
    }

    private func launchFilterCount(_ f: LaunchFilter) -> Int {
        switch f {
        case .all:      return inv.launchItems.count
        case .running:  return inv.launchItems.filter { !$0.disabled && $0.running }.count
        case .userOnly: return inv.launchItems.filter { $0.canToggle }.count
        case .stopped:  return inv.launchItems.filter { !$0.disabled && !$0.running }.count
        case .disabled: return inv.launchItems.filter { $0.disabled }.count
        case .broken:   return inv.launchItems.filter { !$0.programExists }.count
        }
    }

    private var launchColumnHeader: some View {
        HStack(spacing: 10) {
            Color.clear.frame(width: 34, height: 1)
            launchSortButton("启动项 / 归属应用", .name, width: 150, alignment: .leading)
            Spacer(minLength: 6)
            launchSortButton("类型", .scope, width: 64)
            launchSortButton("状态", .status, width: 62)
            launchSortButton("内存占用", .memory, width: 118)
        }
        .padding(.horizontal, 16).padding(.vertical, 7)
        .background(T.layer1)
    }

    private func launchSortButton(_ title: String, _ key: LaunchSortKey,
                                  width: CGFloat? = nil,
                                  alignment: Alignment = .trailing) -> some View {
        Button {
            if ui.launchSortKey == key {
                ui.launchSortAscending.toggle()
            } else {
                ui.launchSortKey = key
                ui.launchSortAscending = (key == .name)
            }
        } label: {
            HStack(spacing: 2) {
                Text(title)
                if ui.launchSortKey == key {
                    Image(systemName: ui.launchSortAscending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 7.5, weight: .bold))
                }
            }
            .font(.system(size: 10.5, weight: ui.launchSortKey == key ? .semibold : .regular))
            .foregroundStyle(ui.launchSortKey == key ? T.text1 : T.text3)
            .frame(width: width, alignment: alignment)
        }
        .buttonStyle(.plain)
    }

    private func launchRow(_ item: LaunchItem, maxRss: Int64) -> some View {
        let statusColor = item.disabled ? T.text3 : (item.running ? T.green : T.text3)
        let statusText = item.disabled ? "已禁用" : (item.running ? "运行中" : "已停止")
        let linked = inv.linkedApp(for: item)
        let isInspecting = ui.selectedLaunchID == item.id
        let isHover = ui.hovered == item.id
        let memRatio = CGFloat(item.rss) / CGFloat(max(maxRss, 1))

        return HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { !item.disabled },
                set: { v in toggleLaunchItem(item, enabled: v) }))
            .toggleStyle(.switch)
            .controlSize(.mini)
            .labelsHidden()
            .disabled(!item.canToggle)
            .opacity(item.canToggle ? 1 : 0.35)

            // App icon or semantic scope icon
            if let app = linked {
                Image(nsImage: IconCache.icon(forPath: app.path.path))
                    .resizable().frame(width: 24, height: 24)
            } else {
                let iconName = !item.programExists ? "exclamationmark.triangle.fill"
                    : (item.scope == .userAgent ? "person.crop.circle.fill"
                       : (item.scope == .globalAgent ? "globe" : "gearshape.fill"))
                let iconTint: Color = !item.programExists ? T.red
                    : (item.scope == .userAgent ? T.blue : T.text3)
                Image(systemName: iconName)
                    .font(.system(size: 12))
                    .foregroundStyle(iconTint)
                    .frame(width: 24, height: 24)
                    .background(iconTint.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 6) {
                    Text(linked?.name ?? item.label)
                        .font(.system(size: 12.5, weight: .medium)).foregroundStyle(T.text1)
                        .lineLimit(1).truncationMode(.middle)
                    if linked != nil {
                        Text(item.label)
                            .font(.system(size: 9.5))
                            .foregroundStyle(T.text3)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    if !item.programExists {
                        Text("程序缺失")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(T.red)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(T.red.opacity(0.12), in: Capsule())
                    }
                }
                HStack(spacing: 5) {
                    if item.runAtLoad {
                        Text("开机自启")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(T.blue)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(T.blue.opacity(0.10), in: Capsule())
                    }
                    if item.keepAlive {
                        Text("常驻守护")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(T.amber)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(T.amber.opacity(0.10), in: Capsule())
                    }
                    if let sec = item.startInterval, sec > 0 {
                        Text("每 \(sec >= 3600 ? "\(sec / 3600) 小时" : "\(max(1, sec / 60)) 分钟")")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(T.purple)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(T.purple.opacity(0.10), in: Capsule())
                    }
                    if !item.runAtLoad && !item.keepAlive && item.startInterval == nil {
                        Text("按需触发")
                            .font(.system(size: 9.5)).foregroundStyle(T.text3)
                    }
                }
            }

            Spacer(minLength: 6)

            if isHover {
                HStack(spacing: 4) {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([item.plist])
                    } label: {
                        Image(systemName: "folder")
                            .font(.system(size: 10.5))
                            .foregroundStyle(T.text2)
                            .frame(width: 22, height: 22)
                            .background(T.layer2, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("在访达中显示配置文件")

                    if item.canToggle {
                        Button {
                            trashUserLaunchItem(item)
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 10.5))
                                .foregroundStyle(T.red)
                                .frame(width: 22, height: 22)
                                .background(T.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help("停用并将此启动项移到废纸篓")
                    }
                }
            }

            Text(item.scope.rawValue)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(item.canToggle ? T.blue : T.text3)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background((item.canToggle ? T.blue : T.text3).opacity(0.10), in: Capsule())
                .frame(width: 64, alignment: .trailing)

            HStack(spacing: 5) {
                Circle().fill(statusColor).frame(width: 6, height: 6)
                Text(statusText).font(.system(size: 10.5)).foregroundStyle(statusColor)
            }
            .frame(width: 62, alignment: .trailing)

            HStack(spacing: 6) {
                ZStack(alignment: .leading) {
                    Capsule().fill(T.layer3.opacity(0.55)).frame(width: 46, height: 4.5)
                    if item.rss > 0 {
                        Capsule().fill(T.green.opacity(0.85))
                            .frame(width: max(4, 46 * memRatio), height: 4.5)
                    }
                }
                Text(item.rss > 0 ? humanSize(item.rss) : "—")
                    .font(.system(size: 11, weight: item.rss > 0 ? .semibold : .regular))
                    .monospacedDigit().foregroundStyle(item.rss > 0 ? T.text1 : T.text3)
                    .frame(width: 64, alignment: .trailing)
            }
            .frame(width: 118, alignment: .trailing)
        }
        .padding(.horizontal, 6).padding(.vertical, 5)
        .background(isInspecting ? T.accent.opacity(0.08) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .onHover { h in
            ui.hovered = h ? item.id : (ui.hovered == item.id ? nil : ui.hovered)
        }
        .onTapGesture {
            ui.selectedLaunchID = item.id
        }
        .contextMenu {
            if let app = linked {
                Button("查看关联 App「\(app.name)」") {
                    ui.selection = app.id
                    showInstalledApps()
                }
            }
            Button("在访达中显示配置文件") { NSWorkspace.shared.activateFileViewerSelecting([item.plist]) }
            if item.canToggle {
                Divider()
                Button(item.disabled ? "启用此启动项" : "停用此启动项") {
                    toggleLaunchItem(item, enabled: item.disabled)
                }
                Button("停用并移到废纸篓") {
                    trashUserLaunchItem(item)
                }
            }
        }
        .help(item.plist.path)
    }
}
