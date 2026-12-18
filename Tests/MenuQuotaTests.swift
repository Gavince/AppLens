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
        print("Menu quota passed")
    }
}
