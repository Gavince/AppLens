import Foundation

struct HourlyTokens {
    let totals: [Int]
    let currentHour: Int
    let peak: Int
    let peakHours: [Int]

    init(_ events: [TokenEvent], now: Date = Date(), calendar: Calendar = .current) {
        let start = calendar.startOfDay(for: now)
        var hours = Array(repeating: 0, count: 24)
        for event in events where event.date >= start && event.date <= now {
            hours[calendar.component(.hour, from: event.date)] += event.counts.total
        }
        totals = hours
        currentHour = calendar.component(.hour, from: now)
        let maximum = hours.max() ?? 0
        peak = maximum
        peakHours = hours.indices.filter { maximum > 0 && hours[$0] == maximum }
    }

    func interval(_ hour: Int) -> String {
        String(format: "%02d:00", hour) + (hour == currentHour ? " 至今" : String(format: "–%02d:00", hour + 1))
    }
}

struct TokenTrend {
    let revision = UUID()
    struct Bin {
        let tick: String
        let label: String
        var total: Int
        let future: Bool
        var events:[TokenEvent] = []
    }

    let title: String
    let bins: [Bin]
    let total: Int
    let peak: Int
    let peaks: [Int]

    init(_ events: [TokenEvent], period: TokenLedger.Period, customStart:Date? = nil, now: Date = Date(), calendar: Calendar = .current) {
        if period == .today {
            let hourly = HourlyTokens([], now: now, calendar: calendar)
            title = "今日分时用量"
            let start = calendar.startOfDay(for: now)
            var values = (0..<24).map {
                Bin(tick: String(format: "%02d", $0), label: hourly.interval($0),
                    total: 0, future: $0 > hourly.currentHour)
            }
            for event in events where event.date >= start && event.date <= now {
                let hour = calendar.component(.hour, from: event.date)
                values[hour].total += event.counts.total
                values[hour].events.append(event)
            }
            bins = values
        } else {
            let today = calendar.startOfDay(for: now)
            let first = period == .all ? calendar.startOfDay(for: customStart ?? events.lazy.map(\.date).min() ?? now) : period.start(now, calendar: calendar)
            let days = calendar.dateComponents([.day], from: first, to: today).day ?? 0
            let monthly = period == .all && days >= 31
            let unit: Calendar.Component = monthly ? .month : .day
            let start = calendar.dateInterval(of: unit, for: first)?.start ?? first
            let span = max(0, calendar.dateComponents([unit], from: start, to: today).value(for: unit) ?? 0)
            let step = monthly ? span / 24 + 1 : 1
            title = (customStart == nil ? period.rawValue : "所选日期") + (monthly ? (step == 1 ? "月度用量" : "用量 · 每 \(step) 个月") : "每日用量")
            func monthLabel(_ date: Date) -> String {
                "\(calendar.component(.year, from: date))年\(calendar.component(.month, from: date))月"
            }
            var values = stride(from: 0, through: span, by: step).map { offset -> Bin in
                let date = calendar.date(byAdding: unit, value: offset, to: start) ?? start
                let m = calendar.component(.month, from: date)
                let d = calendar.component(.day, from: date)
                if monthly {
                    let last = calendar.date(byAdding: unit, value: min(offset + step - 1, span), to: start) ?? date
                    let label = monthLabel(date) + (last == date ? "" : "–" + monthLabel(last))
                    let tick = String(format: "%04d.%02d", calendar.component(.year, from: date), m)
                    return Bin(tick: tick, label: label, total: 0, future: false)
                }
                let tick = period == .month ? String(format: "%02d", d) : "\(m)/\(d)"
                return Bin(tick: tick, label: "\(m)月\(d)日", total: 0, future: false)
            }
            // Resolve calendar boundaries once, then bucket timestamps without per-event calendar arithmetic.
            let boundaries = values.indices.map { calendar.date(byAdding: unit, value: $0 * step, to: start) ?? start }
            for event in events where event.date >= first && event.date <= now {
                var lower = 0, upper = boundaries.count
                while lower + 1 < upper {
                    let mid = (lower + upper) / 2
                    if boundaries[mid] <= event.date { lower = mid } else { upper = mid }
                }
                values[lower].events.append(event)
                values[lower].total += event.counts.total
            }
            bins = values
        }
        total = bins.reduce(0) { $0 + $1.total }
        let maximum = bins.map(\.total).max() ?? 0
        peak = maximum
        peaks = bins.enumerated().compactMap { maximum > 0 && $0.element.total == maximum ? $0.offset : nil }
    }
}

enum TrendMetric: String, CaseIterable {
    case total = "全部 Token", uncached = "非缓存 Token", cost = "API 等价成本"
}

struct TrendValues {
    let values: [Double]
    let total, peak, average, step: Double
    let peaks: [Int]
    let metric: TrendMetric

    init(_ trend: TokenTrend, metric: TrendMetric, estimate: ([TokenEvent]) -> Double) {
        self.metric = metric
        let numbers = trend.bins.map { bin -> Double in
            switch metric {
            case .total: return Double(bin.total)
            case .uncached: return bin.events.reduce(0) { $0 + Double($1.counts.input + $1.counts.output) }
            case .cost: return bin.events.isEmpty ? 0 : estimate(bin.events)
            }
        }
        values = numbers
        total = numbers.reduce(0,+)
        let high = numbers.max() ?? 0
        peak = high
        peaks = numbers.indices.filter { high > 0 && numbers[$0] == high }
        average = total / Double(max(1,trend.bins.filter { !$0.future }.count))
        let target = max(metric == .cost ? 0.000001 : 1, high / 3.6)
        let base = pow(10.0, floor(log10(target)))
        let factor = [1.0,1.25,1.5,2,2.5,3,4,5,6,8,10].first { $0 * base >= target } ?? 10
        step = metric == .cost ? factor * base : ceil(factor * base)
    }
}
