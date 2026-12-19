import Foundation

@main struct MenuQuotaTests {
    static func main() {
        let now = Date()
        func item(_ value:Double,_ delay:TimeInterval?) -> QuotaSample {
            QuotaSample(title:"每周",percent:value,reset:delay.map { now.addingTimeInterval($0) })
        }
        let expired = [item(0,0),item(2,-1),item(20,300),item(.nan,nil)]
        precondition(QuotaSample.lowest(expired,now:now) == nil)
        precondition(QuotaSample.lowest(expired+[item(11,60),item(6,90)],now:now)?.percent == 6)
        precondition(QuotaSample.lowest([item(0,nil)],now:now)?.percent == 0)
        func sample(_ age: Double, _ percent: Double) -> QuotaSample {
            QuotaSample(date: now.addingTimeInterval(-age), title: "weekly", percent: percent,
                        reset: now.addingTimeInterval(3600))
        }
        precondition(QuotaSample.forecast([sample(600,80),sample(0,60)],now:now)?.willExhaustBeforeReset == true)
        precondition(QuotaSample.forecast([sample(3600,80),sample(1801,60)],now:now) == nil)
        precondition(QuotaSample.forecast([sample(600,80),sample(-1,60)],now:now) == nil)
        precondition(QuotaSample.forecast([sample(600,80),sample(0,.nan)],now:now) == nil)
        print("Menu quota passed")
    }
}
