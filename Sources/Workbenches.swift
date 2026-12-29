import SwiftUI

struct CleaningDesk: View {
    @ObservedObject var inv: Inventory
    let query: String
    let refresh: Int
    let prefill: Set<String>
    let cache: ([DevCacheItem]) -> Void
    private final class Picks: ObservableObject {
        @Published var paths = Set<String>()
    }
    @StateObject private var picks = Picks()
    private func eligible(_ url: URL) -> Bool { picks.paths.contains(url.path) }
    @ViewBuilder private var batch: some View {
        let caches = inv.devCaches.filter { $0.safeToTrash && $0.size > 0 && eligible($0.url) }
        let builds = inv.projectArtifacts.filter { eligible($0.artifactURL) }
        let remnants = inv.orphans.filter { eligible($0.url) }
        let files = inv.largeFiles.filter { eligible($0.url) }
        let groups = [caches.count, builds.count, remnants.count, files.count].filter { $0 > 0 }
        let total = caches.reduce(Int64(0)) { $0 + $1.size } + builds.reduce(Int64(0)) { $0 + $1.size } + remnants.reduce(Int64(0)) { $0 + $1.size } + files.reduce(Int64(0)) { $0 + $1.size }
        if !picks.paths.isEmpty {
            HStack {
                if groups.count != 1 || groups.first != picks.paths.count {
                    Text("请选择同一类别的有效项目")
                } else if Self.overlaps(picks.paths) {
                    Text("所选目录重叠，请取消其中一项")
                } else {
                    Text("已选 \(picks.paths.count) 项 · 预计可释放 \(humanSize(total))").bold()
                    Button("批量预览") {
                        if !builds.isEmpty { projects(builds) }
                        else if !remnants.isEmpty { leftovers(remnants) }
                        else if !files.isEmpty { large(files) }
                        else { cache(caches) }
                        picks.paths.removeAll()
                    }.disabled(busy || inv.scanning || (!remnants.isEmpty && inv.apps.isEmpty))
                }
                Spacer()
                Button("取消选择") { picks.paths.removeAll() }
            }
        }
    }
    static func overlaps(_ paths: Set<String>) -> Bool {
        guard paths.count > 1 else { return false }
        let roots = paths.map { URL(fileURLWithPath:$0).resolvingSymlinksInPath().standardizedFileURL.path + "/" }.sorted()
        return zip(roots, roots.dropFirst()).contains { $1.hasPrefix($0) }
    }
    let projects: ([ProjectArtifactItem]) -> Void
    let leftovers: ([OrphanItem]) -> Void
    let large: ([LargeFileItem]) -> Void
    let consumePrefill: () -> Void

    private var busy: Bool { inv.scanning || inv.scanningDevCaches || inv.scanningProjects || inv.scanningOrphans }
    private func scan(force: Bool = true) {
        picks.paths.removeAll()
        inv.scanDevCaches(force: force)
        if !inv.scanningProjects { inv.scanProjectArtifacts(force: force) }
        if !inv.scanning && !inv.apps.isEmpty { inv.scanOrphans() }
        if inv.largeFiles.isEmpty { inv.scanLargeFiles() }
        if !prefill.isEmpty {
            picks.paths = prefill
            consumePrefill()
        }
    }

    var body: some View {
        let safeCaches = inv.devCaches.filter { $0.safeToTrash && $0.size > 0 }.sorted { $0.size > $1.size }
        let sortedBuilds = inv.projectArtifacts.sorted { $0.size > $1.size }
        let sortedOrphans = inv.orphans.sorted { $0.size > $1.size }
        let cacheTotal = safeCaches.reduce(Int64(0)) { $0 + $1.size }
        let buildTotal = sortedBuilds.reduce(Int64(0)) { $0 + $1.size }
        let orphanTotal = sortedOrphans.reduce(Int64(0)) { $0 + $1.size }
        let sortedLarge = inv.largeFiles.sorted { $0.size > $1.size }
        let largeTotal = sortedLarge.reduce(Int64(0)) { $0 + $1.size }
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Label("智能清理中心", systemImage: "sparkles").font(.system(size: 20, weight: .bold)).foregroundStyle(T.text1)
                    Text("同类项目可多选。依赖可能需要重新下载，残留可能包含个人数据。预览确认后移到废纸篓。" + ProductLimits.trashNotFreed)
                        .font(T.Font.caption).foregroundStyle(T.text2)
                }
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button("重新扫描") { scan() }.buttonStyle(GhostButtonStyle()).disabled(busy)
            }

            HStack(spacing: 10) {
                cleanSummaryCard("可清开发缓存", humanSize(cacheTotal), "\(safeCaches.count) 项安全候选", "archivebox", T.green)
                cleanSummaryCard("项目依赖与构建", humanSize(buildTotal), "\(sortedBuilds.count) 项可重建", "shippingbox", T.blue)
                cleanSummaryCard("疑似卸载残留", humanSize(orphanTotal), inv.apps.isEmpty ? "等待应用清单" : "\(sortedOrphans.count) 项待核对", "trash.slash", T.amber)
                cleanSummaryCard("大文件", humanSize(largeTotal), "\(sortedLarge.count) 项待核对", "doc", T.purple)
            }

            batch
            List {
                Section("开发缓存 · 仅列出支持清理的目录") {
                    ForEach(safeCaches) { item in
                        row(item.name, item.url, item.size, item.note) { cache([item]) }
                    }
                }
                Section("项目依赖与构建产物 · 可能需要重建") {
                    ForEach(sortedBuilds) { item in
                        row(item.projectName + "/" + item.artifactName, item.artifactURL, item.size, item.kind.rebuildHint) { projects([item]) }
                    }
                }
                Section("疑似残留 · 可能含个人数据，请核对归属") {
                    if inv.scanning || inv.apps.isEmpty {
                        Text("应用清单未就绪，请在加载完成后重新扫描。").foregroundStyle(T.text2)
                    } else {
                        ForEach(sortedOrphans) { item in
                            row(item.name, item.url, item.size, "未匹配到已扫描的应用") { leftovers([item]) }
                        }
                    }
                }
                Section("大文件 · 请确认后再移动") {
                    ForEach(sortedLarge) { item in
                        row(item.name, item.url, item.size, item.folder) { large([item]) }
                    }
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            .background(T.cardFill, in: RoundedRectangle(cornerRadius: T.Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: T.Radius.card, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5))
        }
        .padding(T.Space.page)
        .background(T.canvas)
        .onChange(of: query) { picks.paths.removeAll() }
        .onAppear { scan(force: false) }
        .onChange(of: refresh) { scan() }
    }

    private func cleanSummaryCard(_ title: String, _ value: String, _ sub: String, _ icon: String, _ color: Color) -> some View {
        SurfaceCard(padding: T.Space.compactCard) {
            VStack(alignment: .leading, spacing: 4) {
                Label(title, systemImage: icon).font(T.Font.caption).foregroundStyle(color)
                Text(value).font(.title3.bold()).monospacedDigit().foregroundStyle(T.text1)
                Text(sub).font(T.Font.micro).foregroundStyle(T.text3)
            }
        }
    }

    @ViewBuilder private func row(_ name: String, _ url: URL, _ size: Int64, _ note: String, action: @escaping () -> Void) -> some View {
        if query.isEmpty || name.localizedCaseInsensitiveContains(query) || note.localizedCaseInsensitiveContains(query) {
            HStack(spacing: 10) {
                Toggle("选取 " + name, isOn: Binding(get: { eligible(url) }, set: { on in
                    if on { picks.paths.insert(url.path) } else { picks.paths.remove(url.path) }
                })).toggleStyle(.checkbox).labelsHidden().disabled(busy)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(T.Font.bodyMedium).foregroundStyle(T.text1)
                    Text(note).font(T.Font.caption).foregroundStyle(T.text2).lineLimit(1)
                }
                Spacer()
                Text(humanSize(size)).font(T.Font.bodyMedium.weight(.semibold)).monospacedDigit().foregroundStyle(T.text1)
                Button("定位") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    .buttonStyle(GhostButtonStyle())
                Button("预览", action: action)
                    .buttonStyle(GhostButtonStyle())
                    .disabled(busy)
            }.padding(.vertical, 4)
        }
    }
}

struct ProjectCosts: View {
    let path: String
    let openUsage: (TokenLedger.Period) -> Void
    @ObservedObject private var store = TokenStore.shared
    private final class Model: ObservableObject {
        @Published var period = TokenLedger.Period.month
        @Published var revision = 0
        @Published var summary: UsageInsights?
        @Published var tools: [(String, Int)] = []
    }
    @StateObject private var state = Model()

    var body: some View {
        SurfaceCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("项目 AI 用量", systemImage: "chart.bar.fill").font(.headline)
                    Spacer()
                    Button(store.scanning ? "扫描中…" : "扫描用量") { store.ensureLoaded(); store.loadTools() }.disabled(store.scanning)
                }
                Picker("周期", selection: $state.period) {
                    ForEach(TokenLedger.Period.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.segmented)
                if store.scanning || (store.ledger != nil && state.summary == nil) {
                    ProgressView("正在汇总项目用量…").controlSize(.small)
                } else if let summary = state.summary, summary.counts.total > 0 {
                    Text("\(TokenNotation.compact.display(summary.counts.total)) Token").font(.title3.bold())
                    ForEach(state.tools, id: \.0) { tool in
                        HStack {
                            Text(tool.0)
                            Spacer()
                            Text(TokenNotation.compact.display(tool.1)).monospacedDigit()
                        }
                    }
                    let quote = UsageRank(id: path, events: [], tokens: summary.counts.total,
                        estimate: summary.quotes.isEmpty ? nil : summary.low...summary.high, partial: false)
                    Text("API 等价估算 " + quote.amount + String(format:" · 覆盖 %.1f%%", summary.coverage * 100))
                    Button("查看项目 Token 用量") { openUsage(state.period) }
                } else {
                    Text(store.includeTools ? ProjectUsageHint.missingLogs(files: store.ledger?.files ?? [:]) : "正在读取本机用量以显示项目成本")
                }
                Text("仅按工作目录归属。" + ProductLimits.estimateNotBill).font(.caption).foregroundStyle(.secondary)
            }
        }
        .onAppear { store.ensureLoaded() }
        .onReceive(store.$ledger) { _ in state.revision += 1 }
        .onReceive(store.$prices) { _ in state.revision += 1 }
        .task(id: "\(state.revision)-\(state.period.rawValue)") {
            state.summary = nil
            guard let events = store.ledger?.events else { return }
            let prices = store.prices, period = state.period, path = path
            let job = Task.detached(priority: .utility) {
                let now = Date(), start = period.start(now)
                let rows = events.filter { !Task.isCancelled && $0.date >= start && $0.date <= now && $0.belongs(to: path) }
                let insights = UsageInsights(events: rows, period: period, previous: 0, prices: prices) {
                    TokenStore.cost($0, $1, prices: prices)
                }
                let totals = Dictionary(grouping: rows, by: \.tool).mapValues { $0.reduce(0) { $0 + $1.counts.total } }
                return (insights, totals.sorted { $0.value > $1.value })
            }
            let result = await withTaskCancellationHandler(operation:{ await job.value }, onCancel:{ job.cancel() })
            guard !Task.isCancelled else { return }
            state.summary = result.0
            state.tools = result.1.map { ($0.key, $0.value) }
        }
    }
}
