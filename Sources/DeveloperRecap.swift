import SwiftUI
import AppKit

enum RecapRange: String, CaseIterable, Identifiable {
    case week = "近 7 天周报", month = "本月复盘", all = "全部战绩"
    var id: Self { self }
    var period: TokenLedger.Period {
        switch self {
        case .week: return .week
        case .month: return .month
        case .all: return .all
        }
    }
    func subtitle(from start: Date, to end: Date) -> String {
        let fmt: Date.FormatStyle = .dateTime.month().day()
        switch self {
        case .week:
            return "\(start.formatted(fmt)) – \(end.formatted(fmt)) · 本机 AI 开发回顾"
        case .month:
            return "\(start.formatted(fmt)) – \(end.formatted(fmt)) · 本月 AI 开发回顾"
        case .all:
            return "截至 \(end.formatted(fmt)) · 本机累计 AI 开发回顾"
        }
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
                let periodWord = range == .week ? "上周" : "上月"
                deltaText = String(format: "%@ %.1f%% vs %@", arrow, abs(pct), periodWord)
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
        let byModel = Dictionary(grouping: events.filter { $0.model != "未知模型" }, by: \.model)
            .map { name, list -> (String, Int) in (name, list.reduce(0) { $0 + $1.counts.total }) }
            .sorted { $0.1 > $1.1 }
            .prefix(3)
            .enumerated()
            .map { idx, item in
                Entry(id: item.0, label: item.0, tokens: item.1, share: Double(item.1) / Double(max(total, 1)), color: modelPalette[idx % modelPalette.count])
            }

        // Daily sparkline
        let bucketCount = range == .week ? 7 : 14
        let todayStart = cal.startOfDay(for: now)
        var dayTotals: [(Date, Int)] = []
        for offset in stride(from: bucketCount - 1, through: 0, by: -1) {
            let day = cal.date(byAdding: .day, value: -offset, to: todayStart) ?? todayStart
            let nextDay = cal.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86400)
            let sum = events.reduce(0) { acc, e in
                acc + (e.date >= day && e.date < nextDay ? e.counts.total : 0)
            }
            dayTotals.append((day, sum))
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

    var markdown: String {
        var lines = [
            "# MacLens · \(range.rawValue)（\(persona.title)）",
            "",
            "> \(dateSubtitle)",
            "",
            "- 设备：\(chipName) · \(memoryGB) GB 统一内存 · \(localModelCount) 个本地模型",
            "- Token 总量：\(TokenNotation.compact.display(totalTokens))（\(totalTokens.formatted())）" + (deltaText.map { " · \($0)" } ?? ""),
        ]
        if !hideCost {
            lines.append("- API 等价估算：\(costText)")
        }
        var cacheLine = "- 缓存命中率：\(cacheHitRate.formatted(.percent.precision(.fractionLength(1))))"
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

    private var isPortrait: Bool { layout == .portrait }
    private var dark: Bool { theme != .pearl }
    private var primaryText: Color { dark ? .white : Color(nsColor: nsColor(0x0F172A)) }
    private var secondaryText: Color { dark ? .white.opacity(0.74) : Color(nsColor: nsColor(0x475569)) }
    private var tertiaryText: Color { dark ? .white.opacity(0.48) : Color(nsColor: nsColor(0x94A3B8)) }
    private var tileFill: Color { dark ? .white.opacity(0.10) : .white.opacity(0.88) }
    private var tileBorder: Color { dark ? .white.opacity(0.16) : Color.black.opacity(0.06) }
    private var badgeAccent: Color {
        switch theme {
        case .pearl: return Color(nsColor: nsColor(0x2563EB))
        case .midnight: return Color(nsColor: nsColor(0x60A5FA))
        case .sunset: return Color(nsColor: nsColor(0xFDE047))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isPortrait ? 14 : 15) {
            // Header
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        Text("MACLENS RECAP")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .tracking(1.6)
                            .foregroundStyle(badgeAccent)
                        HStack(spacing: 4) {
                            Image(systemName: data.persona.icon).font(.system(size: 9.5, weight: .bold))
                            Text(data.persona.title).font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundStyle(dark ? .white : badgeAccent)
                        .padding(.horizontal, 7).padding(.vertical, 2.5)
                        .background(badgeAccent.opacity(dark ? 0.24 : 0.12), in: Capsule())
                    }
                    Text(data.range.rawValue)
                        .font(.system(size: isPortrait ? 24 : 22, weight: .bold, design: .rounded))
                        .foregroundStyle(primaryText)
                    Text(data.dateSubtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(secondaryText)
                }
                Spacer()
                if !isPortrait {
                    hardwareBadge
                }
            }

            // Coding biological clock + optional hardware pill (for portrait)
            if data.codingClock != nil || isPortrait {
                HStack(spacing: 8) {
                    if let clock = data.codingClock {
                        HStack(spacing: 6) {
                            Image(systemName: clock.icon)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(badgeAccent)
                            Text(clock.label)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(primaryText)
                            Text("黄金时段 \(clock.window)")
                                .font(.system(size: 10.5))
                                .foregroundStyle(secondaryText)
                                .monospacedDigit()
                        }
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(tileFill, in: Capsule())
                        .overlay(Capsule().strokeBorder(tileBorder, lineWidth: 0.5))
                    }
                    Spacer(minLength: 0)
                    if isPortrait {
                        Text("\(data.chipName) · \(data.memoryGB)G")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(secondaryText)
                            .padding(.horizontal, 9).padding(.vertical, 6)
                            .background(tileFill, in: Capsule())
                            .overlay(Capsule().strokeBorder(tileBorder, lineWidth: 0.5))
                    }
                }
            }

            // Hero metrics
            HStack(spacing: 12) {
                heroTile(
                    title: "Token 总消耗",
                    value: TokenNotation.compact.display(data.totalTokens),
                    badge: data.deltaText,
                    badgeColor: data.deltaPositive ? Color(nsColor: nsColor(0x10B981)) : Color(nsColor: nsColor(0xF59E0B)),
                    sub: "\(data.sessions) 次会话 · 非缓存 \(TokenNotation.compact.display(data.uncachedTokens))",
                    accent: Color(nsColor: nsColor(0x3B82F6))
                )
                if data.hideCost {
                    heroTile(
                        title: "缓存读取命中率",
                        value: data.cacheHitRate.formatted(.percent.precision(.fractionLength(1))),
                        badge: nil,
                        badgeColor: .clear,
                        sub: "缓存命中 \(TokenNotation.compact.display(data.cachedReadTokens)) · \(data.localModelCount) 本地模型",
                        accent: Color(nsColor: nsColor(0x10B981))
                    )
                } else {
                    let plusHint = data.plusMonthsEquivalent.map { "≈ 省 \($0) 月 Plus" }
                    heroTile(
                        title: "缓存省下成本",
                        value: data.cacheSavedUSD >= 0.01 ? DeveloperRecapData.formatUSD(data.cacheSavedUSD) : "—",
                        badge: plusHint,
                        badgeColor: Color(nsColor: nsColor(0x10B981)),
                        sub: "命中率 \(data.cacheHitRate.formatted(.percent.precision(.fractionLength(1)))) · 等价 \(data.costText)",
                        accent: Color(nsColor: nsColor(0x10B981))
                    )
                }
            }

            // Daily Rhythm Sparkline
            if data.dailyBars.contains(where: { $0.tokens > 0 }) {
                let maxVal = max(1, data.dailyBars.map(\.tokens).max() ?? 1)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("每日算力节奏")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(secondaryText)
                        Spacer()
                        if let peak = data.peakDayLabel {
                            Text(peak)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(badgeAccent)
                                .monospacedDigit()
                        }
                    }
                    HStack(alignment: .bottom, spacing: 5) {
                        ForEach(data.dailyBars) { bar in
                            let ratio = Double(bar.tokens) / Double(maxVal)
                            VStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                    .fill(
                                        bar.isPeak
                                            ? AnyShapeStyle(LinearGradient(colors: [Color(nsColor: nsColor(0x38BDF8)), Color(nsColor: nsColor(0x6366F1))], startPoint: .top, endPoint: .bottom))
                                            : AnyShapeStyle(bar.tokens > 0 ? primaryText.opacity(dark ? 0.30 : 0.16) : primaryText.opacity(dark ? 0.10 : 0.06))
                                    )
                                    .frame(height: bar.tokens > 0 ? max(5, CGFloat(ratio) * 34) : 3)
                                if data.dailyBars.count <= 7 || bar.id % 2 == 0 || bar.isPeak {
                                    Text(bar.label)
                                        .font(.system(size: 8.5, weight: bar.isPeak ? .bold : .regular))
                                        .foregroundStyle(bar.isPeak ? primaryText : tertiaryText)
                                        .monospacedDigit()
                                        .lineLimit(1)
                                } else {
                                    Text(" ").font(.system(size: 8.5))
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: 50, alignment: .bottom)
                }
                .padding(.horizontal, 14).padding(.vertical, 11)
                .background(tileFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(tileBorder, lineWidth: 0.5))
            }

            // Tool distribution
            if !data.tools.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    Text("AI 编程工具分布")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(secondaryText)

                    GeometryReader { geo in
                        HStack(spacing: 2.5) {
                            ForEach(data.tools) { tool in
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(tool.color.gradient)
                                    .frame(width: max(8, (geo.size.width - CGFloat(max(0, data.tools.count - 1)) * 2.5) * CGFloat(tool.share)))
                            }
                        }
                    }
                    .frame(height: 11)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: isPortrait ? 120 : 112), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 6) {
                        ForEach(data.tools) { tool in
                            HStack(spacing: 5) {
                                Circle().fill(tool.color).frame(width: 7, height: 7)
                                Text(tool.label).font(.system(size: 10.5, weight: .medium)).foregroundStyle(primaryText).lineLimit(1)
                                Text(tool.share.formatted(.percent.precision(.fractionLength(0))))
                                    .font(.system(size: 10)).foregroundStyle(secondaryText).monospacedDigit()
                            }
                        }
                    }
                }
                .padding(14)
                .background(tileFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(tileBorder, lineWidth: 0.5))
            }

            // Top Projects & Top Models (stacked in portrait, side-by-side in landscape)
            if isPortrait {
                VStack(spacing: 10) {
                    rankCard(title: "最活跃项目", icon: "folder.fill", color: Color(nsColor: nsColor(0x0EA5E9)), items: data.projects)
                    rankCard(title: "最常用模型", icon: "cpu.fill", color: Color(nsColor: nsColor(0x8B5CF6)), items: data.models)
                }
            } else {
                HStack(alignment: .top, spacing: 12) {
                    rankCard(title: "最活跃项目", icon: "folder.fill", color: Color(nsColor: nsColor(0x0EA5E9)), items: data.projects)
                    rankCard(title: "最常用模型", icon: "cpu.fill", color: Color(nsColor: nsColor(0x8B5CF6)), items: data.models)
                }
            }

            // Footer watermark with real MacLens icon + optional personal signature
            HStack {
                HStack(spacing: 7) {
                    if let appIcon = NSApp.applicationIconImage {
                        Image(nsImage: appIcon)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 17, height: 17)
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                    Text(isPortrait ? "MacLens" : "MacLens · Local-First AI Inspector")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(secondaryText)
                }
                Spacer()
                HStack(spacing: 6) {
                    if !data.signature.isEmpty {
                        Text(data.signature)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(primaryText.opacity(0.85))
                        Text("·").foregroundStyle(tertiaryText)
                    }
                    Text(data.generatedAt.formatted(.dateTime.year().month().day()))
                        .font(.system(size: 10.5))
                        .foregroundStyle(tertiaryText)
                        .monospacedDigit()
                }
            }
            .padding(.top, 2)
        }
        .padding(isPortrait ? 22 : 24)
        .frame(width: isPortrait ? 430 : 540)
        .background { posterBackground }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(dark ? Color.white.opacity(0.18) : Color.black.opacity(0.08), lineWidth: 0.75)
        )
    }

    private var hardwareBadge: some View {
        VStack(alignment: .trailing, spacing: 3) {
            Text(data.chipName)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(primaryText)
            Text("\(data.memoryGB) GB · \(data.localModelCount) 本地模型")
                .font(.system(size: 10.5))
                .foregroundStyle(secondaryText)
                .monospacedDigit()
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(tileFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(tileBorder, lineWidth: 0.5))
    }

    @ViewBuilder private var posterBackground: some View {
        switch theme {
        case .pearl:
            ZStack {
                LinearGradient(
                    colors: [Color(nsColor: nsColor(0xFFFFFF)), Color(nsColor: nsColor(0xF1F5FD)), Color(nsColor: nsColor(0xF8FAFC))],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [Color(nsColor: nsColor(0x60A5FA)).opacity(0.16), .clear],
                    center: .topTrailing,
                    startRadius: 10,
                    endRadius: 320
                )
                RadialGradient(
                    colors: [Color(nsColor: nsColor(0xF472B6)).opacity(0.10), .clear],
                    center: .bottomLeading,
                    startRadius: 10,
                    endRadius: 280
                )
            }
        case .midnight:
            ZStack {
                LinearGradient(
                    colors: [Color(nsColor: nsColor(0x0F172A)), Color(nsColor: nsColor(0x1E1B4B)), Color(nsColor: nsColor(0x111827))],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [Color(nsColor: nsColor(0x38BDF8)).opacity(0.24), .clear],
                    center: .topTrailing,
                    startRadius: 10,
                    endRadius: 340
                )
                RadialGradient(
                    colors: [Color(nsColor: nsColor(0xEC4899)).opacity(0.18), .clear],
                    center: .bottomLeading,
                    startRadius: 10,
                    endRadius: 300
                )
            }
        case .sunset:
            ZStack {
                LinearGradient(
                    colors: [Color(nsColor: nsColor(0x3B1D5E)), Color(nsColor: nsColor(0x831843)), Color(nsColor: nsColor(0xC2410C))],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [Color(nsColor: nsColor(0xFBBF24)).opacity(0.32), .clear],
                    center: .topTrailing,
                    startRadius: 10,
                    endRadius: 340
                )
                RadialGradient(
                    colors: [Color(nsColor: nsColor(0xA855F7)).opacity(0.28), .clear],
                    center: .bottomLeading,
                    startRadius: 10,
                    endRadius: 300
                )
            }
        }
    }

    private func heroTile(title: String, value: String, badge: String?, badgeColor: Color, sub: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Circle().fill(accent).frame(width: 7, height: 7)
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(secondaryText).lineLimit(1)
                Spacer(minLength: 2)
                if let badge {
                    Text(badge)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(dark ? .white : badgeColor)
                        .padding(.horizontal, 5).padding(.vertical, 1.5)
                        .background(badgeColor.opacity(dark ? 0.28 : 0.14), in: Capsule())
                        .lineLimit(1)
                }
            }
            Text(value)
                .font(.system(size: isPortrait ? 23 : 26, weight: .bold, design: .rounded))
                .foregroundStyle(primaryText)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(sub)
                .font(.system(size: 10))
                .foregroundStyle(secondaryText)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tileFill, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(tileBorder, lineWidth: 0.5))
    }

    private func rankCard(title: String, icon: String, color: Color, items: [DeveloperRecapData.Entry]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(color)
                Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(secondaryText)
            }
            if items.isEmpty {
                Text("暂无记录").font(.system(size: 11)).foregroundStyle(tertiaryText)
            } else {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                    HStack(spacing: 6) {
                        Text("\(idx + 1)")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(color)
                            .frame(width: 14)
                        Text(item.label)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(primaryText)
                            .lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 4)
                        Text(TokenNotation.compact.display(item.tokens))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(secondaryText)
                            .monospacedDigit()
                    }
                }
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(tileFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(tileBorder, lineWidth: 0.5))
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
                CardHeader("AI 开发者复盘卡片", icon: "sparkles.rectangle.stack", color: T.indigo)
                Spacer()
                Button("关闭", action: dismiss).buttonStyle(GhostButtonStyle())
            }

            SurfaceCard(padding: 12) {
                VStack(spacing: 10) {
                    HStack(spacing: 12) {
                        Picker("统计周期", selection: $state.range) {
                            Text("近 7 天").tag(RecapRange.week)
                            Text("本月").tag(RecapRange.month)
                            Text("全部").tag(RecapRange.all)
                        }
                        .labelsHidden().pickerStyle(.segmented).fixedSize()

                        Spacer()

                        Picker("主题", selection: $state.theme) {
                            Text("珠光白").tag(RecapTheme.pearl)
                            Text("深空蓝").tag(RecapTheme.midnight)
                            Text("霞光").tag(RecapTheme.sunset)
                        }
                        .labelsHidden().pickerStyle(.segmented).fixedSize()
                    }
                    Divider().opacity(0.45)
                    HStack(spacing: 12) {
                        Picker("画幅", selection: $state.layout) {
                            Text("横版").tag(RecapLayout.landscape)
                            Text("竖版").tag(RecapLayout.portrait)
                        }
                        .labelsHidden().pickerStyle(.segmented).fixedSize()

                        Toggle("隐藏项目名", isOn: $state.privacyMode)
                            .toggleStyle(.checkbox).controlSize(.small).fixedSize()
                        Toggle("隐藏金额", isOn: $state.hideCost)
                            .toggleStyle(.checkbox).controlSize(.small).fixedSize()

                        Spacer(minLength: 8)

                        HStack(spacing: 6) {
                            Text("署名").font(T.Font.caption).foregroundStyle(T.text2).fixedSize()
                            TextField("选填，如 @Gavince", text: $state.signature)
                                .textFieldStyle(.roundedBorder)
                                .controlSize(.small)
                                .frame(width: 148)
                        }
                    }
                }
            }

            ScrollView {
                RecapPosterCard(data: data, theme: state.theme, layout: state.layout)
                    .shadow(color: Color.black.opacity(0.14), radius: 18, x: 0, y: 10)
                    .padding(.vertical, 22)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity)
            }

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
        .frame(width: 660, height: 800)
        .background(T.canvas)
        .onAppear {
            if store.ledger == nil { store.loadTools() }
        }
    }

    @MainActor
    private func renderPoster(data: DeveloperRecapData, theme: RecapTheme, layout: RecapLayout) -> NSImage? {
        let renderer = ImageRenderer(content: RecapPosterCard(data: data, theme: theme, layout: layout).padding(16))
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
