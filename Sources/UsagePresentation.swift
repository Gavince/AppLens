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
    let info: UsageInsights
    private var counts: TokenCounts { info.counts }
    let period: String
    var editPrices: () -> Void = {}

    var body: some View {
        SurfaceCard(padding: T.Space.card) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Image(systemName: "chart.bar.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(T.blue)
                            Text(period + " Token 总量").font(T.Font.cardTitle)
                        }
                        Text(notation.display(counts.total)).help(counts.total.formatted()).font(T.Font.hero)
                    }
                    Spacer()
                    VStack(alignment:.trailing,spacing:4) {
                        Text("API 等价成本估算").font(T.Font.cardTitle)
                        if info.quotes.isEmpty {
                            Button("设置模型单价",action:editPrices).buttonStyle(.link)
                        } else {
                            Text(amount).font(.title3.weight(.semibold))
                            Text("计价覆盖 \(info.coverage.formatted(.percent.precision(.fractionLength(1)))) Token · 非实际账单")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                HStack {
                    if let comparison = info.comparison { Text(comparison) }
                    Spacer()
                    Text("缓存读取占比 " + (Double(counts.read) / Double(max(1, counts.total))).formatted(.percent.precision(.fractionLength(1))))
                }.font(.callout).foregroundStyle(.secondary)
                Divider()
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
                Divider()
                HStack(spacing:16) {
                    Text("\(info.sessions-info.requests) 个会话 · \(info.requests) 次 API 请求")
                    Text("\(info.tools) 个活跃工具").help("按开发工具去重，独立 API 请求不计入工具数")
                    Text("\(info.models) 个已知模型").help("按模型标识去重，不含未知模型")
                    Spacer()
                    let uncached = counts.input + counts.output
                    Text("非缓存用量 " + notation.display(uncached))
                        .help("未缓存输入 + 输出 · " + uncached.formatted() + " tokens")
                }.font(.callout).foregroundStyle(.secondary)
            }.monospacedDigit()
        }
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private final class Cursor: ObservableObject {
        @Published var hover: Int?
        @Published var pinned: Int?
    }
    @StateObject private var cursor = Cursor()
    private var selected: Int? {
        guard let i = cursor.pinned ?? cursor.hover, data.bins.indices.contains(i), !data.bins[i].future else { return nil }
        return i
    }

    var body: some View {
        SurfaceCard(padding: T.Space.card) {
            VStack(alignment: .leading, spacing: 14) {
                CardHeader(data.title, icon: "chart.bar.fill", color: T.indigo) {
                    if let peak = data.peaks.first {
                        Text((data.peaks.count > 1 ? "并列峰值 " : "峰值 ") + data.bins[peak].label)
                            .font(T.Font.caption).foregroundStyle(.secondary)
                        Text(notation.display(data.peak) + " tokens").font(T.Font.bodyMedium.weight(.bold))
                            .foregroundStyle(T.indigo).help(data.peak.formatted())
                    }
                }
                GeometryReader { proxy in
                    let width = max(1, (proxy.size.width - 60) / CGFloat(data.bins.count))
                    let step = max(1, Int(ceil(CGFloat((data.bins.first?.tick.count ?? 2) * 7 + 6) / width)))
                    let unit = data.gridStep
                    ZStack(alignment: .topLeading) {
                        ForEach(0...4, id: \.self) { i in
                            HStack(spacing: 8) {
                                Text(axis(unit * Double(4-i))).font(.caption).foregroundStyle(.secondary)
                                    .frame(width: 52, alignment: .trailing)
                                Rectangle().fill(Color.secondary.opacity(i == 4 ? 0.32 : 0.15)).frame(height: 1)
                            }.frame(height: 16).offset(y: CGFloat(i)*35)
                        }
                        HStack(alignment:.bottom,spacing:0) {
                            ForEach(data.bins.indices, id: \.self) { i in
                                column(i, width:width, scale:unit*4, tick:i % step == 0)
                            }
                        }
                        .frame(height:172,alignment:.bottom)
                        .contentShape(Rectangle())
                        .onContinuousHover { phase in
                            guard case .active(let point) = phase else {
                                if cursor.hover != nil { cursor.hover = nil }
                                return
                            }
                            let i = min(data.bins.count-1,max(0,Int(point.x/width)))
                            if cursor.pinned == nil && cursor.hover != i { cursor.hover = i }
                        }
                        .padding(.leading,60)
                    }
                }.frame(height:172)
                .focusable()
                .onKeyPress(keys:[.leftArrow,.rightArrow,.escape]) { key in
                    if key.key == .escape { cursor.pinned = nil; return .handled }
                    guard let last = data.bins.lastIndex(where:{!$0.future}) else { return .ignored }
                    let next = cursor.pinned.map { $0 + (key.key == .leftArrow ? -1 : 1) } ?? data.peaks.first ?? 0
                    cursor.pinned = min(last,max(0,next))
                    return .handled
                }
                HStack(spacing:6) {
                    Image(systemName:cursor.pinned == nil ? "cursorarrow" : "pin.fill")
                    if let i = selected {
                        Text(description(i)).fontWeight(.medium)
                        if cursor.pinned != nil {
                            Button("取消固定") { cursor.pinned = nil }.buttonStyle(.link)
                        }
                    } else {
                        Text("悬停查看用量 · 点击分析来源")
                        Spacer()
                        Text("本机时间 · 含缓存读写")
                    }
                }.font(.callout).foregroundStyle(.secondary).frame(height:18)
                if let i = cursor.pinned, data.bins.indices.contains(i) {
                    Divider()
                    let rows = data.bins[i].events
                    let c = rows.reduce(TokenCounts()){$0+$1.counts}
                    Text("未缓存输入 " + notation.display(c.input) + "   ·   输出 " + notation.display(c.output) + "   ·   缓存读取 " + notation.display(c.read) + "   ·   缓存写入 " + notation.display(c.write)).font(.callout)
                    UsageBreakdown(events:rows).id(i)
                }
            }.monospacedDigit()
        }
    }

    private func axis(_ value: Double) -> String {
        TokenNotation.compact.display(Int(value.rounded())).replacingOccurrences(of:".00",with:"")
    }

    private func description(_ index: Int) -> String {
        let bin = data.bins[index]
        let share = Double(bin.total) / Double(max(1, data.total))
        return bin.label + "   " + bin.total.formatted() + " tokens   ·   占比 " +
            share.formatted(.percent.precision(.fractionLength(1))) +
            (data.peaks.contains(index) ? "   ·   峰值" : "")
    }

    private func column(_ index: Int, width: CGFloat, scale: Double, tick: Bool) -> some View {
        let bin = data.bins[index]
        let active = selected == index
        let peak = data.peaks.contains(index)
        let color: Color = peak ? .indigo : .teal
        let height = bin.total == 0 ? 0 : max(1,140 * CGFloat(bin.total) / scale)
        let label = notation.display(bin.total)
        return VStack(spacing: 8) {
            ZStack(alignment:.bottom) {
                Color.clear
                UnevenRoundedRectangle(topLeadingRadius:4,topTrailingRadius:4)
                    .fill(color.gradient)
                    .frame(width:min(92,width*0.62),height:height)
                    .opacity(selected == nil || active || peak ? 1 : 0.58)
                    .animation(reduceMotion ? nil : .easeOut(duration:0.12),value:active)
                if !bin.future && ((bin.total > 0 && width >= CGFloat(max(6,label.count)*7+9)) || active) {
                    Text(label).font(.caption.weight(.semibold)).fixedSize()
                        .foregroundStyle(peak ? Color.indigo : Color.primary)
                        .padding(.horizontal,4).padding(.vertical,2)
                        .background(T.layer2,in:RoundedRectangle(cornerRadius:4))
                        .offset(x:active ? edgeOffset(index,width:width,label:label) : 0,y:-height-3)
                }
            }.frame(width:width,height:148)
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
            cursor.pinned = cursor.pinned == index ? nil : index
        }
        .accessibilityElement(children:.ignore)
        .accessibilityAction { if !bin.future { cursor.pinned = cursor.pinned == index ? nil : index } }
        .accessibilityLabel(bin.future ? "\(index) 点，尚未到达" : description(index))
    }

    private func edgeOffset(_ index:Int,width:CGFloat,label:String) -> CGFloat {
        let half = CGFloat(label.count * 7 + 10) / 2
        let x = width * (CGFloat(index) + 0.5)
        return max(half-x,min(0,width * CGFloat(data.bins.count)-half-x))
    }
}
