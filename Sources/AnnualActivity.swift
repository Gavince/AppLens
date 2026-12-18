import SwiftUI
import Charts

struct ActivityDay: Identifiable {
    let id: Date
    var events: [TokenEvent] = []
    var counts = TokenCounts()
    var low = 0.0
    var high = 0.0
    var priced = 0
    var value = 0.0
    var label: String { id.formatted(.dateTime.month().day()) }
    var detail: String {
        guard counts.total > 0 else { return label + " · 无用量记录" }
        let models = Dictionary(grouping: events, by: \.model).mapValues { $0.reduce(0) { $0 + $1.counts.total } }
        let model = models.max { $0.value < $1.value }?.key ?? ""
        return label + " · " + counts.total.formatted() + " tokens · 缓存读取 " +
            String(format: "%.1f%%", Double(counts.read)*100/Double(counts.total)) + " · " + model
    }
}

struct ActivityYear {
    var days: [ActivityDay] = []
    var offset = 0
    var columns = 53
    var active = 0
    var streak = 0
    var peak = 0.0
    var total = 0.0
    var tokens = 0
    var priced = 0
    var weekly: [Double] = []
    var monthly: [Double] = []
    var longest = 0
    var activeWeeks = Set<Int>()
    var activeMonths = Set<Int>()
    var cumulative: [Double] = []
    var months: [Int:Int] = [:]

    init(events: [TokenEvent], year: Int, tool: String, metric: Int, now: Date = Date(),
         calendar: Calendar = Calendar(identifier: .gregorian),
         prices: [String:[String]] = [:], cost: (String,TokenCounts) -> ClosedRange<Double>?) {
        guard let start = calendar.date(from: DateComponents(year:year,month:1,day:1)),
              let end = calendar.date(byAdding:.year,value:1,to:start) else { return }
        offset = (calendar.component(.weekday,from:start)+5)%7
        columns = (offset + (calendar.dateComponents([.day],from:start,to:end).day ?? 365) + 6)/7
        var dayIndex = 0
        var date = start
        while date < end {
            if calendar.component(.day,from:date) == 1 { months[(dayIndex+offset)/7] = calendar.component(.month,from:date) }
            if date <= now { days.append(ActivityDay(id:date)) }
            guard let next = calendar.date(byAdding:.day,value:1,to:date) else { break }
            dayIndex += 1
            date = next
        }
        for event in events where event.date >= start && event.date < end && event.date <= now && (tool.isEmpty || event.tool == tool) {
            let index = (calendar.ordinality(of:.day,in:.year,for:event.date) ?? 0)-1
            guard days.indices.contains(index) else { continue }
            days[index].events.append(event)
            days[index].counts = days[index].counts + event.counts
        }
        for i in days.indices {
            let counts = days[i].counts
            if metric == 2 {
                let groups = Dictionary(grouping:days[i].events,by: \.priceKey)
                let sums = groups.mapValues { $0.reduce(TokenCounts()) { $0 + $1.counts } }
                let quotes = UsageInsights.quoteGroups(groups,sums:sums,prices:prices,cost:cost)
                for (key,range) in quotes {
                    days[i].low += range.lowerBound
                    days[i].high += range.upperBound
                    days[i].priced += sums[key]?.total ?? 0
                }
            }
            let value = metric == 2 ? days[i].high : Double(metric == 1 ? counts.input + counts.output : counts.total)
            days[i].value = value
            tokens += counts.total
            priced += days[i].priced
            if counts.total > 0 { active += 1; streak += 1 } else { streak = 0 }
            peak = max(peak,value)
            total += value
            cumulative.append(total)
            let week = (i+offset)/7
            if week == weekly.count { weekly.append(0) }
            weekly[week] += value
            let month = calendar.component(.month,from:days[i].id)-1
            if month == monthly.count { monthly.append(0) }
            monthly[month] += value
            longest = max(longest,streak)
            if counts.total > 0 {
                activeWeeks.insert(week)
                activeMonths.insert(month)
            }
        }
    }
}

private final class ActivityControls: ObservableObject {
    @Published var year = Calendar(identifier:.gregorian).component(.year,from:Date())
    @Published var tool = ""
    @Published var mode = 0
    @Published var metric = 0
    @Published var selected: Int?
    @Published var data: ActivityYear?
    @Published var years = Set<Int>()
    @Published var tools: [String] = []
}

struct AnnualActivity: View {
    let events: [TokenEvent]
    let store: TokenStore
    let revision: Date
    let query: String
    let project: String?
    var privacy = false
    @AppStorage("tokenNotation") private var notation = TokenNotation.compact
    @StateObject private var controls = ActivityControls()

    private struct Key: Equatable {
        let revision: Date
        let year, metric: Int
        let tool, query: String
        let project: String?
        let prices: [String:[String]]
    }

    var body: some View {
        let cal = Calendar(identifier:.gregorian)
        let years = controls.years.union([cal.component(.year,from:Date()),controls.year])
        let tools = controls.tools
        let key = Key(revision:revision, year:controls.year, metric:controls.metric, tool:controls.tool,
                      query:query, project:project, prices:store.prices)
        return SurfaceCard(padding:16) {
            VStack(alignment:.leading,spacing:12) {
                ViewThatFits(in:.horizontal) {
                    HStack(spacing:12) {
                        activityTitle
                        filters(years,tools).frame(width:388)
                        Spacer()
                        modes
                    }.frame(minWidth:840)
                    VStack(spacing:7) {
                        HStack { activityTitle; Spacer(); modes }
                        filters(years,tools)
                    }
                }
                if controls.data == nil { ProgressView().frame(maxWidth:.infinity,minHeight:150) }
                else if let data = controls.data, controls.metric == 2 && data.priced == 0 {
                    Text(data.tokens == 0 ? "本年度暂无记录" : "— 暂无可计价记录，请在概览设置单价").foregroundStyle(.secondary)
                } else if let data = controls.data {
                    if controls.mode < 3 {
                        ActivityGrid(data:data, metric:controls.metric, mode:controls.mode, selected:$controls.selected)
                            .id(controls.mode)
                    } else {
                        series(data)
                    }
                    HStack {
                        stat("年度合计", format(data.total))
                        if controls.mode == 1 || controls.mode == 2 {
                            let week = controls.mode == 1
                            let unit = week ? "周" : "月"
                            let values = week ? data.weekly : data.monthly
                            stat("活跃"+unit+"数",String(week ? data.activeWeeks.count : data.activeMonths.count))
                            stat(unit+"均用量", format(data.total / Double(max(1,values.count))))
                            stat("单"+unit+"峰值",format(values.max() ?? 0))
                        } else {
                            stat("活跃天数", String(data.active))
                            stat("连续活跃", String(data.streak) + " 天")
                            stat("最长连续", String(data.longest) + " 天")
                            stat(controls.mode == 3 ? "日均用量" : "单日峰值",format(controls.mode == 3 ? data.total / Double(max(1,data.days.count)) : data.peak))
                        }
                    }
                    Text(controls.metric == 2 ? "按估算上限显示 · 计价覆盖 " + String(format:"%.1f%%",Double(data.priced)*100/Double(max(data.tokens,1))) + " · 未定价部分不计入" : "按本机时间独立统计全年 · 活跃按全部 Token 计算 · 均值含未结束时段")
                        .font(.caption).foregroundStyle(.secondary)
                    if controls.mode == 0, let index = controls.selected, data.days.indices.contains(index) {
                        let day = data.days[index]
                        HStack {
                            Text(privacy ? day.label + " · " + day.counts.total.formatted() + " tokens" : day.detail).font(.callout)
                            Spacer()
                            Button("收起") { controls.selected = nil }
                        }
                        if !day.events.isEmpty {
                            let end = cal.date(byAdding:.day,value:1,to:day.id)!.addingTimeInterval(-0.001)
                            TokenTrendChart(data:TokenTrend(day.events,period:.today,now:min(Date(),end)),notation:notation,chartTitle:day.label + " · 分时 Token",store:store,privacy:privacy)
                                .id(day.id)
                            if !privacy {
                                UsageBreakdown(events:day.events,dimensions:["模型"]).id(day.id)
                            }
                        }
                    }
                }
            }
        }.task(id:key) {
            controls.data = nil
            let source = events
            let job = Task.detached(priority:.userInitiated) { () -> (Set<Int>,[String],ActivityYear)? in
                let calendar = Calendar(identifier:.gregorian)
                var years = Set<Int>()
                var tools = Set<String>()
                for event in source {
                    if Task.isCancelled { return nil }
                    years.insert(calendar.component(.year,from:event.date))
                    tools.insert(event.tool)
                }
                let data = ActivityYear(events:source,year:key.year,tool:key.tool,metric:key.metric,prices:key.prices) {
                    TokenStore.cost($0,$1,prices:key.prices)
                }
                return (years,tools.sorted(),data)
            }
            let result = await withTaskCancellationHandler(operation:{ await job.value },onCancel:{ job.cancel() })
            guard !Task.isCancelled, let (years,tools,data) = result else { return }
            controls.years = years
            controls.tools = tools
            if !key.tool.isEmpty && !tools.contains(key.tool) { controls.tool = ""; return }
            controls.selected = nil
            controls.data = data
        }
    }

    private var activityTitle: some View {
        Label("年度活动",systemImage:"calendar").font(.headline)
    }

    private var modes: some View {
                    Picker("视图",selection:$controls.mode) {
                        Text("每天").tag(0)
                        Text("每周").tag(1)
                        Text("每月").tag(2)
                        Text("累计总量").tag(3)
                    }.labelsHidden().pickerStyle(.segmented).frame(width:280)
    }

    private func filters(_ years:Set<Int>,_ tools:[String]) -> some View {
        HStack {
                    Picker("年份",selection:$controls.year) {
                        ForEach(years.sorted(by:>),id:\.self) { Text(String($0)).tag($0) }
                    }.labelsHidden().frame(width:84)
                    Picker("工具",selection:$controls.tool) {
                        Text("全部工具").tag("")
                        ForEach(tools,id:\.self) { Text($0).tag($0) }
                    }.labelsHidden().frame(maxWidth:158)
                    Spacer()
                    Picker("指标",selection:$controls.metric) {
                        Text("全部 Token").tag(0)
                        Text("非缓存 Token").tag(1)
                        if !privacy { Text("API 等价成本").tag(2) }
                    }.labelsHidden().frame(width:145)
                }.controlSize(.small)
    }

    private func format(_ value: Double) -> String {
        controls.metric == 2 ? String(format:"$%.4f",value) : notation.display(Int(exactly:value.rounded()) ?? Int.max)
    }

    private func stat(_ name:String,_ value:String) -> some View {
        VStack(alignment:.leading,spacing:3) {
            Text(name).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline).monospacedDigit()
        }.frame(maxWidth:.infinity,alignment:.leading)
    }

    private func series(_ data:ActivityYear) -> some View {
        Chart(Array(data.cumulative.indices),id:\.self) { i in
            let date = data.days[i].id
            let value = data.cumulative[i]
            AreaMark(x:.value("日期",date),y:.value("累计",value))
                .foregroundStyle(LinearGradient(colors:[Color.blue.opacity(0.32),.blue.opacity(0.03)],startPoint:.top,endPoint:.bottom))
            LineMark(x:.value("日期",date),y:.value("累计",value)).foregroundStyle(.blue)
            if i == data.days.count - 1 {
                PointMark(x:.value("日期",date),y:.value("累计",value)).foregroundStyle(.blue)
            }
        }.chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                if let v = value.as(Double.self) { AxisValueLabel { Text(format(max(0,v))) } }
            }
        }.chartOverlay { proxy in
            ActivityCurveHover(data:data,proxy:proxy,format:format)
        }.frame(height:140)
    }
}

private final class ActivityHover: ObservableObject {
    @Published var index: Int?
}

private struct ActivityGrid: View {
    let data: ActivityYear
    let metric: Int
    @AppStorage("tokenNotation") private var notation = TokenNotation.compact
    let mode: Int
    @Binding var selected: Int?
    @StateObject private var hover = ActivityHover()
    private let palette: [Color] = [.secondary.opacity(0.10),.blue.opacity(0.22),.blue.opacity(0.52),.blue,Color(red:0.02,green:0.30,blue:0.61)]

    private func caption(_ i:Int) -> String {
        switch mode {
        case 1:
            let first = max(0,i*7-data.offset)
            let last = min(data.days.count-1,i*7+6-data.offset)
            return data.days[first].label + " – " + data.days[last].label
        case 2: return String(i+1)+"月"
        default: return data.days[i].label
        }
    }

    private func amount(_ value:Double) -> String {
        metric == 2 ? String(format:"$%.4f",value) : value.formatted(.number.precision(.fractionLength(0))) + " tokens"
    }

    var body: some View {
        let values = mode == 0 ? data.days.map(\.value) : mode == 1 ? data.weekly : data.monthly
        let peak = values.max() ?? 0
        let rows = [7,1,2][mode]
        let cols = mode == 2 ? 6 : data.columns
        let left: CGFloat = mode == 0 ? 28 : 0
        let h: CGFloat = [19,58,60][mode]
        let offset = mode == 0 ? data.offset : 0
        return VStack(spacing:6) {
            GeometryReader { geo in
                let w = max(1,(geo.size.width-left)/CGFloat(cols))
                let hit: (CGPoint) -> Int? = { p in
                    guard p.x >= left, p.x < geo.size.width, p.y >= 0, p.y < CGFloat(rows)*h else { return nil }
                    let x = Int((p.x-left)/w), y = Int(p.y/h)
                    let i = mode == 2 ? y*cols+x : x*rows+y-offset
                    return values.indices.contains(i) ? i : nil
                }
                Canvas { context, _ in
                    if mode == 0 {
                        for row in [0,2,4] {
                            context.draw(Text(["周一","周三","周五"][row/2]).font(.caption2).foregroundColor(.secondary),
                                         at:CGPoint(x:0,y:(CGFloat(row)+0.5)*h),anchor:.leading)
                        }
                    }
                    for (i,value) in values.enumerated() {
                        let x = mode == 2 ? i%cols : (i+offset)/rows
                        let y = mode == 2 ? i/cols : (i+offset)%rows
                        let box = CGRect(x:left+CGFloat(x)*w,y:CGFloat(y)*h,width:w,height:h)
                        let rect = box.insetBy(dx:min(w*0.1,mode == 2 ? 4 : 2),dy:mode == 2 ? 4 : 1.5)
                        let path = Path(roundedRect:rect,cornerRadius:mode == 2 ? 7 : 4)
                        let level = value > 0 ? max(1,min(4,Int(ceil(sqrt(value/peak)*4)))) : 0
                        context.fill(path,with:.color(palette[level]))
                        if (mode == 0 && selected == i) || hover.index == i {
                            context.stroke(path,with:.color(.primary),lineWidth:1.5)
                        }
                        if mode == 2 {
                            let ink: Color = level >= 3 ? .white : .primary
                            let number = metric == 2 ? String(format:"$%.2f",value) : notation.display(Int(exactly:value) ?? Int.max)
                            context.draw(Text(caption(i)).font(.caption).foregroundColor(ink),at:CGPoint(x:box.midX,y:box.midY-9))
                            context.draw(Text(number).font(.caption.bold()).foregroundColor(ink),in:CGRect(x:rect.minX+2,y:box.midY,width:rect.width-4,height:18))
                        }
                    }
                    if mode != 2 {
                        for (column,month) in data.months where w >= 9 || month%2 == 1 {
                            context.draw(Text(String(month)+"月").font(.caption).foregroundColor(.secondary),
                                         at:CGPoint(x:left+CGFloat(column)*w,y:CGFloat(rows)*h+4),anchor:.topLeading)
                        }
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    var next: Int?
                    if case .active(let p) = phase { next = hit(p) }
                    if next != hover.index { hover.index = next }
                }
                .onTapGesture { p in
                    if mode == 0, let i = hit(p) { selected = selected == i ? nil : i }
                }
                .overlay(alignment:.topLeading) {
                    if let i = hover.index, values.indices.contains(i) {
                        let x = mode == 2 ? i%cols : (i+offset)/rows
                        let y = mode == 2 ? i/cols : (i+offset)%rows
                        VStack(spacing:3) {
                            Text(caption(i)).foregroundStyle(.secondary)
                            Text(amount(values[i])).bold()
                        }.font(.caption).frame(width:178,height:44)
                            .background(.regularMaterial,in:RoundedRectangle(cornerRadius:8))
                            .shadow(color:.black.opacity(0.14),radius:4)
                            .offset(x:max(0,min(geo.size.width-178,left+(CGFloat(x)+0.5)*w-89)),y:CGFloat(y)*h-48)
                            .allowsHitTesting(false)
                    }
                }
            }.frame(height:CGFloat(rows)*h+(mode == 2 ? 0 : 22))
            HStack(spacing:4) {
                Text(["点击日期查看分时用量","周一至周日 · 仅统计所选年份内的日期","按自然月汇总"][mode])
                Spacer()
                Text("少")
                ForEach(palette.indices,id:\.self) { i in RoundedRectangle(cornerRadius:2).fill(palette[i]).frame(width:10,height:10) }
                Text("多")
            }.font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct ActivityCurveHover: View {
    let data: ActivityYear
    let proxy: ChartProxy
    let format: (Double) -> String
    @StateObject private var hover = ActivityHover()

    var body: some View {
        GeometryReader { geo in
            if let anchor = proxy.plotFrame {
                let plot = geo[anchor]
                Rectangle().fill(Color.clear).contentShape(Rectangle())
                    .onContinuousHover { phase in
                        var next: Int?
                        if case .active(let p) = phase, plot.contains(p),
                           let date: Date = proxy.value(atX:p.x-plot.minX) {
                            next = data.days.indices.min {
                                abs(data.days[$0].id.timeIntervalSince(date)) < abs(data.days[$1].id.timeIntervalSince(date))
                            }
                        }
                        if hover.index != next { hover.index = next }
                    }
                if let i = hover.index, data.days.indices.contains(i),
                   let x = proxy.position(forX:data.days[i].id) {
                    Rectangle().fill(.blue.opacity(0.5)).frame(width:1,height:plot.height)
                        .position(x:plot.minX+x,y:plot.midY).allowsHitTesting(false)
                    Text(data.days[i].label + " · 累计 " + format(data.cumulative[i]))
                        .font(.caption.bold()).padding(7)
                        .background(.regularMaterial,in:RoundedRectangle(cornerRadius:7))
                        .position(x:max(95,min(geo.size.width-95,plot.minX+x)),y:plot.minY+16)
                        .allowsHitTesting(false)
                }
            }
        }
    }
}
