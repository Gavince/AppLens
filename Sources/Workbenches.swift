import SwiftUI

struct CleaningDesk: View {
    @ObservedObject var inv: Inventory
    let cache: (DevCacheItem) -> Void
    let projects: ([ProjectArtifactItem]) -> Void
    let leftovers: ([OrphanItem]) -> Void

    private var busy: Bool { inv.scanningDevCaches || inv.scanningProjects || inv.scanningOrphans }
    private func scan() {
        inv.scanDevCaches()
        inv.scanProjectArtifacts()
        if !inv.scanning && !inv.apps.isEmpty { inv.scanOrphans() }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("智能清理中心", systemImage: "sparkles").font(.title2.bold())
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button("重新扫描", action: scan).disabled(busy)
            }
            Text("按占用从大到小排列。目录可能重叠，大小不累加。请先预览影响，再确认移到废纸篓。")
                .foregroundStyle(.secondary)
            List {
                Section("开发缓存 · 仅列出支持清理的目录") {
                    ForEach(inv.devCaches.filter { $0.safeToTrash && $0.size > 0 }.sorted { $0.size > $1.size }) { item in
                        row(item.name, item.url, item.size, item.note) { cache(item) }
                    }
                }
                Section("项目依赖与构建产物 · 可能需要重建") {
                    ForEach(inv.projectArtifacts.sorted { $0.size > $1.size }) { item in
                        row(item.projectName + "/" + item.artifactName, item.artifactURL, item.size, item.kind.rebuildHint) { projects([item]) }
                    }
                }
                Section("疑似残留 · 可能含个人数据，请核对归属") {
                    if inv.scanning || inv.apps.isEmpty {
                        Text("应用清单未就绪，请在加载完成后重新扫描。").foregroundStyle(.secondary)
                    } else {
                        ForEach(inv.orphans.sorted { $0.size > $1.size }) { item in
                            row(item.name, item.url, item.size, "未匹配到已扫描的应用") { leftovers([item]) }
                        }
                    }
                }
            }
        }.padding().onAppear(perform: scan)
    }

    private func row(_ name: String, _ url: URL, _ size: Int64, _ note: String, action: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(name).fontWeight(.medium)
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(humanSize(size)).monospacedDigit()
            Button("定位") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button("预览", action: action).disabled(busy)
        }.buttonStyle(.bordered).padding(.vertical, 4)
    }
}

struct ProjectCosts: View {
    let path: String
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
                    Button(store.scanning ? "扫描中…" : "扫描用量") { store.loadTools() }.disabled(store.scanning)
                }
                Picker("周期", selection: $state.period) {
                    ForEach(TokenLedger.Period.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.segmented)
                if let summary = state.summary, summary.counts.total > 0 {
                    Text("\(TokenNotation.compact.display(summary.counts.total)) Token").font(.title3.bold())
                    ForEach(state.tools, id: \.0) { tool in
                        HStack {
                            Text(tool.0)
                            Spacer()
                            Text(TokenNotation.compact.display(tool.1)).monospacedDigit()
                        }
                    }
                    Text(summary.quotes.isEmpty ? "暂无可用价格" : String(format: "API 等价估算 $%.2f–$%.2f · 覆盖 %.1f%%", summary.low, summary.high, summary.coverage * 100))
                } else {
                    Text(store.includeTools ? "暂无匹配的项目记录" : "扫描本机用量以查看项目成本")
                }
                Text("仅按工作目录归属，估算不代表实际账单。").font(.caption).foregroundStyle(.secondary)
            }
        }
        .onReceive(store.$ledger) { _ in state.revision += 1 }
        .onReceive(store.$prices) { _ in state.revision += 1 }
        .task(id: "\(state.revision)-\(state.period.rawValue)") {
            state.summary = nil
            guard let events = store.ledger?.events else { return }
            let prices = store.prices, period = state.period, path = path
            let result = await Task.detached(priority: .utility) {
                let now = Date(), start = period.start(now)
                let rows = events.filter { $0.date >= start && $0.date <= now && $0.belongs(to: path) }
                let insights = UsageInsights(events: rows, period: period, previous: 0, prices: prices) {
                    TokenStore.cost($0, $1, prices: prices)
                }
                let totals = Dictionary(grouping: rows, by: \.tool).mapValues { $0.reduce(0) { $0 + $1.counts.total } }
                return (insights, totals.sorted { $0.value > $1.value })
            }.value
            guard !Task.isCancelled else { return }
            state.summary = result.0
            state.tools = result.1.map { ($0.key, $0.value) }
        }
    }
}
