import Foundation

@main struct UsageInsightsTests {
    static func main() {
        var cal = Calendar(identifier:.gregorian)
        cal.timeZone = TimeZone(identifier:"Asia/Shanghai")!
        func date(_ month:Int,_ day:Int,_ hour:Int = 0) -> Date {
            cal.date(from:DateComponents(year:2026,month:month,day:day,hour:hour))!
        }
        func prior(_ p:TokenLedger.Period) -> DateInterval? {
            UsageInsights.previous(p,now:date(3,31,14),calendar:cal)
        }
        precondition(prior(.today) == DateInterval(start:date(3,30),end:date(3,30,14)))
        precondition(prior(.week) == DateInterval(start:date(3,18),end:date(3,24,14)))
        precondition(prior(.month) == DateInterval(start:date(2,1),end:date(3,1)))
        precondition(prior(.all) == nil)
        func event(_ tool:String,_ model:String) -> TokenEvent {
            TokenEvent(date:date(3,31),tool:tool,session:"1",cwd:"",model:model,counts:TokenCounts(input:120000))
        }
        let events = [event("Grok API","grok-4.5"),event("Grok API","grok-4.5"),event("Codex","未知模型")]
        let info = UsageInsights(events:events,period:.today,previous:0,prices:[:]) { _,_ in nil }
        precondition(info.tools == 1 && info.models == 1 && info.sessions == 2)
        precondition(info.quotes.count == 1 && info.totals.count == 2 && info.low == 0.48)
        precondition(info.comparison?.contains("暂无") == true)
        precondition(info.requests == 1 && abs(info.coverage - 2.0/3) < 0.00001)
        func ranks(_ name:String) -> [UsageRank] {
            UsageRank.group(events,by:name,prices:[:]) { _,_ in nil }
        }
        for dimension in ["工具与 API","模型","工作目录"] {
            precondition(ranks(dimension).reduce(0) { $0 + $1.tokens } == info.counts.total)
        }
        let tools = ranks("工具与 API")
        precondition(tools.count == 2 && ranks("模型").count == 2)
        for descending in [true,false] {
            let ordered = UsageRank.sorted(tools,column:"参考成本",descending:descending)
            precondition(ordered.first?.amount == "$0.48" && ordered.last?.amount == "—")
        }
        precondition(UsageRank.sorted(tools,column:"Token",descending:true).first?.id == "Grok API")
        precondition(UsageRank.sorted(tools,column:"占比",descending:false).first?.id == "Codex")
        let folders = ranks("工作目录")
        precondition(folders.count == 1 && folders.first?.amount == "$0.48*" && folders.first?.id == "未知目录")
        print("Usage insights fixtures passed")
    }
}
