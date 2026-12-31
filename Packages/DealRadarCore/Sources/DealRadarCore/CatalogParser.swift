import Foundation

public enum CatalogParseError: Error, Equatable, Sendable {
    case invalidJSON
    case unsupportedSchemaVersion(Int)
    case invalidTimestamp(String)
    case invalidDate(String)
    case missingRequiredField(String)
}

public struct CatalogParseResult: Equatable, Sendable {
    public let catalog: DealCatalog
    public let droppedDealCount: Int
    public let droppedReasons: [String]
}

public enum CatalogParser {
    public static let supportedSchemaVersion = 1

    public static func parse(data: Data) throws -> DealCatalog {
        let result = try parseResilient(data: data)
        return result.catalog
    }

    public static func parseResilient(data: Data) throws -> CatalogParseResult {
        let decoder = JSONDecoder()
        let raw: RawCatalog
        do {
            raw = try decoder.decode(RawCatalog.self, from: data)
        } catch {
            throw CatalogParseError.invalidJSON
        }

        guard raw.schemaVersion == supportedSchemaVersion else {
            throw CatalogParseError.unsupportedSchemaVersion(raw.schemaVersion)
        }

        guard let generatedAt = parseISO8601(raw.generatedAt) else {
            throw CatalogParseError.invalidTimestamp(raw.generatedAt)
        }

        guard let validForDate = CalendarDay(isoString: raw.validForDate) else {
            throw CatalogParseError.invalidDate(raw.validForDate)
        }

        var sources: [CatalogSourceStatus] = []
        for rawSource in raw.sources {
            guard let inst = Institution(rawValue: rawSource.institution),
                  let url = validateHTTPSURL(rawSource.officialUrl),
                  let checkedAt = parseISO8601(rawSource.checkedAt),
                  let fetchStatus = SourceFetchStatus(rawValue: rawSource.fetchStatus)
            else {
                continue
            }
            sources.append(
                CatalogSourceStatus(
                    institution: inst,
                    displayName: rawSource.displayName,
                    officialURL: url,
                    channelType: rawSource.channelType,
                    fetchStatus: fetchStatus,
                    robotsAllowed: rawSource.robotsAllowed,
                    checkedAt: checkedAt,
                    activeDealCount: max(0, rawSource.activeDealCount)
                )
            )
        }

        var deals: [Deal] = []
        var droppedReasons: [String] = []
        var seenIDs = Set<DealID>()

        for rawDeal in raw.deals {
            switch validateDeal(rawDeal) {
            case .success(let deal):
                if seenIDs.insert(deal.id).inserted {
                    deals.append(deal)
                }
            case .failure(let reason):
                droppedReasons.append("\(rawDeal.id): \(reason.message)")
            }
        }

        var cardPresets: [CardPreset] = []
        var seenPresetIDs = Set<String>()
        for rawPreset in raw.cardPresets ?? [] {
            guard let preset = validateCardPreset(rawPreset) else {
                continue
            }
            if seenPresetIDs.insert(preset.id).inserted {
                cardPresets.append(preset)
            }
        }
        let resolvedPresets = cardPresets.isEmpty ? CardCatalog.allPresets : cardPresets

        let catalog = DealCatalog(
            schemaVersion: raw.schemaVersion,
            generatedAt: generatedAt,
            validForDate: validForDate,
            timezoneIdentifier: raw.timezone,
            sources: sources,
            cardPresets: resolvedPresets,
            deals: deals
        )
        return CatalogParseResult(
            catalog: catalog,
            droppedDealCount: droppedReasons.count,
            droppedReasons: droppedReasons
        )
    }

    private struct DealValidationError: Error {
        let message: String
    }

    private static func validateDeal(_ raw: RawDeal) -> Result<Deal, DealValidationError> {
        guard let dealID = DealID(raw.id) else {
            return .failure(DealValidationError(message: "empty id"))
        }
        guard let institution = Institution(rawValue: raw.institution) else {
            return .failure(DealValidationError(message: "invalid institution"))
        }
        guard !raw.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(DealValidationError(message: "empty title"))
        }
        guard !raw.sourceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(DealValidationError(message: "empty sourceName"))
        }
        guard let sourceURL = validateHTTPSURL(raw.sourceUrl) else {
            return .failure(DealValidationError(message: "sourceUrl must be https"))
        }
        guard let validFrom = CalendarDay(isoString: raw.validFrom),
              let validUntil = CalendarDay(isoString: raw.validUntil),
              let validity = ValidityWindow(validFrom: validFrom, validUntil: validUntil)
        else {
            return .failure(DealValidationError(message: "invalid validity window"))
        }
        guard let verifiedAt = CalendarDay(isoString: raw.verifiedAt) else {
            return .failure(DealValidationError(message: "invalid verifiedAt"))
        }

        let scenarios = raw.scenarios.compactMap(ConsumptionScenario.init(rawValue:))
        guard !scenarios.isEmpty, scenarios.count == raw.scenarios.count else {
            return .failure(DealValidationError(message: "invalid scenarios"))
        }

        let cards = raw.applicableCards.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !cards.isEmpty else {
            return .failure(DealValidationError(message: "empty applicableCards"))
        }

        guard let benefit = validateBenefit(raw.benefit) else {
            return .failure(DealValidationError(message: "invalid benefit"))
        }

        guard let geo = validateGeo(raw.geo) else {
            return .failure(DealValidationError(message: "invalid geo"))
        }

        return .success(
            Deal(
                id: dealID,
                institution: institution,
                title: raw.title,
                subtitle: raw.subtitle,
                benefit: benefit,
                scenarios: scenarios,
                geo: geo,
                validity: validity,
                applicableCards: cards,
                requiresEnrollment: raw.requiresEnrollment,
                enrollmentHint: raw.enrollmentHint,
                termsSummary: raw.termsSummary,
                sourceName: raw.sourceName,
                sourceURL: sourceURL,
                verifiedAt: verifiedAt
            )
        )
    }

    private static func validateBenefit(_ raw: RawBenefit) -> Benefit? {
        let summary = raw.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !summary.isEmpty, let kind = BenefitKind(rawValue: raw.kind) else {
            return nil
        }

        switch kind {
        case .instantDiscount:
            guard let threshold = raw.thresholdCny, threshold > 0,
                  let discount = raw.discountCny, discount > 0
            else {
                return nil
            }
            if let cap = raw.maxCapCny, cap <= 0 { return nil }
            return .instantDiscount(
                thresholdCny: Decimal(threshold),
                discountCny: Decimal(discount),
                maxCapCny: raw.maxCapCny.map { Decimal($0) },
                summary: summary
            )
        case .cashback:
            guard let rate = raw.ratePercent, rate > 0, rate <= 100 else {
                return nil
            }
            if let threshold = raw.thresholdCny, threshold < 0 { return nil }
            if let cap = raw.maxCapCny, cap <= 0 { return nil }
            return .cashback(
                ratePercent: Decimal(rate),
                thresholdCny: raw.thresholdCny.map { Decimal($0) },
                maxCapCny: raw.maxCapCny.map { Decimal($0) },
                summary: summary
            )
        case .perk:
            if let est = raw.estimatedValueCny, est <= 0 { return nil }
            return .perk(
                estimatedValueCny: raw.estimatedValueCny.map { Decimal($0) },
                summary: summary
            )
        }
    }

    private static func validateGeo(_ raw: RawGeo) -> GeoCoverage? {
        guard let scope = GeoScope(rawValue: raw.scope),
              !raw.regionLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return nil
        }

        var hotspots: [GeoHotspot] = []
        for hs in raw.hotspots {
            guard !hs.name.isEmpty,
                  !hs.city.isEmpty,
                  (-90...90).contains(hs.latitude),
                  (-180...180).contains(hs.longitude),
                  hs.radiusKm > 0
            else {
                return nil
            }
            hotspots.append(
                GeoHotspot(
                    name: hs.name,
                    city: hs.city,
                    coordinate: GeoCoordinate(latitude: hs.latitude, longitude: hs.longitude),
                    radiusKm: hs.radiusKm
                )
            )
        }

        return GeoCoverage(
            scope: scope,
            cities: raw.cities,
            regionLabel: raw.regionLabel,
            hotspots: hotspots
        )
    }

    private static func validateHTTPSURL(_ string: String) -> URL? {
        guard let url = URL(string: string),
              url.scheme?.lowercased() == "https",
              url.host != nil
        else {
            return nil
        }
        return url
    }

    private static func parseISO8601(_ string: String) -> Date? {
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: string) {
            return date
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: string)
    }

    private static func validateCardPreset(_ raw: RawCardPreset) -> CardPreset? {
        let id = raw.id.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = raw.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty,
              !name.isEmpty,
              let bank = Institution(rawValue: raw.bank), bank.kind == .bank,
              let network = Institution(rawValue: raw.network), network.kind == .cardNetwork,
              let tier = CardTier(rawValue: raw.tier)
        else {
            return nil
        }
        let cardType: CardType
        if let rawType = raw.cardType {
            guard let parsed = CardType(rawValue: rawType) else { return nil }
            cardType = parsed
        } else {
            cardType = .credit
        }
        return CardPreset(
            id: id,
            bank: bank,
            network: network,
            name: name,
            tier: tier,
            cardType: cardType,
            aliases: raw.aliases ?? [],
            keywords: raw.keywords ?? []
        )
    }

    private struct RawCatalog: Decodable {
        let schemaVersion: Int
        let generatedAt: String
        let validForDate: String
        let timezone: String
        let sources: [RawSource]
        let cardPresets: [RawCardPreset]?
        let deals: [RawDeal]
    }

    private struct RawCardPreset: Decodable {
        let id: String
        let bank: String
        let network: String
        let name: String
        let tier: String
        let cardType: String?
        let aliases: [String]?
        let keywords: [String]?
    }

    private struct RawSource: Decodable {
        let institution: String
        let displayName: String
        let officialUrl: String
        let channelType: String
        let fetchStatus: String
        let robotsAllowed: Bool
        let checkedAt: String
        let activeDealCount: Int
    }

    private struct RawDeal: Decodable {
        let id: String
        let institution: String
        let title: String
        let subtitle: String
        let benefit: RawBenefit
        let scenarios: [String]
        let geo: RawGeo
        let validFrom: String
        let validUntil: String
        let applicableCards: [String]
        let requiresEnrollment: Bool
        let enrollmentHint: String?
        let termsSummary: String
        let sourceName: String
        let sourceUrl: String
        let verifiedAt: String
    }

    private struct RawBenefit: Decodable {
        let kind: String
        let thresholdCny: Double?
        let discountCny: Double?
        let ratePercent: Double?
        let maxCapCny: Double?
        let estimatedValueCny: Double?
        let summary: String
    }

    private struct RawGeo: Decodable {
        let scope: String
        let cities: [String]
        let regionLabel: String
        let hotspots: [RawHotspot]
    }

    private struct RawHotspot: Decodable {
        let name: String
        let city: String
        let latitude: Double
        let longitude: Double
        let radiusKm: Double
    }
}
