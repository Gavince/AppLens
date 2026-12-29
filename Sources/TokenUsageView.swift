import SwiftUI

final class TokenStore: ObservableObject {
    static let shared = TokenStore()
    @Published var vendor = VendorAccount.deepseek
    @Published private(set) var ledger: TokenLedger? {
        didSet { recentSnapshots.removeAll() }
    }
    // Keep only two common period views, scoped to the current ledger and minute.
    private var recentSnapshots: [(minute: Int, snapshot: UsageSnapshot)] = []
    @MainActor func cachedSnapshot(_ key: UsageSnapshot.Key, now: Date) -> UsageSnapshot? {
        let minute = Int(now.timeIntervalSince1970 / 60)
        return recentSnapshots.first { $0.minute == minute && $0.snapshot.key == key }?.snapshot
    }
    @MainActor func remember(_ result: UsageSnapshot, now: Date) {
        let key = result.key
        guard key.revision != nil, key.revision == ledger?.updated, key.overview,
              key.query.isEmpty, key.project == nil, key.from == nil else { return }
        let minute = Int(now.timeIntervalSince1970 / 60)
        recentSnapshots.removeAll { $0.minute != minute || $0.snapshot.key == key }
        recentSnapshots.insert((minute, result), at: 0)
        if recentSnapshots.count > 2 { recentSnapshots.removeLast() }
    }
    @Published private(set) var scanning = false
    @Published var period = TokenLedger.Period.today
    @Published var rangeActive = false
    @Published var from = Calendar.current.startOfDay(for: Date())
    @Published var to = Date()
    func endDate(_ now:Date) -> Date {
        guard rangeActive else { return now }
        let dayEnd = Calendar.current.dateInterval(of:.day,for:to)?.end ?? to
        return min(now,Date(timeIntervalSinceReferenceDate:dayEnd.timeIntervalSinceReferenceDate.nextDown))
    }
    @Published var tool = UsageTool.codex
    @Published var group = "已用模型"
    @Published var overviewGroup = "工具与 API"
    @Published var priceExpanded = false
    @Published var priceKey = ""
    @Published var prices = UserDefaults.standard.dictionary(forKey: "tokenRates") as? [String:[String]] ?? [:] {
        didSet { UserDefaults.standard.set(prices, forKey:"tokenRates") }
    }
    @Published private(set) var includeTools = false
    @Published private(set) var imports = [URL]()
    @Published private(set) var importStatus = ""
    @Published private(set) var importRevision = 0
    private var choosing = false
    private var pendingImport = false
    func chooseImports() {
        guard !scanning, !choosing else { return }
        choosing = true
        defer { choosing = false }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "选择 DeepSeek、Grok 或 Gemini API 响应（JSON / JSONL，每个文件最多 64 MiB）。请勿重复导入已由编程工具统计的请求。"
        if panel.runModal() == .OK, !scanning {
            pendingImport = true
            importStatus = "正在检查用量文件…"
            imports = Array(Set(imports + panel.urls))
            scan()
        }
    }
    func removeImports() {
        importStatus = ""
        pendingImport = false
        imports = []
        if includeTools { scan() } else { clear() }
    }
    private var reader = TokenLedger.Reader()
    func loadTools() {
        includeTools = true
        scan()
    }
    func ensureLoaded() {
        if UsageLoad.shouldAutoRead(hasLedger: ledger != nil, scanning: scanning) {
            loadTools()
        }
    }
    func scanForSpikeIfNeeded() {
        let defaults = UserDefaults.standard
        let start = Calendar.current.startOfDay(for: Date())
        guard defaults.bool(forKey: "usageSpike"),
              defaults.object(forKey: "usageLastSpike") as? Date != start,
              !scanning else { return }
        if !includeTools && ledger == nil { includeTools = true }
        scan()
    }
    func scan() {
        guard !scanning, !choosing || pendingImport else { return }
        scanning = true
        let source = reader
        let urls = imports
        let tools = includeTools
        DispatchQueue.global(qos: .utility).async {
            var summary = tools ? source.scan() : TokenLedger()
            let imported = APIUsageImport.read(urls)
            summary.files["API"] = imported.events.count
            summary.events += imported.events
            summary.errors += imported.errors
            summary.skipped += imported.skipped
            if imported.errors > 0 { summary.errorsByTool["API", default:0] += imported.errors }
            if imported.skipped > 0 { summary.skippedByTool["API", default:0] += imported.skipped }
            let result = summary
            DispatchQueue.main.async {
                guard self.reader === source else { return }
                self.ledger = result
                self.checkSpike(result)
                self.scanning = false
                if !urls.isEmpty {
                    let count = imported.events.count
                    self.importStatus = "API 文件合计 · " + String(count) + " 个独立请求 · 跳过 " + String(imported.skipped) + " 条 · 读取失败 " + String(imported.errors) + " 个文件"
                    if count == 0 {
                        self.importStatus += "。请选含模型、时间、请求 ID 和用量的 API 响应 JSON / JSONL。"
                    } else if self.pendingImport {
                        let start = self.period.start()
                        if !imported.events.contains(where: { $0.date >= (self.rangeActive ? Calendar.current.startOfDay(for:self.from) : start) && $0.date <= self.endDate(Date()) }) { self.rangeActive = false; self.period = .all }
                        self.importRevision += 1
                    }
                }
                self.pendingImport = false
            }
        }
    }
    private func checkSpike(_ result:TokenLedger) {
        let defaults = UserDefaults.standard
        let now = Date()
        let start = Calendar.current.startOfDay(for:now)
        guard defaults.bool(forKey:"usageSpike"), defaults.object(forKey:"usageLastSpike") as? Date != start,
              let previous = UsageInsights.previous(.today,now:now) else { return }
        var before = 0, current = 0
        for e in result.events where e.date <= now {
            if e.date >= start { current += e.counts.total }
            else if e.date >= previous.start && e.date < previous.end { before += e.counts.total }
        }
        guard before > 0, current >= 1_000_000, current/2 >= before else { return }
        defaults.set(start,forKey:"usageLastSpike")
        SystemNotifier.notify(title:"MacLens · Token 管理",body:"今日 Token 用量已达昨日同期两倍。")
    }
    func clear() {
        reader = TokenLedger.Reader()
        includeTools = false
        importStatus = ""
        pendingImport = false
        imports = []
        ledger = nil
        scanning = false
        priceKey = ""
    }
    func cost(_ key: String, _ counts: TokenCounts) -> ClosedRange<Double>? {
        Self.cost(key,counts,prices:prices)
    }
    static func cost(_ key:String,_ counts:TokenCounts,prices:[String:[String]]) -> ClosedRange<Double>? {
        guard !key.hasSuffix(" · 未知模型") else { return nil }
        if prices[key] == nil {
            return APIProvider.estimate(key.components(separatedBy:" · ").last ?? "", counts)
        }
        let rates = (prices[key] ?? []).compactMap { Double($0.replacingOccurrences(of:",",with:".")) }
        guard rates.allSatisfy({ $0.isFinite && $0 >= 0 }), let value = counts.cost(rates), value.isFinite else { return nil }
        return value...value
    }
    private var todayCache: (revision:Date,start:Date,count:Int)?
    var today: Int {
        guard let ledger else { return 0 }
        let start = TokenLedger.Period.today.start()
        if let cache = todayCache, cache.revision == ledger.updated, cache.start == start { return cache.count }
        let now = Date()
        let count = ledger.events.reduce(0) { $0 + ($1.date >= start && $1.date <= now ? $1.counts.total : 0) }
        todayCache = (ledger.updated,start,count)
        return count
    }
}

struct UsagePanel: View {
    private final class Controls: ObservableObject {
        @Published var snapshot: UsageSnapshot?
        @Published var pricing = false
        @Published var dates = false
        @Published var quotas = false
        @Published var annual = false
        @Published var metric = TrendMetric.total
        @Published var pinned: Int?
    }
    @StateObject private var controls = Controls()
    @ObservedObject var store: TokenStore
    @Binding var overviewPrivacy: Bool
    let openProject:(String)->Void
    let query: String
    let project: String?
    let page: LensPage
    let navigate: (LensPage) -> Void
    var openRecap: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceTrendMotion
    @AppStorage(ModelAward.preference) private var showAwards = true
    @AppStorage("tokenNotation") private var notation = TokenNotation.compact
    @AppStorage("codexQuotaEnabled") private var codexEnabled = false
    @AppStorage("harnessAccountEnabled") private var harnessEnabled = false
    @AppStorage("agyEnabled") private var agyEnabled = false
    @AppStorage("grokQuotaEnabled") private var grokEnabled = false
    private var tools: Bool { page == .tools }
    private var models: Bool { page == .modelUsage }
    private func matches(_ event:TokenEvent) -> Bool {
        (project.map { event.belongs(to:$0) } ?? true) &&
        (query.isEmpty || event.priceKey.localizedCaseInsensitiveContains(query) || APIProvider.identify(event.model)?.rawValue.localizedCaseInsensitiveContains(query) == true || event.cwd.localizedCaseInsensitiveContains(query))
    }
    var body: some View {
        Group {
            if page == .accounts && overviewPrivacy {
                ContentUnavailableView {
                    Label("账户信息已隐藏",systemImage:"eye.slash")
                } description: {
                    Text("隐私模式已覆盖 Token 管理的所有页面。")
                } actions: {
                    Button("关闭隐私模式并查看账户") { overviewPrivacy = false }
                }
            } else if page == .accounts {
                AccountManagement(query:query,navigate:navigate,store:store)
            } else {
                statistics
            }
        }
        .onAppear {
            AccountSync.shared.refreshDue()
            store.ensureLoaded()
        }
        .onReceive(Timer.publish(every:60,on:.main,in:.common).autoconnect()) { _ in
            if page != .accounts && store.ledger != nil && NSApp.isActive { store.scan() }
        }
    }

    private var statistics: some View {
        let now = Date()
        let privacy = overviewPrivacy
        let key = UsageSnapshot.Key(revision:store.ledger?.updated,day:Calendar.current.startOfDay(for:now),
            period:store.period,from:store.rangeActive ? store.from : nil,to:store.rangeActive ? store.to : nil,
            query:query,project:project,overview:page == .usage,group:store.overviewGroup,
            modelFamily:models ? store.group == "模型系列" : nil,modelPrivacy:models && privacy,
            modelAwards:models && showAwards && store.group != "模型系列",prices:store.prices)
        let snapshot = controls.snapshot?.key.sameFilters(as:key) == true ? controls.snapshot : nil
        let filtered = snapshot?.filtered ?? []
        let overview = snapshot?.info
        let exportRows = snapshot?.key != key ? [] : (tools ? filtered.filter{$0.tool == store.tool.rawValue} : filtered)
        return VStack(spacing:0) {
            HStack {
                Group {
                    if store.rangeActive {
                        Button(store.from.formatted(date:.numeric,time:.omitted) + " – " + store.to.formatted(date:.numeric,time:.omitted) + " ×") { store.rangeActive = false }
                    } else {
                    Picker("时间范围",selection:$store.period) {
                        ForEach(TokenLedger.Period.allCases,id: \.self) { Text($0.rawValue) }
                    }.labelsHidden().pickerStyle(.segmented).frame(maxWidth:280)
                    }
                    Button { controls.dates = true } label: { Image(systemName:"calendar") }.help("自定义日期").popover(isPresented:$controls.dates) {
                        VStack {
                            DatePicker("开始",selection:$store.from,in:...store.to,displayedComponents:.date)
                            DatePicker("结束",selection:$store.to,in:store.from...max(Date(),store.from),displayedComponents:.date)
                            Button("查看所选日期") { store.rangeActive = true; controls.dates = false }
                        }.padding()
                    }
                    if page != .usage && !privacy { Button { UsageExport.save(exportRows) } label: { Image(systemName:"square.and.arrow.up") }.disabled(exportRows.isEmpty).help("导出筛选后的 CSV") }
                }
                Spacer()
                Group {
                    Picker("数字格式",selection:$notation) {
                        ForEach(TokenNotation.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                    }.labelsHidden().frame(width:108).help("简写采用千 K、百万 M、十亿 B。悬停查看完整 Token 数。")
                }
                if store.scanning { ProgressView().controlSize(.small) }
                Group {
                    Button {
                        controls.pricing = false
                        overviewPrivacy.toggle()
                    } label: {
                        Label(privacy ? "隐私中" : "隐私",systemImage:privacy ? "eye.slash.fill" : "eye")
                    }.help("隐藏 Token 管理全部页面中的账户、金额、路径与会话，暂停导出")
                    if page == .usage { Menu("更多") {
                        Button("周报卡片",action:openRecap)
                        Button("导出筛选后的 CSV") { UsageExport.save(exportRows) }.disabled(exportRows.isEmpty)
                        Button("导入 API") { store.chooseImports() }.disabled(store.scanning)
                    }.disabled(privacy).fixedSize() }
                }
                Group {
                    if let updated = snapshot?.key.revision {
                        Text("更新于 " + updated.formatted(date:.omitted,time:.shortened))
                            .font(T.Font.caption).foregroundStyle(T.text3).monospacedDigit()
                            .help("点击窗口右上角刷新按钮或按 ⌘R 重新扫描")
                    }
                }
            }.padding(.horizontal,T.Space.page).padding(.vertical,10)
                .background(LensChrome(fallback:.clear))
            if models {
                HStack {
                    Picker("模型范围", selection:$store.group) {
                    ForEach(["已用模型","模型系列"],id:\.self) { Text($0) }
                }.pickerStyle(.segmented).labelsHidden().frame(maxWidth:380)
                    if store.group != "模型系列" {
                        Toggle("趣味称号", isOn:$showAwards).controlSize(.small)
                            .help("专项称号优先，其他模型按用途、排名或用量占比分配角色。悬停查看全部成就。全部时间的趋势按近 7 天与前 7 天同期比较")
                    }
                }.padding(.bottom,10)
            }
            Divider()
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    if page == .usage {
                        if !privacy, let ledger = store.ledger, ledger.errors > 0 || ledger.missingZstd {
                            Label("部分用量日志未能读取，请查看数据来源详情", systemImage: "exclamationmark.triangle")
                                .font(.caption).foregroundStyle(T.amber)
                        }
                        if !privacy && !store.importStatus.isEmpty { Text(store.importStatus).font(.caption).foregroundStyle(T.text2) }
                        if let overview {
                            UsageHeadline(info:overview,period:store.rangeActive ? "所选日期" : store.period.rawValue,editPrices:{ controls.pricing = true },privacy:privacy)
                                .popover(isPresented:$controls.pricing) { PriceEditor(store:store,info:overview,expanded:true).padding().frame(width:510) }
                            ZStack {
                                if let trend = snapshot?.trend { TokenTrendChart(data:trend,notation:notation,store:store,privacy:privacy,linkedSelection:privacy ? nil : $controls.pinned, sharedMetric:$controls.metric)
                                    .id(privacy)
                                    .id("\(store.period)-\(store.rangeActive)-\(store.from)-\(store.to)-\(query)-\(project ?? "")").transition(.opacity) }
                            }.animation(reduceTrendMotion ? nil : .easeOut(duration:0.16),value:store.period)
                        }
                        if !privacy {
                            DisclosureGroup(isExpanded:$controls.quotas) {
                                topMonitorRow.padding(.top,6)
                                accountOverview
                            } label: {
                                Label("额度与重置预告",systemImage:"gauge.with.dots.needle.50percent").font(T.Font.cardTitle)
                                QuotaPreview(codex:codexEnabled,agy:agyEnabled)
                            }.padding(.vertical, 4)
                        }
                    }
                    if store.ledger != nil && snapshot == nil {
                        ProgressView("正在汇总用量…")
                    } else if let ledger = store.ledger, let snapshot {
                        if privacy && !query.isEmpty { Text("已应用搜索筛选 · 内容已隐藏").font(.caption).foregroundStyle(.secondary) }
                        if !privacy, let project { Text(project).font(.caption).textSelection(.enabled) }
                        if tools { toolDetails(ledger,events:filtered) }
                        else if filtered.isEmpty { Text("所选范围内没有匹配的用量记录").font(.headline) }
                        else if models { ModelComparison(snapshot:snapshot,family:store.group == "模型系列",store:store,privacy:privacy).id(privacy) }
                        else if !privacy { summary(snapshot) }
                        if page == .usage {
                            PeriodActivity(events:snapshot.activity,ledger:ledger,store:store,now:now)
                            if !store.rangeActive && store.period == .all {
                                AnnualActivity(events:filtered,store:store,revision:snapshot.key.revision ?? ledger.updated,query:query,project:project,privacy:privacy).id(privacy)
                            } else {
                                DisclosureGroup("年度活动 · 独立于顶部时间范围",isExpanded:$controls.annual) {
                                    if controls.annual { AnnualActivity(events:ledger.events.filter(matches),store:store,revision:ledger.updated,query:query,project:project,privacy:privacy).id(privacy) }
                                }
                            }
                        }

                    } else if store.scanning {
                        ProgressView("正在读取本机用量记录…")
                    } else {
                        ContentUnavailableView {
                            Label("查看本机用量",systemImage:"chart.bar")
                        } description: {
                            Text("读取 Codex、Claude Code、DeepSeek Harness、Antigravity 和 Grok Build 的会话日志。首次使用请点击下方按钮。仅在内存中统计，不上传对话。读取失败时请检查对应日志的访问权限。")
                        } actions: {
                            Button("读取本机记录") { store.loadTools() }.buttonStyle(PrimaryButtonStyle())
                            Text(ProductLimits.quotaVsTokens).font(.caption).foregroundStyle(T.text2)
                        }
                    }
                }.padding(T.Space.page).frame(maxWidth:.infinity,alignment:.leading)
            }.background(T.canvas).id(page)
        }
        .onKeyPress(.escape) {
            guard page == .usage, controls.pinned != nil else { return .ignored }
            controls.pinned = nil
            return .handled
        }
        .onChange(of:privacy) { controls.pinned = nil }
        .onChange(of:key) { old,new in
            if old.period != new.period || old.from != new.from || old.to != new.to ||
                old.query != new.query || old.project != new.project || old.day != new.day ||
                old.overview != new.overview || new.revision == nil { controls.pinned = nil }
        }
        .task(id:key) {
            guard let ledger = store.ledger else { controls.snapshot = nil; return }
            guard controls.snapshot?.key != key else { return }
            if let hit = store.cachedSnapshot(key, now: now) {
                controls.snapshot = hit
                return
            }
            if controls.snapshot?.key.query != key.query && !key.query.isEmpty {
                try? await Task.sleep(nanoseconds:150_000_000)
            }
            guard !Task.isCancelled else { return }
            let end = store.endDate(now)
            let job = Task.detached(priority:.userInitiated) {
                UsageSnapshot(key:key,events:ledger.events,now:now,end:end)
            }
            let result = await withTaskCancellationHandler(operation:{ await job.value },onCancel:{ job.cancel() })
            if !Task.isCancelled {
                if let i = controls.pinned {
                    let bins = result?.trend?.bins ?? []
                    let old = controls.snapshot?.trend?.bins ?? []
                    if !bins.indices.contains(i) || !old.indices.contains(i) || bins[i].tick != old[i].tick {
                        controls.pinned = nil
                    }
                }
                if let result { store.remember(result, now: now) }
                controls.snapshot = result
            }
        }
    }

    @ViewBuilder private var topMonitorRow: some View {
        VStack(alignment:.leading,spacing:12) {
            if agyEnabled || codexEnabled {
                ViewThatFits(in:.horizontal) {
                    HStack(alignment:.top,spacing:12) {
                        subscriptionQuotaCard
                            .frame(minWidth:380,maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                        ResetWatchCard()
                            .frame(minWidth:380,maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                    }
                    .fixedSize(horizontal:false,vertical:true)
                    VStack(alignment:.leading,spacing:12) {
                        subscriptionQuotaCard
                        ResetWatchCard()
                    }
                }
            } else {
                ResetWatchCard()
            }
            if harnessEnabled && grokEnabled {
                ViewThatFits(in:.horizontal) {
                    HStack(alignment:.top,spacing:12) {
                        SurfaceCard(padding:12) {
                            HarnessAccountView(overview:true)
                                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                        }
                        .frame(minWidth:350,maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                        SurfaceCard(padding:12) {
                            GrokQuotaView(overview:true)
                                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                        }
                        .frame(minWidth:350,maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                    }
                    .fixedSize(horizontal:false,vertical:true)
                    VStack(alignment:.leading,spacing:12) {
                        SurfaceCard(padding:12) { HarnessAccountView(overview:true) }
                        SurfaceCard(padding:12) { GrokQuotaView(overview:true) }
                    }
                }.controlSize(.small)
            } else if harnessEnabled {
                SurfaceCard(padding:12) { HarnessAccountView(overview:true) }.controlSize(.small)
            } else if grokEnabled {
                SurfaceCard(padding:12) { GrokQuotaView(overview:true) }.controlSize(.small)
            }
        }
    }

    private var subscriptionQuotaCard: some View {
        SurfaceCard(padding:T.Space.card) {
            VStack(alignment:.leading,spacing:10) {
                CardHeader("当前订阅额度", icon:"gauge.with.dots.needle.50percent", color:T.green) {
                    Text("不受时间筛选影响").font(T.Font.caption).foregroundStyle(T.text3)
                }
                if codexEnabled { CodexQuotaView() }
                if codexEnabled && agyEnabled { Divider() }
                if agyEnabled { AntigravityQuotaView(overview:true) }
            }
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .controlSize(.small)
        }
    }

    @ViewBuilder private var accountOverview: some View {
        AccountSummary { navigate(.accounts) }
    }

    @ViewBuilder private func toolDetails(_ ledger:TokenLedger,events:[TokenEvent]) -> some View {
        if !store.includeTools {
            Text("当前只读取了导入文件。").foregroundStyle(T.text2)
            Button("读取本机开发工具日志") { store.loadTools() }.disabled(store.scanning)
        } else {
            let totals = Dictionary(grouping:events,by:\.tool).mapValues { $0.reduce(0){$0+$1.counts.total} }
            ViewThatFits(in:.horizontal) {
                HStack(spacing:10) {
                    ForEach(UsageTool.allCases) { tool in
                        toolCard(tool, total:totals[tool.rawValue])
                            .frame(minWidth:130,maxWidth:.infinity)
                    }
                }
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10),count:3),spacing:10) {
                    ForEach(UsageTool.allCases) { tool in
                        toolCard(tool, total:totals[tool.rawValue])
                    }
                }
            }
            Text("仅显示支持本机用量日志的工具。Gemini 等独立 API 请求可在用量概览导入。").font(.caption).foregroundStyle(T.text2)
            let tool = store.tool
            let rows = events.filter { $0.tool == tool.rawValue }
            HStack {
                Text(tool.rawValue).font(.headline)
                Text("已读 \(ledger.files[tool.rawValue,default:0]) 个日志文件").foregroundStyle(T.text2)
                Spacer()
                if let last = rows.max(by:{$0.date < $1.date}) { Text("最近活动 " + last.date.formatted()).foregroundStyle(T.text2) }
            }
            if tool == .antigravity {
                Text("合并桌面版和 CLI 的本机会话。缓存单独计入，输出已包含思考 Token。记录缺少工作目录，无法按项目归属。").font(.caption).foregroundStyle(T.text2)
            }
            if tool == .grok {
                Text("本机 Token 统计读取 Grok CLI 的 ~/.grok/sessions/**/usage.json，以及 Grok Build 桌面版写入 ~/.grok/agent-host-daemon/daemon.log 的逐轮 Token。每周订阅剩余额度可在「账户管理 → Grok Build」同步查看。").font(.caption).foregroundStyle(T.text2)
            }
            if tool == .harness && ledger.missingZstd {
                Text("未检测到 zstd。安装后刷新即可读取 .jsonl.zstd 文件。").foregroundStyle(T.amber)
            }
            if ledger.errors + ledger.skipped > 0 {
                Text("全部来源有 \(ledger.errors) 项读取失败、\(ledger.skipped) 条记录跳过。").foregroundStyle(T.amber)
            }
            if rows.isEmpty {
                Text("当前范围没有匹配记录，请检查时间、搜索条件或工具日志目录。").foregroundStyle(T.text2)
            } else {
                let sessions = Set(rows.map(\.session)).count
                Text("平均每会话 " + notation.display(rows.reduce(0){$0+$1.counts.total}/max(1,sessions)) + " tokens").foregroundStyle(.secondary)
                toolMetrics(rows)
                TokenTrendChart(data:TokenTrend(rows,period:store.rangeActive ? .all : store.period,customStart:store.rangeActive ? store.from : nil,now:store.endDate(Date())),notation:notation,store:store,privacy:overviewPrivacy)
                    .id(tool)
                if !overviewPrivacy {
                    SurfaceCard(padding:14) {
                        UsageBreakdown(events:rows,dimensions:tool == .antigravity ? ["会话","模型"] : ["工作目录","会话","模型"],openProject:openProject).id(tool)
                    }
                }
            }
            if !overviewPrivacy { DisclosureGroup("本机日志位置") {
                ForEach(tool.roots(home:FileManager.default.homeDirectoryForCurrentUser),id:\.path) { url in
                    Text(url.path).textSelection(.enabled).font(.caption)
                }
                if tool == .grok {
                    Text(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".grok/agent-host-daemon/daemon.log").path)
                        .textSelection(.enabled).font(.caption)
                }
            } }
        }
    }

    private func toolCard(_ tool: UsageTool, total: Int?) -> some View {
        let active = store.tool == tool
        let tint = toolColor(tool.rawValue)
        return Button { store.tool = tool } label: {
            VStack(alignment:.leading,spacing:6) {
                Label(tool.rawValue,systemImage:active ? "checkmark.circle.fill" : "terminal").bold().foregroundStyle(tint)
                Text(total.map { notation.display($0) + " tokens" } ?? "暂无记录")
            }.padding(12).frame(maxWidth:.infinity,alignment:.leading)
            .background(tint.opacity(active ? 0.12 : 0.035),in:RoundedRectangle(cornerRadius:10))
            .overlay(RoundedRectangle(cornerRadius:10).stroke(tint.opacity(active ? 0.8 : 0.15)))
        }.buttonStyle(.plain)
    }

    private func toolMetrics(_ events:[TokenEvent]) -> some View {
        let total = events.reduce(TokenCounts()){$0+$1.counts}
        let sessions = Set(events.map(\.session)).count
        let models = Set(events.map(\.model)).subtracting(["未知模型"]).count
        let items: [(String,Int)] = [
            ("Token 总量",total.total),("会话",sessions),("已用模型",models),
            ("未缓存输入",total.input),("输出",total.output),("缓存读取",total.read),("缓存写入",total.write)
        ]
        return ViewThatFits(in:.horizontal) {
            HStack(alignment:.top,spacing:10) {
                ForEach(items,id:\.0) { label, value in
                    metric(label,value).frame(minWidth:96,maxWidth:.infinity,alignment:.leading)
                }
            }
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10,alignment:.leading),count:4),spacing:10) {
                ForEach(items,id:\.0) { label, value in
                    metric(label,value)
                }
            }
        }
    }
    private func summary(_ snapshot:UsageSnapshot) -> some View {
        let range = store.rangeActive ? "所选日期" : store.period.rawValue
        return LinkedComposition(snapshot:snapshot,metric:controls.metric,range:range,pinned:$controls.pinned,group:$store.overviewGroup,notation:notation,openProject:openProject) { tool in
            store.tool = tool
            navigate(.tools)
        }
    }

    private func tokenNumber(_ count:Int) -> some View {
        Text(notation.display(count)).monospacedDigit().fixedSize()
            .help(count.formatted() + " tokens").accessibilityLabel(count.formatted() + " tokens")
    }

    private func toolColor(_ name: String) -> Color {
        switch UsageTool(rawValue:name) {
        case .codex: return .blue
        case .antigravity: return .purple
        case .harness: return .teal
        case .claude: return .orange
        case .grok: return .indigo
        case nil: return .indigo
        }
    }
    private func metric(_ label: String, _ value: Int) -> some View {
        VStack(alignment:.leading,spacing:3) {
            Text(label).font(.caption).foregroundStyle(T.text2)
            if label == "会话" || label == "已用模型" {
                Text(value.formatted()).monospacedDigit().fontWeight(.medium)
            } else { tokenNumber(value).fontWeight(.medium) }
        }
    }

}

private struct PriceEditor: View {
    static func amount(_ low:Double, _ high:Double) -> String {
        String(format:"$%.6f",low) + (high > low ? String(format:" – $%.6f",high) : "")
    }
    @ObservedObject var store: TokenStore
    let info: UsageInsights
    var expanded = false
    var body: some View {
        let totals = info.totals
        let keys = totals.keys.sorted()
        let key = keys.contains(store.priceKey) ? store.priceKey : keys.first ?? ""
        let quotes = info.quotes
        let costs = quotes.values
        let amount = Self.amount(info.low,info.high)
        DisclosureGroup(isExpanded:expanded ? .constant(true) : $store.priceExpanded) {
            VStack(alignment:.leading,spacing:8) {
                Text("美元 / 百万 Token · 仅作 API 参考，不代表订阅费用或实际账单。单价保存在本机。")
                Picker("模型",selection:Binding(get:{key},set:{store.priceKey = $0})) {
                    ForEach(keys,id:\.self) { Text($0) }
                }
                if let quote = quotes[key] {
                    Text((store.prices[key] == nil ? "内置参考价" : "自定义单价") + " · " + Self.amount(quote.lowerBound,quote.upperBound))
                    if store.prices[key] == nil {
                        Text("按 2026-12 官方标准价估算（含 OpenAI、Claude、Gemini、DeepSeek、Grok）。DeepSeek 显示低峰至高峰区间；Claude 缓存写入按 5 分钟 TTL 估算；长上下文阶梯模型按单次输入计算。代理价格可能不同。").foregroundStyle(T.text2)
                    }
                }
                ForEach(0..<4,id:\.self) { i in
                    HStack {
                        Text(["未缓存输入","输出","缓存读取","缓存写入"][i])
                        Spacer()
                        TextField("自定义",text:Binding(get:{ store.prices[key]?[safeRate:i] ?? "" },set:{ value in
                            var rates = store.prices[key] ?? []
                            if rates.count != 4 { rates = Array(repeating:"",count:4) }
                            rates[i] = value
                            store.prices[key] = rates
                        })).frame(width:105).disabled(key.hasSuffix(" · 未知模型"))
                    }
                }
                Text("自定义时请填齐四项，免费项填 0。已计价 \(costs.count) / \(keys.count) 个模型。")
                ForEach(keys.filter { quotes[$0] == nil }, id: \.self) { missing in
                    Button {
                        store.priceKey = missing
                    } label: {
                        HStack {
                            Text("未计价 · " + missing).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text((totals[missing]?.total ?? 0).formatted() + " tokens")
                        }
                    }.buttonStyle(.plain).foregroundStyle(T.amber)
                }
                if key.hasSuffix(" · 未知模型") {
                    Text("日志缺少模型标识，仅统计用量，不套用其他模型的价格。")
                }
                Button("清除此模型单价") { store.prices.removeValue(forKey:key) }
            }.font(.caption).padding(.top,8)
        } label: {
            Text(costs.isEmpty ? "参考成本 · 设置单价" : "参考成本 " + amount + (costs.count < keys.count ? "（部分模型）" : ""))
        }
    }
}

private extension Array where Element == String {
    subscript(safeRate i: Int) -> String? { indices.contains(i) ? self[i] : nil }
}

struct AvailableModels: View {
    @ObservedObject private var sync = AccountSync.shared
    let query: String
    let manage: () -> Void
    var body: some View {
        let accounts = sync.accounts.filter { !$0.billing }
        VStack(alignment:.leading,spacing:12) {
            Text("按已绑定的 API 密钥列出可访问模型，独立于本机用量和时间范围。").font(.caption).foregroundStyle(T.text2)
            if accounts.isEmpty {
                Text("尚未绑定模型查询密钥")
                Button("添加 API 密钥",action:manage)
            }
            ForEach(accounts) { account in
                let report = sync.reports[account.id]
                let rows = (report?.models ?? []).filter { query.isEmpty || $0.id.localizedCaseInsensitiveContains(query) || ($0.display_name ?? "").localizedCaseInsensitiveContains(query) }
                HStack {
                    Text(account.vendor.rawValue + " · " + account.name).font(.headline)
                    Spacer()
                    Button("刷新") { sync.refresh(account) }.disabled(sync.busy.contains(account.id))
                }
                if sync.failures[account.id] != nil { Text("同步失败，请在账户管理核对。").foregroundStyle(T.amber) }
                if let warning = report?.warning { Text(warning).foregroundStyle(T.amber) }
                if let report {
                    Text("匹配 \(rows.count) / \(report.models.count) · " + report.date.formatted()).font(.caption)
                    LazyVStack(alignment:.leading,spacing:8) {
                        ForEach(rows) { model in Text(model.id).textSelection(.enabled) }
                    }
                }
                Divider()
            }
        }
    }
}

private struct QuotaPreview: View {
    let codex, agy: Bool
    @ObservedObject private var state = QuotaState.shared
    @ObservedObject private var gravity = AntigravityState.shared
    @ObservedObject private var watch = ResetWatch.shared
    var body: some View {
        TimelineView(.periodic(from:.now,by:60)) { clock in
            HStack {
                if codex, let quota = state.quota {
                    minimum("Codex",quota.windows.compactMap { w -> (String,Double)? in
                        if let reset = w.resetsAt, Date(timeIntervalSince1970:reset) <= clock.date { return nil }
                        return (w.title,(100-w.usedPercent)/100)
                    })
                }
                if agy, let report = gravity.report {
                    minimum("Antigravity",report.groups.flatMap { group in group.buckets.compactMap { b -> (String,Double)? in
                        if let reset = b.reset, reset <= clock.date { return nil }
                        return b.fraction.map { (group.title + " " + b.label,$0) }
                    } })
                }
                ForEach(OfficialReset.Person.watched,id:\.handle) { person in
                    let status = OfficialReset.Forecast.status(watch.latest(person,now:clock.date),now:clock.date)
                    switch status {
                    case .timed(let date,let deadline):
                        Text(person.product + " " + date.formatted(.dateTime.month().day().hour().minute()) + (deadline ? " 前重置" : " 左右重置")).foregroundStyle(.blue)
                    case .pending: Text(person.product + " 已发预告").foregroundStyle(.blue)
                    case .running: Text(person.product + " 正在重置").foregroundStyle(.purple)
                    default: EmptyView()
                    }
                }
            }.font(.caption)
        }
    }

    @ViewBuilder private func minimum(_ title:String,_ values:[(String,Double)]) -> some View {
        if let (label,n) = values.min(by:{ $0.1 < $1.1 }) {
            Text(title + " · " + label + " 剩余 " + n.formatted(.percent.precision(.fractionLength(0...1))))
                .foregroundStyle(n <= 0.1 ? Color.red : n <= 0.3 ? Color.orange : Color.secondary)
        }
    }
}

struct UsageSources: View {
    @ObservedObject var store: TokenStore
    let ledger: TokenLedger
    @AppStorage("codexQuotaEnabled") private var codexEnabled = false
    private func windowDescription(_ index: Int) -> String {
        let window = ledger.windows[index]
        let minutes = window.window_minutes ?? 0
        let title: String
        if minutes == 0 { title = "窗口 \(index + 1)" }
        else if minutes % 60 == 0 { title = "\(minutes / 60) 小时" }
        else { title = "\(minutes) 分钟" }
        var result = "\(title) · 已用 \(window.used_percent.formatted())%"
        if let timestamp = window.resets_at {
            let reset = Date(timeIntervalSince1970: timestamp)
            result += reset < Date() ? " · 已过重置时间 " : " · 重置 "
            result += reset.formatted()
        }
        return result
    }

    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            Divider()
            if !codexEnabled, let date = ledger.quotaDate {
                Text("Codex 额度快照 · 全局").font(.headline)
                Text(date.formatted()).foregroundStyle(T.text2)
                ForEach(ledger.windows.indices,id:\.self) { i in
                    Text(windowDescription(i))
                }
                Text("来自最近一次本地记录，可能与账户当前额度不同。").foregroundStyle(T.text2)
            }
            if !store.imports.isEmpty {
                Text("API 导入 · \(store.imports.count) 个文件 · \(ledger.files["API",default:0]) 个独立请求")
                Text("仅导入文件之间按请求 ID 去重。与工具日志重叠的请求可能重复计入。").foregroundStyle(T.amber)
                Button("移除全部导入") { store.removeImports() }.disabled(store.scanning)
            }
            if !store.includeTools { Button("同时读取 Codex、Claude Code、DeepSeek Harness、Antigravity 和 Grok Build 日志") { store.loadTools() }.disabled(store.scanning) }
            Text(UsageTool.allCases.map { $0.rawValue + " " + String(ledger.files[$0.rawValue,default:0]) + " 个文件" }.joined(separator:" · "))
            if ledger.missingZstd { Text("未发现 zstd，已跳过 Harness 压缩日志。").foregroundStyle(T.amber) }
            Text("仅统计本机可读记录。按本地日期归类，缓存已计入总数。工作目录取自日志，可能与项目根目录不同。").foregroundStyle(T.text2)
            if ledger.errors + ledger.skipped > 0 {
                let details = (UsageTool.allCases.map(\.rawValue) + ["API"]).compactMap { name -> String? in
                    let err = ledger.errorsByTool[name, default: 0]
                    let skip = ledger.skippedByTool[name, default: 0]
                    guard err + skip > 0 else { return nil }
                    var parts = [String]()
                    if err > 0 { parts.append("失败 \(err)") }
                    if skip > 0 { parts.append("跳过 \(skip)") }
                    return "\(name)（" + parts.joined(separator: "，") + "）"
                }
                Text("读取失败 \(ledger.errors) 项，跳过 \(ledger.skipped) 条记录" + (details.isEmpty ? "" : " · " + details.joined(separator: " · "))).foregroundStyle(T.amber)
            }
            Button("清除内存统计") { store.clear() }.help("保留原始日志和自定义单价，停止自动刷新")
        }.font(.caption)
    }
}

struct UsageCoverageCard: View {
    @ObservedObject var store: TokenStore
    @AppStorage("codexQuotaEnabled") private var codexEnabled = false
    @AppStorage("harnessAccountEnabled") private var harnessEnabled = false
    @AppStorage("agyEnabled") private var agyEnabled = false
    @AppStorage("grokQuotaEnabled") private var grokEnabled = false
    @AppStorage("claudeStatusEnabled") private var claudeEnabled = false

    var body: some View {
        let events = Dictionary(grouping: store.ledger?.events ?? [], by: \.tool).mapValues(\.count)
        let rows = UsageCoverage.rows(
            files: store.ledger?.files ?? [:],
            eventsByTool: events,
            includeTools: store.includeTools && store.ledger != nil,
            quotaEnabled: [
                "Codex": codexEnabled,
                "Claude Code": claudeEnabled,
                "DeepSeek Harness": harnessEnabled,
                "Antigravity": agyEnabled,
                "Grok Build": grokEnabled
            ]
        )
        SurfaceCard(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("用量覆盖").font(.headline)
                    Spacer()
                    Button(store.ledger == nil || !store.includeTools ? "读取本机用量" : "刷新") {
                        store.loadTools()
                    }.disabled(store.scanning)
                }
                Text("全部本机记录 · 不受概览时间筛选影响").font(.caption).foregroundStyle(T.text2)
                ForEach(rows, id: \.tool) { row in
                    HStack(alignment: .top) {
                        Text(row.tool).frame(width: 128, alignment: .leading)
                        Text(row.detail)
                            .foregroundStyle(row.status == .counted || row.status == .noProject ? T.text1 : T.text2)
                        Spacer()
                    }
                    .font(.caption)
                }
            }
        }
    }
}
