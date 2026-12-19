import Foundation

struct UsageInsights {
    let counts: TokenCounts
    let requests:Int
    let sessions: Int
    var coverage:Double { Double(quotes.keys.reduce(0){$0+(totals[$1]?.total ?? 0)}) / Double(max(1,counts.total)) }
    let tools: Int
    let models: Int
    let comparison: String?
    let totals: [String:TokenCounts]
    let quotes: [String:ClosedRange<Double>]
    let low: Double
    let high: Double

    var cacheReadRatio: Double {
        Double(counts.read) / Double(max(counts.total, 1))
    }

    /// Actionable cost-control insight when uncached input dominates spend.
    var costAdvice: String? {
        guard !quotes.isEmpty, counts.total >= 500_000 else { return nil }
        if high >= 2.0 && cacheReadRatio < 0.45 {
            let pct = cacheReadRatio.formatted(.percent.precision(.fractionLength(1)))
            return "当前缓存读取占比仅 \(pct)，未缓存输入推高了等价成本；建议复用长会话或精简重复上下文。"
        }
        if high >= 10.0 && counts.output > 0 && Double(counts.input) / Double(counts.output) > 40 && cacheReadRatio < 0.65 {
            return "输入/输出比较高且缓存命中一般，长上下文重复发送可能造成额外 Token 消耗。"
        }
        return nil
    }

    init(events: [TokenEvent], period: TokenLedger.Period, previous: Int,
         prices: [String:[String]], cost: (String,TokenCounts) -> ClosedRange<Double>?) {
        let grouped = Dictionary(grouping: events, by: \.priceKey)
        let sums = grouped.mapValues { $0.reduce(TokenCounts()) { $0 + $1.counts } }
        totals = sums
        let current = sums.values.reduce(TokenCounts(),+)
        counts = current
        requests = Dictionary(grouping:events.filter{$0.tool.hasSuffix(" API")},by: \.tool).values.reduce(0) { $0 + Set($1.map(\.session)).count }
        sessions = Dictionary(grouping:events,by: \.tool).values.reduce(0) { $0 + Set($1.map(\.session)).count }
        tools = Set(events.lazy.map(\.tool).filter { !$0.hasSuffix(" API") }).count
        models = Set(events.lazy.map(\.model).filter { !$0.isEmpty && $0 != "未知模型" }).count
        let label: String?
        switch period {
        case .today: label = "较昨日同期"
        case .week: label = "较前 7 天同期"
        case .month: label = "较上月同期"
        case .all: label = nil
        }
        comparison = label.map { prefix in
            guard previous > 0 else { return prefix + " · 暂无可比数据" }
            let delta = Double(current.total - previous) / Double(previous)
            return prefix + (delta == 0 ? " 持平" : (delta > 0 ? " ↑ " : " ↓ ") +
                abs(delta).formatted(.percent.precision(.fractionLength(1))))
        }
        let priced = Self.quoteGroups(grouped,sums:sums,prices:prices,cost:cost)
        quotes = priced
        low = priced.values.reduce(0) { $0 + $1.lowerBound }
        high = priced.values.reduce(0) { $0 + $1.upperBound }
    }

    static func quoteGroups(_ grouped:[String:[TokenEvent]], sums:[String:TokenCounts],
                            prices:[String:[String]], cost:(String,TokenCounts) -> ClosedRange<Double>?) -> [String:ClosedRange<Double>] {
        // Apply context thresholds per request, independent of the selected grouping.
        return grouped.compactMapValues { rows -> ClosedRange<Double>? in
            guard let first = rows.first, let counts = sums[first.priceKey] else { return nil }
            let model = first.model.lowercased().split(separator: "/").last.map(String.init) ?? ""
            let stepped = model.hasPrefix("grok-") || model.hasPrefix("gemini-2.5-pro") ||
                model.hasPrefix("gemini-3.1-pro") || model.hasPrefix("claude-haiku-5")
            if !stepped || prices[first.priceKey] != nil {
                return cost(first.priceKey,counts)
            }
            // The current step schedules are linear within each tier.
            // Group by actual request size before applying rates to avoid per-event regex work.
            let threshold = model.hasPrefix("claude-") ? 100_000 : 200_000
            var small = TokenCounts(), large = TokenCounts()
            for row in rows {
                let c = row.counts
                let prompt = c.input + c.read + c.write
                if prompt > threshold || (model.hasPrefix("grok-") && prompt == threshold) {
                    large = large + c
                } else { small = small + c }
            }
            guard let a = APIProvider.estimate(first.model,small, tierPrompt:0),
                  let b = APIProvider.estimate(first.model,large, tierPrompt:threshold+1) else { return nil }
            return (a.lowerBound+b.lowerBound)...(a.upperBound+b.upperBound)
        }
    }

    static func previous(_ period: TokenLedger.Period, now: Date, calendar: Calendar = .current) -> DateInterval? {
        let start = period.start(now,calendar:calendar)
        let unit: Calendar.Component
        let shift: Int
        switch period {
        case .today: unit = .day; shift = -1
        case .week: unit = .day; shift = -7
        case .month: unit = .month; shift = -1
        case .all: return nil
        }
        guard let from = calendar.date(byAdding:unit,value:shift,to:start),
              let until = calendar.date(byAdding:unit,value:shift,to:now) else { return nil }
        // If last month was shorter, include its entire final day.
        let clipped = period == .month && calendar.component(.day,from:until) != calendar.component(.day,from:now)
        return DateInterval(start:from,end:clipped ? start : until)
    }
}
