import Foundation

// Immutable inputs let the worker run without accessing SwiftUI or the live store.
struct UsageSnapshot {
    struct Key: Equatable {
        var revision: Date?
        let day: Date
        let period: TokenLedger.Period
        let from, to: Date?
        let query: String
        let project: String?
        let overview: Bool
        let group: String
        var modelAwards = false
        let prices: [String:[String]]

        func sameFilters(as other:Key) -> Bool {
            var copy = self
            copy.revision = other.revision
            return copy == other
        }
    }
    let key: Key
    let filtered, activity: [TokenEvent]
    let info: UsageInsights?
    let trend: TokenTrend?
    var previousModels = [String:Int]()
    var nightModels = [String:Int]()
    let rows: [UsageRank]

    init?(key:Key,events:[TokenEvent],now:Date,end:Date) {
        self.key = key
        let period = key.from == nil ? key.period : .all
        let start = key.from.map { Calendar.current.startOfDay(for:$0) } ?? period.start(now)
        let comparison = key.overview || key.modelAwards ? UsageInsights.previous(period,now:now) : nil
        let week = key.overview && period == .today ? TokenLedger.Period.week.start(now) : nil
        let earliest = min(start,comparison?.start ?? start,week ?? start)
        var current = [TokenEvent](), recent = [TokenEvent]()
        var previous = 0
        let calendar = Calendar.current
        for event in events {
            if Task.isCancelled { return nil }
            guard event.date >= earliest, event.date <= end else { continue }
            if let project = key.project, !event.belongs(to:project) { continue }
            if !key.query.isEmpty && !event.priceKey.localizedCaseInsensitiveContains(key.query)
                && APIProvider.identify(event.model)?.rawValue.localizedCaseInsensitiveContains(key.query) != true
                && !event.cwd.localizedCaseInsensitiveContains(key.query) { continue }
            if event.date >= start {
                current.append(event)
                if key.modelAwards && calendar.component(.hour, from:event.date) < 5 {
                    nightModels[event.model, default:0] += event.counts.total
                }
            }
            if let week, event.date >= week { recent.append(event) }
            if let comparison, event.date >= comparison.start && event.date < comparison.end {
                previous += event.counts.total
                if key.modelAwards { previousModels[event.model, default:0] += event.counts.total }
            }
        }
        filtered = current
        activity = week == nil ? current : recent
        guard key.overview && !current.isEmpty else {
            info = nil; trend = nil; rows = []
            return
        }
        func cost(_ name:String,_ counts:TokenCounts) -> ClosedRange<Double>? {
            TokenStore.cost(name,counts,prices:key.prices)
        }
        info = UsageInsights(events:current,period:period,previous:previous,prices:key.prices,cost:cost)
        guard !Task.isCancelled else { return nil }
        trend = TokenTrend(current,period:period,customStart:key.from,now:end)
        guard !Task.isCancelled else { return nil }
        rows = UsageRank.group(current,by:key.group,prices:key.prices,cost:cost)
    }
}
