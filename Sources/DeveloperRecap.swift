import SwiftUI
import AppKit

enum RecapRange: String, CaseIterable, Identifiable {
    case week = "AI 用量周报", month = "AI 用量月报", all = "累计用量"
    var id: Self { self }
    var period: TokenLedger.Period {
        switch self {
        case .week: return .week
        case .month: return .month
        case .all: return .all
        }
    }
    func subtitle(from start: Date, to end: Date) -> String {
        let fmt: Date.FormatStyle = .dateTime.year().month(.twoDigits).day(.twoDigits)
        if self == .all { return "截至 \(end.formatted(fmt))" }
        return "\(start.formatted(fmt)) – \(end.formatted(fmt))"
    }
}

enum RecapTheme: String, CaseIterable, Identifiable {
    case pearl = "珠光白", midnight = "深空蓝", sunset = "日落霞光"
    var id: Self { self }
}

enum RecapLayout: String, CaseIterable, Identifiable {
    case landscape = "横版卡片", portrait = "竖版海报"
    var id: Self { self }
}

struct DeveloperRecapData {
    struct Entry: Identifiable {
        let id: String
        let label: String
        let tokens: Int
        let share: Double
        let color: Color
    }

    struct DayBar: Identifiable {
        let id: Int
        let label: String
        let tokens: Int
        let isPeak: Bool
    }

    struct Persona {
        let title: String
        let icon: String
    }

    struct CodingClock {
        let label: String
        let window: String
        let icon: String
    }

    let range: RecapRange
    let dateSubtitle: String
    let generatedAt: Date
    let chipName: String
    let memoryGB: Int
    let localModelCount: Int
    let totalTokens: Int
    let uncachedTokens: Int
    let cachedReadTokens: Int
    let cacheHitRate: Double
    let estimatedCostLow: Double
    let estimatedCostHigh: Double
    let cacheSavedUSD: Double
    let sessions: Int
    let deltaText: String?
    let deltaPositive: Bool
    let tools: [Entry]
    let projects: [Entry]
    let models: [Entry]
    let dailyBars: [DayBar]
    let peakDayLabel: String?
    let persona: Persona
    let codingClock: CodingClock?
    let hideCost: Bool
    let signature: String

    static func formatUSD(_ value: Double) -> String {
        if value > 0 && value < 0.01 { return "<$0.01" }
        return value.formatted(.currency(code: "USD").precision(.fractionLength(2)))
            .replacingOccurrences(of: "US$", with: "$")
    }

    static func build(
        range: RecapRange,
        store: TokenStore,
        profile: MacProfile,
        localModelCount: Int,
        privacyMode: Bool,
        hideCost: Bool,
        signature: String
    ) -> DeveloperRecapData {
        let now = Date()
        let cal = Calendar.current
        let start = range.period.start(now, calendar: cal)
        let allEvents = store.ledger?.events ?? []
        let events = allEvents.filter { $0.date >= start && $0.date <= now }
        let insights = UsageInsights(
            events: events,
            period: range.period,
            previous: 0,
            prices: store.prices,
            cost: store.cost
        )
        let counts = insights.counts
        let total = max(counts.total, 0)
        let hitRate = total > 0 ? Double(counts.read) / Double(total) : 0

        // Period-over-period delta vs previous equivalent window
        var deltaText: String? = nil
        var deltaPositive = true
        if let prevInterval = UsageInsights.previous(range.period, now: now, calendar: cal) {
            let prevTotal = allEvents.reduce(0) { acc, e in
                acc + (e.date >= prevInterval.start && e.date < prevInterval.end ? e.counts.total : 0)
            }
            if prevTotal > 0 {
                let pct = Double(total - prevTotal) / Double(prevTotal) * 100
                deltaPositive = pct >= 0
                let arrow = pct >= 0 ? "↑" : "↓"
                let periodWord = range == .week ? "前 7 天" : "上月"
                deltaText = String(format: "较%@ %@ %.1f%%", periodWord, arrow, abs(pct))
            }
        }

        // Cache savings in USD
        var saved: Double = 0
        for event in events where event.counts.read > 0 {
            let asCached = event.counts
            var asUncached = asCached
            asUncached.input += asCached.read
            asUncached.read = 0
            if let uncachedRange = store.cost(event.priceKey, asUncached),
               let cachedRange = store.cost(event.priceKey, asCached) {
                saved += max(0, uncachedRange.lowerBound - cachedRange.lowerBound)
            }
        }

        func colorForTool(_ name: String) -> Color {
            switch UsageTool(rawValue: name) {
            case .codex: return Color(nsColor: nsColor(0x2563EB))
            case .antigravity: return Color(nsColor: nsColor(0x8B5CF6))
            case .harness: return Color(nsColor: nsColor(0x0D9488))
            case .claude: return Color(nsColor: nsColor(0xEA580C))
            case .grok: return Color(nsColor: nsColor(0xEC4899))
            case nil: return Color(nsColor: nsColor(0x6366F1))
            }
        }

        let byTool = Dictionary(grouping: events, by: \.tool)
            .map { name, list -> (String, Int) in (name, list.reduce(0) { $0 + $1.counts.total }) }
            .sorted { $0.1 > $1.1 }
            .prefix(5)
            .map { name, tok in
                Entry(id: name, label: name, tokens: tok, share: Double(tok) / Double(max(total, 1)), color: colorForTool(name))
            }

        let maskLabels = ["项目 A", "项目 B", "项目 C"]
        let projectPalette: [Color] = [.blue, .teal, .indigo]
        let byProject = Dictionary(grouping: events.filter { !$0.cwd.isEmpty }, by: \.cwd)
            .map { path, list -> (String, String, Int) in
                let name = URL(fileURLWithPath: path).lastPathComponent
                return (path, name.isEmpty ? path : name, list.reduce(0) { $0 + $1.counts.total })
            }
            .sorted { $0.2 > $1.2 }
            .prefix(3)
            .enumerated()
            .map { idx, item in
                let display = privacyMode ? maskLabels[idx % maskLabels.count] : item.1
                return Entry(id: item.0, label: display, tokens: item.2, share: Double(item.2) / Double(max(total, 1)), color: projectPalette[idx % projectPalette.count])
            }

        let modelPalette: [Color] = [.indigo, .purple, .cyan]
        let byModel = Dictionary(grouping: events.filter { !$0.model.isEmpty && $0.model != "未知模型" }, by: \.model)
            .map { name, list -> (String, Int) in (name, list.reduce(0) { $0 + $1.counts.total }) }
            .sorted { $0.1 > $1.1 }
            .prefix(3)
            .enumerated()
            .map { idx, item in
                Entry(id: item.0, label: item.0, tokens: item.1, share: Double(item.1) / Double(max(total, 1)), color: modelPalette[idx % modelPalette.count])
            }

        // Daily sparkline
        let bucketCount = range == .week ? 7 : range == .month ? cal.component(.day, from: now) : 14
        let todayStart = cal.startOfDay(for: now)
        var sums: [Date: Int] = [:]
        let first = cal.date(byAdding: .day, value: 1 - bucketCount, to: todayStart) ?? todayStart
        for event in events where event.date >= first {
            sums[cal.startOfDay(for: event.date), default: 0] += event.counts.total
        }
        let dayTotals = (0..<bucketCount).map { offset -> (Date, Int) in
            let day = cal.date(byAdding: .day, value: offset, to: first) ?? first
            return (day, sums[day, default: 0])
        }
        let maxDay = dayTotals.map(\.1).max() ?? 0
        let bars: [DayBar] = dayTotals.enumerated().map { idx, pair in
            let lbl = pair.0.formatted(.dateTime.month(.defaultDigits).day(.defaultDigits))
            return DayBar(id: idx, label: lbl, tokens: pair.1, isPeak: maxDay > 0 && pair.1 == maxDay)
        }
        let peakBar = bars.first(where: \.isPeak)
        let peakLabel = peakBar.map { "峰值 \($0.label) · \(TokenNotation.compact.display($0.tokens))" }

        // Coding biological clock (peak 3-hour sliding window across local 24h)
        var hourBuckets = Array(repeating: 0, count: 24)
        for e in events {
            let h = cal.component(.hour, from: e.date)
            if (0..<24).contains(h) { hourBuckets[h] += e.counts.total }
        }
        var bestHour = 0
        var bestWindowSum = 0
        for h in 0..<24 {
            let sum = hourBuckets[h] + hourBuckets[(h + 1) % 24] + hourBuckets[(h + 2) % 24]
            if sum > bestWindowSum {
                bestWindowSum = sum
                bestHour = h
            }
        }
        let codingClock: CodingClock? = bestWindowSum > 0 ? {
            let endHour = (bestHour + 3) % 24
            let window = String(format: "%02d:00–%02d:00", bestHour, endHour)
            switch bestHour {
            case 5..<9:   return CodingClock(label: "清晨引擎", window: window, icon: "sunrise.fill")
            case 9..<14:  return CodingClock(label: "日间构建者", window: window, icon: "sun.max.fill")
            case 14..<19: return CodingClock(label: "午后加速器", window: window, icon: "bolt.circle.fill")
            case 19..<23: return CodingClock(label: "夜航开发者", window: window, icon: "moon.stars.fill")
            default:      return CodingClock(label: "深夜极客", window: window, icon: "sparkles")
            }
        }() : nil

        // Dynamic achievement badge
        let persona: Persona = {
            if total >= 500_000_000 {
                return Persona(title: "算力永动机", icon: "bolt.fill")
            } else if byTool.count >= 4 {
                return Persona(title: "多模型指挥官", icon: "square.grid.2x2.fill")
            } else if hitRate >= 0.90 && total >= 10_000_000 {
                return Persona(title: "缓存架构师", icon: "sparkles")
            } else if localModelCount >= 10 {
                return Persona(title: "本地模型收藏家", icon: "brain.head.profile")
            } else if total > 0 {
                return Persona(title: "AI 创作者", icon: "wand.and.stars")
            } else {
                return Persona(title: "整装待发", icon: "laptopcomputer")
            }
        }()

        let memGB = Int(round(Double(profile.memoryBytes) / (1024 * 1024 * 1024)))
        return DeveloperRecapData(
            range: range,
            dateSubtitle: range.subtitle(from: start, to: now),
            generatedAt: now,
            chipName: profile.chipName.isEmpty ? "Apple Silicon" : profile.chipName,
            memoryGB: memGB,
            localModelCount: localModelCount,
            totalTokens: total,
            uncachedTokens: counts.input + counts.output,
            cachedReadTokens: counts.read,
            cacheHitRate: hitRate,
            estimatedCostLow: insights.low,
            estimatedCostHigh: insights.high,
            cacheSavedUSD: saved,
            sessions: max(0, insights.sessions - insights.requests),
            deltaText: deltaText,
            deltaPositive: deltaPositive,
            tools: Array(byTool),
            projects: Array(byProject),
            models: Array(byModel),
            dailyBars: bars,
            peakDayLabel: peakLabel,
            persona: persona,
            codingClock: codingClock,
            hideCost: hideCost,
            signature: signature.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    var costText: String {
        if estimatedCostLow <= 0 && estimatedCostHigh <= 0 { return "—" }
        let l = Self.formatUSD(estimatedCostLow), h = Self.formatUSD(estimatedCostHigh)
        return l == h ? l : "\(l) – \(h)"
    }

    var plusMonthsEquivalent: Int? {
        guard cacheSavedUSD >= 20 else { return nil }
        return Int((cacheSavedUSD / 20.0).rounded())
    }

    var leaderTitle: String? {
        guard UserDefaults.standard.bool(forKey: ModelAward.preference) || UserDefaults.standard.object(forKey: ModelAward.preference) == nil,
              models.count >= 2, models[1].tokens >= 10000, models[0].tokens > models[1].tokens else { return nil }
        return "首席牛马 · " + models[0].label
    }

    var markdown: String {
        var lines = [
            "# MacLens · \(range.rawValue)",
            "",
            "> \(dateSubtitle)",
            "",
            "- 设备：\(chipName) · \(memoryGB) GB 统一内存 · \(localModelCount) 个本地模型",
            "- Token 总量：\(TokenNotation.compact.display(totalTokens))（\(totalTokens.formatted())）" + (deltaText.map { " · \($0)" } ?? ""),
        ]
        if !hideCost {
            lines.append("- API 等价估算：\(costText)")
        }
        var cacheLine = "- 缓存读取占比：\(cacheHitRate.formatted(.percent.precision(.fractionLength(1))))"
        if !hideCost && cacheSavedUSD >= 0.01 {
            cacheLine += "（约节省 \(Self.formatUSD(cacheSavedUSD))" + (plusMonthsEquivalent.map { "，≈ \($0) 个月 Plus 订阅" } ?? "") + "）"
        }
        lines.append(cacheLine)
        lines.append("- 活跃会话：\(sessions) 次")
        if let clock = codingClock {
            lines.append("- 编码生物钟：\(clock.label)（黄金时段 \(clock.window)）")
        }
        if let peakDayLabel {
            lines.append("- 日消耗峰值：\(peakDayLabel)")
        }
        if !tools.isEmpty {
            lines.append("")
            lines.append("## 工具分布")
            for t in tools {
                lines.append("- \(t.label)：\(TokenNotation.compact.display(t.tokens))（\(t.share.formatted(.percent.precision(.fractionLength(1))))）")
            }
        }
        if !projects.isEmpty {
            lines.append("")
            lines.append("## 最活跃项目")
            for p in projects {
                lines.append("- \(p.label)：\(TokenNotation.compact.display(p.tokens))")
            }
        }
        if let leaderTitle { lines.append("\n**" + leaderTitle + "**") }
        if !models.isEmpty {
            lines.append("")
            lines.append("## 常用模型")
            for m in models {
                lines.append("- \(m.label)：\(TokenNotation.compact.display(m.tokens))")
            }
        }
        lines.append("")
        let sigPart = signature.isEmpty ? "" : " · \(signature)"
        lines.append("_由 MacLens 本机生成\(sigPart) · \(generatedAt.formatted(date: .abbreviated, time: .shortened))_")
        return lines.joined(separator: "\n")
    }
}

struct RecapPosterCard: View {
    let data: DeveloperRecapData
    let theme: RecapTheme
    let layout: RecapLayout

    private var vertical: Bool { layout == .portrait }
    private var ink: Color { theme == .pearl ? Color(nsColor: nsColor(0x12213B)) : .white }
    private var muted: Color { ink.opacity(0.70) }
    private var accent: Color {
        Color(nsColor: nsColor(theme == .pearl ? 0x155FE6 : theme == .midnight ? 0x80CBFF : 0xFFBB88))
    }
    private var rule: some View { Rectangle().fill(ink.opacity(0.14)).frame(height: 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: vertical ? 20 : 16) {
            HStack {
                Label("MacLens", systemImage: "chart.bar.fill").foregroundStyle(accent)
                Text(data.range.rawValue)
                Spacer()
                Text(data.dateSubtitle).font(.system(size: 13)).foregroundStyle(muted)
            }.font(.system(size: 18, weight: .bold))
            rule
            HStack(alignment: .bottom, spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Token 总量").foregroundStyle(muted)
                    Text(TokenNotation.compact.display(data.totalTokens))
                        .font(.system(size: vertical ? 38 : 46, weight: .bold))
                    Text(data.deltaText ?? "\(data.sessions) 次会话").foregroundStyle(accent)
                }
                Spacer(minLength: 0)
                metric("缓存读取占比", data.totalTokens == 0 ? "—" : data.cacheHitRate.formatted(.percent.precision(.fractionLength(1))),
                       "读取 " + TokenNotation.compact.display(data.cachedReadTokens))
                Spacer(minLength: 0)
                if data.hideCost {
                    metric("非缓存用量", TokenNotation.compact.display(data.uncachedTokens), "输入与输出")
                } else {
                    metric("API 等价成本", data.costText, "估算值 · 非实际账单")
                }
            }.frame(height: 96)
            rule
            if vertical {
                trend
                rule
                tools
            } else {
                HStack(alignment: .top, spacing: 28) {
                    trend
                    tools.frame(width: 250)
                }
            }
            rule
            HStack(alignment: .top, spacing: 26) {
                ranking("项目用量", data.projects)
                ranking("模型用量", data.models)
            }
            Spacer(minLength: 0)
            HStack {
                Text("\(data.sessions) 次会话")
                if let clock = data.codingClock { Text("·  高峰时段 " + clock.window) }
                Spacer()
                if let title = data.leaderTitle {
                    Label(title, systemImage:"crown.fill").foregroundStyle(accent).truncationMode(.middle)
                }
                if !data.signature.isEmpty { Text(data.signature) }
            }.foregroundStyle(muted)
        }
        .font(.system(size: 13, weight: .medium)).monospacedDigit()
        .lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(ink)
        .padding(28)
        .frame(width: vertical ? 510 : 760, height: vertical ? 760 : 560)
        .background(LinearGradient(colors: [
            Color(nsColor: nsColor(theme == .pearl ? 0xFFFFFF : theme == .midnight ? 0x0D192F : 0x271932)),
            Color(nsColor: nsColor(theme == .pearl ? 0xF2F6FF : theme == .midnight ? 0x152D49 : 0x58283B))
        ], startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    private func metric(_ label: String, _ value: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(label).foregroundStyle(muted)
            Text(value).font(.system(size: 23, weight: .semibold)).minimumScaleFactor(0.55)
            Text(note).font(.system(size: 12)).foregroundStyle(muted)
        }
    }

    private var trend: some View {
        let peak = data.dailyBars.map(\.tokens).max() ?? 0
        let count = data.dailyBars.count
        return VStack(spacing: 12) {
            HStack {
                Text(data.range == .all ? "近 14 天用量" : "每日用量").bold()
                Spacer()
                Text(data.peakDayLabel ?? "暂无用量").foregroundStyle(accent)
            }
            ZStack(alignment: .bottom) {
                VStack {
                    rule
                    Spacer()
                    rule
                    Spacer()
                    rule
                }.padding(.bottom, 22)
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(data.dailyBars) { bar in
                        VStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(bar.isPeak ? accent : accent.opacity(0.42))
                                .frame(maxWidth: 36)
                                .frame(height: bar.tokens == 0 ? 0 : max(1, 96 * CGFloat(bar.tokens) / CGFloat(max(1, peak))))
                                .padding(.horizontal, 2)
                            Text(bar.label).font(.system(size: 11))
                                .foregroundStyle(bar.isPeak ? accent : muted)
                                .opacity(count <= 8 ? 1 : 0).frame(height: 16)
                        }.frame(maxWidth: .infinity)
                    }
                }
                if count > 8 {
                    HStack {
                        Text(data.dailyBars.first?.label ?? "")
                        Spacer()
                        Text(data.dailyBars[count / 2].label)
                        Spacer()
                        Text(data.dailyBars.last?.label ?? "")
                    }.font(.system(size: 11)).foregroundStyle(muted).frame(height: 16)
                }
            }.frame(height: 118)
        }
    }

    private var tools: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("工具占比 · 前五").bold()
            if data.tools.isEmpty { Text("暂无记录").foregroundStyle(muted) }
            ForEach(data.tools) { tool in
                HStack {
                    Circle().fill(tool.color).frame(width: 8, height: 8)
                    Text(tool.label)
                    Spacer()
                    Text(TokenNotation.compact.display(tool.tokens)).foregroundStyle(muted)
                    Text(tool.share.formatted(.percent.precision(.fractionLength(1))))
                        .frame(width: 54, alignment: .trailing)
                }.frame(height: 17)
            }
        }.frame(maxWidth: .infinity, minHeight: 148, alignment: .topLeading)
    }

    private func ranking(_ title: String, _ entries: [DeveloperRecapData.Entry]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).bold()
            if entries.isEmpty { Text("暂无记录").foregroundStyle(muted) }
            ForEach(Array(entries.prefix(3).enumerated()), id: \.offset) { index, entry in
                HStack {
                    Text("0\(index + 1)").foregroundStyle(accent).font(.caption)
                    Text(entry.label).truncationMode(.middle)
                    Spacer(minLength: 2)
                    Text(TokenNotation.compact.display(entry.tokens)).foregroundStyle(muted).fixedSize()
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private final class RecapSheetState: ObservableObject {
    @Published var range: RecapRange = .week
    @Published var theme: RecapTheme = .pearl
    @Published var layout: RecapLayout = .landscape
    @Published var privacyMode = false
    @Published var hideCost = false
    @Published var signature = UserDefaults.standard.string(forKey: "recapSignature") ?? "" {
        didSet { UserDefaults.standard.set(signature, forKey: "recapSignature") }
    }
    @Published var feedback = ""
}

struct DeveloperRecapSheet: View {
    @ObservedObject var store: TokenStore
    let profile: MacProfile
    let localModelCount: Int
    let dismiss: () -> Void
    @StateObject private var state = RecapSheetState()

    var body: some View {
        let data = DeveloperRecapData.build(
            range: state.range,
            store: store,
            profile: profile,
            localModelCount: localModelCount,
            privacyMode: state.privacyMode,
            hideCost: state.hideCost,
            signature: state.signature
        )
        VStack(spacing: 12) {
            HStack {
                CardHeader("AI 用量报告", icon: "doc.text", color: T.indigo)
                Spacer()
                Button("关闭", action: dismiss).buttonStyle(GhostButtonStyle())
            }

            HStack(spacing: 20) {
                GeometryReader { area in
                    let portrait = state.layout == .portrait
                    let scale = min(area.size.width / (portrait ? 510 : 760), area.size.height / (portrait ? 760 : 560))
                    RecapPosterCard(data: data, theme: state.theme, layout: state.layout)
                        .shadow(color: .black.opacity(0.12), radius: 10, y: 3)
                        .scaleEffect(scale)
                        .position(x: area.size.width / 2, y: area.size.height / 2)
                }
                Divider()
                VStack(alignment: .leading, spacing: 14) {
                    Text("统计周期").bold()
                    Picker("统计周期", selection: $state.range) {
                        Text("近 7 天").tag(RecapRange.week)
                        Text("本月").tag(RecapRange.month)
                        Text("全部").tag(RecapRange.all)
                    }.labelsHidden().pickerStyle(.segmented)
                    Text("画幅").bold()
                    Picker("画幅", selection: $state.layout) {
                        Text("横版").tag(RecapLayout.landscape)
                        Text("竖版").tag(RecapLayout.portrait)
                    }.labelsHidden().pickerStyle(.segmented)
                    Picker("主题", selection: $state.theme) {
                        ForEach(RecapTheme.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Divider()
                    Text("分享设置").bold()
                    Toggle("隐藏项目名", isOn: $state.privacyMode)
                    Toggle("隐藏金额", isOn: $state.hideCost)
                    TextField("署名（选填）", text: $state.signature)
                        .textFieldStyle(.roundedBorder)
                    Spacer()
                }.frame(width: 190)
            }.padding(.vertical, 6)
            Divider()
            HStack(spacing: 10) {
                if !state.feedback.isEmpty {
                    Label(state.feedback, systemImage: "checkmark.circle.fill")
                        .font(T.Font.caption).foregroundStyle(T.green)
                }
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(data.markdown, forType: .string)
                    state.feedback = "已复制 Markdown"
                } label: {
                    Label("复制 Markdown", systemImage: "doc.on.doc")
                }
                .buttonStyle(GhostButtonStyle())

                Button {
                    if let img = renderPoster(data: data, theme: state.theme, layout: state.layout) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.writeObjects([img])
                        state.feedback = "已复制 2x 高清图片，可直接粘贴分享"
                    }
                } label: {
                    Label("复制图片", systemImage: "photo.on.rectangle")
                }
                .buttonStyle(GhostButtonStyle())

                Button {
                    savePoster(data: data, theme: state.theme, layout: state.layout)
                } label: {
                    Label("导出 PNG…", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(20)
        .frame(width: 930, height: 630)
        .background(T.canvas)
        .onAppear {
            if store.ledger == nil { store.loadTools() }
        }
    }

    @MainActor
    private func renderPoster(data: DeveloperRecapData, theme: RecapTheme, layout: RecapLayout) -> NSImage? {
        let renderer = ImageRenderer(content: RecapPosterCard(data: data, theme: theme, layout: layout))
        renderer.scale = 2.0
        return renderer.nsImage
    }

    @MainActor
    private func savePoster(data: DeveloperRecapData, theme: RecapTheme, layout: RecapLayout) {
        guard let image = renderPoster(data: data, theme: theme, layout: layout),
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        let tag = layout == .portrait ? "Portrait" : "Card"
        panel.nameFieldStringValue = "MacLens-Recap-\(state.range.rawValue)-\(tag).png"
        if panel.runModal() == .OK, let url = panel.url {
            try? png.write(to: url, options: .atomic)
            state.feedback = "已保存到 \(url.lastPathComponent)"
        }
    }
}
