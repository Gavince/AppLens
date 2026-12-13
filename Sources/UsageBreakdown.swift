import SwiftUI

struct UsageBreakdown: View {
    private final class Controls: ObservableObject {
        @Published var selection = 0
        @Published var limit = 8
    }
    @StateObject private var controls = Controls()
    let events: [TokenEvent]
    var dimensions = ["工具","模型","工作目录","会话"]
    var openProject: ((String)->Void)? = nil
    @AppStorage("tokenNotation") private var notation = TokenNotation.compact

    private struct Row: Identifiable {
        let id: String
        let title: String
        let counts: TokenCounts
        let detail: String
    }

    private func rows(_ dimension:String) -> [Row] {
        let groups = Dictionary(grouping:events) { e in
            switch dimension {
            case "工具": return e.tool
            case "模型": return e.model
            case "工作目录": return e.cwd
            default: return e.tool + "\u{0}" + e.session
            }
        }
        return groups.compactMap { key, values in
            guard let last = values.max(by: { $0.date < $1.date }) else { return nil }
            let names = Set(values.map(\.model)).sorted().joined(separator:" / ")
            let session = dimension == "会话"
            let title = session ? last.tool + " · " + String(last.session.suffix(12)) : key.isEmpty ? "未知目录" : key
            let detail = session ? last.date.formatted() + " · " + names + " · " + (last.cwd.isEmpty ? "未知目录" : last.cwd) : ""
            return Row(id:key,title:title,counts:values.reduce(TokenCounts()){$0+$1.counts},detail:detail)
        }.sorted { $0.counts.total == $1.counts.total ? $0.id < $1.id : $0.counts.total > $1.counts.total }
    }

    var body: some View {
        let index = dimensions.indices.contains(controls.selection) ? controls.selection : 0
        let dimension = dimensions.isEmpty ? "工具" : dimensions[index]
        let list = rows(dimension)
        let total = list.reduce(0){$0+$1.counts.total}
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Picker("分析维度",selection:Binding(get:{ index },set:{ controls.selection = $0 })) {
                    ForEach(dimensions.indices,id:\.self) { i in Text(dimensions[i]).tag(i) }
                }.labelsHidden().pickerStyle(.segmented).frame(maxWidth:380)
                Spacer()
                Text("\(list.count) 项 · " + notation.display(total)).foregroundStyle(.secondary)
            }
            ForEach(list.prefix(controls.limit)) { row in
                let share = Double(row.counts.total)/Double(max(1,total))
                VStack(alignment:.leading,spacing:4) {
                    HStack {
                        if dimension == "工作目录", !row.id.isEmpty, let openProject {
                            Button { openProject(row.id) } label: {
                                Label(row.title,systemImage:"folder")
                            }.buttonStyle(.link).help("前往项目透视 · " + row.title)
                        } else { Text(row.title).textSelection(.enabled) }
                        Spacer()
                        Text(notation.display(row.counts.total)).bold().help(row.counts.total.formatted())
                        Text(share.formatted(.percent.precision(.fractionLength(1)))).foregroundStyle(.secondary).frame(width:65,alignment:.trailing)
                    }.lineLimit(1).truncationMode(.middle)
                    if !row.detail.isEmpty { Text(row.detail).lineLimit(1).truncationMode(.middle).help(row.detail).foregroundStyle(.secondary) }
                    ProgressView(value:share).tint(.indigo)
                }
            }
            if list.count > controls.limit { Button("显示更多") { controls.limit += 20 } }
        }.monospacedDigit().onChange(of:controls.selection) { controls.limit = 8 }
    }
}

struct ModelComparison: View {
    private final class Controls: ObservableObject {
        @Published var order = 0
        @Published var reverse = false
    }
    @StateObject private var controls = Controls()
    let events:[TokenEvent]
    let family:Bool
    @ObservedObject var store:TokenStore
    @AppStorage("tokenNotation") private var notation = TokenNotation.compact
    private let columns = ["Token 总量","非缓存","缓存读取占比","估算 USD"]
    private struct Row:Identifiable {
        let id:String
        let sources:String
        let info:UsageInsights
        let events:[TokenEvent]
        var metrics:[Double] {
            let c = info.counts
            return [Double(c.total),Double(c.input+c.output),Double(c.read)/Double(max(c.total,1)),info.quotes.isEmpty ? -1 : info.low]
        }
        var cost:String {
            guard !info.quotes.isEmpty else { return "—" }
            let partial = info.quotes.count < info.totals.count
            let range = info.high > info.low
            return (partial ? "部分 " : "") + String(format:"%.4f",info.low) + (range ? String(format:"–%.4f",info.high) : "")
        }
    }
    private var rows:[Row] {
        Dictionary(grouping:events){family ? TokenEvent.family($0.model) : $0.model}.map { key, group in
            Row(id:key,sources:Set(group.map(\.tool)).sorted().joined(separator:" · "),
                info:UsageInsights(events:group,period:.all,previous:0,prices:store.prices,cost:store.cost),events:group)
        }.sorted {
            let a = $0.metrics[controls.order], b = $1.metrics[controls.order]
            if a == b { return $0.id < $1.id }
            if a < 0 || b < 0 { return a > b }
            return controls.reverse ? a < b : a > b
        }
    }
    var body:some View {
        SurfaceCard(padding:14) {
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Text(family ? "模型系列" : "模型与来源").bold()
                    Spacer()
                    ForEach(columns.indices,id:\.self) { i in
                        Button(columns[i] + (controls.order == i ? (controls.reverse ? " ↑" : " ↓") : "")) {
                            controls.reverse = controls.order == i ? !controls.reverse : false
                            controls.order = i
                        }.buttonStyle(.plain).foregroundStyle(controls.order == i ? Color.indigo : .secondary)
                        .frame(width:i == 3 ? 150 : 100,alignment:.trailing)
                    }
                }
                ForEach(rows) { row in
                    Divider()
                    DisclosureGroup {
                        TokenTrendChart(data:TokenTrend(row.events,period:store.rangeActive ? .all : store.period,customStart:store.rangeActive ? store.from : nil,now:store.endDate(Date())),notation:notation)
                        UsageBreakdown(events:row.events,dimensions:["工具","工作目录","会话"])
                    } label: {
                        HStack {
                            VStack(alignment:.leading) {
                                Text(row.id).bold().lineLimit(1).truncationMode(.middle).help(row.id)
                                Text(row.sources).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(notation.display(row.info.counts.total)).frame(width:100,alignment:.trailing)
                            Text(notation.display(row.info.counts.input + row.info.counts.output)).frame(width:100,alignment:.trailing)
                            Text(row.metrics[2].formatted(.percent.precision(.fractionLength(1)))).frame(width:100,alignment:.trailing)
                            Text(row.cost).frame(width:150,alignment:.trailing)
                        }
                    }
                }
                Text("展开查看趋势和来源 · 估算按下限排序，— 表示缺少价格，部分计价仅含已知单价。").font(.caption).foregroundStyle(.secondary)
            }.monospacedDigit()
        }
    }
}

enum UsageExport {
    @MainActor static func save(_ events:[TokenEvent]) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "MacLens-usage.csv"
        panel.message = "导出用量明细，包含本机工作目录，不含对话和原始会话 ID。"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        DispatchQueue.global(qos:.utility).async {
            var csv = "\u{feff}时间(UTC),工具,模型,工作目录,会话或请求编号,未缓存输入,输出,缓存读取,缓存写入,总量\r\n"
            var ids = [String:Int]()
            for e in events {
                let key = e.tool + "\u{0}" + e.session
                if ids[key] == nil { ids[key] = ids.count+1 }
                let fields = [e.date.ISO8601Format(),e.tool,e.model,e.cwd].map { value -> String in
                    let risky = value.trimmingCharacters(in:.whitespacesAndNewlines).first.map { "=+-@".contains($0) } ?? false
                    return "\"" + (risky ? "'" : "") + value.replacingOccurrences(of:"\"",with:"\"\"") + "\""
                }
                let c = e.counts
                csv += fields.joined(separator:",") + ",\(ids[key]!),\(c.input),\(c.output),\(c.read),\(c.write),\(c.total)\r\n"
            }
            do { try csv.write(to:url,atomically:true,encoding:.utf8) }
            catch { DispatchQueue.main.async { NSApp.presentError(error) } }
        }
    }
}

struct UsageActivity: View {
    let events:[TokenEvent]
    let ledger:TokenLedger
    @AppStorage("usageSpike") private var alerts = false
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            if ledger.errors + ledger.skipped > 0 || ledger.missingZstd {
                Label("全部来源 · 读取失败 \(ledger.errors) · 跳过 \(ledger.skipped)" + (ledger.missingZstd ? " · 缺少 zstd" : ""),systemImage:"exclamationmark.triangle").foregroundStyle(T.amber)
            }
            DisclosureGroup("活跃时间热力图与提醒") {
                let cal = Calendar.current
                let groups = Dictionary(grouping:events) { (cal.component(.weekday,from:$0.date)+5)%7*24 + cal.component(.hour,from:$0.date) }
                let totals = groups.mapValues { $0.reduce(0){$0+$1.counts.total} }
                let peak = Double(max(1,totals.values.max() ?? 0))
                VStack(alignment:.leading,spacing:4) {
                    Text("按本机时间汇总 · 颜色越深，累计 Token 越多").foregroundStyle(.secondary)
                    ForEach(0..<7,id:\.self) { day in
                        HStack(spacing:4) {
                            Text(["一","二","三","四","五","六","日"][day])
                            ForEach(0..<24,id:\.self) { hour in
                                let total = totals[day*24+hour,default:0]
                                RoundedRectangle(cornerRadius:3).fill(total == 0 ? Color.secondary.opacity(0.08) : Color.indigo.opacity(0.18+0.82*sqrt(Double(total)/peak)))
                                    .frame(height:18).help("\(hour) 时 · \(total.formatted()) tokens")
                                    .accessibilityLabel("周\(day+1) \(hour) 时 \(total) tokens")
                            }
                        }
                    }
                    HStack(spacing:4) {
                        Text("一").hidden()
                        ForEach(0..<24,id:\.self) { hour in Text(hour%3 == 0 ? String(hour) : "").frame(maxWidth:.infinity) }
                    }
                    Toggle("扫描时提醒今日用量突增（全部来源，至少 1M 且达到昨日同期两倍，每天一次）",isOn:$alerts)
                }
            }
        }.font(.callout)
    }
}
