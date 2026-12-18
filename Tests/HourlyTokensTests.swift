import Foundation

@main struct HourlyTokensTests {
    static func main() {
        var cal = Calendar(identifier:.gregorian)
        cal.timeZone = TimeZone(identifier:"Asia/Shanghai")!
        let day = cal.date(from:DateComponents(year:2026,month:12,day:12))!
        func event(_ offset:Int, _ tokens:Int) -> TokenEvent {
            TokenEvent(date:day.addingTimeInterval(Double(offset)),tool:"Test",session:"1",
                       cwd:"",model:"Sample",counts:TokenCounts(input:tokens,read:1))
        }
        let now = day.addingTimeInterval(9*3600+60)
        let data = HourlyTokens([event(-1,100),event(0,1),event(3599,2),event(3600,4),
                                 event(9*3600,2),event(9*3600+61,500)],now:now,calendar:cal)
        precondition(data.totals.count == 24 && data.totals.reduce(0,+) == 13)
        precondition(data.peakHours == [0,1] && data.peak == 5)
        precondition(data.interval(9) == "09:00 至今" && data.interval(0) == "00:00–01:00")
        precondition(HourlyTokens([],now:now,calendar:cal).peakHours.isEmpty)
        let history = [event(-900*86400,10), event(-11*86400,8), event(-6*86400,6), event(0,6), event(86400,100)]
        let trends = TokenLedger.Period.allCases.map { TokenTrend(history,period:$0,now:now,calendar:cal) }
        precondition(trends.map(\.total) == [7,14,23,34])
        precondition(trends[0].bins.count == 24 && trends[1].bins.count == 7)
        precondition(trends[1].peaks == [0,6] && trends[1].bins[1].total == 0)
        precondition(trends[2].bins.count == 12 && trends[3].bins.count <= 24)
        for trend in trends {
            for bin in trend.bins {
                precondition(bin.events.reduce(0){$0+$1.counts.total} == bin.total)
            }
        }
        let all = TrendValues(trends[0],metric:.total) { _ in fatalError() }
        precondition(all.total == 7 && all.average == 0.7 && all.peaks == [0])
        let uncached = TrendValues(trends[1],metric:.uncached) { _ in fatalError() }
        precondition(uncached.total == 12 && uncached.peaks == [0,6])
        let cost = TrendValues(trends[1],metric:.cost) { _ in 0.001 }
        precondition(cost.total == 0.002 && cost.step * 4 >= cost.peak && cost.step < 0.001)
        let missing = TrendValues(trends[0],metric:.cost) { _ in 0 }
        precondition(missing.peaks.isEmpty && missing.average == 0 && missing.step > 0)
        let custom = TokenTrend(history,period:.all,customStart:day.addingTimeInterval(-8*86400),now:now,calendar:cal)
        precondition(custom.total == 14 && custom.bins.count == 9 && custom.bins[0].events.isEmpty)
        print("Token trend fixtures passed")
    }
}
