import SwiftUI
import AppKit

extension ContentView {
    var listArea: some View {
        let filter = ui.softwareFilter
        let apps = filter.includesApps ? sortedApps : []
        let downloads = filter.includesDownloads ? matchedSoftwareDownloads : []
        let launchItems = filter.includesLaunch ? matchedSoftwareLaunchItems : []
        let maxTotalSize = max(apps.map { $0.size + $0.leftoverSize }.max() ?? 1, 1)
        let copies = Dictionary(grouping: inv.apps.compactMap(\.softwareGroupID), by: { $0 })
        let runningByPath = Dictionary(monitor.groups.map { ($0.path, $0) }, uniquingKeysWith: { a, b in a.rss >= b.rss ? a : b })
        var launchCounts: [String: Int] = [:]
        if !inv.launchItems.isEmpty && !apps.isEmpty {
            for item in inv.launchItems {
                for app in apps where Inventory.launchMatches(item, app: app) {
                    launchCounts[app.id, default: 0] += 1
                }
            }
        }
        let issueCounts: [SoftwareIssueFilter: Int] = [
            .updatable: inv.apps.filter { softwareUpdates.update(for: $0) != nil }.count,
            .heavyCache: inv.apps.filter { $0.leftoverSize >= 1_000_000_000 }.count,
            .duplicates: inv.apps.filter { ( $0.softwareGroupID.flatMap { copies[$0]?.count } ?? 0 ) > 1 }.count,
            .intel: inv.apps.filter { $0.arch == .intel }.count,
            .running: inv.apps.filter { inv.softwareRunningPaths.contains($0.id) }.count,
            .neverUsed: inv.apps.filter { $0.lastUsed == nil }.count
        ]
        return VStack(spacing: 0) {
            // Compact unified top filter & actions bar (Issue Quick-Filters + Update & Scope)
            HStack(spacing: 8) {
                if filter.includesApps {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            filterChip("全部 \(inv.apps.count)",
                                       active: ui.softwareIssueFilter == nil && ui.bucketFilter == nil,
                                       tint: T.accent) {
                                ui.softwareIssueFilter = nil
                                ui.bucketFilter = nil
                            }
                            ForEach(SoftwareIssueFilter.allCases) { issue in
                                let count = issueCounts[issue, default: 0]
                                if count > 0 {
                                    let tint: Color = {
                                        switch issue {
                                        case .updatable: return T.green
                                        case .heavyCache, .duplicates, .intel: return T.amber
                                        case .running: return T.blue
                                        case .neverUsed: return T.red
                                        }
                                    }()
                                    filterChip("\(issue.rawValue) \(count)",
                                               active: ui.softwareIssueFilter == issue,
                                               tint: tint) {
                                        ui.bucketFilter = nil
                                        ui.softwareIssueFilter = (ui.softwareIssueFilter == issue) ? nil : issue
                                    }
                                }
                            }
                        }
                    }
                } else {
                    Text(filter == .downloads ? "已扫描下载目录中的安装包（DMG / PKG / ZIP）" : "全部软件、安装文件与启动项")
                        .font(T.Font.caption).foregroundStyle(T.text2).lineLimit(1)
                    Spacer()
                }

                if softwareUpdates.checking {
                    ProgressView().controlSize(.small)
                } else if !softwareUpdates.status.isEmpty {
                    Text(softwareUpdates.status)
                        .font(T.Font.micro)
                        .foregroundStyle(softwareUpdates.updates.isEmpty ? T.text2 : T.green)
                        .lineLimit(1)
                }

                Menu {
                    Button { softwareUpdates.check() } label: {
                        Label("检查 Homebrew 软件更新", systemImage: "arrow.triangle.2.circlepath")
                    }
                    if !softwareUpdates.updates.isEmpty {
                        Button {
                            let cmd = "brew upgrade --cask " + softwareUpdates.updates.map(\.token).joined(separator: " ")
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(cmd, forType: .string)
                            showToast("已复制批量升级命令（\(softwareUpdates.updates.count) 个软件）")
                        } label: {
                            Label("复制全部升级命令（\(softwareUpdates.updates.count) 个）", systemImage: "doc.on.doc")
                        }
                    }
                    Button {
                        if let url = URL(string: "macappstore://showUpdatesPage") {
                            NSWorkspace.shared.open(url)
                        }
                    } label: {
                        Label("打开 App Store 更新页 ↗", systemImage: "bag")
                    }
                    Divider()
                    Button { appUpdater.check(userInitiated: true) } label: {
                        Label("检查 MacLens 自身更新…", systemImage: "sparkles")
                    }
                } label: {
                    Label(softwareUpdates.updates.isEmpty ? "检查更新" : "可更新 \(softwareUpdates.updates.count)",
                          systemImage: softwareUpdates.updates.isEmpty ? "arrow.down.circle" : "arrow.down.circle.fill")
                        .font(T.Font.caption.weight(.medium))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(softwareUpdates.updates.isEmpty ? T.cardFill : T.green.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: T.Radius.control, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: T.Radius.control, style: .continuous)
                    .strokeBorder(softwareUpdates.updates.isEmpty ? Color.primary.opacity(0.10) : T.green.opacity(0.35), lineWidth: 0.5))

                Button("扫描范围", systemImage: "folder") { ui.showSoftwareCoverage = true }
                    .buttonStyle(GhostButtonStyle())
                    .controlSize(.small)
                    .popover(isPresented: $ui.showSoftwareCoverage, arrowEdge: .top) {
                        softwareCoveragePopover
                    }
            }
            .padding(.horizontal, 16).padding(.vertical, 9)
            .background(T.cardFill.opacity(0.75))
            Divider().opacity(0.6)

            // Main elevated list card on T.canvas
            GeometryReader { proxy in
                let compact = proxy.size.width < 800
                VStack(spacing: 0) {
                    if filter.includesApps && !apps.isEmpty {
                        listHeader(compact: compact)
                        Divider().opacity(0.5)
                    }
                    if apps.isEmpty && downloads.isEmpty && launchItems.isEmpty {
                        if inv.scanning {
                            scanningPlaceholder
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            ContentUnavailableView(ui.query.isEmpty ? "暂无软件项目" : "没有匹配的项目",
                                                   systemImage: "magnifyingglass",
                                                   description: Text("可以换个关键词、切换类型或检查扫描范围。"))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    } else {
                        List(selection: $ui.selected) {
                            if !apps.isEmpty {
                                ForEach(apps) { app in
                                    let count = app.softwareGroupID.flatMap { copies[$0]?.count } ?? 0
                                    let runningGroup = runningByPath[app.path.path]
                                        ?? monitor.groups.first { $0.path.hasPrefix(app.path.path + "/") }
                                    listRow(app, maxTotalSize: maxTotalSize, copyCount: count,
                                            runningGroup: runningGroup, launchCount: launchCounts[app.id, default: 0],
                                            compact: compact)
                                        .tag(app.id)
                                        .listRowInsets(EdgeInsets(top: 2, leading: 10, bottom: 2, trailing: 10))
                                }
                            }
                            if !downloads.isEmpty {
                                Section("安装文件（\(downloads.count)）") {
                                    ForEach(downloads) { item in softwareDownloadRow(item) }
                                }
                            }
                            if !launchItems.isEmpty {
                                Section("后台启动项（\(launchItems.count)）") {
                                    ForEach(launchItems) { item in softwareLaunchRow(item) }
                                }
                            }
                        }
                        .listStyle(.inset)
                        .scrollContentBackground(.hidden)
                    }
                }
            }
            .background(T.cardFill, in: RoundedRectangle(cornerRadius: T.Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: T.Radius.card, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5))
            .shadow(color: Color.black.opacity(0.035), radius: 5, x: 0, y: 2)
            .padding(12)

            if filter.includesApps && !selectedApps.isEmpty { batchBar }
        }
        .frame(minWidth: 560)
        .background(T.canvas)
        .onChange(of: ui.softwareFilter) {
            ui.selected.removeAll()
            ui.selection = nil
        }
        .onAppear {
            if monitor.groups.isEmpty { monitor.tick() }
        }
    }

    private var listFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                filterChip("全部 (\(inv.apps.count))", active: ui.bucketFilter == nil, tint: T.accent) {
                    ui.bucketFilter = nil
                }
                ForEach(UsageBucket.allCases) { b in
                    let count = inv.apps.filter { bucket(for: $0.lastUsed) == b }.count
                    if count > 0 {
                        filterChip("\(bucketLabel(b)) \(count)", active: ui.bucketFilter == b, tint: bucketColor(b)) {
                            ui.bucketFilter = (ui.bucketFilter == b) ? nil : b
                        }
                    }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
        }
        .background(T.layer1)
    }

    private func filterChip(_ title: String, active: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? tint : T.text2)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(active ? tint.opacity(0.14) : T.layer2, in: Capsule())
                .overlay(Capsule().strokeBorder(active ? tint.opacity(0.35) : T.border1, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func listHeader(compact: Bool) -> some View {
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
                    .font(T.Font.bodyMedium)
                    .foregroundStyle(allOn ? T.accent : T.text3)
            }
            .buttonStyle(.plain)
            .help("全选 / 取消全选")

            sortButton("应用", .name, width: 120, alignment: .leading)
            Spacer(minLength: 6)
            if !compact {
                Text("来源 / 架构")
                .font(T.Font.caption).foregroundStyle(T.text3)
                .frame(width: 120, alignment: .leading)
            }
            sortButton("数据/缓存", .leftover, width: 78)
            sortButton(compact ? "总占用" : "总占用 / 占比", .total, width: compact ? 70 : 142)
            sortButton("最后使用", .lastUsed, width: 82)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(T.layer1.opacity(0.65))
    }

    private func sortButton(_ title: String, _ key: SortKey,
                            width: CGFloat? = nil,
                            alignment: Alignment = .trailing) -> some View {
        Button {
            if ui.sortKey == key {
                ui.sortAscending.toggle()
            } else {
                ui.sortKey = key
                ui.sortAscending = (key == .name)
            }
        } label: {
            HStack(spacing: 2) {
                Text(title)
                if ui.sortKey == key {
                    Image(systemName: ui.sortAscending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 7.5, weight: .bold))
                }
            }
            .font(.system(size: 10.5, weight: ui.sortKey == key ? .semibold : .regular))
            .foregroundStyle(ui.sortKey == key ? T.text1 : T.text3)
            .frame(width: width, alignment: alignment)
        }
        .buttonStyle(.plain)
    }

    private func listRow(_ app: AppInfo, maxTotalSize: Int64, copyCount: Int,
                         runningGroup: RunningGroup?, launchCount: Int, compact: Bool) -> some View {
        let isOpen = ui.selection == app.id
        let usage = bucket(for: app.lastUsed)
        let appRatio = CGFloat(app.size) / CGFloat(max(maxTotalSize, 1))
        let dataRatio = CGFloat(app.leftoverSize) / CGFloat(max(maxTotalSize, 1))
        let isStandardPath = app.path.deletingLastPathComponent().path == "/Applications"
        let caskUpdate = softwareUpdates.update(for: app)
        let totalFootprint = app.size + app.leftoverSize

        return HoverContainer { isHover in
            HStack(spacing: 11) {
            Image(nsImage: IconCache.icon(forPath: app.path.path))
                .resizable().frame(width: 30, height: 30)

            VStack(alignment: .leading, spacing: 2.5) {
                Text(app.name)
                    .font(T.Font.body.weight(.medium)).foregroundStyle(T.text1)
                    .truncationMode(.middle)
                    .help(app.name + " · " + app.softwareSourceTitle + " · " + app.version)
                HStack(spacing: 5) {
                    Text("v\(app.version)")
                        .font(T.Font.caption).foregroundStyle(T.text2).monospacedDigit()
                        .truncationMode(.middle)
                    if inv.softwareRunningPaths.contains(app.id) || runningGroup != nil {
                        let memLabel = runningGroup.map { "运行中 · \(liveBytes($0.rss))" } ?? "运行中"
                        Text(compact ? "运行中" : memLabel).help(memLabel)
                            .font(T.Font.micro.weight(.semibold)).foregroundStyle(T.green)
                            .monospacedDigit()
                            .padding(.horizontal, 6).padding(.vertical, 1.5)
                            .background(T.green.opacity(0.12), in: Capsule())
                    }
                    if !compact && launchCount > 0 {
                        Text("\(launchCount) 守护")
                            .font(T.Font.micro).foregroundStyle(T.text2)
                            .padding(.horizontal, 5).padding(.vertical, 1.5)
                            .background(T.layer3.opacity(0.55), in: Capsule())
                            .help("关联 \(launchCount) 个开机启动项或后台守护进程")
                    }
                    if let upd = caskUpdate {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(upd.upgradeCommand, forType: .string)
                            showToast("已复制升级命令：\(upd.upgradeCommand)")
                        } label: {
                            Text("↑ v\(upd.latestVersion)")
                                .font(T.Font.micro.weight(.semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 1.5)
                                .background(T.green, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("点击复制升级命令：\(upd.upgradeCommand)")
                    }
                    if copyCount > 1 {
                        Text("\(copyCount) 份")
                            .font(T.Font.micro.weight(.semibold)).foregroundStyle(T.amber)
                            .help("发现 \(copyCount) 份具有相同包标识符的应用")
                    }
                    if !compact && !isStandardPath {
                        Text("· " + (app.path.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                            .font(T.Font.caption).foregroundStyle(T.text3)
                            .lineLimit(1).truncationMode(.middle)
                    }
                }
            }

            .frame(maxWidth: .infinity, alignment: .leading)

            if isHover && !compact {
                HStack(spacing: 4) {
                    if !app.cacheLeftovers.isEmpty {
                        Button {
                            ui.pendingCacheApp = app
                            ui.confirmCacheCleanup = true
                        } label: {
                            Image(systemName: "sparkles")
                                .font(T.Font.caption)
                                .foregroundStyle(T.green)
                                .frame(width: 24, height: 24)
                                .background(T.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help("仅清理缓存 (\(humanSize(app.cacheSize)))")
                    }
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([app.path])
                    } label: {
                        Image(systemName: "folder")
                            .font(T.Font.caption)
                            .foregroundStyle(T.text2)
                            .frame(width: 24, height: 24)
                            .background(T.layer2, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("在访达中显示")
                }
            }

            if !compact {
            HStack(spacing: 5) {
                Text(app.softwareSourceTitle)
                    .font(T.Font.caption).foregroundStyle(T.text2).lineLimit(1)
                if app.arch == .intel {
                    Text("Intel")
                        .font(T.Font.micro.weight(.semibold)).foregroundStyle(T.amber)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(T.amber.opacity(0.14), in: Capsule())
                } else if app.arch == .appleSilicon {
                    Text("M")
                        .font(T.Font.micro.weight(.semibold)).foregroundStyle(T.blue)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(T.blue.opacity(0.10), in: Capsule())
                        .help("Apple Silicon 原生")
                }
            }
            .frame(width: 120, alignment: .leading)

            }

            // Data / Cache column
            Text(app.leftoverSize > 0 ? humanSize(app.leftoverSize) : "—")
                .font(T.Font.bodyMedium.weight(app.leftoverSize >= 1_000_000_000 ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(app.leftoverSize >= 1_000_000_000 ? T.amber : (app.leftoverSize > 0 ? T.text2 : T.text3))
                .frame(width: 78, alignment: .trailing)

            // Dual-segment bar: App bundle (blue) + Data/Cache (amber)
            HStack(spacing: 7) {
                if !compact {
                ZStack(alignment: .leading) {
                    Capsule().fill(T.layer3.opacity(0.55)).frame(width: 64, height: 6.5)
                    HStack(spacing: 1) {
                        Capsule().fill(T.blue.opacity(0.88))
                            .frame(width: max(3, min(64, 64 * appRatio)), height: 6.5)
                        if app.leftoverSize > 0 {
                            Capsule().fill(T.amber.opacity(0.88))
                                .frame(width: max(2, min(64 - max(3, 64 * appRatio), 64 * dataRatio)), height: 6.5)
                        }
                    }
                    .clipShape(Capsule())
                }
                .help("蓝：本体 \(humanSize(app.size)) · 橙：数据/缓存 \(humanSize(app.leftoverSize)) · 合计 \(humanSize(app.size + app.leftoverSize))")
                }
                Text(humanSize(totalFootprint))
                    .font(T.Font.bodyMedium.weight(.semibold)).monospacedDigit().foregroundStyle(T.text1)
                    .frame(width: 70, alignment: .trailing)
            }

            HStack(spacing: 5) {
                Circle().fill(bucketColor(usage)).frame(width: 6.5, height: 6.5)
                Text(relativeDate(app.lastUsed))
                    .font(T.Font.caption).foregroundStyle(T.text2)
            }
            .frame(width: 82, alignment: .trailing)
        }
        .lineLimit(1)
        .padding(.horizontal, 6).padding(.vertical, 5)
        .background(isOpen ? T.accent.opacity(0.08) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .contentShape(Rectangle())
        }
        .onTapGesture(count: 2) { ui.selection = app.id }
        .contextMenu {
            Button("查看详情") { ui.selection = app.id }
            Button("打开") { NSWorkspace.shared.open(app.path) }
            Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([app.path]) }
            if let upd = caskUpdate {
                Button("复制升级命令 (\(upd.upgradeCommand))") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(upd.upgradeCommand, forType: .string)
                    showToast("已复制：\(upd.upgradeCommand)")
                }
            }
            if !app.cacheLeftovers.isEmpty {
                Button("仅清理缓存 (\(humanSize(app.cacheSize)))") {
                    ui.pendingCacheApp = app
                    ui.confirmCacheCleanup = true
                }
            }
            Divider()
            Button("查看卸载方式") { requestAppRemoval([app]) }
                .disabled(ui.checkingSoftwareRemoval)
        }
        .help("\(app.name) · 本体 \(humanSize(app.size)) · 数据 \(humanSize(app.leftoverSize)) · \(app.arch.rawValue) · \(bucketLabel(usage))")
    }

    private var batchBar: some View {
        HStack(spacing: 10) {
            Text("已选 \(selectedApps.count) 个应用")
                .font(T.Font.bodyMedium.weight(.semibold)).foregroundStyle(T.text1)
            Toggle("含残留", isOn: $ui.batchWithLeftovers)
                .toggleStyle(.checkbox).controlSize(.mini)
                .font(T.Font.caption).foregroundStyle(T.text2)
            Spacer()
            Button("取消") { ui.selected.removeAll() }
                .buttonStyle(GhostButtonStyle())
            Button(ui.checkingSoftwareRemoval ? "检查中…" : "查看卸载方式") {
                requestAppRemoval(selectedApps)
            }
            .buttonStyle(GhostButtonStyle())
            .disabled(ui.checkingSoftwareRemoval)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(T.layer1)
        .overlay(alignment: .top) { Divider().overlay(T.border1) }
    }
}
