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
        var modelFamily: Bool? = nil
        var modelPrivacy = false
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
    struct ModelRow:Identifiable {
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
    private(set) var modelRows = [ModelRow]()
    private(set) var awards = [String:ModelAward]()
    let rows: [UsageRank]

    init?(key:Key,events:[TokenEvent],now:Date,end:Date) {
        self.key = key
        let period = key.from == nil ? key.period : .all
        let start = key.from.map { Calendar.current.startOfDay(for:$0) } ?? period.start(now)
        var previousModels = [String:Int](), nightModels = [String:Int](), currentWeek = [String:Int]()
        let rolling = key.modelAwards && key.from == nil && period == .all
        let weekStart = TokenLedger.Period.week.start(now)
        let comparison = key.overview || key.modelAwards ? UsageInsights.previous(rolling ? .week : period,now:now) : nil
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
                if rolling && event.date >= weekStart { currentWeek[event.model,default:0] += event.counts.total }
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
        func cost(_ name:String,_ counts:TokenCounts) -> ClosedRange<Double>? {
            TokenStore.cost(name,counts,prices:key.prices)
        }
        if let family = key.modelFamily {
            let groups = Dictionary(grouping: current) { family ? TokenEvent.family($0.model) : $0.model }
            var samples = [ModelAward.Sample]()
            for (id, events) in groups {
                guard !Task.isCancelled else { return nil }
                let info = UsageInsights(events:events,period:.all,previous:0,prices:key.prices,cost:cost)
                let sources = Set(events.map(\.tool)).sorted().joined(separator:" · ")
                modelRows.append(ModelRow(id:id,sources:sources,info:info,events:events))
                if key.modelAwards && !family {
                    samples.append(.init(name:id,total:info.counts.total,previous:previousModels[id] ?? 0,
                        records:events.count,night:nightModels[id] ?? 0,
                        projects:key.modelPrivacy ? 0 : Set(events.lazy.map(\.cwd).filter { !$0.isEmpty }).count,
                        cache:info.cacheReadRatio,cost:key.modelPrivacy || info.coverage < 1 ? nil : info.high,
                        recentWeek:rolling ? currentWeek[id,default:0] : nil))
                }
            }
            awards = ModelAward.displayTitles(samples)
        }
        guard key.overview && !current.isEmpty else {
            info = nil; trend = nil; rows = []
            return
        }
        info = UsageInsights(events:current,period:period,previous:previous,prices:key.prices,cost:cost)
        guard !Task.isCancelled else { return nil }
        trend = TokenTrend(current,period:period,customStart:key.from,now:end)
        guard !Task.isCancelled else { return nil }
        rows = UsageRank.group(current,by:key.group,prices:key.prices,cost:cost)
    }
}
