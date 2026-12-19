import SwiftUI

struct UsageRank: Identifiable {
    let id: String
    let events: [TokenEvent]
    let tokens: Int
    let estimate: ClosedRange<Double>?
    let partial: Bool

    static func group(_ events:[TokenEvent], by group:String, prices:[String:[String]],
                      cost:(String,TokenCounts) -> ClosedRange<Double>?) -> [UsageRank] {
        let buckets = Dictionary(grouping:events) { event -> String in
            switch group {
            case "会话": return event.tool + "\u{0}" + event.session
            case "模型": return event.model.isEmpty ? "未知模型" : event.model
            case "工作目录": return event.cwd.isEmpty ? "未知目录" : event.cwd
            default: return event.tool
            }
        }
        return buckets.map { name, entries in
            let info = UsageInsights(events:entries,period:.all,previous:0,prices:prices,cost:cost)
            return UsageRank(id:name,events:entries,tokens:info.counts.total,
                             estimate:info.quotes.isEmpty ? nil : info.low...info.high,
                             partial:!info.quotes.isEmpty && info.coverage < 1)
        }
    }

    static func sorted(_ rows:[UsageRank], column:String, descending:Bool) -> [UsageRank] {
        rows.sorted { a,b in
            if column == "参考成本" {
                if let x = a.estimate?.upperBound, let y = b.estimate?.upperBound {
                    if x != y { return descending ? x > y : x < y }
                } else if (a.estimate == nil) != (b.estimate == nil) {
                    return a.estimate != nil
                }
            }
            if a.tokens == b.tokens { return a.id < b.id }
            return descending ? a.tokens > b.tokens : a.tokens < b.tokens
        }
    }

    var amount: String {
        guard let range = estimate else { return "—" }
        func usd(_ n:Double) -> String { n > 0 && n < 0.01 ? "<$0.01" : String(format:"$%.2f",n) }
        let low = usd(range.lowerBound), high = usd(range.upperBound)
        return (low == high ? low : low + "–" + high) + (partial ? "*" : "")
    }
}

struct LinkedComposition: View {
    let snapshot: UsageSnapshot
    let metric: TrendMetric
    let range: String
    @Binding var pinned: Int?
    @Binding var group: String
    let notation: TokenNotation
    let openProject: (String) -> Void
    let openTool: (UsageTool) -> Void

    private struct Selection: Equatable {
        let key: UsageSnapshot.Key
        let index: Int?
    }
    private final class Detail: ObservableObject {
        @Published var result: (Selection,[UsageRank])?
    }
    @StateObject private var detail = Detail()

    var body: some View {
        let bins = snapshot.trend?.bins ?? []
        let bin = pinned.flatMap { bins.indices.contains($0) ? bins[$0] : nil }
        let selection = Selection(key:snapshot.key,index:pinned)
        let rows = bin == nil ? snapshot.rows : (detail.result?.0 == selection ? detail.result?.1 : nil)
        return UsageComposition(costMode:metric == .cost,range:range,bin:bin,pinned:$pinned,rows:rows ?? [],loading:rows == nil,
                                group:$group,notation:notation,openProject:openProject,openTool:openTool)
            .task(id:selection) {
                guard let bin else { detail.result = nil; return }
                let prices = selection.key.prices
                let job = Task.detached(priority:.userInitiated) {
                    UsageRank.group(bin.events,by:selection.key.group,prices:prices) {
                        TokenStore.cost($0,$1,prices:prices)
                    }
                }
                let result = await withTaskCancellationHandler(operation:{ await job.value }, onCancel:{ job.cancel() })
                if !Task.isCancelled { detail.result = (selection,result) }
            }
    }
}

private struct UsageComposition: View {
    let costMode: Bool
    let range: String
    let bin: TokenTrend.Bin?
    @Binding var pinned: Int?

    let rows: [UsageRank]
    let loading: Bool
    @Binding var group: String
    let notation: TokenNotation
    let openProject: (String) -> Void
    let openTool: (UsageTool) -> Void
    private final class Options: ObservableObject {
        @Published var column = "Token"
        @Published var descending = true
        @Published var showAll = false
        @Published var limit = 55
        @Published var expanded: String?
    }
    @StateObject private var options = Options()
    private let dimensions = ["工具与 API","模型","工作目录","会话"]

    private func identity(_ name:String) -> AccountIdentity? {
        guard group == dimensions[0] else { return nil }
        switch UsageTool(rawValue:name) {
        case .codex: return .codex
        case .antigravity: return .antigravity
        case .harness: return .deepseek
        case .claude: return .claude
        case .grok: return .grok
        case nil: return nil
        }
    }

    private func tint(_ name:String) -> Color {
        if let app = identity(name) { return app.color }
        let hash = name.utf8.reduce(0) { ($0 * 31 + Int($1)) % 360 }
        return Color(hue:Double(hash)/360,saturation:0.72,brightness:0.82)
    }

    private func sort(_ title:String,_ width:CGFloat) -> some View {
        Button {
            options.descending = options.column == title ? !options.descending : true
            options.column = title
            options.expanded = nil
        } label: {
            HStack(spacing:3) {
                Text(title)
                if options.column == title { Image(systemName:options.descending ? "chevron.down" : "chevron.up") }
            }.frame(width:width,alignment:.trailing).contentShape(Rectangle())
        }.buttonStyle(.plain).help(title == "参考成本" ? "按估算上限排序，未定价项排在最后" : "按"+title+"排序")
    }

    var body: some View {
        let ordered = UsageRank.sorted(rows,column:options.column,descending:options.descending)
        let visible = Array(ordered.prefix(options.showAll ? min(options.limit,ordered.count) : 5))
        let total = max(1,rows.reduce(0) { $0 + $1.tokens })
        let rest = ordered.dropFirst(visible.count).reduce(0) { $0 + $1.tokens }
        return SurfaceCard(padding:16) {
            VStack(alignment:.leading,spacing:11) {
                CardHeader("用量构成 · " + (bin?.label ?? range),icon:"chart.bar.xaxis") {
                    Picker("对比维度",selection:$group) {
                        ForEach(dimensions,id:\.self) { Text($0).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().frame(width:310)
                }
                if let bin {
                    HStack {
                        Text("全部 Token · " + notation.display(bin.total)).monospacedDigit().help(bin.total.formatted())
                        Spacer()
                        Button("恢复" + range + " ×") { pinned = nil }.buttonStyle(.link)
                    }.font(.callout)
                }
                if group == "工作目录", let missing = rows.first(where: { $0.id.isEmpty }), missing.tokens > 0 {
                    Text("未提供目录 · " + (Double(missing.tokens) / Double(total)).formatted(.percent.precision(.fractionLength(1))))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if loading {
                    ProgressView().controlSize(.small)
                } else if rows.isEmpty {
                    Text("该时段暂无用量记录").foregroundStyle(.secondary)
                } else {
                GeometryReader { geo in
                    HStack(spacing:0) {
                        ForEach(visible) { row in
                            tint(row.id).frame(width:geo.size.width * CGFloat(row.tokens)/CGFloat(total))
                                .help((group == "会话" ? sessionTitle(row) : row.id) + " · " + row.tokens.formatted() + " tokens")
                        }
                        if rest > 0 {
                            Color.secondary.opacity(0.35).frame(width:geo.size.width * CGFloat(rest)/CGFloat(total))
                                .help("其余 · " + rest.formatted() + " tokens")
                        }
                    }.clipShape(Capsule())
                }.frame(height:10)
                HStack {
                    Text(group)
                    Spacer()
                    sort("Token",116)
                    sort("用量占比",67)
                    sort("参考成本",140)
                }.font(.caption).foregroundStyle(.secondary)
                ForEach(visible) { row in
                    entry(row,total:total)
                }
                if rows.count > 5 || rows.contains(where: { $0.partial }) {
                    HStack {
                        if rows.count > 5 {
                            if visible.count < rows.count {
                                Button("再显示 \(min(50,rows.count-visible.count)) 项") {
                                    options.limit = visible.count + 50
                                    options.showAll = true
                                }.buttonStyle(.link)
                            }
                            if options.showAll { Button("收起") { options.showAll = false }.buttonStyle(.link) }
                        }
                        Spacer()
                        if rows.contains(where: { $0.partial }) { Text("* 仅含已定价部分").foregroundStyle(.secondary) }
                    }.font(.caption)
                }
            }
                }
        }.onAppear {
            if costMode { options.column = "参考成本" }
        }.onChange(of:costMode) { _, enabled in
            options.column = enabled ? "参考成本" : "Token"
            options.descending = true
        }.onChange(of:pinned) {
            options.showAll = false
            options.expanded = nil
        }.onChange(of:group) { _,_ in
            options.showAll = false
            options.expanded = nil
        }
    }

    private func sessionTitle(_ row:UsageRank) -> String {
        guard let event = row.events.first else { return "未知会话" }
        return event.tool + " · " + (event.session.isEmpty ? "未知会话" : String(event.session.suffix(12)))
    }

    @ViewBuilder private func entry(_ row:UsageRank,total:Int) -> some View {
        let expanded = options.expanded == row.id
        let title = group == "会话" ? sessionTitle(row) : (row.id.isEmpty ? "未知目录" : row.id)
        Button {
            options.expanded = expanded ? nil : row.id
        } label: {
            HStack {
                Image(systemName:expanded ? "chevron.down" : "chevron.right").font(.caption).foregroundStyle(.secondary).frame(width:12)
                Circle().fill(tint(row.id)).frame(width:8,height:8)
                if let app = identity(row.id) { app.icon(size:20) }
                Text(title).lineLimit(1).truncationMode(.middle).help(title)
                Spacer()
                Text(notation.display(row.tokens)).frame(width:116,alignment:.trailing).help(row.tokens.formatted())
                Text((Double(row.tokens)/Double(total)).formatted(.percent.precision(.fractionLength(1))))
                    .foregroundStyle(.secondary).frame(width:67,alignment:.trailing)
                Text(row.amount).frame(width:140,alignment:.trailing).lineLimit(1).minimumScaleFactor(0.7)
            }.monospacedDigit().frame(minHeight:24).contentShape(Rectangle())
        }.buttonStyle(.plain)
        if expanded {
            VStack(alignment:.leading,spacing:8) {
                if group == dimensions[0], let tool = UsageTool(rawValue:row.id) {
                    Button("查看开发工具详情") { openTool(tool) }.buttonStyle(.link)
                }
                UsageBreakdown(events:row.events,dimensions:["工具","模型","工作目录","会话"].filter {
                    $0 != (group == dimensions[0] ? "工具" : group)
                },openProject:openProject)
            }.padding(12).background(Color.secondary.opacity(0.06),in:RoundedRectangle(cornerRadius:8))
        }
    }
}
