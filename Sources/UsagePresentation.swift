import SwiftUI

struct RemainingQuota: View {
    let title: String
    let fraction: Double?
    let reset: Date?
    let now: Date
    var overview = false

    var body: some View {
        HStack(spacing: 8) {
            Text(title).frame(width: 62, alignment: .leading)
            if let reset, reset <= now {
                Label("待刷新", systemImage: "clock.arrow.circlepath").foregroundStyle(.secondary)
            } else if let fraction {
                let low = fraction <= 0.1
                let color: Color = low ? .red : fraction <= 0.3 ? .orange : .green
                if overview {
                    ProgressView(value:fraction).progressViewStyle(.linear).tint(color)
                        .frame(minWidth:44)
                } else {
                    GeometryReader { size in
                        Capsule().fill(Color.secondary.opacity(0.16))
                            .overlay(alignment: .leading) {
                                Capsule().fill(color.gradient)
                                    .frame(width: size.size.width * fraction)
                            }
                    }.frame(minWidth: 44).frame(height: 8).accessibilityHidden(true)
                }
                HStack(spacing: 4) {
                    if low { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(color) }
                    Text("剩余 " + fraction.formatted(.percent.precision(.fractionLength(0...1))))
                        .fontWeight(.semibold).monospacedDigit()
                }.frame(width: 102, alignment: .trailing)
                if let reset {
                    Text(reset.formatted(.dateTime.month().day().hour().minute()) + " 重置")
                        .foregroundStyle(.secondary).frame(width: 135, alignment: .trailing)
                        .help(reset.formatted())
                } else {
                    Text("—")
                        .foregroundStyle(T.text3).frame(width: 135, alignment: .trailing)
                }
            } else {
                Text("暂无数据").foregroundStyle(.secondary)
            }
        }.font(.callout).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct UsageHeadline: View {
    @AppStorage("tokenNotation") private var notation = TokenNotation.compact
    @AppStorage("monthlyCostBudgetUSD") private var monthlyBudgetUSD: Double = 0
    private final class BudgetEditor: ObservableObject {
        @Published var open = false
        @Published var draft = ""
    }
    @StateObject private var budgetUI = BudgetEditor()
    let info: UsageInsights
    private var counts: TokenCounts { info.counts }
    let period: String
    var editPrices: () -> Void = {}

    var privacy = false

    private func metric(_ title:String, _ value:String, _ note:String) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            Text(value).font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.65)
            Text(note).font(.caption).foregroundStyle(.secondary)
        }
    }

    var body: some View {
        SurfaceCard(padding:14) {
            VStack(alignment:.leading,spacing:9) {
                LazyVGrid(columns:[GridItem(.adaptive(minimum:160),alignment:.topLeading)]) {
                    VStack(alignment:.leading,spacing:4) {
                        Label(period + " Token",systemImage:"chart.bar.fill").font(.headline).foregroundStyle(.blue)
                        Text(notation.display(counts.total)).font(.title.bold()).lineLimit(1).minimumScaleFactor(0.6).help(counts.total.formatted())
                        if let comparison = info.comparison {
                            Text(comparison).font(.caption).padding(.horizontal,5).padding(.vertical,2)
                                .background(Color.blue.opacity(0.09),in:Capsule())
                        }
                    }
                    if privacy {
                        metric("非缓存用量",notation.display(counts.input + counts.output),"已隐藏金额")
                    } else {
                        Button(action:editPrices) {
                            metric("API 等价成本估算",info.quotes.isEmpty ? "设置单价" : amount,
                                   "覆盖 " + info.coverage.formatted(.percent.precision(.fractionLength(1))) + " · 非账单")
                        }.buttonStyle(.plain).help("查看计价明细与设置单价")
                    }
                    metric("缓存读取占比",(Double(counts.read)/Double(max(counts.total,1))).formatted(.percent.precision(.fractionLength(1))),
                           privacy ? "按全部 Token 计算" : "非缓存 " + notation.display(counts.input + counts.output))
                    metric("活跃工具 · " + String(info.models) + " 个模型",String(info.tools),"\(info.sessions-info.requests) 个会话 · \(info.requests) 次 API 请求")
                }
                GeometryReader { geo in
                    HStack(spacing:0) {
                        segment(counts.input,.blue,geo.size.width)
                        segment(counts.output,.purple,geo.size.width)
                        segment(counts.read,.teal,geo.size.width)
                        segment(counts.write,.orange,geo.size.width)
                    }
                }.frame(height:6).clipShape(Capsule())
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 10) {
                        item("未缓存输入", counts.input, .blue).frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)
                        item("输出", counts.output, .purple).frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)
                        item("缓存读取", counts.read, .teal).frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)
                        item("缓存写入", counts.write, .orange).frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .leading), count: 2), spacing: 10) {
                        item("未缓存输入", counts.input, .blue)
                        item("输出", counts.output, .purple)
                        item("缓存读取", counts.read, .teal)
                        item("缓存写入", counts.write, .orange)
                    }
                }
                if !privacy {
                    HStack(spacing: 10) {
                        if monthlyBudgetUSD > 0 && period == "本月" {
                            let ratio = info.high / monthlyBudgetUSD
                            let barColor: Color = ratio >= 1.0 ? T.red : (ratio >= 0.8 ? T.amber : T.green)
                            HStack(spacing: 8) {
                                Image(systemName: ratio >= 1.0 ? "exclamationmark.triangle.fill" : "shield.lefthalf.filled")
                                    .foregroundStyle(barColor).font(T.Font.caption)
                                Text("本月预算")
                                    .font(T.Font.caption).foregroundStyle(T.text2)
                                ProgressView(value: min(1.0, max(0, ratio)))
                                    .progressViewStyle(.linear)
                                    .tint(barColor)
                                    .frame(width: 96)
                                Text(String(format: "%.0f%% · 上限 $%.0f", ratio * 100, monthlyBudgetUSD))
                                    .font(T.Font.caption.weight(.medium)).foregroundStyle(ratio >= 0.8 ? barColor : T.text2)
                            }
                        }
                        if let advice = info.costAdvice {
                            Label(advice, systemImage: "lightbulb.fill")
                                .font(T.Font.caption).foregroundStyle(T.amber)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 4)
                        Button(monthlyBudgetUSD > 0 ? String(format: "月预算 $%.0f", monthlyBudgetUSD) : "设置月预算") {
                            budgetUI.draft = monthlyBudgetUSD > 0 ? String(format: "%.0f", monthlyBudgetUSD) : ""
                            budgetUI.open = true
                        }
                        .buttonStyle(.link)
                        .font(T.Font.caption)
                        .popover(isPresented: $budgetUI.open) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("本月 API 等价参考预算 (USD)").font(.headline)
                                Text("达到 80% 时温和预警，达到 100% 时标红提示。留空或填 0 关闭。")
                                    .font(.caption).foregroundStyle(.secondary)
                                HStack {
                                    Text("$")
                                    TextField("例如 200", text: $budgetUI.draft)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(width: 110)
                                    Button("保存") {
                                        let v = Double(budgetUI.draft.trimmingCharacters(in: .whitespaces)) ?? 0
                                        monthlyBudgetUSD = max(0, v)
                                        budgetUI.open = false
                                    }.buttonStyle(.borderedProminent)
                                    if monthlyBudgetUSD > 0 {
                                        Button("关闭") {
                                            monthlyBudgetUSD = 0
                                            budgetUI.open = false
                                        }
                                    }
                                }
                            }.padding(14).frame(width: 300)
                        }
                    }
                    .padding(.top, 2)
                }
            }.monospacedDigit()
        }
    }

    private func segment(_ n:Int,_ color:Color,_ width:CGFloat) -> some View {
        color.frame(width:width * CGFloat(n)/CGFloat(max(1,counts.total)))
            .help(n.formatted() + " · " + (Double(n)/Double(max(1,counts.total))).formatted(.percent))
    }

    private var amount: String {
        func usd(_ n:Double) -> String {
            n > 0 && n < 0.01 ? "<$0.01" : String(format:"$%.2f",n)
        }
        let low = usd(info.low), high = usd(info.high)
        return low == high ? low : low + " – " + high
    }

    private func item(_ label: String, _ count: Int, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(label).foregroundStyle(.secondary)
            }.font(.callout)
            Text(notation.display(count)).help(count.formatted()).font(.title3.weight(.semibold))
        }
    }
}

struct TokenTrendChart: View {
    let data: TokenTrend
    let notation: TokenNotation
    var chartTitle: String? = nil
    var store: TokenStore? = nil
    var privacy = false

    var linkedSelection: Binding<Int?>? = nil
    var sharedMetric: Binding<TrendMetric>? = nil

    private final class MetricChoice: ObservableObject {
        @Published var metric = TrendMetric.total
        @Published var cost: (UUID, TrendValues)?

    }
    @StateObject private var choice = MetricChoice()
    var body: some View {
        let selected = sharedMetric?.wrappedValue ?? choice.metric
        let metric = privacy && selected == .cost ? TrendMetric.total : selected
        let needCost = metric == .cost && choice.cost?.0 != data.revision
        let plot = metric == .cost ? choice.cost?.1 : TrendValues(data,metric:metric) { _ in 0 }
        return Group {
            if !needCost, let plot {
                TrendPlot(data:data,notation:notation,chartTitle:chartTitle,privacy:privacy,
                          canChoose:store != nil,plot:plot,choice:sharedMetric ?? $choice.metric,linkedSelection:linkedSelection)
            } else {
                ProgressView("正在计算分时成本…").frame(maxWidth:.infinity,minHeight:180)
            }
        }.task(id: needCost ? data.revision : nil) {
            guard needCost else { return }
            let prices = store?.prices ?? [:], trend = data
            let job = Task.detached(priority:.userInitiated) {
                TrendValues(trend,metric:.cost) { events in
                    if Task.isCancelled { return 0 }
                    return UsageInsights(events:events,period:.all,previous:0,prices:prices) {
                        TokenStore.cost($0,$1,prices:prices)
                    }.high
                }
            }
            let result = await withTaskCancellationHandler(operation:{ await job.value },onCancel:{ job.cancel() })
            if !Task.isCancelled { choice.cost = (trend.revision,result) }
        }
    }
}

private struct TrendPlot: View {
    let data: TokenTrend
    let notation: TokenNotation
    let chartTitle: String?
    let privacy, canChoose: Bool
    let plot: TrendValues
    @Binding var choice: TrendMetric
    let linkedSelection: Binding<Int?>?
    private var pinned: Int? {
        get { if let linkedSelection { return linkedSelection.wrappedValue }; return cursor.pinned }
        nonmutating set {
            if let linkedSelection { linkedSelection.wrappedValue = newValue }
            else { cursor.pinned = newValue }
        }
    }
    private var metric: TrendMetric { plot.metric }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private final class Cursor: ObservableObject {
        @Published var hover: Int?
        @Published var pinned: Int?
    }
    @StateObject private var cursor = Cursor()
    private var selected: Int? {
        guard let i = pinned ?? cursor.hover, data.bins.indices.contains(i), !data.bins[i].future else { return nil }
        return i
    }

    var body: some View {
        return SurfaceCard(padding:14) {
            VStack(alignment:.leading,spacing:10) {
                CardHeader(chartTitle ?? data.title, icon:"chart.bar.fill", color:T.indigo) {
                    if canChoose {
                        Picker("趋势指标",selection:$choice) {
                            ForEach(TrendMetric.allCases.filter { !privacy || $0 != .cost },id:\.self) { Text($0.rawValue).tag($0) }
                        }.labelsHidden().frame(width:133).controlSize(.small)
                    }
                    if let i = plot.peaks.first {
                        Text((plot.peaks.count > 1 ? "并列峰值 " : "峰值 ") + data.bins[i].label).font(.caption)
                        Text(display(plot.peak,metric)).bold().foregroundStyle(T.indigo)
                    }
                }
                GeometryReader { proxy in
                    let width = max(1, (proxy.size.width - 60) / CGFloat(data.bins.count))
                    let step = max(1, Int(ceil(CGFloat((data.bins.first?.tick.count ?? 2) * 7 + 6) / width)))
                    let unit = plot.step
                    ZStack(alignment: .topLeading) {
                        ForEach(0...4, id: \.self) { i in
                            HStack(spacing: 8) {
                                Text(axis(unit * Double(4-i),metric)).font(.caption).foregroundStyle(.secondary)
                                    .frame(width: 52, alignment: .trailing)
                                Rectangle().fill(Color.secondary.opacity(i == 4 ? 0.32 : 0.15)).frame(height: 1)
                            }.frame(height: 16).offset(y: CGFloat(i)*28)
                        }
                        if plot.average > 0 {
                            Path { path in
                                let y = 120 - 112 * CGFloat(plot.average / (unit*4))
                                path.move(to:CGPoint(x:60,y:y))
                                path.addLine(to:CGPoint(x:proxy.size.width,y:y))
                            }.stroke(Color.indigo.opacity(0.55),style:StrokeStyle(lineWidth:1,dash:[4,4]))
                        }
                        HStack(alignment:.bottom,spacing:0) {
                            ForEach(data.bins.indices, id: \.self) { i in
                                column(i, plot:plot, width:width, scale:unit*4, tick:i % step == 0)
                            }
                        }
                        .frame(height:144,alignment:.bottom)
                        .contentShape(Rectangle())
                        .onContinuousHover { phase in
                            guard case .active(let point) = phase else {
                                if cursor.hover != nil { cursor.hover = nil }
                                return
                            }
                            let i = min(data.bins.count-1,max(0,Int(point.x/width)))
                            if pinned == nil && cursor.hover != i { cursor.hover = i }
                        }
                        .padding(.leading,60)
                    }
                }.frame(height:144)
                .focusable()
                .onKeyPress(keys:[.leftArrow,.rightArrow,.escape]) { key in
                    if key.key == .escape { pinned = nil; return .handled }
                    guard let last = data.bins.lastIndex(where:{!$0.future}) else { return .ignored }
                    let next = pinned.map { $0 + (key.key == .leftArrow ? -1 : 1) } ?? plot.peaks.first ?? 0
                    pinned = min(last,max(0,next))
                    return .handled
                }
                HStack(spacing:6) {
                    Image(systemName:pinned == nil ? "cursorarrow" : "pin.fill")
                    if let i = selected {
                        Text(description(i,plot)).fontWeight(.medium)
                        if pinned != nil {
                            Button("取消固定") { pinned = nil }.buttonStyle(.link)
                        }
                    } else {
                        if let i = plot.peaks.first {
                            let tie = plot.peaks.count > 1 ? "（并列）" : ""
                            let share = (plot.peak/plot.total).formatted(.percent.precision(.fractionLength(1)))
                            Text(data.bins[i].label + " 占" + tie + share)
                        } else { Text(metric == .cost ? "暂无正值估算" : "暂无用量") }
                        Spacer()
                        Text((plot.average > 0 ? "虚线均值 " + display(plot.average,metric) : "") + (metric == .cost ? " · 估算上限，未计未定价项" : linkedSelection == nil ? " · 点击柱形查看明细" : " · 点击柱形筛选下方构成"))
                    }
                }.font(.callout).foregroundStyle(.secondary).frame(height:18)
                if let i = pinned, data.bins.indices.contains(i) {
                    Divider()
                    let rows = data.bins[i].events
                    let c = rows.reduce(TokenCounts()){$0+$1.counts}
                    let breakdown = "未缓存输入 \(notation.display(c.input))   ·   输出 \(notation.display(c.output))   ·   缓存读取 \(notation.display(c.read))   ·   缓存写入 \(notation.display(c.write))"
                    Text(breakdown).font(.callout)
                    if !privacy && linkedSelection == nil {
                        Text("来源明细 · 全部 Token").font(.caption).foregroundStyle(.secondary)
                        UsageBreakdown(events:rows).id(i)
                    }
                }
            }.monospacedDigit()
        }
    }

    private func display(_ n:Double,_ metric:TrendMetric) -> String {
        if metric == .cost { return n > 0 && n < 0.0001 ? "<$0.0001" : String(format:n < 0.1 ? "$%.4f" : "$%.2f",n) }
        return notation.display(Int(exactly:n.rounded()) ?? Int.max)
    }

    private func axis(_ value:Double,_ metric:TrendMetric) -> String {
        if metric == .cost { return "$" + String(format:"%.3g",value) }
        return TokenNotation.compact.display(Int(exactly:value.rounded()) ?? Int.max).replacingOccurrences(of:".00",with:"")
    }

    private func description(_ index:Int,_ plot:TrendValues) -> String {
        let value = plot.values[index]
        let share = plot.total > 0 ? value / plot.total : 0
        let amount = plot.metric == .cost ? display(value,.cost) : value.formatted() + " tokens"
        return data.bins[index].label + "   " + amount + " · 占比 " + share.formatted(.percent.precision(.fractionLength(1)))
    }

    private func column(_ index:Int, plot:TrendValues, width:CGFloat, scale:Double, tick:Bool) -> some View {
        let bin = data.bins[index]
        let value = plot.values[index]
        let active = selected == index
        let peak = plot.peaks.contains(index)
        let color: Color = peak ? .indigo : .teal
        let height = value == 0 ? 0 : max(1,112 * CGFloat(value) / scale)
        let label = display(value,plot.metric)
        return VStack(spacing: 8) {
            ZStack(alignment:.bottom) {
                Color.clear
                UnevenRoundedRectangle(topLeadingRadius:4,topTrailingRadius:4)
                    .fill(color.gradient)
                    .frame(width:min(92,width*0.62),height:height)
                    .opacity(selected == nil || active || peak ? 1 : 0.58)
                    .animation(reduceMotion ? nil : .easeOut(duration:0.12),value:active)
                if !bin.future && ((value > 0 && width >= CGFloat(max(6,label.count)*7+9)) || active) {
                    Text(label).font(.caption.weight(.semibold)).fixedSize()
                        .foregroundStyle(peak ? Color.indigo : Color.primary)
                        .padding(.horizontal,4).padding(.vertical,2)
                        .background(T.layer2,in:RoundedRectangle(cornerRadius:4))
                        .offset(x:active ? edgeOffset(index,width:width,label:label) : 0,y:-height-3)
                }
            }.frame(width:width,height:120)
            Color.clear.frame(width:width,height:16).overlay {
                if tick {
                    Text(bin.tick).font(.caption).fixedSize()
                        .foregroundStyle(bin.future ? Color.secondary.opacity(0.55) : peak ? Color.indigo : Color.secondary)
                }
            }
        }
        .zIndex(active ? 1 : 0)
        .background(active ? color.opacity(0.08) : .clear,in:RoundedRectangle(cornerRadius:6))
        .contentShape(Rectangle())
        .onTapGesture {
            guard !bin.future else { return }
            pinned = pinned == index ? nil : index
        }
        .accessibilityElement(children:.ignore)
        .accessibilityAction { if !bin.future { pinned = pinned == index ? nil : index } }
        .accessibilityLabel(bin.future ? "\(index) 点，尚未到达" : description(index,plot))
    }

    private func edgeOffset(_ index:Int,width:CGFloat,label:String) -> CGFloat {
        let half = CGFloat(label.count * 7 + 10) / 2
        let x = width * (CGFloat(index) + 0.5)
        return max(half-x,min(0,width * CGFloat(data.bins.count)-half-x))
    }
}
