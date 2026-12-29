import SwiftUI
import Charts

struct StorageRoot: Identifiable {
    let path: String
    let name: String
    let bytes: Int64
    let page: LensPage
    var id: String { path }
    var children: [StorageRoot] = []

    static func group(_ input: [Self]) -> [Self] {
        var roots: [String:Self] = [:]
        let index = Dictionary(input.map { ($0.path, $0) }, uniquingKeysWith: { a,b in a.bytes >= b.bytes ? a : b })
        for entry in index.values.sorted(by: { $0.path.count < $1.path.count }) {
            var parent = (entry.path as NSString).deletingLastPathComponent
            while !parent.isEmpty && roots[parent] == nil && parent != "/" {
                parent = (parent as NSString).deletingLastPathComponent
            }
            if roots[parent] != nil && parent != entry.path { roots[parent]?.children.append(entry) }
            else { roots[entry.path] = entry }
        }
        return roots.values.sorted { $0.bytes > $1.bytes }
    }

    static func appDiskBreakdown(apps: [AppInfo], orphans: [OrphanItem]) -> (apps: Int64, appData: Int64, orphans: Int64) {
        var items = apps.map { StorageRoot(path: $0.id, name: $0.name, bytes: $0.size, page: .apps) }
        items += apps.flatMap { $0.leftovers.map { StorageRoot(path: $0.url.path, name: "", bytes: $0.size, page: .map) } }
        items += orphans.map { StorageRoot(path: $0.url.path, name: "", bytes: $0.size, page: .orphans) }
        let roots = group(items.filter { !$0.path.hasPrefix("/Volumes/") })
        return (
            roots.filter { $0.page == .apps }.reduce(Int64(0)) { $0 + $1.bytes },
            roots.filter { $0.page == .map }.reduce(Int64(0)) { $0 + $1.bytes },
            roots.filter { $0.page == .orphans }.reduce(Int64(0)) { $0 + $1.bytes }
        )
    }
}

extension ContentView {
    var storageRoots: [StorageRoot] {
        var data = inv.devCaches.map { StorageRoot(path: $0.id, name: $0.name, bytes: $0.size,
                                                    page: $0.name.contains("HuggingFace") ? .models : .storageDev) }
        data += inv.localModels.map { StorageRoot(path: $0.id, name: $0.displayName, bytes: $0.size, page: .models) }
        data += inv.projectArtifacts.map { StorageRoot(path: $0.id, name: $0.projectName + "/" + $0.artifactName, bytes: $0.size, page: .cleanup) }
        for env in development.snapshot.entries where env.kind == .environment {
            if let bytes = env.bytes, bytes > 0 { data.append(StorageRoot(path: env.url.path, name: env.name, bytes: bytes, page: .environment)) }
        }
        for asset in development.snapshot.index.assets where asset.kind.ai {
            data.append(StorageRoot(path: asset.id, name: asset.url.lastPathComponent, bytes: asset.bytes, page: .assets))
        }
        return StorageRoot.group(data)
    }

    var developerStorage: some View {
        let roots = storageRoots
        let visible = roots.filter { root in
            ui.query.isEmpty || ([root] + root.children).contains { $0.name.localizedCaseInsensitiveContains(ui.query) || $0.path.localizedCaseInsensitiveContains(ui.query) }
        }
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("开发与 AI 资产").font(.title2.bold())
                Spacer()
                if inv.scanningSpace { SpaceScanButtons(inv: inv) }
                if (inv.scanningSpace && !inv.spacePaused) || development.scanning {
                    ProgressView().controlSize(.small)
                }
                Button("模型管理") { navigate(.models) }
                Button("环境") { navigate(.environment) }
                Button("智能清理") { navigate(.smartClean) }
            }
            storageMetrics(roots)
            storageSourceSummary
            Text("按已扫描的父目录归组，展开项已包含在父级内。共享块和跨卷资产可能影响估算，不能直接等同于可释放空间。")
                .font(.callout).foregroundStyle(T.text2)
            if visible.isEmpty {
                if assetsLoading {
                    ProgressView("正在扫描开发目录与模型…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ContentUnavailableView("暂无匹配资产", systemImage: "folder", description: Text("刷新扫描或清空搜索条件"))
                }
            } else {
                List(visible) { root in
                    if root.children.isEmpty { storageAssetRow(root) }
                    else {
                        DisclosureGroup {
                            ForEach(root.children.sorted { $0.bytes > $1.bytes }) { storageAssetRow($0) }
                        } label: { storageAssetRow(root) }
                    }
                }.listStyle(.inset)
            }
        }.padding(T.Space.page).task { await loadStorageOverview() }
    }

    private func storageAssetRow(_ item: StorageRoot) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(item.name).fontWeight(.medium)
                Text((item.path as NSString).abbreviatingWithTildeInPath).font(.caption).foregroundStyle(T.text2)
                    .lineLimit(1).truncationMode(.middle).help(item.path)
            }
            Spacer()
            Text(humanSize(item.bytes)).monospacedDigit()
            Button(item.page == .storageDev ? "目录透视" : item.page.rawValue) {
                if item.page == .storageDev {
                    navigate(.folders)
                    explorer.scan(URL(fileURLWithPath: item.path), compare: false)
                } else {
                    navigate(item.page)
                    ui.query = ""
                    if item.page == .models {
                        ui.modelScope = "全部"
                        ui.modelProviderFilter = nil
                        ui.selectedModelID = inv.localModels.first { $0.id == item.id }?.id
                    }
                    if item.page == .cleanup { ui.selectedProjectID = item.id }
                    if item.page == .environment { development.selection = development.snapshot.entries.first { $0.url.path == item.path }?.id }
                    if item.page == .assets { workspace.owner = nil; workspace.category = nil; ui.query = item.path }
                }
            }.buttonStyle(.bordered)
            Button { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)]) } label: { Image(systemName:"folder") }.buttonStyle(.borderless)
        }.padding(.vertical,5)
    }

    @MainActor func loadStorageOverview() async {
        await development.loadIfVisible()
        guard !Task.isCancelled else { return }
        if !inv.scanning && !inv.spaceCancelled { inv.loadMissingSpaceSources() }
    }

    private var assetsLoading: Bool {
        inv.scanningSpace || development.scanning ||
        (!inv.spaceCancelled && !inv.scanMeter.cancelled && inv.scanning && inv.spaceCoverage.count < SpaceSource.allCases.count)
    }

    private var assetsReady: Bool {
        development.lastScan != nil && inv.spaceCoverage.count == SpaceSource.allCases.count
    }

    private var partialAssets: Bool {
        !development.snapshot.coverage.unreadable.isEmpty ||
        inv.spaceCoverage.values.contains { !$0.unreadable.isEmpty }
    }

    private func assetValue(_ bytes: Int64) -> String {
        guard assetsReady else {
            if inv.spacePaused { return "已暂停" }
            if assetsLoading { return "扫描中…" }
            return inv.spaceCancelled || inv.scanMeter.cancelled ? "已取消" : "待扫描"
        }
        if bytes > 0 { return humanSize(bytes) }
        return partialAssets ? "部分未读取" : "未发现"
    }

    var storageSourceSummary: some View {
        let dates = Array(inv.spaceScanDates.values) + [development.lastScan].compactMap { $0 }
        let status = inv.spacePaused ? "已暂停" : assetsLoading ? (assetsReady ? "更新中" : "扫描中") :
            inv.spaceCancelled ? "扫描已取消" : assetsReady ? "最近更新 " + (dates.max()?.formatted(date: .omitted, time: .standard) ?? "—") : "待扫描"
        return Text(status + (partialAssets ? " · 部分目录未读取" : "") + " · 来源为开发环境、项目依赖、开发缓存和本地模型，按父目录归组")
            .font(.caption).foregroundStyle(partialAssets ? T.amber : T.text2)
    }

    func storageMetrics(_ roots: [StorageRoot]) -> some View {
        let ai = roots.filter { $0.page == .models || $0.page == .assets }.reduce(Int64(0)) { $0 + $1.bytes }
        let dev = roots.reduce(Int64(0)) { $0 + $1.bytes } - ai
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 164), spacing: T.Space.section)], spacing: T.Space.section) {
            storageMetric("已使用", inv.disk.total > 0 ? humanSize(inv.disk.used) : "—", "internaldrive", T.blue, .folders)
            storageMetric("AI 资产", assetValue(ai), "brain.head.profile", T.purple, .storageDev)
            storageMetric("开发资产", assetValue(dev), "terminal", T.teal, .storageDev)
            storageMetric("缓存候选", inv.apps.isEmpty && inv.scanning ? "扫描中…" : humanSize(cacheReview.reduce(0) { $0 + $1.bytes }), "archivebox", T.amber, .overview)
        }
    }

    private func storageMetric(_ title: String, _ value: String, _ icon: String, _ color: Color, _ page: LensPage) -> some View {
        Button {
            if page == .overview { reviewCaches() }
            else if page == .storageDev && currentPage == .storageDev { navigate(title == "AI 资产" ? .models : .cleanup) }
            else { navigate(page) }
        } label: {
            SurfaceCard(padding: 12) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Label(title,systemImage:icon).font(T.Font.cardTitle)
                            .foregroundStyle(T.text1, color)
                        Spacer(minLength: 2)
                        Image(systemName: "chevron.right").font(T.Font.micro).foregroundStyle(T.text2)
                    }
                    Text(value).font(.title2.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                }.frame(maxWidth:.infinity, alignment:.leading)
            }
        }.buttonStyle(.plain)
    }

    var cacheReview: [StorageRoot] {
        StorageRoot.group(inv.apps.flatMap { app in app.cacheLeftovers.filter { ["Caches","Logs"].contains($0.parent) }.map {
            StorageRoot(path: $0.url.path, name: app.name, bytes: $0.size, page: .apps)
        } })
    }

    func reviewCaches() {
        let items = cacheReview.map { CleanupPreviewItem(url: URL(fileURLWithPath: $0.path), name: $0.name, bytes: $0.bytes,
                                                        reason: "应用缓存或日志", impact: "可能需要重新下载内容，日志移除后可能影响故障排查。") }
        guard !items.isEmpty else { showToast("暂无可检查缓存"); return }
        ui.cleanupPreview = CleanupPreview(title: "核对缓存与日志 · 移到废纸篓", items: items) {
            let res = Trash.moveToTrash(items.map { ($0.url, $0.bytes) })
            showCleanupResult(res, title: "清理应用缓存")
            inv.refreshAfterCacheCleanup(res)
        }
    }

    var diskHistory: some View {
        let start = Calendar.current.date(byAdding: .day, value: 1-explorer.days, to: Calendar.current.startOfDay(for: Date())) ?? Date()
        let points = explorer.history.filter { $0.date >= start }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("启动卷已用空间").font(.headline)
                Spacer()
                Picker("趋势", selection: $explorer.days) {
                    ForEach([7,30,90], id: \.self) { day in Text("近 \(day) 天").tag(day) }
                }.pickerStyle(.segmented).labelsHidden().frame(width: 228)
            }
            if points.count >= 2 {
                Chart(points, id: \.date) { p in
                    LineMark(x: .value("日期",p.date),y: .value("已用 GB",Double(p.used)/1e9)).symbol(.circle)
                }.chartYScale(domain: .automatic(includesZero: false)).frame(height: 100)
                DisclosureGroup("每日净变化 · 正值为占用增加") {
                    ForEach(Array(points.indices.dropFirst().reversed()), id: \.self) { i in
                        let delta = points[i].used - points[i-1].used
                        HStack {
                            Text(points[i-1].date.formatted(date: .numeric, time: .omitted) + " → " + points[i].date.formatted(date: .numeric, time: .omitted))
                            Spacer()
                            Text((delta >= 0 ? "+" : "−") + humanSize(abs(delta))).foregroundStyle(delta > 0 ? T.amber : T.teal)
                        }
                    }
                }
                if let first = points.first, let last = points.last {
                    let delta = last.used - first.used
                    let span = Calendar.current.dateComponents([.day], from: first.date, to: last.date).day ?? 0
                    Text("期间净变化 " + (delta >= 0 ? "+" : "−") + humanSize(abs(delta)) + " · \(points.count) 个采样日").monospacedDigit()
                    if points.count >= 7 && span >= 6 && delta > 0 {
                        let days = Double(inv.disk.available) / Double(delta) * Double(span)
                        Text("若维持期间平均增速，约 \(Int(days.rounded(.up))) 天后用尽可用空间，仅供参考。").foregroundStyle(T.text2)
                    }
                }
                if let before = points.dropLast().last, let last = points.last, last.used - before.used > 5_000_000_000 {
                    Label("较上个采样日增长超过 5 GB，建议检查大文件。", systemImage: "exclamationmark.triangle").foregroundStyle(T.amber)
                }
            } else { Text("每日保留最后一次容量采样，累积两天后显示趋势。").foregroundStyle(T.text2) }
        }.font(.callout)
    }
}
