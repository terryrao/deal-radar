import Foundation
import Testing
@testable import DealRadarCore

@Suite("CardCatalog and CardDealMatcher tests")
struct CardDealMatcherTests {
    private let referenceDate = ISO8601DateFormatter().date(from: "2026-12-31T04:00:00Z")!

    private func loadRealCatalog() throws -> DealCatalog {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let catalogURL = repoRoot.appendingPathComponent("data/catalog.json")
        let data = try Data(contentsOf: catalogURL)
        return try CatalogParser.parse(data: data)
    }

    private func loadRealCatalogDeals() throws -> [Deal] {
        try loadRealCatalog().deals.filter { !$0.id.rawValue.contains("-pw-") }
    }

    @Test("Typing '汇丰银联双币信用卡' resolves HSBC Pulse and filters exact eligible deals")
    func hsbcUnionPayDualCurrencyMatchesPulseAndUnionPayOnly() throws {
        let catalog = try loadRealCatalog()
        let deals = catalog.deals.filter { !$0.id.rawValue.contains("-pw-") }
        let presets = catalog.cardPresets
        let inferred = CardCatalog.inferAttributes(fromText: "汇丰银联双币信用卡", in: presets)
        #expect(inferred.matchedPreset?.id == "hsbc-pulse-unionpay")
        #expect(inferred.bank == .hsbcHK)
        #expect(inferred.network == .unionpay)
        #expect(inferred.tier == .diamond)

        let card = CardCatalog.makeUserCard(
            name: "汇丰银联双币信用卡",
            bank: inferred.bank!,
            network: inferred.network!,
            tier: inferred.tier,
            preset: inferred.matchedPreset,
            in: presets
        )

        let matchedIDs = Set(deals.filter { CardDealMatcher.matches(deal: $0, card: card, presets: presets) }.map(\.id.rawValue))

        // Should match HSBC Pulse + all 4 UnionPay network deals
        #expect(matchedIDs.contains("hsbc-hk-pulse-mainland-cashback-44pct"))
        #expect(matchedIDs.contains("unionpay-dining-weekend-100-30"))
        #expect(matchedIDs.contains("unionpay-transit-daily-50pct"))
        #expect(matchedIDs.contains("unionpay-hk-uplan-cashback-5pct"))
        #expect(matchedIDs.contains("unionpay-diamond-airport-lounge"))
        #expect(matchedIDs.count == 5)

        // Must NOT match other HSBC cards, Visa, Mastercard, or other banks
        #expect(!matchedIDs.contains("hsbc-hk-red-online-4pct"))
        #expect(!matchedIDs.contains("hsbc-hk-redhot-dining-36pct"))
        #expect(!matchedIDs.contains("hsbc-hk-everymile-travel-perk"))
        #expect(!matchedIDs.contains("visa-crossborder-super-cashback-8pct"))
        #expect(!matchedIDs.contains("mastercard-agoda-hotel-cashback-12pct"))
    }

    @Test("CMB standard UnionPay card excludes platinum-only airport lounge deals")
    func cmbStandardExcludesPlatinumOnlyPerks() throws {
        let deals = try loadRealCatalogDeals()
        let preset = CardCatalog.preset(withID: "cmb-unionpay-standard")!
        let card = CardCatalog.makeUserCard(
            name: preset.name,
            bank: preset.bank,
            network: preset.network,
            tier: preset.tier,
            preset: preset
        )
        let matchedIDs = Set(deals.filter { CardDealMatcher.matches(deal: $0, card: card) }.map(\.id.rawValue))

        #expect(matchedIDs.contains("cmb-wednesday-dining-100-50"))
        #expect(matchedIDs.contains("cmb-coffee-199-coupon"))
        #expect(matchedIDs.contains("cmb-movie-ticket-50-15"))
        #expect(matchedIDs.contains("unionpay-dining-weekend-100-30"))
        #expect(matchedIDs.contains("unionpay-transit-daily-50pct"))
        #expect(matchedIDs.contains("unionpay-hk-uplan-cashback-5pct"))
        #expect(!matchedIDs.contains("cmb-classic-platinum-airport-perk"))
        #expect(!matchedIDs.contains("unionpay-diamond-airport-lounge"))
    }

    @Test("CMBC Sam's Club card matches Sam's cashback and CMBC UnionPay offers")
    func cmbcSamsCardMatchesProperly() throws {
        let deals = try loadRealCatalogDeals()
        let preset = CardCatalog.preset(withID: "cmbc-sams-unionpay")!
        let card = CardCatalog.makeUserCard(
            name: preset.name,
            bank: preset.bank,
            network: preset.network,
            tier: preset.tier,
            preset: preset
        )
        let matchedIDs = Set(deals.filter { CardDealMatcher.matches(deal: $0, card: card) }.map(\.id.rawValue))

        #expect(matchedIDs.contains("cmbc-sams-club-cashback-2pct"))
        #expect(matchedIDs.contains("cmbc-ecommerce-alipay-wechat-100-15"))
        #expect(matchedIDs.contains("cmbc-daily-commute-subway-5-2"))
        #expect(matchedIDs.contains("unionpay-diamond-airport-lounge")) // rule allows platinum
        #expect(!matchedIDs.contains("boc-supermarket-weekend-100-20"))
    }

    @Test("RecommendationEngine filters by selectedCardFilter and attaches matchedCard badge")
    func recommendationEngineFiltersBySpecificCard() throws {
        let deals = try loadRealCatalogDeals()
        let preset = CardCatalog.preset(withID: "hsbc-pulse-unionpay")!
        let card = CardCatalog.makeUserCard(
            name: preset.name,
            bank: preset.bank,
            network: preset.network,
            tier: preset.tier,
            preset: preset
        )
        let ranked = RecommendationEngine.recommend(
            deals: deals,
            input: RecommendationInput(
                heldCards: [card],
                selectedCardFilter: card,
                referenceDate: referenceDate
            )
        )
        #expect(ranked.count == 5)
        #expect(ranked.allSatisfy { $0.reasons.contains(.matchedCard(card.name)) })
    }
}
