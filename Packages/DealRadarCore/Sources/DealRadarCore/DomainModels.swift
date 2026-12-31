import Foundation

public extension TimeZone {
    static let asiaShanghai: TimeZone = {
        guard let tz = TimeZone(identifier: "Asia/Shanghai") else {
            preconditionFailure("Asia/Shanghai timezone is required")
        }
        return tz
    }()
}

public struct DealID: Hashable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: String

    public init?(_ rawValue: String) {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        self.rawValue = trimmed
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let valid = DealID(raw) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "DealID cannot be empty")
        }
        self = valid
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public var description: String { rawValue }
}

public enum InstitutionKind: String, Codable, Sendable, CaseIterable {
    case cardNetwork
    case bank
    case partner

    public var displayName: String {
        switch self {
        case .cardNetwork: "卡组织"
        case .bank: "银行"
        case .partner: "出行与支付平台"
        }
    }
}

public enum Institution: String, Codable, Sendable, CaseIterable, Identifiable {
    case unionpay
    case mastercard
    case visa
    case boc
    case cmb
    case cmbc
    case hsbcHK = "hsbc_hk"
    case octopus

    public var id: String { rawValue }

    public static let cardNetworks: [Institution] = [.unionpay, .mastercard, .visa]
    public static let banks: [Institution] = [.boc, .cmb, .cmbc, .hsbcHK]
    public static let partners: [Institution] = [.octopus]

    public var kind: InstitutionKind {
        switch self {
        case .unionpay, .mastercard, .visa:
            .cardNetwork
        case .boc, .cmb, .cmbc, .hsbcHK:
            .bank
        case .octopus:
            .partner
        }
    }

    public var displayName: String {
        switch self {
        case .unionpay: "中国银联"
        case .mastercard: "万事达卡"
        case .visa: "Visa"
        case .boc: "中国银行"
        case .cmb: "招商银行"
        case .cmbc: "民生银行"
        case .hsbcHK: "香港汇丰银行"
        case .octopus: "香港八达通"
        }
    }

    public var shortName: String {
        switch self {
        case .unionpay: "银联"
        case .mastercard: "万事达"
        case .visa: "Visa"
        case .boc: "中行"
        case .cmb: "招行"
        case .cmbc: "民生"
        case .hsbcHK: "汇丰HK"
        case .octopus: "八达通"
        }
    }

    public var accentHex: String {
        switch self {
        case .unionpay: "00447C"
        case .mastercard: "EB001B"
        case .visa: "1A1F71"
        case .boc: "B81C22"
        case .cmb: "C8102E"
        case .cmbc: "007A5E"
        case .hsbcHK: "DB0011"
        case .octopus: "F58220"
        }
    }

    public var officialHomeURL: URL {
        switch self {
        case .unionpay: URL(string: "https://www.unionpayintl.com/cardholderServ/serviceCenter/merchant?language=cn")!
        case .mastercard: URL(string: "https://specials.priceless.com/zh-cn/homepage")!
        case .visa: URL(string: "https://www.visa.cn/zh_cn/visa-offers-and-perks/")!
        case .boc: URL(string: "https://www.boc.cn/bcservice/bi3/")!
        case .cmb: URL(string: "https://cc.cmbchina.com/")!
        case .cmbc: URL(string: "https://creditcard.cmbc.com.cn/")!
        case .hsbcHK: URL(string: "https://www.redhotoffers.hsbc.com.hk/sc/")!
        case .octopus: URL(string: "https://www.octopus.com.hk/sc/consumer/latest-promotions/index.html")!
        }
    }
}

public enum ConsumptionScenario: String, Codable, Sendable, CaseIterable, Identifiable {
    case dining
    case coffeeTea
    case supermarket
    case commute
    case hotelTravel
    case ecommerce
    case crossBorder
    case entertainment

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .dining: "餐饮"
        case .coffeeTea: "咖啡茶饮"
        case .supermarket: "商超"
        case .commute: "通勤出行"
        case .hotelTravel: "酒店差旅"
        case .ecommerce: "网购电商"
        case .crossBorder: "跨境海淘"
        case .entertainment: "影音娱乐"
        }
    }

    public var sfSymbolName: String {
        switch self {
        case .dining: "fork.knife"
        case .coffeeTea: "cup.and.saucer.fill"
        case .supermarket: "cart.fill"
        case .commute: "tram.fill"
        case .hotelTravel: "bed.double.fill"
        case .ecommerce: "bag.fill"
        case .crossBorder: "airplane"
        case .entertainment: "ticket.fill"
        }
    }

    public var typicalSpendCny: Decimal {
        switch self {
        case .dining: 200
        case .coffeeTea: 35
        case .supermarket: 250
        case .commute: 10
        case .hotelTravel: 1200
        case .ecommerce: 300
        case .crossBorder: 1000
        case .entertainment: 80
        }
    }
}

public enum BenefitKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case instantDiscount
    case cashback
    case perk

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .instantDiscount: "满减"
        case .cashback: "返现"
        case .perk: "礼遇"
        }
    }
}

public enum Benefit: Equatable, Sendable {
    case instantDiscount(thresholdCny: Decimal, discountCny: Decimal, maxCapCny: Decimal?, summary: String)
    case cashback(ratePercent: Decimal, thresholdCny: Decimal?, maxCapCny: Decimal?, summary: String)
    case perk(estimatedValueCny: Decimal?, summary: String)

    public var kind: BenefitKind {
        switch self {
        case .instantDiscount: .instantDiscount
        case .cashback: .cashback
        case .perk: .perk
        }
    }

    public var kindLabel: String { kind.displayName }

    public var summary: String {
        switch self {
        case .instantDiscount(_, _, _, let summary),
             .cashback(_, _, _, let summary),
             .perk(_, let summary):
            summary
        }
    }

    public var maxCapCny: Decimal? {
        switch self {
        case .instantDiscount(_, _, let cap, _),
             .cashback(_, _, let cap, _):
            cap
        case .perk:
            nil
        }
    }

    public func effectiveSavingsRate(forSpendCny spend: Decimal) -> Double {
        let baseSpend = NSDecimalNumber(decimal: max(spend, 1)).doubleValue
        switch self {
        case .instantDiscount(let threshold, let discount, let maxCap, _):
            let effectiveBase = max(baseSpend, NSDecimalNumber(decimal: threshold).doubleValue)
            var savings = NSDecimalNumber(decimal: discount).doubleValue
            if let maxCap {
                savings = min(savings, NSDecimalNumber(decimal: maxCap).doubleValue)
            }
            return min(max(savings / effectiveBase, 0), 1)
        case .cashback(let ratePercent, let threshold, let maxCap, _):
            let effectiveBase = max(baseSpend, NSDecimalNumber(decimal: threshold ?? 0).doubleValue)
            let rate = NSDecimalNumber(decimal: ratePercent).doubleValue / 100.0
            var savings = effectiveBase * rate
            if let maxCap {
                savings = min(savings, NSDecimalNumber(decimal: maxCap).doubleValue)
            }
            return min(max(savings / effectiveBase, 0), 1)
        case .perk(let estimatedValue, _):
            guard let estimatedValue else { return 0.05 }
            let est = NSDecimalNumber(decimal: estimatedValue).doubleValue
            return min(max(est / max(baseSpend, est * 2), 0.04), 0.35)
        }
    }
}

public struct GeoCoordinate: Equatable, Codable, Sendable {
    public let latitude: Double
    public let longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    public func distanceKm(to other: GeoCoordinate) -> Double {
        let earthRadiusKm = 6371.0
        let dLat = (other.latitude - latitude) * .pi / 180.0
        let dLon = (other.longitude - longitude) * .pi / 180.0
        let lat1 = latitude * .pi / 180.0
        let lat2 = other.latitude * .pi / 180.0

        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        let c = 2 * atan2(sqrt(a), sqrt(max(1 - a, 0)))
        return earthRadiusKm * c
    }
}

public struct GeoHotspot: Equatable, Codable, Sendable, Identifiable {
    public var id: String { "\(city)-\(name)" }
    public let name: String
    public let city: String
    public let coordinate: GeoCoordinate
    public let radiusKm: Double

    public init(name: String, city: String, coordinate: GeoCoordinate, radiusKm: Double) {
        self.name = name
        self.city = city
        self.coordinate = coordinate
        self.radiusKm = radiusKm
    }
}

public enum GeoScope: String, Codable, Sendable {
    case nationwideMainland
    case cities
    case hongKongMacau
    case onlineGlobal
}

public enum DealRegion: String, CaseIterable, Codable, Sendable, Identifiable {
    case all
    case mainland
    case hongKongMacau
    case overseas

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .all: "全部"
        case .mainland: "内地"
        case .hongKongMacau: "港澳"
        case .overseas: "境外"
        }
    }

    public var navigationTitle: String {
        switch self {
        case .all: "全部优惠"
        case .mainland: "内地优惠"
        case .hongKongMacau: "港澳优惠"
        case .overseas: "境外优惠"
        }
    }

    public var subtitle: String {
        switch self {
        case .all: "全部适用地区活动"
        case .mainland: "中国内地商户与全国通用活动"
        case .hongKongMacau: "中国香港及澳门商户、餐饮与购物活动"
        case .overseas: "海外线下、跨境旅游、免税店与全球线上返现"
        }
    }

    public var sfSymbolName: String {
        switch self {
        case .all: "globe"
        case .mainland: "map.fill"
        case .hongKongMacau: "building.2.fill"
        case .overseas: "airplane.departure"
        }
    }
}

public struct GeoCoverage: Equatable, Sendable {
    public let scope: GeoScope
    public let cities: [String]
    public let regionLabel: String
    public let hotspots: [GeoHotspot]

    public init(scope: GeoScope, cities: [String], regionLabel: String, hotspots: [GeoHotspot]) {
        self.scope = scope
        self.cities = cities
        self.regionLabel = regionLabel
        self.hotspots = hotspots
    }
}

public struct CalendarDay: Comparable, Hashable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public init?(year: Int, month: Int, day: Int) {
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = .asiaShanghai
        components.year = year
        components.month = month
        components.day = day
        guard let date = components.date else { return nil }
        let roundTrip = components.calendar!.dateComponents(in: .asiaShanghai, from: date)
        guard roundTrip.year == year, roundTrip.month == month, roundTrip.day == day else {
            return nil
        }
        self.year = year
        self.month = month
        self.day = day
    }

    public init?(isoString: String) {
        let parts = isoString.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2])
        else {
            return nil
        }
        self.init(year: y, month: m, day: d)
    }

    public static func today(in timeZone: TimeZone = .asiaShanghai, from date: Date = Date()) -> CalendarDay {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return CalendarDay(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)!
    }

    public var isoString: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public var description: String { isoString }

    public func daysUntil(_ other: CalendarDay) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .asiaShanghai
        let start = calendar.date(from: DateComponents(year: year, month: month, day: day))!
        let end = calendar.date(from: DateComponents(year: other.year, month: other.month, day: other.day))!
        return calendar.dateComponents([.day], from: start, to: end).day ?? 0
    }

    public static func < (lhs: CalendarDay, rhs: CalendarDay) -> Bool {
        if lhs.year != rhs.year { return lhs.year < rhs.year }
        if lhs.month != rhs.month { return lhs.month < rhs.month }
        return lhs.day < rhs.day
    }
}

public struct ValidityWindow: Equatable, Sendable {
    public let validFrom: CalendarDay
    public let validUntil: CalendarDay

    public init?(validFrom: CalendarDay, validUntil: CalendarDay) {
        guard validUntil >= validFrom else { return nil }
        self.validFrom = validFrom
        self.validUntil = validUntil
    }

    public func isActive(on day: CalendarDay) -> Bool {
        day <= validUntil
    }

    public func daysRemaining(from day: CalendarDay) -> Int? {
        guard day <= validUntil else { return nil }
        return max(0, day.daysUntil(validUntil))
    }
}

public struct Deal: Equatable, Sendable, Identifiable {
    public let id: DealID
    public let institution: Institution
    public let title: String
    public let subtitle: String
    public let benefit: Benefit
    public let scenarios: [ConsumptionScenario]
    public let geo: GeoCoverage
    public let validity: ValidityWindow
    public let applicableCards: [String]
    public let requiresEnrollment: Bool
    public let enrollmentHint: String?
    public let termsSummary: String
    public let sourceName: String
    public let sourceURL: URL
    public let verifiedAt: CalendarDay

    public var isOctopusRelated: Bool {
        if institution == .octopus { return true }
        let text = "\(title) \(subtitle) \(geo.regionLabel) \(termsSummary)".lowercased()
        return text.contains("八达通") || text.contains("octopus") || text.contains("乐悠咭")
    }

    public var regions: Set<DealRegion> {
        var result = Set<DealRegion>()
        let text = "\(title) \(subtitle) \(geo.regionLabel)".lowercased()
        let hkMacauCities: Set<String> = ["香港", "澳门"]

        if institution == .octopus
            || geo.scope == .hongKongMacau
            || geo.cities.contains(where: { hkMacauCities.contains($0) })
            || text.contains("港澳")
            || text.contains("香港")
            || text.contains("澳门")
            || text.contains("八达通")
            || text.contains("乐悠咭")
        {
            result.insert(.hongKongMacau)
        }

        let overseasMarkers = [
            "境外", "海外", "全球", "日本", "大阪", "阪急", "澳洲", "墨尔本",
            "布里斯班", "新加坡", "新航", "海淘", "外币", "康养", "lanserhof",
            "chiva-som", "gha",
        ]
        if geo.scope == .onlineGlobal || overseasMarkers.contains(where: { text.contains($0) }) {
            result.insert(.overseas)
        }

        if geo.scope == .nationwideMainland
            || (geo.scope == .cities && geo.cities.contains(where: { !hkMacauCities.contains($0) }))
            || text.contains("内地")
            || text.contains("全国")
        {
            result.insert(.mainland)
        }

        if result.isEmpty {
            result.insert(.mainland)
        }
        return result
    }

    public init(
        id: DealID,
        institution: Institution,
        title: String,
        subtitle: String,
        benefit: Benefit,
        scenarios: [ConsumptionScenario],
        geo: GeoCoverage,
        validity: ValidityWindow,
        applicableCards: [String],
        requiresEnrollment: Bool,
        enrollmentHint: String?,
        termsSummary: String,
        sourceName: String,
        sourceURL: URL,
        verifiedAt: CalendarDay
    ) {
        self.id = id
        self.institution = institution
        self.title = title
        self.subtitle = subtitle
        self.benefit = benefit
        self.scenarios = scenarios
        self.geo = geo
        self.validity = validity
        self.applicableCards = applicableCards
        self.requiresEnrollment = requiresEnrollment
        self.enrollmentHint = enrollmentHint
        self.termsSummary = termsSummary
        self.sourceName = sourceName
        self.sourceURL = sourceURL
        self.verifiedAt = verifiedAt
    }
}

public enum SourceFetchStatus: String, Codable, Sendable {
    case liveFetched = "live_fetched"
    case verifiedBulletin = "verified_bulletin"
    case skippedRobots = "skipped_robots"
    case blockedWAF = "blocked_waf"
    case brokenLink = "broken_link"
    case networkUnavailable = "network_unavailable"

    public var displayName: String {
        switch self {
        case .liveFetched: "已通过 Playwright 实时核验"
        case .verifiedBulletin: "官方公告核验"
        case .skippedRobots: "遵守robots协议跳过直抓"
        case .blockedWAF: "受官网防火墙保护（请点官方页查看）"
        case .brokenLink: "官方链接待修复（检测到404）"
        case .networkUnavailable: "离线回退至已核验数据"
        }
    }
}

public struct CatalogSourceStatus: Equatable, Sendable, Identifiable {
    public var id: Institution { institution }
    public let institution: Institution
    public let displayName: String
    public let officialURL: URL
    public let channelType: String
    public let fetchStatus: SourceFetchStatus
    public let robotsAllowed: Bool
    public let checkedAt: Date
    public let activeDealCount: Int

    public init(
        institution: Institution,
        displayName: String,
        officialURL: URL,
        channelType: String,
        fetchStatus: SourceFetchStatus,
        robotsAllowed: Bool,
        checkedAt: Date,
        activeDealCount: Int
    ) {
        self.institution = institution
        self.displayName = displayName
        self.officialURL = officialURL
        self.channelType = channelType
        self.fetchStatus = fetchStatus
        self.robotsAllowed = robotsAllowed
        self.checkedAt = checkedAt
        self.activeDealCount = activeDealCount
    }
}

public struct DealCatalog: Equatable, Sendable {
    public let schemaVersion: Int
    public let generatedAt: Date
    public let validForDate: CalendarDay
    public let timezoneIdentifier: String
    public let sources: [CatalogSourceStatus]
    public let cardPresets: [CardPreset]
    public let deals: [Deal]

    public init(
        schemaVersion: Int,
        generatedAt: Date,
        validForDate: CalendarDay,
        timezoneIdentifier: String,
        sources: [CatalogSourceStatus],
        cardPresets: [CardPreset] = CardCatalog.allPresets,
        deals: [Deal]
    ) {
        self.schemaVersion = schemaVersion
        self.generatedAt = generatedAt
        self.validForDate = validForDate
        self.timezoneIdentifier = timezoneIdentifier
        self.sources = sources
        self.cardPresets = cardPresets
        self.deals = deals
    }
}

public enum CatalogOrigin: Equatable, Sendable {
    case remote
    case diskCache
    case bundled

    public var displayName: String {
        switch self {
        case .remote: "云端每日更新"
        case .diskCache: "本地缓存"
        case .bundled: "内置离线目录"
        }
    }
}

public enum CatalogLoadState: Equatable, Sendable {
    case idle
    case loading
    case loaded(DealCatalog, origin: CatalogOrigin)
    case failed(String)
}
