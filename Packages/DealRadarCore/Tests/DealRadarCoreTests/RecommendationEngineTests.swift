import Foundation
import Testing
@testable import DealRadarCore

@Suite("RecommendationEngine tests")
struct RecommendationEngineTests {
    private let referenceDate = ISO8601DateFormatter().date(from: "2026-12-31T04:00:00Z")! // 12:00 CST

    private func makeDeal(
        id: String,
        institution: Institution,
        benefit: Benefit,
        scenarios: [ConsumptionScenario],
        scope: GeoScope = .nationwideMainland,
        cities: [String] = [],
        hotspots: [GeoHotspot] = [],
        validUntil: String = "2027-06-30"
    ) -> Deal {
        Deal(
            id: DealID(id)!,
            institution: institution,
            title: id,
            subtitle: "subtitle",
            benefit: benefit,
            scenarios: scenarios,
            geo: GeoCoverage(scope: scope, cities: cities, regionLabel: "region", hotspots: hotspots),
            validity: ValidityWindow(validFrom: CalendarDay(isoString: "2026-12-01")!, validUntil: CalendarDay(isoString: validUntil)!)!,
            applicableCards: ["Card"],
            requiresEnrollment: false,
            enrollmentHint: nil,
            termsSummary: "terms",
            sourceName: institution.displayName,
            sourceURL: institution.officialHomeURL,
            verifiedAt: CalendarDay(isoString: "2026-12-31")!
        )
    }

    @Test("Ranks nearby hotspot deal above nationwide deal and attaches distance reason")
    func ranksNearbyHotspotFirst() {
        let jinganHotspot = GeoHotspot(
            name: "静安嘉里中心",
            city: "上海",
            coordinate: GeoCoordinate(latitude: 31.2244, longitude: 121.4508),
            radiusKm: 3.0
        )
        let shanghaiNearby = makeDeal(
            id: "shanghai-nearby",
            institution: .unionpay,
            benefit: .instantDiscount(thresholdCny: 100, discountCny: 30, maxCapCny: 30, summary: "满100减30"),
            scenarios: [.dining],
            scope: .cities,
            cities: ["上海"],
            hotspots: [jinganHotspot]
        )
        let nationwide = makeDeal(
            id: "nationwide-dining",
            institution: .cmb,
            benefit: .instantDiscount(thresholdCny: 100, discountCny: 20, maxCapCny: 20, summary: "满100减20"),
            scenarios: [.dining]
        )
        let beijingOnly = makeDeal(
            id: "beijing-only",
            institution: .boc,
            benefit: .instantDiscount(thresholdCny: 100, discountCny: 40, maxCapCny: 40, summary: "满100减40"),
            scenarios: [.dining],
            scope: .cities,
            cities: ["北京"]
        )

        let input = RecommendationInput(
            scenario: .dining,
            location: UserLocationContext(
                city: "上海",
                coordinate: GeoCoordinate(latitude: 31.2260, longitude: 121.4520)
            ),
            strictCityMatch: true,
            referenceDate: referenceDate
        )

        let ranked = RecommendationEngine.recommend(
            deals: [nationwide, beijingOnly, shanghaiNearby],
            input: input
        )
        #expect(ranked.map(\.deal.id.rawValue) == ["shanghai-nearby", "nationwide-dining"])
        #expect(ranked[0].nearestDistanceKm != nil)
        #expect(ranked[0].reasons.contains { if case .nearbyHotspot = $0 { return true } else { return false } })
    }

    @Test("Boosts held institutions and filters expired deals even when passed directly")
    func boostsHeldAndExcludesExpired() {
        let expired = makeDeal(
            id: "expired",
            institution: .hsbcHK,
            benefit: .cashback(ratePercent: 20, thresholdCny: 0, maxCapCny: nil, summary: "返现20%"),
            scenarios: [.crossBorder],
            validUntil: "2026-12-30"
        )
        let held = makeDeal(
            id: "held-hsbc",
            institution: .hsbcHK,
            benefit: .cashback(ratePercent: 4, thresholdCny: 0, maxCapCny: nil, summary: "返现4%"),
            scenarios: [.crossBorder]
        )
        let unheld = makeDeal(
            id: "unheld-visa",
            institution: .visa,
            benefit: .cashback(ratePercent: 4, thresholdCny: 0, maxCapCny: nil, summary: "返现4%"),
            scenarios: [.crossBorder]
        )

        let ranked = RecommendationEngine.recommend(
            deals: [expired, unheld, held],
            input: RecommendationInput(
                scenario: .crossBorder,
                heldInstitutions: [.hsbcHK],
                referenceDate: referenceDate
            )
        )
        #expect(ranked.map(\.deal.id.rawValue) == ["held-hsbc", "unheld-visa"])
        #expect(ranked[0].reasons.contains(.heldInstitution(.hsbcHK)))
    }

    @Test("Hong Kong and Shenzhen include cross-border HK/Macau offers")
    func hongKongAndShenzhenIncludeHKMacauOffers() {
        let hkOffer = makeDeal(
            id: "hk-dining",
            institution: .hsbcHK,
            benefit: .cashback(ratePercent: 3.6, thresholdCny: 0, maxCapCny: nil, summary: "返现3.6%"),
            scenarios: [.dining],
            scope: .hongKongMacau,
            cities: ["香港"]
        )
        let szRanked = RecommendationEngine.recommend(
            deals: [hkOffer],
            input: RecommendationInput(
                location: UserLocationContext(city: "深圳"),
                strictCityMatch: true,
                referenceDate: referenceDate
            )
        )
        let bjRanked = RecommendationEngine.recommend(
            deals: [hkOffer],
            input: RecommendationInput(
                location: UserLocationContext(city: "北京"),
                strictCityMatch: true,
                referenceDate: referenceDate
            )
        )
        #expect(szRanked.count == 1)
        #expect(bjRanked.isEmpty)
    }

    @Test("Surfaces ending soon reason when validUntil is within 7 days")
    func surfacesEndingSoonReason() {
        let endingSoon = makeDeal(
            id: "ending-soon",
            institution: .cmb,
            benefit: .instantDiscount(thresholdCny: 25, discountCny: 9, maxCapCny: 9, summary: "满25减9"),
            scenarios: [.coffeeTea],
            validUntil: "2027-01-05"
        )
        let ranked = RecommendationEngine.recommend(
            deals: [endingSoon],
            input: RecommendationInput(referenceDate: referenceDate)
        )
        #expect(ranked.first?.daysRemaining == 5)
        #expect(ranked.first?.reasons.contains(.endingSoon(days: 5)) == true)
    }

    @Test("Separates Hong Kong/Macau and overseas regions on real catalog and bypasses mainland city filter")
    func separatesHKMacauAndOverseasRegions() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let catalogURL = repoRoot.appendingPathComponent("data/catalog.json")
        let catalog = try CatalogParser.parse(data: Data(contentsOf: catalogURL))
        let byID = Dictionary(uniqueKeysWithValues: catalog.deals.map { ($0.id.rawValue, $0) })

        let hsbcDining = try #require(byID["hsbc-hk-redhot-dining-36pct"])
        #expect(hsbcDining.regions.contains(.hongKongMacau))
        #expect(!hsbcDining.regions.contains(.overseas))

        let unionPayHK = try #require(byID["unionpay-hk-uplan-cashback-5pct"])
        #expect(unionPayHK.regions.contains(.hongKongMacau))
        #expect(!unionPayHK.regions.contains(.overseas))

        let mcAgoda = try #require(byID["mastercard-agoda-hotel-cashback-12pct"])
        #expect(mcAgoda.regions.contains(.overseas))
        #expect(!mcAgoda.regions.contains(.hongKongMacau))

        let visaCrossBorder = try #require(byID["visa-crossborder-super-cashback-8pct"])
        #expect(visaCrossBorder.regions.contains(.overseas))
        #expect(!visaCrossBorder.regions.contains(.hongKongMacau))

        let mcDutyFree = try #require(byID["mastercard-overseas-dutyfree-10pct"])
        #expect(mcDutyFree.regions.contains(.hongKongMacau))
        #expect(mcDutyFree.regions.contains(.overseas))

        // Even when user is in Beijing with strictCityMatch, 港澳 & 境外 tabs return all matching deals
        let hkFromBeijing = RecommendationEngine.recommend(
            deals: catalog.deals,
            input: RecommendationInput(
                regionFilter: .hongKongMacau,
                location: UserLocationContext(city: "北京"),
                strictCityMatch: true,
                referenceDate: referenceDate
            )
        )
        #expect(hkFromBeijing.contains { $0.deal.id.rawValue == "hsbc-hk-redhot-dining-36pct" })
        #expect(hkFromBeijing.contains { $0.deal.id.rawValue == "unionpay-hk-uplan-cashback-5pct" })
        #expect(hkFromBeijing.allSatisfy { $0.deal.regions.contains(.hongKongMacau) })

        let overseasFromBeijing = RecommendationEngine.recommend(
            deals: catalog.deals,
            input: RecommendationInput(
                regionFilter: .overseas,
                location: UserLocationContext(city: "北京"),
                strictCityMatch: true,
                referenceDate: referenceDate
            )
        )
        #expect(overseasFromBeijing.contains { $0.deal.id.rawValue == "mastercard-agoda-hotel-cashback-12pct" })
        #expect(overseasFromBeijing.contains { $0.deal.id.rawValue == "visa-crossborder-super-cashback-8pct" })
        #expect(overseasFromBeijing.allSatisfy { $0.deal.regions.contains(.overseas) })
    }
}
