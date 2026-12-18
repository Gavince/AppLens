import Foundation
@main
struct AnnualActivityTests {
    static func main() {
        let cal = Calendar(identifier:.gregorian)
        func date(_ y:Int,_ m:Int,_ d:Int) -> Date {
            cal.date(from:DateComponents(year:y,month:m,day:d))!
        }
        func event(_ date:Date,_ tool:String) -> TokenEvent {
            TokenEvent(date:date,tool:tool,session:"",cwd:"",model:"test",counts:TokenCounts(input:2,output:3,read:5))
        }
        let events = [event(date(2023,12,31),"A"),event(date(2024,2,29),"A"),event(date(2024,3,1),"B"),event(date(2024,3,2),"A")]
        func data(_ metric:Int,_ tool:String = "") -> ActivityYear {
            ActivityYear(events:events,year:2024,tool:tool,metric:metric,now:date(2024,3,1),calendar:cal) { key,_ in
                key.hasPrefix("A") ? 1.0...2.0 : nil
            }
        }
        let daily = data(0)
        precondition(daily.monthly == [0,10,10] && daily.activeMonths.count == 2)
        precondition(daily.activeWeeks.count == 1 && daily.longest == 2)
        precondition(data(2).monthly == [0,2,0] && data(2).activeMonths.count == 2)
        precondition(daily.months.count == 12 && daily.weekly.count == 9)
        precondition(daily.days.count == 61 && daily.days[59].counts.total == 10)
        precondition(daily.weekly.reduce(0,+) == 20 && daily.cumulative.last == 20 && daily.streak == 2)
        precondition(data(1,"A").total == 5 && data(1,"A").streak == 0)
        precondition(data(2).priced == 10 && data(2).total == 2)
        let grok = TokenEvent(date:date(2024,2,29),tool:"Grok API",session:"1",cwd:"",model:"grok-4.5",counts:TokenCounts(input:120000))
        let requests = [grok,grok,events[1]]
        let annual = ActivityYear(events:requests,year:2024,tool:"",metric:2,now:date(2024,3,1),calendar:cal) { _,_ in nil }
        let overview = UsageInsights(events:requests,period:.all,previous:0,prices:[:]) { _,_ in nil }
        precondition(annual.total == overview.high && annual.priced == 240000 && annual.total == 0.48)
        let override = ActivityYear(events:requests,year:2024,tool:"Grok API",metric:2,now:date(2024,3,1),calendar:cal,prices:[grok.priceKey:["1","0","0","0"]]) { _,counts in
            let value = Double(counts.input)/1e6
            return value...value
        }
        precondition(override.total == 0.24 && override.monthly == [0,0.24,0])
        print("Annual activity passed")
    }
}
