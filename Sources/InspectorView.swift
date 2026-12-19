import SwiftUI
import AppKit

extension ContentView {
    var supportsRail: Bool {
        if [.folders,.duplicates,.storageDev,.smartClean,.aiTools].contains(ui.viewMode) { return false }
        if ui.viewMode == .overview {
            return selectedApp != nil
        }
        if ui.viewMode == .macInfo || ui.viewMode == .usage {
            return false
        }
        return true
    }

    var shouldShowRail: Bool {
        supportsRail && !ui.inspectorHidden
    }

    var rail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                switch ui.viewMode {
                case .overview:
                    if let app = selectedApp { detail(app) }
                case .map, .list:
                    if ui.viewMode == .list && ui.selected.count >= 2 {
                        batchSummary
                    } else if let app = selectedApp {
                        detail(app)
                    } else {
                        appsOverviewRail
                    }
                case .orphans:
                    if let orphan = selectedOrphan {
                        orphanDetail(orphan)
                    } else {
                        orphansGuideRail
                    }
                case .largeFiles:
                    if let lf = selectedLargeFile {
                        largeFileDetail(lf)
                    } else {
                        largeFilesGuideRail
                    }
                case .workspace:
                    workspaceDetail
                case .development:
                    developmentDetail
                case .projects:
                    if let proj = selectedProjectArtifact {
                        projectDetail(proj)
                    } else {
                        projectsGuideRail
                    }
                case .models:
                    if let m = selectedLocalModel {
                        modelDetail(m)
                    } else {
                        modelsGuideRail
                    }
                case .launch:
                    if let item = selectedLaunchItem {
                        launchDetail(item)
                    } else {
                        launchGuideRail
                    }
                case .ports:
                    if let port = selectedPortItem {
                        portDetail(port)
                    } else {
                        portsGuideRail
                    }
                case .live:
                    if let group = selectedRunningGroup {
                        runningDetail(group)
                    } else {
                        liveHealthRail
                    }
                case .folders, .storageDev, .duplicates, .smartClean, .aiTools, .usage, .macInfo:
                    EmptyView()
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 290, idealWidth: 336, maxWidth: 380)
        .background(T.layer1)
    }

    // MARK: - Apps Overview Rail (for Map / List when nothing selected)

    private var appsOverviewRail: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !inv.fullDiskAccess && !ui.fdaBannerDismissed {
                fdaBanner(dismissable: true)
            }

            sectionTitle("应用概览")

            HStack(spacing: 8) {
                metric("已安装", "\(inv.apps.count) 个")
                metric("应用本体", humanSize(totalSize))
            }
            HStack(spacing: 8) {
                metric("可清缓存", humanSize(inv.totalCacheSize))
                metric("从未打开", "\(inv.apps.filter { $0.lastUsed == nil }.count) 个")
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    sectionTitle("按使用频率筛选")
                    Spacer()
                    if ui.bucketFilter != nil {
                        Button("清除") { ui.bucketFilter = nil }
                            .font(.system(size: 10.5))
                            .buttonStyle(.plain)
                            .foregroundStyle(T.accent)
                    }
                }
                ForEach(UsageBucket.allCases) { b in
                    let active = ui.bucketFilter == b
                    Button {
                        ui.bucketFilter = active ? nil : b
                    } label: {
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(bucketColor(b)).frame(width: 10, height: 10)
                            Text(bucketLabel(b))
                                .font(.system(size: 12, weight: active ? .semibold : .regular))
                                .foregroundStyle(active ? T.text1 : T.text2)
                            Spacer()
                            Text("\(inv.apps.filter { bucket(for: $0.lastUsed) == b }.count)")
                                .font(.system(size: 11, weight: .medium)).foregroundStyle(active ? T.accent : T.text3)
                        }
                        .padding(.horizontal, 7).padding(.vertical, 4)
                        .background(active ? T.accent.opacity(0.10) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            if !suggestions.isEmpty {
                Divider().overlay(T.border1)
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 6) {
                        sectionTitle("建议清理")
                        Text("\(suggestions.count) 个 · \(humanSize(suggestions.reduce(0) { $0 + $1.app.size }))")
                            .font(.system(size: 10.5)).foregroundStyle(T.text3)
                        Spacer(minLength: 4)
                        Button("全选") {
                            ui.selected = Set(suggestions.map { $0.app.id })
                            showInstalledApps()
                        }
                        .buttonStyle(GhostButtonStyle())
                    }
                    ForEach(suggestions.prefix(5)) { s in
                        HStack(alignment: .top, spacing: 6) {
                            Button {
                                ui.selection = s.app.id
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(s.app.name)
                                            .font(.system(size: 12, weight: .medium)).foregroundStyle(T.text1)
                                            .lineLimit(1).truncationMode(.middle)
                                        Spacer(minLength: 4)
                                        Text(humanSize(s.app.size))
                                            .font(.system(size: 11)).foregroundStyle(T.text2)
                                    }
                                    HStack(spacing: 4) {
                                        ForEach(s.reasons, id: \.self) { r in
                                            Text(r)
                                                .font(.system(size: 9.5))
                                                .foregroundStyle(T.text3)
                                                .padding(.horizontal, 5).padding(.vertical, 1.5)
                                                .background(T.layer3.opacity(0.75), in: Capsule())
                                        }
                                        Spacer(minLength: 0)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Button {
                                inv.ignoreSuggestion(s.app)
                                showToast("已忽略「\(s.app.name)」，可在设置中恢复")
                            } label: {
                                Image(systemName: "eye.slash")
                                    .font(.system(size: 10))
                                    .foregroundStyle(T.text3)
                                    .padding(4)
                            }
                            .buttonStyle(.plain)
                            .help("不再推荐清理此 App")
                        }
                    }
                }
            }

            Text("点击左侧任意应用即可查看详情、清理缓存或安全卸载。")
                .font(.system(size: 11)).foregroundStyle(T.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Batch Summary (multi-select in List view)

    private var batchSummary: some View {
        let appTotal = selectedApps.reduce(0) { $0 + $1.size }
        let loTotal = selectedApps.reduce(0) { $0 + $1.leftoverSize }
        let runningPaths = Set(monitor.groups.map { $0.path })
        let runningSelected = selectedApps.filter { runningPaths.contains($0.path.path) }

        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                sectionTitle("批量操作")
                Spacer()
                Button("取消选择") { ui.selected.removeAll() }
                    .buttonStyle(GhostButtonStyle())
            }

            HStack(spacing: 8) {
                metric("已选应用", "\(selectedApps.count) 个")
                metric("预计释放", humanSize(selectedSize))
            }
            HStack(spacing: 8) {
                metric("应用本体", humanSize(appTotal))
                metric("关联数据", humanSize(loTotal))
            }

            Toggle("卸载时一并清理关联残留数据", isOn: $ui.batchWithLeftovers)
                .toggleStyle(.checkbox)
                .font(.system(size: 11.5)).foregroundStyle(T.text2)

            if !runningSelected.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 11)).foregroundStyle(T.amber)
                    Text("其中 \(runningSelected.count) 个应用正在运行")
                        .font(.system(size: 11)).foregroundStyle(T.text2)
                    Spacer()
                    Button("排除运行中") {
                        for a in runningSelected { ui.selected.remove(a.id) }
                    }
                    .buttonStyle(GhostButtonStyle())
                }
                .padding(9)
                .background(T.amber.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 6) {
                sectionTitle("已选列表")
                ForEach(selectedApps.prefix(12)) { app in
                    HStack(spacing: 8) {
                        Image(nsImage: IconCache.icon(forPath: app.path.path))
                            .resizable().frame(width: 16, height: 16)
                        Text(app.name).font(.system(size: 11.5)).foregroundStyle(T.text1).lineLimit(1)
                        Spacer()
                        Text(humanSize(app.size)).font(.system(size: 10.5)).foregroundStyle(T.text3)
                    }
                }
                if selectedApps.count > 12 {
                    Text("以及另外 \(selectedApps.count - 12) 个应用…")
                        .font(.system(size: 10)).foregroundStyle(T.text3)
                }
            }

            Button {
                requestAppRemoval(selectedApps)
            } label: {
                Label("查看卸载方式", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(GhostButtonStyle(destructive: true))
        }
    }

    // MARK: - Single App Detail

    private func detail(_ app: AppInfo) -> some View {
        let linkedAgents = inv.launchItems(for: app)
        let totalWithLeftovers = max(app.size + app.leftoverSize, 1)

        return VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 10) {
                Image(nsImage: IconCache.icon(forPath: app.path.path))
                    .resizable().frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(T.text1)
                        .lineLimit(1)
                    Text("v\(app.version) · 总占用 \(humanSize(app.size + app.leftoverSize))")
                        .font(.system(size: 11.5)).foregroundStyle(T.text2)
                }
                Spacer(minLength: 4)
                Button { ui.selection = nil } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(GhostButtonStyle())
            }

            // Arch & Source badges
            HStack(spacing: 6) {
                badgePill(app.arch.rawValue,
                          tint: app.arch == .intel ? T.amber : (app.arch == .appleSilicon ? T.green : T.blue))
                badgePill(app.softwareSourceTitle, tint: T.text2)
                if inv.softwareRunningPaths.contains(app.id) { badgePill("运行中", tint: T.green) }
            }

            VStack(alignment: .leading, spacing: 7) {
                metaRow("最后使用", relativeDate(app.lastUsed))
                metaRow("标识符", app.bundleID.isEmpty ? "未知" : app.bundleID)
                metaRow("应用位置", app.path.path)
                if let origin = app.downloadOrigin { metaRow("下载线索", origin) }
                if app.possibleBrewInstall == true { metaRow("安装线索", "存在名称相近的 Homebrew 记录") }
            }

            softwareCopyDetails(app)

            // Storage breakdown bar
            if app.leftoverSize > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    GeometryReader { g in
                        let w = g.size.width
                        let appW = max(4, w * CGFloat(app.size) / CGFloat(totalWithLeftovers))
                        let cacheW = app.cacheSize > 0 ? max(3, w * CGFloat(app.cacheSize) / CGFloat(totalWithLeftovers)) : 0
                        let dataW = app.dataLeftoverSize > 0 ? max(3, w * CGFloat(app.dataLeftoverSize) / CGFloat(totalWithLeftovers)) : 0
                        HStack(spacing: 1) {
                            Rectangle().fill(T.blue).frame(width: min(appW, w))
                            if dataW > 0 { Rectangle().fill(T.amber).frame(width: min(dataW, w)) }
                            if cacheW > 0 { Rectangle().fill(T.green).frame(width: min(cacheW, w)) }
                        }
                        .clipShape(Capsule())
                    }
                    .frame(height: 6)

                    HStack(spacing: 10) {
                        legendDot(T.blue, "本体 \(humanSize(app.size))")
                        if app.dataLeftoverSize > 0 { legendDot(T.amber, "数据 \(humanSize(app.dataLeftoverSize))") }
                        if app.cacheSize > 0 { legendDot(T.green, "缓存 \(humanSize(app.cacheSize))") }
                    }
                }
            }

            HStack(spacing: 6) {
                Button("访达") { NSWorkspace.shared.activateFileViewerSelecting([app.path]) }
                    .buttonStyle(GhostButtonStyle())
                Button("打开") { NSWorkspace.shared.open(app.path) }
                    .buttonStyle(GhostButtonStyle())
                if !app.cacheLeftovers.isEmpty {
                    Button("仅清缓存") {
                        ui.pendingCacheApp = app
                        ui.confirmCacheCleanup = true
                    }
                    .buttonStyle(PrimaryButtonStyle(tint: T.green))
                    .help("将 \(humanSize(app.cacheSize)) 缓存移到废纸篓，保留 App 与配置")
                }
                if !app.leftovers.filter({ !$0.restricted && $0.size > 0 }).isEmpty {
                    Button("重置配置") {
                        ui.pendingResetApp = app
                        ui.confirmResetApp = true
                    }
                    .buttonStyle(GhostButtonStyle())
                    .help("保留 App 本体，把所有偏好设置、数据与缓存移到废纸篓（可恢复）")
                }
            }

            if !linkedAgents.isEmpty {
                Divider().overlay(T.border1)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        sectionTitle("关联后台启动项")
                        Spacer()
                        Text("\(linkedAgents.count) 个")
                            .font(.system(size: 10.5)).foregroundStyle(T.text3)
                    }
                    ForEach(linkedAgents) { item in
                        HStack(spacing: 6) {
                            Circle()
                                .fill(item.disabled ? T.text3 : (item.running ? T.green : T.text3))
                                .frame(width: 6, height: 6)
                            Text(item.label)
                                .font(.system(size: 11)).foregroundStyle(T.text2)
                                .lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(item.scope.rawValue)
                                .font(.system(size: 9.5)).foregroundStyle(T.text3)
                        }
                    }
                    if !softwareAgentsToRemove(app).isEmpty {
                        Toggle("卸载时停用并移除用户启动项", isOn: $ui.deleteWithLaunchItems)
                            .toggleStyle(.checkbox).controlSize(.mini)
                            .font(.system(size: 11)).foregroundStyle(T.text2)
                    }
                }
            }

            Divider().overlay(T.border1)

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    sectionTitle("关联数据与缓存")
                    Spacer()
                    Text(humanSize(app.leftoverSize))
                        .font(.system(size: 11)).foregroundStyle(T.text3)
                }
                if app.leftovers.isEmpty {
                    Text("没有发现可清理的关联目录").font(.system(size: 11.5)).foregroundStyle(T.text3)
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
                requestAppRemoval([app])
            } label: {
                Label(ui.checkingSoftwareRemoval ? "检查中…" : "查看卸载方式", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(GhostButtonStyle())
            .disabled(ui.checkingSoftwareRemoval)

            if !inv.fullDiskAccess {
                fdaBanner(dismissable: false)
            }

        }
    }

    // MARK: - Shared Inspector Subviews

    func fdaBanner(dismissable: Bool) -> some View {
        SurfaceCard(padding: 12, cornerRadius: 10, tint: T.amber) {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "lock.shield.fill").font(.system(size: 14)).foregroundStyle(T.amber)
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("开启完全磁盘访问，统计更准确")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(T.text1)
                        Spacer()
                        if dismissable {
                            Button { ui.fdaBannerDismissed = true } label: {
                                Image(systemName: "xmark").font(.system(size: 9.5)).foregroundStyle(T.text3)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Text("macOS 默认保护 ~/Library/Containers 目录，授权后可完整统计沙盒应用体积与缓存。")
                        .font(.system(size: 11)).foregroundStyle(T.text2)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        Button("打开隐私设置") {
                            if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                                NSWorkspace.shared.open(u)
                            }
                        }
                        .buttonStyle(GhostButtonStyle())
                        Button("重新检测") {
                            inv.recheckFullDiskAccess()
                            showToast(inv.fullDiskAccess ? "已获得完全磁盘访问权限，正在重新扫描" : "仍未检测到权限，请授权后重启或再试")
                        }
                        .buttonStyle(GhostButtonStyle())
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func badgePill(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 7).padding(.vertical, 2.5)
            .background(tint.opacity(0.12), in: Capsule())
    }

    private func legendDot(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label).font(.system(size: 10)).foregroundStyle(T.text2)
        }
    }

    private func leftoverRow(_ lo: Leftover) -> some View {
        HStack(spacing: 9) {
            Toggle("", isOn: Binding(
                get: { ui.checked.contains(lo.id) },
                set: { v in if v { ui.checked.insert(lo.id) } else { ui.checked.remove(lo.id) } }))
            .toggleStyle(.checkbox).labelsHidden().controlSize(.mini)
            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 4) {
                    Text(lo.name).font(.system(size: 11.5)).foregroundStyle(T.text1)
                        .lineLimit(1).truncationMode(.middle)
                    if lo.isCache {
                        Text("缓存")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(T.green)
                            .padding(.horizontal, 4.5).padding(.vertical, 1)
                            .background(T.green.opacity(0.12), in: Capsule())
                    }
                }
                Text(lo.parent)
                    .font(.system(size: 9.5)).foregroundStyle(T.text3)
            }
            Spacer(minLength: 4)
            Text(lo.size == 0 ? "需授权" : humanSize(lo.size))
                .font(.system(size: 10.5)).monospacedDigit().foregroundStyle(T.text2)
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .onTapGesture {
            if ui.checked.contains(lo.id) { ui.checked.remove(lo.id) } else { ui.checked.insert(lo.id) }
        }
    }

    func sectionTitle(_ s: String) -> some View {
        Text(s).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(T.text2)
    }

    func metric(_ title: String, _ value: String) -> some View {
        SurfaceCard(padding: 11, cornerRadius: 9) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 10.5)).foregroundStyle(T.text3)
                Text(value).font(.system(size: 16, weight: .bold)).foregroundStyle(T.text1)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
        }
    }

    func metaRow(_ k: String, _ v: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(k).font(.system(size: 11)).foregroundStyle(T.text3)
                .frame(width: 56, alignment: .leading)
            Text(v).font(.system(size: 11.5)).foregroundStyle(T.text2)
                .textSelection(.enabled).lineLimit(3)
            Spacer(minLength: 0)
        }
    }
}
