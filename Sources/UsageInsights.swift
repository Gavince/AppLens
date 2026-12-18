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
        // Grok context thresholds apply to each request, not the aggregated model.
        return grouped.compactMapValues { rows -> ClosedRange<Double>? in
            guard let first = rows.first, let counts = sums[first.priceKey] else { return nil }
            if APIProvider.identify(first.model) != .grok || prices[first.priceKey] != nil {
                return cost(first.priceKey,counts)
            }
            var sum = 0.0
            for row in rows {
                guard let quote = APIProvider.estimate(row.model,row.counts) else { return nil }
                sum += quote.lowerBound
            }
            return sum...sum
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
