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
        let other = TokenEvent(date:start,tool:"Other",session:"1",cwd:"/demo/a",model:"Sample",counts:TokenCounts(input:3))
        let week = snapshot(events + [other],period:.week)
        let bin = week.trend!.bins.last!
        precondition(week.info?.counts.total == 19 && bin.total == 7)
        for dimension in ["工具与 API","模型","工作目录","会话"] {
            let rows = UsageRank.group(bin.events,by:dimension,prices:[:]) { _,_ in nil }
            precondition(rows.reduce(0) { $0 + $1.tokens } == bin.total)
            if dimension == "会话" { precondition(rows.count == 2) }
        }
        precondition(week.rows.reduce(0) { $0 + $1.tokens } == 19)
        for model in ["gemini-2.5-pro", "gemini-3.1-pro", "claude-haiku-5-5"] {
            let rows = (0..<3).map { i in
                TokenEvent(date:start, tool:"Test", session:String(i), cwd:"/demo/a", model:model, counts:TokenCounts(input:80000))
            }
            let combined = snapshot(rows).info!.high
            let separate = rows.reduce(0.0) { $0 + snapshot([$1]).info!.high }
            precondition(combined > 0 && abs(combined - separate) < 0.000001)
        }
        precondition(CleaningDesk.overlaps(["/demo/a", "/demo/a/child"]))
        precondition(!CleaningDesk.overlaps(["/demo/a", "/demo/ab"]))
        let sample = Array(repeating:event(0,1),count:20000)
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            let result = snapshot(sample)
            precondition(result.info?.counts.total == sample.count && result.trend?.total == sample.count)
        }
        print("20k synthetic events, snapshot:",elapsed)
        var key = UsageSnapshot.Key(revision:now,day:start,period:.all,from:nil,to:nil,query:"",project:nil,overview:false,group:"",modelFamily:false,modelAwards:true,prices:[:])
        let rankingTime = clock.measure {
            let ranking = UsageSnapshot(key:key,events:sample,now:now,end:now)!
            precondition(ranking.modelRows.first?.info.counts.total == 20000)
        }
        print("20k model snapshot:", rankingTime)
        let history = [event(-8,20000),event(-1,50000),event(-30,1000000),
            TokenEvent(date:start,tool:"Test",session:"2",cwd:"",model:"GPT",counts:TokenCounts(input:2000000))]
        let all = UsageSnapshot(key:key,events:history,now:now,end:now)!
        precondition(all.awards["Sample"]?.title == "当红炸子鸡")
        precondition(all.awards["Sample"]?.reason.contains("近 7 天") == true)
        key.modelPrivacy = true
        precondition(!key.sameFilters(as:all.key))
        key.modelFamily = true
        precondition(UsageSnapshot(key:key,events:history,now:now,end:now)!.awards.isEmpty)
    }
}
