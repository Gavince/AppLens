import SwiftUI
import AppKit

extension ContentView {
    var listArea: some View {
        let filter = ui.softwareFilter
        let apps = filter.includesApps ? sortedApps : []
        let downloads = filter.includesDownloads ? matchedSoftwareDownloads : []
        let launchItems = filter.includesLaunch ? matchedSoftwareLaunchItems : []
        let maxAppSize = max(apps.map(\.size).max() ?? 1, 1)
        let copies = Dictionary(grouping: inv.apps.compactMap(\.softwareGroupID), by: { $0 })
        return VStack(spacing: 0) {
            softwareManagementToolbar
            Divider().overlay(T.border1)
            if filter.includesApps {
                listFilterBar
                Divider().overlay(T.border1)
                if !apps.isEmpty {
                    listHeader
                    Divider().overlay(T.border1)
                }
            }
            if apps.isEmpty && downloads.isEmpty && launchItems.isEmpty {
                if inv.scanning {
                    scanningPlaceholder
                } else {
                    ContentUnavailableView(ui.query.isEmpty ? "暂无软件项目" : "没有匹配的项目",
                                           systemImage: "magnifyingglass",
                                           description: Text("可以换个关键词、切换类型或检查扫描范围。"))
                }
            } else {
                List(selection: $ui.selected) {
                    if !apps.isEmpty {
                        Section("应用（\(apps.count)）") {
                            ForEach(apps) { app in
                                let count = app.softwareGroupID.flatMap { copies[$0]?.count } ?? 0
                                listRow(app, maxAppSize: maxAppSize, copyCount: count)
                                    .tag(app.id)
                                    .listRowInsets(EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10))
                            }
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
            if filter.includesApps && !selectedApps.isEmpty { batchBar }
        }
        .frame(minWidth: 560)
        .background(T.bgBase)
        .onChange(of: ui.softwareFilter) {
            ui.selected.removeAll()
            ui.selection = nil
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

            sortButton("应用", .name, width: 110, alignment: .leading)
            Spacer(minLength: 6)
            sortButton("数据/缓存", .leftover, width: 68)
            sortButton("占用体积", .size, width: 120)
            sortButton("最后使用", .lastUsed, width: 80)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(T.layer1)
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

    private func listRow(_ app: AppInfo, maxAppSize: Int64, copyCount: Int) -> some View {
        let isOpen = ui.selection == app.id
        let isHover = ui.hovered == app.id
        let usage = bucket(for: app.lastUsed)
        let ratio = CGFloat(app.size) / CGFloat(max(maxAppSize, 1))

        return HStack(spacing: 11) {
            Image(nsImage: IconCache.icon(forPath: app.path.path))
                .resizable().frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 6) {
                    Text(app.name)
                        .font(.system(size: 12.5, weight: .medium)).foregroundStyle(T.text1)
                        .lineLimit(1).truncationMode(.middle)
                    if app.arch == .intel {
                        Text("Intel")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(T.amber)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(T.amber.opacity(0.14), in: Capsule())
                    }
                    if copyCount > 1 {
                        Text("\(copyCount) 份")
                            .font(.system(size: 9, weight: .semibold)).foregroundStyle(T.amber)
                            .help("发现 \(copyCount) 份具有相同包标识符的应用")
                    }
                    if inv.softwareRunningPaths.contains(app.id) {
                        Text("运行中").font(.system(size: 9, weight: .medium)).foregroundStyle(T.green)
                    }
                }
                Text((app.path.path as NSString).abbreviatingWithTildeInPath)
                    .font(.system(size: 10.5)).foregroundStyle(T.text2)
                    .lineLimit(1).truncationMode(.middle).help(app.path.path)
                Text("v\(app.version) · \(app.softwareSourceTitle)")
                    .font(.system(size: 10)).foregroundStyle(T.text3).lineLimit(1)
            }

            Spacer(minLength: 8)

            if isHover {
                HStack(spacing: 4) {
                    if !app.cacheLeftovers.isEmpty {
                        Button {
                            ui.pendingCacheApp = app
                            ui.confirmCacheCleanup = true
                        } label: {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11))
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
                            .font(.system(size: 11))
                            .foregroundStyle(T.text2)
                            .frame(width: 24, height: 24)
                            .background(T.layer2, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("在访达中显示")
                }
            }

            Text(app.leftoverSize > 0 ? humanSize(app.leftoverSize) : "—")
                .font(.system(size: 11)).monospacedDigit().foregroundStyle(T.text3)
                .frame(width: 68, alignment: .trailing)

            HStack(spacing: 6) {
                ZStack(alignment: .leading) {
                    Capsule().fill(T.layer3.opacity(0.65)).frame(width: 52, height: 5)
                    Capsule().fill(bucketColor(usage).opacity(0.85))
                        .frame(width: max(4, 52 * ratio), height: 5)
                }
                Text(humanSize(app.size))
                    .font(.system(size: 11.5, weight: .semibold)).monospacedDigit().foregroundStyle(T.text1)
                    .frame(width: 62, alignment: .trailing)
            }

            HStack(spacing: 5) {
                Circle().fill(bucketColor(usage)).frame(width: 6, height: 6)
                Text(relativeDate(app.lastUsed))
                    .font(.system(size: 10.5)).foregroundStyle(T.text2)
            }
            .frame(width: 80, alignment: .trailing)
        }
        .padding(.horizontal, 6).padding(.vertical, 5)
        .background(isOpen ? T.accent.opacity(0.08) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .onHover { h in
            ui.hovered = h ? app.id : (ui.hovered == app.id ? nil : ui.hovered)
        }
        .onTapGesture(count: 2) { ui.selection = app.id }
        .contextMenu {
            Button("查看详情") { ui.selection = app.id }
            Button("打开") { NSWorkspace.shared.open(app.path) }
            Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([app.path]) }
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
        .help("\(app.name) · \(humanSize(app.size)) · \(app.arch.rawValue) · \(bucketLabel(usage))")
    }

    private var batchBar: some View {
        HStack(spacing: 10) {
            Text("已选 \(selectedApps.count) 个应用")
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(T.text1)
            Toggle("含残留", isOn: $ui.batchWithLeftovers)
                .toggleStyle(.checkbox).controlSize(.mini)
                .font(.system(size: 11)).foregroundStyle(T.text2)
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
