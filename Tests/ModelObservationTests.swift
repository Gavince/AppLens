import Foundation

@main struct ModelObservationTests {
    static func main() {
        var cal = Calendar(identifier:.gregorian)
        cal.timeZone = TimeZone(identifier:"Asia/Shanghai")!
        let now = cal.date(from:DateComponents(year:2026,month:12,day:13,hour:12))!
        func ago(_ n:Int) -> Date { cal.date(byAdding:.day,value:-n,to:now)! }
        let days = (0..<30).map(ago)
        func eligible(_ last:Date?, _ samples:[Date]) -> Bool {
            ModelObservation.eligible(last:last,days:samples,now:now,calendar:cal)
        }
        precondition(!eligible(nil,days))
        precondition(!eligible(ago(89),days))
        precondition(!eligible(ago(100),Array(repeating:now,count:90)))
        precondition(!eligible(ago(100),Array(days.dropLast()) + [ago(90),ago(-1)]))
        precondition(eligible(ago(90),days))
        precondition(ModelObservation.recentDays((0...100).map(ago),now:now,calendar:cal).count == 90)
        print("Observation coverage tests passed")
    }
}
