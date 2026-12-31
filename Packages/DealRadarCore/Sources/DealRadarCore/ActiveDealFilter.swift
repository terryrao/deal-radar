import Foundation

public enum ActiveDealFilter {
    public static func activeDeals(
        from deals: [Deal],
        on referenceDate: Date,
        timeZone: TimeZone = .asiaShanghai
    ) -> [Deal] {
        let today = CalendarDay.today(in: timeZone, from: referenceDate)
        return deals.filter { $0.validity.isActive(on: today) }
    }

    public static func daysRemaining(
        for deal: Deal,
        on referenceDate: Date,
        timeZone: TimeZone = .asiaShanghai
    ) -> Int? {
        let today = CalendarDay.today(in: timeZone, from: referenceDate)
        return deal.validity.daysRemaining(from: today)
    }
}
