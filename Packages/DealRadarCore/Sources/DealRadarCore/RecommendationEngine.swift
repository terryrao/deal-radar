import Foundation

public struct UserLocationContext: Equatable, Sendable {
    public let city: String?
    public let coordinate: GeoCoordinate?

    public init(city: String? = nil, coordinate: GeoCoordinate? = nil) {
        self.city = city?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.coordinate = coordinate
    }

    public static let nationwide = UserLocationContext(city: nil, coordinate: nil)
}

public enum BenefitFilter: String, CaseIterable, Sendable, Identifiable {
    case all
    case instantDiscount
    case cashback
    case perk

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .all: "全部"
        case .instantDiscount: "满减"
        case .cashback: "返现"
        case .perk: "礼遇"
        }
    }

    public func matches(_ benefit: Benefit) -> Bool {
        switch self {
        case .all: true
        case .instantDiscount: benefit.kind == .instantDiscount
        case .cashback: benefit.kind == .cashback
        case .perk: benefit.kind == .perk
        }
    }
}

public struct RecommendationInput: Equatable, Sendable {
    public var scenario: ConsumptionScenario?
    public var regionFilter: DealRegion
    public var location: UserLocationContext
    public var strictCityMatch: Bool
    public var heldInstitutions: Set<Institution>
    public var heldCards: [UserCard]
    public var selectedCardFilter: UserCard?
    public var cardPresets: [CardPreset]
    public var onlyHeldInstitutions: Bool
    public var benefitFilter: BenefitFilter
    public var searchQuery: String
    public var referenceDate: Date
    public var hourOfDay: Int?

    public init(
        scenario: ConsumptionScenario? = nil,
        regionFilter: DealRegion = .all,
        location: UserLocationContext = .nationwide,
        strictCityMatch: Bool = true,
        heldInstitutions: Set<Institution> = [],
        heldCards: [UserCard] = [],
        selectedCardFilter: UserCard? = nil,
        cardPresets: [CardPreset] = CardCatalog.allPresets,
        onlyHeldInstitutions: Bool = false,
        benefitFilter: BenefitFilter = .all,
        searchQuery: String = "",
        referenceDate: Date = Date(),
        hourOfDay: Int? = nil
    ) {
        self.scenario = scenario
        self.regionFilter = regionFilter
        self.location = location
        self.strictCityMatch = strictCityMatch
        self.heldInstitutions = heldInstitutions
        self.heldCards = heldCards
        self.selectedCardFilter = selectedCardFilter
        self.cardPresets = cardPresets
        self.onlyHeldInstitutions = onlyHeldInstitutions
        self.benefitFilter = benefitFilter
        self.searchQuery = searchQuery
        self.referenceDate = referenceDate
        self.hourOfDay = hourOfDay
    }
}

public enum RecommendationReason: Equatable, Sendable {
    case nearbyHotspot(name: String, distanceKm: Double)
    case cityMatch(city: String)
    case crossBorderMatch
    case nationwideAvailable
    case scenarioMatch(ConsumptionScenario)
    case timeOfDayBoost(ConsumptionScenario)
    case heldInstitution(Institution)
    case matchedCard(String)
    case highValue(String)
    case endingSoon(days: Int)

    public var badgeText: String {
        switch self {
        case .nearbyHotspot(let name, let distanceKm):
            if distanceKm < 1.0 {
                return "距\(name) \(Int((distanceKm * 1000).rounded()))m"
            }
            return String(format: "距%@ %.1fkm", name, distanceKm)
        case .cityMatch(let city):
            return "\(city)可用"
        case .crossBorderMatch:
            return "跨境与港澳优选"
        case .nationwideAvailable:
            return "全国通用"
        case .scenarioMatch(let scenario):
            return "\(scenario.displayName)推荐"
        case .timeOfDayBoost(let scenario):
            return "当前时段\(scenario.displayName)"
        case .heldInstitution(let institution):
            return "已持有\(institution.shortName)"
        case .matchedCard(let name):
            return "适用 \(name)"
        case .highValue(let label):
            return label
        case .endingSoon(let days):
            return days == 0 ? "今日到期" : "剩\(days)天结束"
        }
    }
}

public struct RankedDeal: Equatable, Sendable, Identifiable {
    public var id: DealID { deal.id }
    public let deal: Deal
    public let score: Double
    public let daysRemaining: Int
    public let nearestDistanceKm: Double?
    public let reasons: [RecommendationReason]
}

public enum RecommendationEngine {
    public static func recommend(
        deals: [Deal],
        input: RecommendationInput,
        timeZone: TimeZone = .asiaShanghai
    ) -> [RankedDeal] {
        let activeDeals = ActiveDealFilter.activeDeals(
            from: deals,
            on: input.referenceDate,
            timeZone: timeZone
        )
        let today = CalendarDay.today(in: timeZone, from: input.referenceDate)
        let normalizedQuery = input.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let hour = input.hourOfDay ?? currentHour(from: input.referenceDate, timeZone: timeZone)

        var ranked: [RankedDeal] = []
        ranked.reserveCapacity(activeDeals.count)

        for deal in activeDeals {
            guard let daysLeft = deal.validity.daysRemaining(from: today) else {
                continue
            }
            if input.regionFilter != .all, !deal.regions.contains(input.regionFilter) {
                continue
            }
            if let targetScenario = input.scenario, !deal.scenarios.contains(targetScenario) {
                continue
            }
            if let selectedCard = input.selectedCardFilter {
                if !CardDealMatcher.matches(deal: deal, card: selectedCard, presets: input.cardPresets) {
                    continue
                }
            } else if input.onlyHeldInstitutions {
                if !input.heldCards.isEmpty {
                    let matchesAnyCard = !CardDealMatcher.matchingCards(
                        for: deal,
                        from: input.heldCards,
                        presets: input.cardPresets
                    ).isEmpty
                    let matchesLegacyInstitution = input.heldInstitutions.contains(deal.institution)
                    if !matchesAnyCard && !matchesLegacyInstitution {
                        continue
                    }
                } else if !input.heldInstitutions.contains(deal.institution) {
                    continue
                }
            }
            if !input.benefitFilter.matches(deal.benefit) {
                continue
            }
            if !normalizedQuery.isEmpty, !matchesSearchQuery(deal, query: normalizedQuery) {
                continue
            }

            let nearest = nearestHotspot(for: deal, from: input.location.coordinate)
            let bypassCityFilterForRegion = input.regionFilter == .hongKongMacau || input.regionFilter == .overseas
            if !bypassCityFilterForRegion,
               input.strictCityMatch,
               let userCity = input.location.city,
               !isEligibleForCity(deal, city: userCity)
            {
                continue
            }

            var score = 0.0
            var candidates: [(priority: Double, reason: RecommendationReason)] = []

            if let nearest {
                if nearest.distanceKm <= 5.0 {
                    let proximityBonus = 48.0 * (1.0 - min(nearest.distanceKm, 5.0) / 6.0)
                    score += proximityBonus
                    candidates.append((95, .nearbyHotspot(name: nearest.hotspot.name, distanceKm: nearest.distanceKm)))
                } else if nearest.distanceKm <= 25.0 {
                    score += 22.0
                    candidates.append((70, .nearbyHotspot(name: nearest.hotspot.name, distanceKm: nearest.distanceKm)))
                }
            }

            if let userCity = input.location.city {
                if deal.geo.cities.contains(userCity) {
                    score += 24.0
                    candidates.append((75, .cityMatch(city: userCity)))
                } else if userCity == "香港" || userCity == "澳门" || userCity == "深圳",
                          deal.geo.scope == .hongKongMacau || deal.scenarios.contains(.crossBorder)
                {
                    score += userCity == "深圳" ? 12.0 : 26.0
                    candidates.append((72, .crossBorderMatch))
                } else if deal.geo.scope == .nationwideMainland || deal.geo.scope == .onlineGlobal {
                    score += 10.0
                    candidates.append((30, .nationwideAvailable))
                }
            } else if deal.geo.scope == .nationwideMainland || deal.geo.scope == .onlineGlobal {
                score += 8.0
                candidates.append((25, .nationwideAvailable))
            }

            if let selectedScenario = input.scenario, deal.scenarios.contains(selectedScenario) {
                score += 25.0
                candidates.append((80, .scenarioMatch(selectedScenario)))
            } else if let boostScenario = timeOfDayScenarioBoost(hour: hour),
                      deal.scenarios.contains(boostScenario)
            {
                score += 11.0
                candidates.append((55, .timeOfDayBoost(boostScenario)))
            }

            if let matchedCard = input.selectedCardFilter
                ?? CardDealMatcher.matchingCards(for: deal, from: input.heldCards, presets: input.cardPresets).first
            {
                score += 24.0
                candidates.append((88, .matchedCard(matchedCard.name)))
            } else if input.heldInstitutions.contains(deal.institution) {
                score += 20.0
                candidates.append((85, .heldInstitution(deal.institution)))
            }

            let referenceSpend = input.scenario?.typicalSpendCny
                ?? deal.scenarios.first?.typicalSpendCny
                ?? 200
            let savingsRate = deal.benefit.effectiveSavingsRate(forSpendCny: referenceSpend)
            score += min(savingsRate * 100.0, 35.0)
            if savingsRate >= 0.10 {
                candidates.append((65, .highValue("力度\(deal.benefit.summary)")))
            }

            if daysLeft <= 7 {
                score += 8.0
                candidates.append((90, .endingSoon(days: daysLeft)))
            }

            let selectedReasons = candidates
                .sorted { $0.priority > $1.priority }
                .prefix(3)
                .map(\.reason)

            ranked.append(
                RankedDeal(
                    deal: deal,
                    score: score,
                    daysRemaining: daysLeft,
                    nearestDistanceKm: nearest?.distanceKm,
                    reasons: Array(selectedReasons)
                )
            )
        }

        ranked.sort { lhs, rhs in
            if abs(lhs.score - rhs.score) > 0.0001 {
                return lhs.score > rhs.score
            }
            if lhs.daysRemaining != rhs.daysRemaining {
                return lhs.daysRemaining < rhs.daysRemaining
            }
            return lhs.deal.id.rawValue < rhs.deal.id.rawValue
        }

        return ranked
    }

    private static func isEligibleForCity(_ deal: Deal, city: String) -> Bool {
        switch deal.geo.scope {
        case .nationwideMainland, .onlineGlobal:
            return true
        case .cities:
            return deal.geo.cities.contains(city)
        case .hongKongMacau:
            if deal.geo.cities.contains(city) { return true }
            return city == "香港" || city == "澳门" || city == "深圳"
        }
    }

    private static func nearestHotspot(
        for deal: Deal,
        from coordinate: GeoCoordinate?
    ) -> (hotspot: GeoHotspot, distanceKm: Double)? {
        guard let coordinate else { return nil }
        return deal.geo.hotspots
            .map { ($0, coordinate.distanceKm(to: $0.coordinate)) }
            .min { $0.1 < $1.1 }
    }

    private static func matchesSearchQuery(_ deal: Deal, query: String) -> Bool {
        let fields = [
            deal.title,
            deal.subtitle,
            deal.institution.displayName,
            deal.institution.shortName,
            deal.benefit.summary,
            deal.geo.regionLabel,
            deal.termsSummary,
        ] + deal.applicableCards + deal.scenarios.map(\.displayName) + deal.geo.cities

        return fields.contains { $0.lowercased().contains(query) }
    }

    private static func timeOfDayScenarioBoost(hour: Int) -> ConsumptionScenario? {
        switch hour {
        case 7...10, 14...16:
            .coffeeTea
        case 11...13, 18...21:
            .dining
        case 22...23:
            .ecommerce
        default:
            nil
        }
    }

    private static func currentHour(from date: Date, timeZone: TimeZone) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.component(.hour, from: date)
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
