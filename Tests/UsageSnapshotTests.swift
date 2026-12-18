import Foundation

@main struct UsageSnapshotTests {
    static func main() {
        let cal = Calendar.current
        let start = cal.startOfDay(for:Date())
        let now = start.addingTimeInterval(600)
        func event(_ days:Int,_ amount:Int,_ path:String = "/demo/a") -> TokenEvent {
            TokenEvent(date:cal.date(byAdding:.day,value:days,to:start)!,tool:"Test",session:"1",cwd:path,model:"Sample",counts:TokenCounts(input:amount))
        }
        let events = [event(-7,500),event(-6,10),event(-1,2),event(0,4),event(0,1,"/other"),event(1,99)]
        func snapshot(_ events:[TokenEvent],period:TokenLedger.Period = .today,query:String = "",overview:Bool = true) -> UsageSnapshot {
            let key = UsageSnapshot.Key(revision:now,day:start,period:period,from:nil,to:nil,query:query,project:"/demo",overview:overview,group:"工具与 API",prices:[:])
            return UsageSnapshot(key:key,events:events,now:now,end:now)!
        }
        let today = snapshot(events)
        precondition(today.info?.counts.total == 4 && today.info?.comparison?.contains("100") == true)
        precondition(today.activity.count == 3 && today.trend?.total == 4 && today.rows.first?.tokens == 4)
        precondition(snapshot(events,period:.week,query:"sample").info?.counts.total == 16)
        precondition(snapshot(events,query:"missing").filtered.isEmpty)
        precondition(snapshot(events,overview:false).info == nil)
        let sample = Array(repeating:event(0,1),count:20000)
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            let result = snapshot(sample)
            precondition(result.info?.counts.total == sample.count && result.trend?.total == sample.count)
        }
        print("20k synthetic events, snapshot:",elapsed)
    }
}
