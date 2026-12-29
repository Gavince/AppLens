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
    @AppStorage(ModelAward.preference) private var showAwards = true
    var previous = [String:Int]()
    var night = [String:Int]()
    private final class Controls: ObservableObject {
        @Published var order = 0
        @Published var reverse = false
    }
    @StateObject private var controls = Controls()
    let events:[TokenEvent]
    let family:Bool
    @ObservedObject var store:TokenStore
    @AppStorage("tokenNotation") private var notation = TokenNotation.compact
    var privacy = false
    private var columns: [String] { ["Token 总量","非缓存","缓存读取占比"] + (privacy ? [] : ["估算 USD"]) }
    private struct Row:Identifiable {
        let id:String
        let sources:String
        let info:UsageInsights
        let events:[TokenEvent]
        var metrics:[Double] {
            let c = info.counts
            return [Double(c.total),Double(c.input+c.output),Double(c.read)/Double(max(c.total,1)),info.quotes.isEmpty ? -1 : info.high]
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
    private func titles(_ list: [Row]) -> [String:ModelAward] {
        guard showAwards && !family else { return [:] }
        return ModelAward.assign(list.map { row in
            let info = row.info
            return ModelAward.Sample(name:row.id,total:info.counts.total,previous:previous[row.id] ?? 0,
                records:row.events.count,night:night[row.id] ?? 0,
                projects:privacy ? 0 : Set(row.events.lazy.map(\.cwd).filter { !$0.isEmpty }).count,
                cache:info.cacheReadRatio,cost:privacy || info.coverage < 1 ? nil : info.high)
        })
    }
    var body:some View {
        let list = rows
        let awards = titles(list)
        let total = list.reduce(0) { $0 + $1.info.counts.total }
        return SurfaceCard(padding:14) {
            VStack(alignment:.leading,spacing:12) {
                if let leader = list.first(where: { awards[$0.id]?.title == "首席牛马" }) {
                    let share = Double(leader.info.counts.total) / Double(max(1,total))
                    Label("\(leader.id) 扛下了本期 \(share.formatted(.percent.precision(.fractionLength(1)))) 的 Token", systemImage:"crown.fill")
                        .font(.callout.weight(.medium)).foregroundStyle(.indigo).lineLimit(1)
                }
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
                ForEach(list) { row in
                    Divider()
                    DisclosureGroup {
                        TokenTrendChart(data:TokenTrend(row.events,period:store.rangeActive ? .all : store.period,customStart:store.rangeActive ? store.from : nil,now:store.endDate(Date())),notation:notation,store:store,privacy:privacy)
                        UsageBreakdown(events:row.events,dimensions:privacy ? ["工具"] : ["工具","工作目录","会话"]).id(privacy)
                    } label: {
                        HStack {
                            VStack(alignment:.leading) {
                                HStack(spacing:6) {
                                    Text(row.id).bold().lineLimit(1).truncationMode(.middle).help(row.id)
                                    if let award = awards[row.id] {
                                        Label(award.title,systemImage:award.symbol)
                                            .font(.caption2.weight(.medium)).foregroundStyle(.indigo)
                                            .padding(.horizontal,6).padding(.vertical,2)
                                            .background(.indigo.opacity(0.09),in:Capsule())
                                            .fixedSize().help(award.reason)
                                    }
                                }
                                Text(row.sources).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(notation.display(row.info.counts.total)).frame(width:100,alignment:.trailing)
                            Text(notation.display(row.info.counts.input + row.info.counts.output)).frame(width:100,alignment:.trailing)
                            Text(row.metrics[2].formatted(.percent.precision(.fractionLength(1)))).frame(width:100,alignment:.trailing)
                            if !privacy { Text(row.cost).frame(width:150,alignment:.trailing) }
                        }
                    }
                }
                Text(privacy ? "展开查看趋势和工具" : "展开查看趋势和来源 · 估算按上限排序，— 表示缺少价格，部分计价仅含已知单价。").font(.caption).foregroundStyle(.secondary)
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

struct PeriodActivity: View {
    let events: [TokenEvent]
    let ledger: TokenLedger
    @ObservedObject var store: TokenStore
    let now: Date
    @AppStorage("tokenNotation") private var notation = TokenNotation.compact

    var body: some View {
        let cal = Calendar.current
        let today = !store.rangeActive && store.period == .today
        let start = today ? TokenLedger.Period.week.start(now) : store.rangeActive ? cal.startOfDay(for:store.from) : store.period.start(now)
        let end = store.endDate(now)
        let span = store.rangeActive || today || store.period != .all ? (cal.dateComponents([.day],from:start,to:cal.startOfDay(for:end)).day ?? 0) : 0
        return VStack(alignment:.leading,spacing:8) {
            if ledger.errors + ledger.skipped > 0 || ledger.missingZstd {
                Label("全部来源 · 读取失败 \(ledger.errors) · 跳过 \(ledger.skipped)" + (ledger.missingZstd ? " · 缺少 zstd" : ""),systemImage:"exclamationmark.triangle").foregroundStyle(T.amber)
            }
            if (today || !events.isEmpty) && (store.rangeActive || store.period != .all) {
                SurfaceCard(padding:14) {
                    VStack(alignment:.leading,spacing:10) {
                        if today || (store.rangeActive ? span != 6 && span < 42 : store.period == .month) {
                            Label(today ? "近 7 天活跃情况 · 含今日" : "所选时段 · 每日活动",systemImage:"calendar").font(.headline)
                            calendarGrid(start:start,days:span+1,source:events)
                        } else {
                            Label("所选时段 · 星期与小时分布",systemImage:"clock").font(.headline)
                            hours
                        }
                    }
                }
            }
        }.font(.callout)
    }

    private func dayCell(_ day: Date, count: Int, peak: Double) -> some View {
        let intensity: Double = sqrt(Double(count) / peak)
        let fill: Color = count == 0 ? .secondary.opacity(0.07) : .blue.opacity(0.09 + 0.32 * intensity)
        let label = day.formatted(.dateTime.month(.defaultDigits).day())
        let hint = "\(day.formatted(date: .long, time: .omitted)) · \(count.formatted()) tokens"
        return VStack(spacing: 2) {
            Text(label).font(.caption)
            Text(notation.display(count)).bold().monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }.frame(maxWidth: .infinity).padding(.vertical, 5)
            .background(fill, in: RoundedRectangle(cornerRadius: 6)).help(hint)
    }

    private func hourCell(_ day: Int, _ hour: Int, count: Int, peak: Double) -> some View {
        let intensity: Double = sqrt(Double(count) / peak)
        let fill: Color = count == 0 ? .secondary.opacity(0.08) : .blue.opacity(0.18 + 0.82 * intensity)
        return RoundedRectangle(cornerRadius: 3).fill(fill).frame(height: 16)
            .help("\(hour) 时 · \(count.formatted()) tokens")
            .accessibilityLabel("周\(day+1) \(hour) 时 \(count) tokens")
    }

    private func calendarGrid(start:Date,days:Int,source:[TokenEvent]) -> some View {
        let cal = Calendar.current
        let daily = Dictionary(grouping:source) { cal.startOfDay(for:$0.date) }.mapValues { $0.reduce(0){$0+$1.counts.total} }
        let peak = Double(max(1,daily.values.max() ?? 0))
        let offset = days <= 7 ? 0 : (cal.component(.weekday,from:start)+5)%7
        let dates = (0..<max(0,days)).compactMap { cal.date(byAdding:.day,value:$0,to:start) }
        return LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:5),count:7),spacing:5) {
            if days > 7 {
                ForEach(["一","二","三","四","五","六","日"],id:\.self) { Text("周"+$0).foregroundStyle(.secondary) }
            }
            ForEach(0..<offset,id:\.self) { _ in Color.clear.frame(height:1) }
            ForEach(dates,id:\.self) { day in
                dayCell(day, count: daily[day, default: 0], peak: peak)
            }
        }
    }

    private var hours: some View {
        let cal = Calendar.current
        let groups = Dictionary(grouping:events) { (cal.component(.weekday,from:$0.date)+5)%7*24 + cal.component(.hour,from:$0.date) }
        let totals = groups.mapValues { $0.reduce(0){$0+$1.counts.total} }
        let peak = Double(max(1,totals.values.max() ?? 0))
        return VStack(alignment:.leading,spacing:4) {
            ForEach(0..<7,id:\.self) { day in
                HStack(spacing:4) {
                    Text(["一","二","三","四","五","六","日"][day])
                    ForEach(0..<24,id:\.self) { hour in
                        hourCell(day, hour, count: totals[day * 24 + hour, default: 0], peak: peak)
                    }
                }
            }
            HStack(spacing:4) {
                Text("一").hidden()
                ForEach(0..<24,id:\.self) { hour in Text(hour%3 == 0 ? String(hour) : "").frame(maxWidth:.infinity) }
            }
        }
    }
}
