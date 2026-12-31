import Foundation
import Testing
@testable import DealRadarCore

@Suite("ActiveDealFilter expiration tests")
struct ActiveDealFilterTests {
    private func makeDeal(id: String, validFrom: String, validUntil: String) -> Deal {
        Deal(
            id: DealID(id)!,
            institution: .cmb,
            title: "测试活动 \(id)",
            subtitle: "副标题",
            benefit: .instantDiscount(thresholdCny: 100, discountCny: 30, maxCapCny: 30, summary: "满100减30"),
            scenarios: [.dining],
            geo: GeoCoverage(scope: .nationwideMainland, cities: [], regionLabel: "全国", hotspots: []),
            validity: ValidityWindow(
                validFrom: CalendarDay(isoString: validFrom)!,
                validUntil: CalendarDay(isoString: validUntil)!
            )!,
            applicableCards: ["招行信用卡"],
            requiresEnrollment: false,
            enrollmentHint: nil,
            termsSummary: "细则",
            sourceName: "招商银行",
            sourceURL: URL(string: "https://cc.cmbchina.com/")!,
            verifiedAt: CalendarDay(isoString: "2026-12-31")!
        )
    }

    @Test("Respects Asia/Shanghai midnight boundary even when UTC date is previous day")
    func respectsShanghaiMidnightBoundary() throws {
        let formatter = ISO8601DateFormatter()
        // 2026-12-31T15:59:00Z == 2026-12-31 23:59:00 CST (still Dec 31 in Shanghai)
        let beforeMidnightCST = formatter.date(from: "2026-12-31T15:59:00Z")!
        // 2026-12-31T16:00:00Z == 2027-01-01 00:00:00 CST (already Jan 1 in Shanghai!)
        let afterMidnightCST = formatter.date(from: "2026-12-31T16:00:00Z")!

        let dealEndingDec31 = makeDeal(id: "ends-dec-31", validFrom: "2026-12-01", validUntil: "2026-12-31")
        let dealEndingJan01 = makeDeal(id: "ends-jan-01", validFrom: "2026-12-01", validUntil: "2027-01-01")

        let beforeActive = ActiveDealFilter.activeDeals(
            from: [dealEndingDec31, dealEndingJan01],
            on: beforeMidnightCST
        )
        #expect(beforeActive.map(\.id.rawValue) == ["ends-dec-31", "ends-jan-01"])
        #expect(ActiveDealFilter.daysRemaining(for: dealEndingDec31, on: beforeMidnightCST) == 0)

        let afterActive = ActiveDealFilter.activeDeals(
            from: [dealEndingDec31, dealEndingJan01],
            on: afterMidnightCST
        )
        #expect(afterActive.map(\.id.rawValue) == ["ends-jan-01"])
        #expect(ActiveDealFilter.daysRemaining(for: dealEndingDec31, on: afterMidnightCST) == nil)
        #expect(ActiveDealFilter.daysRemaining(for: dealEndingJan01, on: afterMidnightCST) == 0)
    }
}
