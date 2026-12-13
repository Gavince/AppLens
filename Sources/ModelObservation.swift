import Foundation

struct ModelObservation {
    static let minimumDays = 30

    static func recentDays(_ samples: [Date], now: Date, calendar: Calendar = .current) -> [Date] {
        let today = calendar.startOfDay(for:now)
        guard let start = calendar.date(byAdding:.day,value:-89,to:today) else { return [] }
        return Set(samples.filter { $0 >= start && $0 <= now }.map { calendar.startOfDay(for:$0) }).sorted()
    }

    static func eligible(last: Date?, days: [Date], now: Date, calendar: Calendar = .current) -> Bool {
        guard let last, let cutoff = calendar.date(byAdding:.day,value:-90,to:now),
              last <= cutoff, days.count >= minimumDays else { return false }
        return recentDays(days,now:now,calendar:calendar).count >= minimumDays
    }
}
