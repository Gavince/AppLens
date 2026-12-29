import SwiftUI
import AppKit

extension ContentView {
    var dashboardArea: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                dashboardHeader

                if !inv.fullDiskAccess && !ui.fdaBannerDismissed {
                    fdaBanner(dismissable: true)
                }

                diskStorageCard
                storageMetrics(storageRoots)
                storageSourceSummary
                storageDiagnosis
                reclaimableSection
                if !inv.devCaches.isEmpty {
                    DisclosureGroup("开发缓存与数据 · 查看处理建议") { devCachesSection }
                }
                insightsGrid
            }
            .padding(T.Space.page)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(T.canvas)
        .task { await loadStorageOverview() }
    }

    private var dashboardHeader: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("空间概览")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(T.text1)
                HStack(spacing: 6) {
                    DashboardScanSummary(meter: inv.scanMeter, scanning: inv.scanning, appCount: inv.apps.count)
                    if !inv.scanning, let date = inv.appScanDate {
                        Text("· " + date.formatted(date: .omitted, time: .standard)).font(.caption).foregroundStyle(T.text2)
                    }
                }
            }
            Spacer()
            if inv.totalReclaimedBytes > 0 || !inv.cleanupRecords.isEmpty {
                Button {
                    ui.showCleanupHistory = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "clock.badge.checkmark")
                            .font(T.Font.caption.weight(.semibold))
                            .foregroundStyle(T.green)
                        Text(inv.totalReclaimedBytes > 0
                             ? "累计清理 \(humanSize(inv.totalReclaimedBytes))"
                             : "清理记录")
                            .font(T.Font.caption.weight(.medium))
                            .foregroundStyle(T.text1)
                            .contentTransition(.numericText())
                    }
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(T.green.opacity(0.10), in: Capsule())
                    .overlay(Capsule().strokeBorder(T.green.opacity(0.25), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("查看最近清理记录")
            }
            if inv.scanning {
                DashboardScanProgress(meter: inv.scanMeter)
            }
        }
    }

    // MARK: - Real Disk Storage Card

    private var diskStorageCard: some View {
        let disk = inv.disk
        let breakdown = inv.diskBreakdown
        let appsBytes = breakdown.apps
        let appDataBytes = breakdown.appData
        let orphanBytes = breakdown.orphans
        let otherUsed = max(0, disk.used - appsBytes - appDataBytes - orphanBytes)
        let segments: [StorageSegment] = [
            StorageSegment(id: "apps", label: "已安装应用", bytes: appsBytes, color: T.blue),
            StorageSegment(id: "appdata", label: "应用数据与缓存", bytes: appDataBytes, color: T.teal),
            StorageSegment(id: "orphans", label: "疑似残留", bytes: orphanBytes, color: T.amber),
            StorageSegment(id: "other", label: "其他与未分类", bytes: otherUsed, color: Color.gray.opacity(0.55))
        ]
        let availPercent = disk.total > 0 ? Int(round(Double(disk.available) / Double(disk.total) * 100)) : 0
        let healthColor: Color = availPercent < 12 ? T.red : (availPercent < 22 ? T.amber : T.green)

        return SurfaceCard(padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .lastTextBaseline) {
                    HStack(spacing: 8) {
                        Image(systemName: "internaldrive.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(T.blue)
                        Text("启动卷 · 已用 " + String(format: "%.1f%%", disk.usedRatio * 100))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(T.text1)
                    }
                    Spacer()
                    HStack(alignment: .lastTextBaseline, spacing: 6) {
                        Text(disk.total > 0 ? "系统可用 \(humanSize(disk.available))" : "容量暂不可用")
                            .font(.system(size: 20, weight: .bold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(healthColor)
                        Text("/ 共 \(humanSize(disk.total))")
                            .font(T.Font.bodyMedium)
                            .foregroundStyle(T.text2)
                    }
                }

                if let free = disk.free {
                    Text("当前空闲 " + humanSize(free) + " · 系统可用空间可能包含可回收空间")
                        .font(.caption).foregroundStyle(T.text2)
                }
                let issues = Inventory.readIssues(inv.apps)
                if inv.appScanDate != nil && issues.denied + issues.other > 0 {
                    let reasons = [issues.denied > 0 ? "权限受限 \(issues.denied) 项" : nil,
                                   issues.other > 0 ? "其他读取错误 \(issues.other) 项" : nil]
                        .compactMap { $0 }.joined(separator: " · ")
                    Label("应用扫描 · " + reasons + " · 按路径去重，占用可能偏低", systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(T.amber)
                }
                if disk.total > 0 && appsBytes + appDataBytes + orphanBytes <= disk.used {
                    SegmentedStorageBar(total: disk.total, segments: segments) { showSpaceCategory($0.id) }
                } else if disk.total > 0 {
                    Text("分类估算超过已用空间，可能包含共享块或不同时间的扫描结果。").foregroundStyle(T.amber)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 176), alignment: .leading)], alignment: .leading) {
                    ForEach(segments) { seg in
                        if seg.bytes > 0 {
                            HStack(spacing: 5) {
                                Circle().fill(seg.color).frame(width: 8, height: 8)
                                Text(seg.label)
                                    .font(T.Font.caption).foregroundStyle(T.text2)
                                Text(humanSize(seg.bytes))
                                    .font(T.Font.caption.weight(.medium)).monospacedDigit()
                                    .foregroundStyle(T.text1)
                            }.contentShape(Rectangle()).onTapGesture { showSpaceCategory(seg.id) }
                        }
                    }
                }
                Text("其他与未分类包含未单列的系统、个人文件及开发资产，按已用空间扣除上方估算值计算。").font(.caption).foregroundStyle(T.text2)
            }
        }
    }

    private func showSpaceCategory(_ id: String) {
        switch id {
        case "apps": showInstalledApps()
        case "appdata": navigate(.map)
        case "orphans": navigate(.orphans)
        default: navigate(.folders)
        }
    }

    // MARK: - Space Growth Tracking ("Who grew recently?")

    var spaceGrowthSection: some View {
        let items = Array(inv.growingApps.prefix(5))
        let sinceText = inv.sizeBaseline.map { relativeDate($0.date) } ?? "上次基准"
        return Group {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    HStack(spacing: 7) {
                        Image(systemName: "chart.line.uptrend.xyaxis")
                            .font(T.Font.bodyMedium.weight(.semibold))
                            .foregroundStyle(T.amber)
                            .frame(width: 22, height: 22)
                            .background(T.amber.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        Text("应用增长 · 独立基准（对比 \(sinceText)）")
                            .font(T.Font.cardTitle).foregroundStyle(T.text1)
                    }
                    Spacer()
                    Button("重置基准") {
                        inv.resetSizeBaseline()
                        showToast("已将当前体积设为新基准")
                    }
                    .buttonStyle(GhostButtonStyle())
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 156))]) {
                    ForEach(items) { g in
                        Button { showInstalledApps(); ui.selection = g.app.id } label: {
                            HStack(spacing: 8) {
                                Image(nsImage: IconCache.icon(forPath: g.app.path.path))
                                    .resizable().frame(width: 22, height: 22)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(g.app.name)
                                        .font(T.Font.caption.weight(.medium)).foregroundStyle(T.text1)
                                        .lineLimit(1)
                                    Text("+\(humanSize(g.deltaBytes))")
                                        .font(.system(size: 11, weight: .bold)).monospacedDigit()
                                        .foregroundStyle(T.amber)
                                }
                            }
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .background(T.layer1.opacity(0.85), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(T.border1, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    // MARK: - Reclaimable Action Cards

    private var reclaimableSection: some View {
        let cacheBytes = cacheReview.reduce(Int64(0)) { $0 + $1.bytes }
        let staleBytes = suggestions.reduce(0) { $0 + $1.app.size }
        let orphanBytes = inv.orphans.reduce(0) { $0 + $1.size }
        return VStack(alignment: .leading, spacing: 10) {
            Text("清理候选").font(.headline)
            Text("以下为扫描占用。" + ProductLimits.trashNotFreed)
                .font(.callout).foregroundStyle(T.text2)
            Button("打开智能清理") { navigate(.smartClean) }
                .buttonStyle(GhostButtonStyle())
            HStack(spacing: 12) {
                reclaimCard(
                    icon: "sparkles",
                    tint: T.green,
                    title: "应用缓存与日志",
                    value: humanSize(cacheBytes),
                    subtitle: "较低风险 · 可能需要重新下载或重建",
                    actionTitle: cacheBytes > 0 ? "预览缓存" : "很干净",
                    actionEnabled: cacheBytes > 0,
                    primary: cacheBytes > 50 * 1024 * 1024
                ) {
                    reviewCaches()
                }

                reclaimCard(
                    icon: "clock.arrow.circlepath",
                    tint: T.amber,
                    title: "谨慎处理 · 闲置应用",
                    value: suggestions.isEmpty ? "暂无" : "\(suggestions.count) 个 · \(humanSize(staleBytes))",
                    subtitle: "超过 \(suggestionStaleDays) 天未打开，且未在后台运行",
                    actionTitle: suggestions.isEmpty ? "去列表查看" : "全选并查看",
                    actionEnabled: true,
                    primary: false
                ) {
                    if !suggestions.isEmpty {
                        ui.selected = Set(suggestions.map { $0.app.id })
                    }
                    showInstalledApps()
                }

                reclaimCard(
                    icon: "trash.slash",
                    tint: T.purple,
                    title: "疑似卸载残留",
                    value: inv.orphans.isEmpty ? (inv.scanningOrphans ? "扫描中…" : "点击扫描") : "\(inv.orphans.count) 项 · \(humanSize(orphanBytes))",
                    subtitle: "需要确认 · 可能仍包含配置和个人数据",
                    actionTitle: inv.orphans.isEmpty ? "扫描残留" : "送到智能清理",
                    actionEnabled: !inv.scanningOrphans,
                    primary: false
                ) {
                    if inv.orphans.isEmpty { inv.scanOrphans(); navigate(.orphans) }
                    else { sendToSmartClean(inv.orphans.map(\.url.path)) }
                }
            }
        }
    }

    private func reclaimCard(icon: String, tint: Color, title: String, value: String,
                             subtitle: String, actionTitle: String,
                             actionEnabled: Bool, primary: Bool,
                             action: @escaping () -> Void) -> some View {
        SurfaceCard(padding: 15, tint: tint) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 7) {
                    Image(systemName: icon)
                        .font(T.Font.cardTitle)
                        .foregroundStyle(tint)
                        .frame(width: 24, height: 24)
                        .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    Text(title)
                        .font(T.Font.cardTitle)
                        .foregroundStyle(T.text1)
                }

                Text(value)
                    .font(.system(size: 19, weight: .bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(T.text1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Text(subtitle)
                    .font(T.Font.caption)
                    .foregroundStyle(T.text2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 30, alignment: .topLeading)

                if primary {
                    Button(actionTitle, action: action)
                        .buttonStyle(PrimaryButtonStyle(tint: tint))
                        .disabled(!actionEnabled)
                } else {
                    Button(actionTitle, action: action)
                        .buttonStyle(GhostButtonStyle())
                        .disabled(!actionEnabled)
                }
            }
        }
    }

    // MARK: - Dev & Large Cache Special Section

    private var devCachesSection: some View {
        SurfaceCard(padding: 16) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .firstTextBaseline) {
                    HStack(spacing: 7) {
                        Image(systemName: "hammer.fill")
                            .font(T.Font.cardTitle)
                            .foregroundStyle(T.teal)
                            .frame(width: 24, height: 24)
                            .background(T.teal.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        Text("大缓存与开发空间专项")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(T.text1)
                    }
                    Text("共 \(humanSize(inv.devCaches.reduce(0) { $0 + $1.size }))")
                        .font(T.Font.caption.weight(.medium))
                        .foregroundStyle(T.text2)
                    Spacer()
                    Button("送到智能清理") { sendToSmartClean(inv.devCaches.filter(\.safeToTrash).map(\.url.path)) }
                        .buttonStyle(GhostButtonStyle())
                    Button { inv.scanDevCaches() } label: {
                        Image(systemName: "arrow.clockwise").font(T.Font.caption)
                    }
                    .buttonStyle(GhostButtonStyle())
                    .disabled(inv.scanningDevCaches)
                    .help("重新扫描开发缓存")
                }

                VStack(spacing: 8) {
                    ForEach(inv.devCaches) { item in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(item.name)
                                        .font(T.Font.bodyMedium)
                                        .foregroundStyle(T.text1)
                                    if !item.safeToTrash {
                                        Text("建议在软件内清理")
                                            .font(.system(size: 9, weight: .medium))
                                            .foregroundStyle(T.amber)
                                            .padding(.horizontal, 5).padding(.vertical, 1)
                                            .background(T.amber.opacity(0.12), in: Capsule())
                                    }
                                }
                                Text(item.note)
                                    .font(T.Font.micro)
                                    .foregroundStyle(T.text2)
                                    .lineLimit(2)
                            }
                            Spacer(minLength: 8)
                            Text(humanSize(item.size))
                                .font(T.Font.bodyMedium.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(T.text1)
                                .frame(width: 68, alignment: .trailing)

                            Button("访达") {
                                NSWorkspace.shared.activateFileViewerSelecting([item.url])
                            }
                            .buttonStyle(GhostButtonStyle())

                            if item.safeToTrash {
                                Button("送到智能清理") {
                                    sendToSmartClean([item.url.path])
                                }
                                .buttonStyle(GhostButtonStyle(destructive: true))
                            }
                        }
                        .padding(.vertical, 3)
                        if item.id != inv.devCaches.last?.id {
                            Divider().overlay(T.border1)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Bottom 2-Column Insights Grid

    private var insightsGrid: some View {
        HStack(alignment: .top, spacing: 14) {
            // Left: Top Apps by size
            SurfaceCard(padding: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("占用最大的应用")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(T.text1)
                        Spacer()
                        Button("查看体积图") { ui.viewMode = .map }
                            .font(T.Font.caption)
                            .buttonStyle(.plain)
                            .foregroundStyle(T.accent)
                    }

                    if inv.apps.isEmpty {
                        Text(inv.scanning ? "正在扫描应用…" : "暂无应用数据")
                            .font(T.Font.bodyMedium).foregroundStyle(T.text2)
                            .padding(.vertical, 20)
                    } else {
                        let maxSz = max(inv.apps.first?.size ?? 1, 1)
                        VStack(spacing: 10) {
                            ForEach(Array(inv.apps.prefix(6))) { app in
                                Button {
                                    ui.selection = app.id
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(nsImage: IconCache.icon(forPath: app.path.path))
                                            .resizable().frame(width: 26, height: 26)
                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack(spacing: 6) {
                                                Text(app.name)
                                                    .font(T.Font.bodyMedium)
                                                    .foregroundStyle(T.text1)
                                                    .lineLimit(1)
                                                Spacer()
                                                Text(humanSize(app.size))
                                                    .font(T.Font.caption.weight(.semibold))
                                                    .monospacedDigit()
                                                    .foregroundStyle(T.text1)
                                            }
                                            GeometryReader { g in
                                                ZStack(alignment: .leading) {
                                                    Capsule().fill(T.layer3.opacity(0.65)).frame(height: 5)
                                                    Capsule().fill(bucketColor(bucket(for: app.lastUsed)).opacity(0.8))
                                                        .frame(width: max(6, g.size.width * CGFloat(app.size) / CGFloat(maxSz)), height: 5)
                                                }
                                            }
                                            .frame(height: 5)
                                        }
                                    }
                                    .padding(.vertical, 2)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            // Right: Mac Health & Quick Insights
            SurfaceCard(padding: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("系统体检速览")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(T.text1)

                    let loadInfo = monitor.loadAssessment
                    let memInfo = monitor.memoryAssessment
                    let perfColor: Color = max(loadInfo.level, memInfo.level) >= 2 ? T.red : (max(loadInfo.level, memInfo.level) == 1 ? T.amber : T.green)

                    insightRow(
                        icon: "waveform.path.ecg",
                        tint: perfColor,
                        title: "\(loadInfo.title) · \(memInfo.title)",
                        subtitle: "当前 \(monitor.groups.count) 个应用活跃 · 内存已用 \(humanSize(monitor.memUsed))"
                    ) {
                        ui.viewMode = .live
                    }

                    Divider().overlay(T.border1)

                    let runningLaunch = inv.launchItems.filter { $0.running }.count
                    insightRow(
                        icon: "bolt.fill",
                        tint: runningLaunch > 8 ? T.amber : T.blue,
                        title: "\(runningLaunch) 个后台启动项运行中",
                        subtitle: "共检测到 \(inv.launchItems.count) 个开机/后台项，用户级可一键关闭"
                    ) {
                        ui.viewMode = .launch
                    }

                    Divider().overlay(T.border1)

                    let intelCount = inv.intelApps.count
                    insightRow(
                        icon: "cpu",
                        tint: intelCount > 0 ? T.amber : T.green,
                        title: intelCount > 0 ? "\(intelCount) 个 Intel 转译应用" : "全部应用原生支持 Apple Silicon",
                        subtitle: intelCount > 0 ? "这些应用依赖 Rosetta 运行，可检查是否有新版" : "无需通过 Rosetta 转译，能效表现最佳"
                    ) {
                        if intelCount > 0 {
                            ui.query = "Intel"
                            ui.bucketFilter = nil
                            showInstalledApps()
                        }
                    }

                    Divider().overlay(T.border1)

                    let neverCount = inv.apps.filter { $0.lastUsed == nil }.count
                    insightRow(
                        icon: "moon.zzz.fill",
                        tint: neverCount > 5 ? T.red : T.teal,
                        title: "\(neverCount) 个应用从未打开过",
                        subtitle: "基于 Spotlight 使用记录统计，点击筛选查看"
                    ) {
                        ui.query = ""
                        ui.bucketFilter = .never
                        showInstalledApps()
                    }
                }
            }
        }
    }

    private func insightRow(icon: String, tint: Color, title: String, subtitle: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: icon)
                    .font(T.Font.cardTitle)
                    .foregroundStyle(tint)
                    .frame(width: 28, height: 28)
                    .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(T.Font.bodyMedium)
                        .foregroundStyle(T.text1)
                    Text(subtitle)
                        .font(T.Font.caption)
                        .foregroundStyle(T.text2)
                        .lineLimit(2)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(T.Font.micro.weight(.semibold))
                    .foregroundStyle(T.text2)
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct DashboardScanSummary: View {
    @ObservedObject var meter: ScanMeter
    let scanning: Bool
    let appCount: Int

    var body: some View {
        Text(summary)
            .font(T.Font.bodyMedium)
            .foregroundStyle(T.text2)
    }

    private var summary: String {
        if meter.cancelled { return scanning ? "正在取消…" : "已取消 · 保留上次结果" }
        if meter.paused { return "应用扫描已暂停" }
        if !scanning { return "已扫描 \(appCount) 个应用" }
        if meter.progress >= 1 { return "正在整理扫描结果…" }
        if meter.progress >= 0.45 { return "正在匹配应用数据、缓存与残留…" }
        if meter.totalApps == 0 { return "正在查找应用…" }
        return "正在扫描应用 · 已检查 \(meter.scannedApps) 个"
    }
}

private struct DashboardScanProgress: View {
    @ObservedObject var meter: ScanMeter

    var body: some View {
        HStack(spacing: 8) {
            ProgressView(value: meter.progress)
                .progressViewStyle(.linear)
                .frame(width: 86)
            Text("总进度 \(Int(meter.progress * 100))%")
                .font(T.Font.caption.weight(.medium)).monospacedDigit()
                .foregroundStyle(T.text2)
                .contentTransition(.numericText())
            Button(meter.paused ? "继续" : "暂停") { meter.togglePause() }
                .disabled(meter.cancelled)
            Button("取消") { meter.cancel() }
                .disabled(meter.cancelled)
        }.controlSize(.small)
    }
}
