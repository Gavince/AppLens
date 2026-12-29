import SwiftUI

final class ProjectStore: ObservableObject {
    @Published var selection: String?
    @Published var links: ProjectModelLinks?
    var lastLinksKey: (UUID, [String])?
    @Published var assets = false
    @Published var owner: URL?
    @Published var category: AssetCategory?
    @Published var scope = false
    @Published var monthly = [String:String]()
    private var indexing: Task<Void,Never>?
    private var lastIndex: (Date, Date, [String:[String]], Set<String>)?

    func indexUsage(_ ledger: TokenLedger?, prices: [String:[String]], roots: Set<String>) {
        if let ledger {
            let month = TokenLedger.Period.month.start()
            if let lastIndex, lastIndex.0 == ledger.updated, lastIndex.1 == month,
               lastIndex.2 == prices, lastIndex.3 == roots { return }
            lastIndex = (ledger.updated,month,prices,roots)
        } else { lastIndex = nil }
        indexing?.cancel()
        monthly = [:]
        guard let ledger, !roots.isEmpty else { return }
        indexing = Task.detached(priority:.utility) { [weak self] in
            let now = Date(), start = TokenLedger.Period.month.start(now)
            var byPath = [String:[TokenEvent]]()
            var matches = [String:[String]]()
            for event in ledger.events where event.date >= start && event.date <= now && event.cwd.hasPrefix("/") {
                if Task.isCancelled { return }
                if matches[event.cwd] == nil {
                    var path = event.cwd[...]
                    var owners = [String]()
                    while !path.isEmpty {
                        if roots.contains(String(path)) { owners.append(String(path)) }
                        guard let slash = path.lastIndex(of:"/") else { break }
                        path = path[..<slash]
                    }
                    matches[event.cwd] = owners
                }
                for root in matches[event.cwd] ?? [] { byPath[root,default:[]].append(event) }
            }
            var output = [String:String]()
            for (root,rows) in byPath {
                if Task.isCancelled { return }
                let info = UsageInsights(events:rows,period:.month,previous:0,prices:prices) {
                    TokenStore.cost($0,$1,prices:prices)
                }
                let amount = UsageRank(id:root,events:[],tokens:info.counts.total,
                    estimate:info.quotes.isEmpty ? nil : info.low...info.high,partial:false).amount
                output[root] = "本月 " + TokenNotation.compact.display(info.counts.total) + " Token · 估算 " + amount + (info.coverage < 1 ? "（未全计价）" : "")
            }
            let result = output
            await MainActor.run { [weak self] in
                if !Task.isCancelled { self?.monthly = result }
            }
        }
    }
}

extension ContentView {
    func refreshWorkspace() {
        development.refresh()
        inv.scanPorts()
    }

    private var foundProjects: [IndexedProject] {
        development.snapshot.index.projects.values.filter { ui.query.isEmpty || $0.id.localizedCaseInsensitiveContains(ui.query) }
            .sorted { $0.bytes > $1.bytes }
    }
    private var foundAssets: [ProjectAsset] {
        development.snapshot.index.assets.filter {
            (workspace.owner == nil || workspace.owner == $0.project) && (workspace.category == nil || workspace.category == $0.kind)
                && (ui.query.isEmpty || $0.id.localizedCaseInsensitiveContains(ui.query) || $0.kind.rawValue.contains(ui.query))
        }
    }

    var workspaceArea: some View {
        VStack(spacing: 0) {
            HStack {
                Text("项目 \(development.snapshot.index.projects.count) · AI 资产 \(development.snapshot.index.assets.count)")
                    .font(.caption).foregroundStyle(T.text2)
                Spacer()
                if development.scanning { ProgressView().controlSize(.small) }
                Button("扫描范围") { workspace.scope = true }
                    .popover(isPresented: $workspace.scope) { workspaceScope }
            }.padding(12)
            if workspace.assets {
                if let owner = workspace.owner {
                    Button("仅看 " + owner.lastPathComponent + "  ×") { workspace.owner = nil }
                        .help("取消项目筛选 · " + owner.path)
                }
                let items = foundAssets
                HStack {
                    Picker("分类", selection: $workspace.category) {
                        Text("全部资产").tag(nil as AssetCategory?)
                        ForEach(AssetCategory.allCases.filter(\.ai), id: \.self) { kind in
                            Text(kind.rawValue).tag(Optional(kind))
                        }
                    }.labelsHidden().frame(width: 132)
                    Spacer()
                    Text("\(items.count) 项 · " + humanSize(items.reduce(0) { $0 + $1.bytes }))
                }.padding(.horizontal, 12).padding(.bottom, 8)
                List(items, selection: $workspace.selection) { asset in
                    workspaceRow(asset.url, asset.kind.icon, asset.kind.rawValue + " · " + (asset.project?.lastPathComponent ?? "未关联项目"), asset.bytes)
                }.overlay { workspaceEmpty(items.isEmpty) }
            } else {
                let items = foundProjects
                List(items, selection: $workspace.selection) { project in
                    let ai = project.sizes.filter { $0.key.ai }.values.reduce(0,+)
                    let summary = ui.overviewPrivacy ? nil : workspace.monthly[project.id]
                    let fallback = ai > 0 ? "AI 资产 " + humanSize(ai) : project.marker
                    let subtitle = ProjectUsageHint.listSubtitle(hasLedger: TokenStore.shared.ledger != nil, scanning: TokenStore.shared.scanning, monthly: summary, fallback: fallback)
                    workspaceRow(project.url, "folder", subtitle, project.bytes)
                }.overlay { workspaceEmpty(items.isEmpty) }
            }
            if !development.snapshot.index.coverage.unreadable.isEmpty || development.snapshot.index.limited > 0 {
                Button("部分目录未统计，查看范围") { workspace.scope = true }.foregroundStyle(T.amber).padding(8)
            }
        }
        .listStyle(.plain)
        .task { await development.loadIfVisible() }
        .onAppear {
            inv.scanPorts(); if inv.localModels.isEmpty { inv.scanLocalModels() }
            TokenStore.shared.ensureLoaded()
        }
        .safeAreaInset(edge: .bottom) {
            if TokenStore.shared.ledger != nil && workspace.monthly.isEmpty && !ui.overviewPrivacy {
                Text(ProjectUsageHint.missingLogs(files: TokenStore.shared.ledger?.files ?? [:]) + " · " + ProductLimits.estimateNotBill)
                    .font(.caption).foregroundStyle(T.text2).padding(8)
            }
        }
        .onReceive(TokenStore.shared.$ledger.combineLatest(TokenStore.shared.$prices)) { ledger, prices in
            workspace.indexUsage(ledger, prices:prices, roots:Set(development.snapshot.index.projects.keys))
        }
        .onReceive(development.$snapshot) { snapshot in
            workspace.indexUsage(TokenStore.shared.ledger, prices:TokenStore.shared.prices, roots:Set(snapshot.index.projects.keys))
            if let owner = workspace.owner, snapshot.index.projects[owner.path] == nil { workspace.owner = nil }
        }
        .onChange(of: workspace.assets) { workspace.selection = nil; if !workspace.assets { workspace.owner = nil } }
    }

    @ViewBuilder private func workspaceEmpty(_ empty: Bool) -> some View {
        if empty {
            ContentUnavailableView(development.scanning ? "正在盘点项目与资产…" : "没有匹配的项目或资产",
                systemImage: "folder", description: Text("在扫描范围中添加项目目录，或调整搜索条件。"))
        }
    }

    private func workspaceRow(_ url: URL, _ icon: String, _ subtitle: String, _ bytes: Int64) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(T.blue).frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(url.lastPathComponent).fontWeight(.medium)
                Text(subtitle).font(.caption).foregroundStyle(T.purple)
                Text(url.path).font(.caption).foregroundStyle(T.text2).truncationMode(.middle)
            }.lineLimit(1)
            Spacer()
            Text(humanSize(bytes)).monospacedDigit().font(.callout)
        }.padding(.vertical, 5).tag(url.path)
        .contextMenu { Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
    }

    private var workspaceScope: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("与开发环境共享项目目录").font(.headline)
            Text("常用目录向下查找五层。项目内最多扫描至根目录下十四层。跳过符号链接、隐藏目录和应用包。资产目录整体统计。达到深度限制的目录共 \(development.snapshot.index.limited) 个。")
            ScrollView { scanCoverageRows(development.snapshot.index.coverage) }.frame(height: 190)
            HStack {
                Button("添加目录…") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    if panel.runModal() == .OK, let url = panel.url {
                        development.setRoot(ScanCoverage.canonical(url).path, include: true)
                    }
                }
                if !development.extra.isEmpty {
                    Menu("移除自选范围") {
                        ForEach(development.extra, id: \.self) { path in
                            Button(path) {
                                development.setRoot(path, include: false)
                            }
                        }
                    }
                }
            }.disabled(development.scanning)
        }.font(.callout).padding(16).frame(width: 420)
    }

    @ViewBuilder var workspaceDetail: some View {
        if workspace.assets, let asset = foundAssets.first(where: { $0.id == workspace.selection }) {
            workspaceHeader(asset.url, bytes: asset.bytes)
            metaRow("推测类型", asset.kind.rawValue)
            metaRow("识别依据", asset.reason)
            metaRow("修改时间", asset.modified.formatted())
            if let root = asset.project, let project = development.snapshot.index.projects[root.path] {
                sectionTitle("所属项目")
                projectBreakdown(project)
            }
            Text("可能包含原创数据或训练成果。分类仅依据文件和目录线索，请在访达中核对。").foregroundStyle(T.amber)
        } else if !workspace.assets, let project = foundProjects.first(where: { $0.id == workspace.selection }) {
            workspaceHeader(project.url, bytes: project.bytes)
            projectHologram(project)
            metaRow("项目标记", project.marker)
            let projectAIConfigs = LocalAsset.projectConfigs(in: project.url)
            if !projectAIConfigs.isEmpty {
                sectionTitle("项目 AI 配置与规则")
                ForEach(projectAIConfigs) { cfg in
                    HStack(spacing: 6) {
                        Text(cfg.category)
                            .font(T.Font.micro.weight(.semibold))
                            .foregroundStyle(T.purple)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(T.purple.opacity(0.12), in: Capsule())
                        Text(cfg.name).font(T.Font.caption).lineLimit(1)
                        Spacer()
                        Button("定位") { NSWorkspace.shared.activateFileViewerSelecting([cfg.url]) }
                            .buttonStyle(.link).font(T.Font.caption)
                    }
                }
            }
            projectBreakdown(project)
            linkedModels(project)
            sectionTitle("关联环境与服务")
            let environments = development.snapshot.entries.filter { $0.project == project.url }
            if environments.isEmpty { Text(development.scanning ? "正在匹配环境…" : "未匹配到项目内的 Python 环境").foregroundStyle(T.text2) }
            ForEach(environments) { entry in
                Button(entry.source + " · Python " + entry.version) {
                    ui.query = ""
                    development.kind = .environment
                    development.selection = entry.id
                    ui.viewMode = .development
                }
                Text(entry.frameworks.joined(separator: " · ")).font(.caption)
                ForEach(entry.pids, id: \.self) { pid in
                    Text("环境进程 PID " + String(pid))
                    ForEach(inv.ports.filter { $0.pid == pid }) { port in
                        Button((port.serviceHint ?? "TCP") + " · " + String(port.port)) {
                            focusPort(port)
                        }
                    }
                }
            }
            Button("查看项目资产") {
                workspace.category = nil
                workspace.owner = project.url
                ui.query = ""
                workspace.assets = true
            }
        } else {
            sectionTitle("全部扫描范围内的 AI 资产")
            ForEach(AssetCategory.allCases.filter(\.ai), id: \.self) { kind in
                let items = development.snapshot.index.assets.filter { $0.kind == kind }
                Button {
                    ui.query = ""
                    workspace.owner = nil
                    workspace.category = kind
                    workspace.assets = true
                } label: {
                    HStack {
                        Label(kind.rawValue, systemImage: kind.icon)
                        Spacer()
                        Text(humanSize(items.reduce(0) { $0 + $1.bytes }))
                    }
                }.buttonStyle(.plain)
            }
            Text("选择项目查看空间分布和开发环境，或选择分类定位文件。仅按环境内可执行路径关联进程，脚本和软链接可能无法识别。").foregroundStyle(T.text2)
        }
        Text("按已扫描文件的分配空间统计，嵌套项目单列。硬链接或共享块可能重复计入，数字不代表可释放空间。").font(.caption).foregroundStyle(T.text3)
    }

    @ViewBuilder private func workspaceHeader(_ url: URL, bytes: Int64) -> some View {
        Text(url.lastPathComponent).font(.headline)
        Text(humanSize(bytes)).font(.title2)
        Text(url.path).font(.caption).textSelection(.enabled)
        HStack {
            Button("访达定位") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button("复制路径") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(url.path, forType: .string)
                showToast("已复制路径")
            }
        }
    }

    @ViewBuilder private func projectHologram(_ project: IndexedProject) -> some View {
        let envs = development.snapshot.entries.filter { $0.project == project.url }
        let envPids = Set(envs.flatMap(\.pids))
        let ports = inv.ports.filter { envPids.contains($0.pid) || $0.project(in: [project.id]) == project.id }
        SurfaceCard(padding: T.Space.compactCard) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 10) {
                hologramCell("磁盘占用", humanSize(project.bytes), "internaldrive", T.blue)
                hologramCell("Python 环境", envs.isEmpty ? "未匹配" : "\(envs.count) 个", "terminal", T.teal)
                hologramCell("监听服务", ports.isEmpty ? "无活跃端口" : "\(ports.count) 个端口", "network", T.amber)
                hologramCell("环境进程", "\(envPids.count) 个", "cpu", T.indigo)
            }
        }
        if !ui.overviewPrivacy { ProjectCosts(path: project.id) { period in
            TokenStore.shared.rangeActive = false
            TokenStore.shared.period = period
            navigate(.usage)
            ui.usageProject = project.id
        }.id(project.id) }
    }

    private func hologramCell(_ label: String, _ value: String, _ icon: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 10.5)).foregroundStyle(color)
                Text(label).font(T.Font.caption).foregroundStyle(T.text2)
            }
            Text(value).font(T.Font.bodyMedium).foregroundStyle(T.text1).monospacedDigit().lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func projectBreakdown(_ project: IndexedProject) -> some View {
        Text(project.url.lastPathComponent).font(.headline)
        ForEach(AssetCategory.allCases, id: \.self) { category in
            if let size = project.sizes[category] {
                VStack(spacing: 4) {
                    metaRow(category.rawValue, humanSize(size))
                    ProgressView(value: Double(size) / Double(max(1, project.bytes))).tint(category.ai ? T.purple : T.blue)
                }
            }
        }
    }
}
