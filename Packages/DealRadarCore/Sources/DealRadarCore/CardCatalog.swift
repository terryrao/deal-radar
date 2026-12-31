import Foundation

public enum CardType: String, Codable, Sendable, CaseIterable, Identifiable {
    case credit
    case debit

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .credit: "信用卡"
        case .debit: "借记卡（储蓄卡）"
        }
    }

    public var shortName: String {
        switch self {
        case .credit: "信用卡"
        case .debit: "借记卡"
        }
    }
}

public enum CardTier: String, Codable, Sendable, CaseIterable, Comparable, Identifiable {
    case standard
    case platinum
    case signature
    case diamond

    public var id: String { rawValue }

    public var rank: Int {
        switch self {
        case .standard: 0
        case .platinum: 1
        case .signature: 2
        case .diamond: 3
        }
    }

    public var displayName: String {
        switch self {
        case .standard: "普卡 / 金卡"
        case .platinum: "白金卡"
        case .signature: "御玺 / 世界卡"
        case .diamond: "钻石 / 无限 / 世界之极"
        }
    }

    public var shortName: String {
        switch self {
        case .standard: "普/金卡"
        case .platinum: "白金"
        case .signature: "御玺/世界"
        case .diamond: "钻石/无限"
        }
    }

    public static func < (lhs: CardTier, rhs: CardTier) -> Bool {
        lhs.rank < rhs.rank
    }
}

public struct CardPreset: Identifiable, Hashable, Sendable {
    public let id: String
    public let bank: Institution
    public let network: Institution
    public let name: String
    public let tier: CardTier
    public let cardType: CardType
    public let aliases: [String]
    public let keywords: [String]

    public init(
        id: String,
        bank: Institution,
        network: Institution,
        name: String,
        tier: CardTier,
        cardType: CardType = .credit,
        aliases: [String] = [],
        keywords: [String] = []
    ) {
        self.id = id
        self.bank = bank
        self.network = network
        self.name = name
        self.tier = tier
        self.cardType = cardType
        self.aliases = aliases
        self.keywords = keywords
    }
}

public struct UserCard: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let bank: Institution
    public let network: Institution
    public let name: String
    public let tier: CardTier
    public let cardType: CardType
    public let presetID: String?

    enum CodingKeys: String, CodingKey {
        case id
        case bank
        case network
        case name
        case tier
        case cardType
        case presetID
    }

    public init(
        id: String = UUID().uuidString,
        bank: Institution,
        network: Institution,
        name: String,
        tier: CardTier,
        cardType: CardType = .credit,
        presetID: String? = nil
    ) {
        self.id = id
        self.bank = bank
        self.network = network
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.tier = tier
        self.cardType = cardType
        self.presetID = presetID
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        bank = try container.decode(Institution.self, forKey: .bank)
        network = try container.decode(Institution.self, forKey: .network)
        name = try container.decode(String.self, forKey: .name)
        tier = try container.decode(CardTier.self, forKey: .tier)
        cardType = try container.decodeIfPresent(CardType.self, forKey: .cardType) ?? .credit
        presetID = try container.decodeIfPresent(String.self, forKey: .presetID)
    }

    public var shortLabel: String { name }
}

public struct InferredCardAttributes: Equatable, Sendable {
    public let bank: Institution?
    public let network: Institution?
    public let tier: CardTier
    public let cardType: CardType
    public let matchedPreset: CardPreset?

    public init(
        bank: Institution?,
        network: Institution?,
        tier: CardTier,
        cardType: CardType = .credit,
        matchedPreset: CardPreset?
    ) {
        self.bank = bank
        self.network = network
        self.tier = tier
        self.cardType = cardType
        self.matchedPreset = matchedPreset
    }
}

public enum CardCatalog {
    public static let allPresets: [CardPreset] = [
        // HSBC HK
        CardPreset(
            id: "hsbc-pulse-unionpay",
            bank: .hsbcHK,
            network: .unionpay,
            name: "汇丰 Pulse 银联双币钻石信用卡",
            tier: .diamond,
            aliases: ["汇丰银联双币信用卡", "汇丰Pulse", "Pulse", "银联双币", "汇丰银联", "汇丰银联双币"],
            keywords: ["pulse", "银联双币", "双币钻石"]
        ),
        CardPreset(
            id: "hsbc-red-mastercard",
            bank: .hsbcHK,
            network: .mastercard,
            name: "汇丰 Red 信用卡",
            tier: .platinum,
            aliases: ["汇丰Red", "Red卡", "Red", "汇丰红卡"],
            keywords: ["red"]
        ),
        CardPreset(
            id: "hsbc-visa-signature",
            bank: .hsbcHK,
            network: .visa,
            name: "汇丰 Visa Signature 卡",
            tier: .signature,
            aliases: ["汇丰VS", "Visa Signature", "汇丰Signature", "汇丰VS卡"],
            keywords: ["signature", "vs"]
        ),
        CardPreset(
            id: "hsbc-everymile-visa",
            bank: .hsbcHK,
            network: .visa,
            name: "汇丰 EveryMile 信用卡",
            tier: .signature,
            aliases: ["汇丰EM", "EveryMile", "汇丰EM卡"],
            keywords: ["everymile"]
        ),

        // Bank of China
        CardPreset(
            id: "boc-zhuojun-visa",
            bank: .boc,
            network: .visa,
            name: "中行卓隽留学卡（Visa）",
            tier: .platinum,
            aliases: ["中行卓隽", "卓隽留学卡", "中国银行卓隽"],
            keywords: ["卓隽"]
        ),
        CardPreset(
            id: "boc-allcurrency-visa",
            bank: .boc,
            network: .visa,
            name: "中行长城全币种国际芯片卡（Visa）",
            tier: .platinum,
            aliases: ["中行全币种Visa", "长城全币种", "中行全币种"],
            keywords: ["全币种", "长城全币种"]
        ),
        CardPreset(
            id: "boc-allcurrency-mc",
            bank: .boc,
            network: .mastercard,
            name: "中行长城全币种国际芯片卡（万事达）",
            tier: .platinum,
            aliases: ["中行全币种万事达", "长城全币种万事达"],
            keywords: ["全币种", "长城全币种"]
        ),
        CardPreset(
            id: "boc-unionpay-platinum",
            bank: .boc,
            network: .unionpay,
            name: "中行银联白金信用卡",
            tier: .platinum,
            aliases: ["中行银联白金", "中国银行银联卡", "中国银行白金卡"],
            keywords: ["银联"]
        ),
        CardPreset(
            id: "boc-unionpay-standard",
            bank: .boc,
            network: .unionpay,
            name: "中行银联标准信用卡",
            tier: .standard,
            aliases: ["中行标准卡", "中国银行信用卡"],
            keywords: ["标准"]
        ),

        // China Merchants Bank
        CardPreset(
            id: "cmb-classic-platinum",
            bank: .cmb,
            network: .unionpay,
            name: "招行经典版白金卡",
            tier: .platinum,
            aliases: ["招行经典白", "经典白", "经典版白金"],
            keywords: ["经典版白金", "经典白"]
        ),
        CardPreset(
            id: "cmb-free-platinum",
            bank: .cmb,
            network: .unionpay,
            name: "招行自由人生白金卡",
            tier: .platinum,
            aliases: ["招行鸟白", "自由人生"],
            keywords: ["自由人生"]
        ),
        CardPreset(
            id: "cmb-centurion-platinum",
            bank: .cmb,
            network: .mastercard,
            name: "招行百夫长白金卡",
            tier: .diamond,
            aliases: ["招行百夫长", "百夫长白金"],
            keywords: ["百夫长"]
        ),
        CardPreset(
            id: "cmb-unionpay-standard",
            bank: .cmb,
            network: .unionpay,
            name: "招行银联标准/联名信用卡",
            tier: .standard,
            aliases: ["招行标准卡", "招行银联卡", "招行YOUNG卡", "招商银行信用卡"],
            keywords: ["标准", "联名"]
        ),
        CardPreset(
            id: "cmb-allcurrency-visa",
            bank: .cmb,
            network: .visa,
            name: "招行全币种国际信用卡（Visa）",
            tier: .signature,
            aliases: ["招行全币种", "招行Visa"],
            keywords: ["全币种"]
        ),

        // China Minsheng Bank
        CardPreset(
            id: "cmbc-sams-unionpay",
            bank: .cmbc,
            network: .unionpay,
            name: "民生山姆联名信用卡",
            tier: .platinum,
            aliases: ["民生山姆", "山姆联名卡", "山姆卡"],
            keywords: ["山姆"]
        ),
        CardPreset(
            id: "cmbc-unionpay-platinum",
            bank: .cmbc,
            network: .unionpay,
            name: "民生银联白金信用卡",
            tier: .platinum,
            aliases: ["民生银联白金", "民生白金"],
            keywords: ["银联"]
        ),
        CardPreset(
            id: "cmbc-unionpay-standard",
            bank: .cmbc,
            network: .unionpay,
            name: "民生银联标准信用卡",
            tier: .standard,
            aliases: ["民生银联卡", "民生标准卡", "民生信用卡"],
            keywords: ["银联"]
        ),
        CardPreset(
            id: "cmbc-mastercard-world",
            bank: .cmbc,
            network: .mastercard,
            name: "民生万事达世界信用卡",
            tier: .signature,
            aliases: ["民生万事达", "民生世界卡"],
            keywords: ["世界卡"]
        ),

        // Mainstream debit cards
        CardPreset(
            id: "boc-unionpay-debit",
            bank: .boc,
            network: .unionpay,
            name: "中国银行长城银联借记卡",
            tier: .standard,
            cardType: .debit,
            aliases: ["中行借记卡", "中行银联借记卡", "中国银行借记卡", "中行储蓄卡", "长城借记卡"],
            keywords: ["借记卡", "储蓄卡", "长城借记"]
        ),
        CardPreset(
            id: "boc-crossborder-debit-mc",
            bank: .boc,
            network: .mastercard,
            name: "中行长城跨境通国际借记卡（万事达）",
            tier: .standard,
            cardType: .debit,
            aliases: ["中行跨境通", "跨境通借记卡", "中行跨境通借记卡"],
            keywords: ["跨境通", "借记卡"]
        ),
        CardPreset(
            id: "boc-crossborder-debit-visa",
            bank: .boc,
            network: .visa,
            name: "中行长城跨境通国际借记卡（Visa）",
            tier: .standard,
            cardType: .debit,
            aliases: ["跨境通Visa", "中行跨境通Visa"],
            keywords: ["跨境通", "借记卡"]
        ),
        CardPreset(
            id: "cmb-unionpay-debit",
            bank: .cmb,
            network: .unionpay,
            name: "招商银行一卡通银联借记卡",
            tier: .standard,
            cardType: .debit,
            aliases: ["招行一卡通", "招行借记卡", "招商银行借记卡", "招行储蓄卡"],
            keywords: ["一卡通", "借记卡", "储蓄卡"]
        ),
        CardPreset(
            id: "cmbc-unionpay-debit",
            bank: .cmbc,
            network: .unionpay,
            name: "民生银行银联借记卡",
            tier: .standard,
            cardType: .debit,
            aliases: ["民生借记卡", "民生银行借记卡", "民生储蓄卡"],
            keywords: ["借记卡", "储蓄卡"]
        ),
        CardPreset(
            id: "hsbc-hk-unionpay-debit",
            bank: .hsbcHK,
            network: .unionpay,
            name: "香港汇丰银联自动柜员机卡 / 扣账卡",
            tier: .standard,
            cardType: .debit,
            aliases: ["汇丰提款卡", "汇丰银联借记卡", "汇丰扣账卡", "香港汇丰借记卡"],
            keywords: ["提款卡", "扣账卡", "借记卡"]
        ),
        CardPreset(
            id: "hsbc-hk-mc-debit",
            bank: .hsbcHK,
            network: .mastercard,
            name: "香港汇丰万事达卡扣账卡（蓝狮子）",
            tier: .standard,
            cardType: .debit,
            aliases: ["汇丰蓝狮子", "蓝狮子", "汇丰万事达扣账卡", "HSBC Mastercard Debit"],
            keywords: ["蓝狮子", "扣账卡", "借记卡"]
        ),
    ]

    public static func preset(withID id: String?, in presets: [CardPreset] = allPresets) -> CardPreset? {
        guard let id else { return nil }
        return presets.first { $0.id == id }
    }

    public static func presets(for bank: Institution?, in presets: [CardPreset] = allPresets) -> [CardPreset] {
        guard let bank else { return presets }
        return presets.filter { $0.bank == bank }
    }

    public static func searchPresets(
        query: String,
        bank: Institution? = nil,
        in availablePresets: [CardPreset] = allPresets
    ) -> [CardPreset] {
        let pool = presets(for: bank, in: availablePresets)
        let normalizedQuery = normalize(query)
        guard !normalizedQuery.isEmpty else { return pool }

        var scored: [(score: Int, preset: CardPreset)] = []
        for preset in pool {
            let score = matchScore(preset: preset, normalizedQuery: normalizedQuery, rawQuery: query)
            if score > 0 {
                scored.append((score, preset))
            }
        }
        return scored
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return lhs.preset.id < rhs.preset.id
            }
            .map(\.preset)
    }

    public static func inferAttributes(
        fromText text: String,
        fallbackBank: Institution? = nil,
        fallbackNetwork: Institution? = nil,
        in availablePresets: [CardPreset] = allPresets
    ) -> InferredCardAttributes {
        let normalized = normalize(text)
        let matchedPreset = normalized.isEmpty ? nil : searchPresets(query: text, in: availablePresets).first

        let bank = matchedPreset?.bank ?? detectBank(in: normalized) ?? fallbackBank
        let network = matchedPreset?.network ?? detectNetwork(in: normalized) ?? fallbackNetwork
        let cardType = detectCardType(in: text.lowercased()) ?? matchedPreset?.cardType ?? .credit
        let tier = cardType == .debit ? .standard : (detectTier(in: normalized) ?? matchedPreset?.tier ?? .standard)

        return InferredCardAttributes(
            bank: bank,
            network: network,
            tier: tier,
            cardType: cardType,
            matchedPreset: matchedPreset
        )
    }

    public static func makeUserCard(
        name: String,
        bank: Institution,
        network: Institution,
        tier: CardTier,
        cardType: CardType = .credit,
        preset: CardPreset? = nil,
        in availablePresets: [CardPreset] = allPresets
    ) -> UserCard {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let suffix = cardType == .debit ? "借记卡" : "信用卡"
        let resolvedName = trimmed.isEmpty ? (preset?.name ?? "\(bank.shortName)\(network.shortName)\(suffix)") : trimmed
        let resolvedPresetID: String?
        if let preset {
            resolvedPresetID = preset.id
        } else {
            let inferred = inferAttributes(
                fromText: resolvedName,
                fallbackBank: bank,
                fallbackNetwork: network,
                in: availablePresets
            )
            if let matched = inferred.matchedPreset, matched.bank == bank, matched.network == network, matched.cardType == cardType {
                resolvedPresetID = matched.id
            } else {
                resolvedPresetID = nil
            }
        }
        return UserCard(
            id: resolvedPresetID.map { "preset:\($0)" } ?? "custom:\(UUID().uuidString)",
            bank: bank,
            network: network,
            name: resolvedName,
            tier: cardType == .debit ? .standard : tier,
            cardType: cardType,
            presetID: resolvedPresetID
        )
    }

    private static func matchScore(preset: CardPreset, normalizedQuery: String, rawQuery: String) -> Int {
        let normalizedName = normalize(preset.name)
        let normalizedAliases = preset.aliases.map(normalize)
        let detectedCardType = detectCardType(in: rawQuery.lowercased())
        if let detectedCardType, preset.cardType != detectedCardType {
            return 0
        }

        if normalizedName == normalizedQuery || normalizedAliases.contains(normalizedQuery) {
            return 100
        }
        if normalizedName.contains(normalizedQuery) || normalizedAliases.contains(where: { $0.contains(normalizedQuery) }) {
            return 85
        }
        if normalizedQuery.contains(normalizedName) || normalizedAliases.contains(where: { !$0.isEmpty && normalizedQuery.contains($0) }) {
            return 75
        }

        // Token-based fuzzy match (handles "汇丰银联双币信用卡" matching "汇丰 Pulse 银联双币钻石信用卡")
        var score = 0
        let detectedBank = detectBank(in: normalizedQuery)
        let detectedNetwork = detectNetwork(in: normalizedQuery)
        if let detectedCardType, preset.cardType == detectedCardType {
            score += 25
        }
        if let detectedBank {
            if preset.bank != detectedBank { return 0 }
            score += 30
        }
        if let detectedNetwork {
            if preset.network != detectedNetwork { return 0 }
            score += 25
        }

        for kw in preset.keywords {
            let nkw = normalize(kw)
            if !nkw.isEmpty && normalizedQuery.contains(nkw) {
                score += 40
            }
        }

        let extraTokens = rawQuery
            .lowercased()
            .split { $0.isWhitespace || $0 == "·" || $0 == "-" || $0 == "/" }
            .map(String.init)
            .filter { $0.count >= 2 }
        for token in extraTokens where normalizedName.contains(normalize(token)) {
            score += 15
        }

        return score >= 50 ? score : 0
    }

    private static func detectBank(in normalized: String) -> Institution? {
        if normalized.contains("汇丰") || normalized.contains("hsbc") { return .hsbcHK }
        if normalized.contains("招行") || normalized.contains("招商") || normalized.contains("cmb") { return .cmb }
        if normalized.contains("中行") || normalized.contains("中国银行") || normalized.contains("boc") { return .boc }
        if normalized.contains("民生") || normalized.contains("cmbc") { return .cmbc }
        return nil
    }

    private static func detectNetwork(in normalized: String) -> Institution? {
        if normalized.contains("银联") || normalized.contains("双币") || normalized.contains("62") || normalized.contains("unionpay") {
            return .unionpay
        }
        if normalized.contains("万事达") || normalized.contains("mastercard") || normalized.contains("世界卡") || normalized.contains("世界之极") {
            return .mastercard
        }
        if normalized.contains("visa") || normalized.contains("维萨") || normalized.contains("御玺") || normalized.contains("无限") || normalized.contains("signature") {
            return .visa
        }
        return nil
    }

    private static func detectCardType(in rawLowercased: String) -> CardType? {
        let debitMarkers = ["借记卡", "储蓄卡", "扣账卡", "提款卡", "一卡通", "跨境通", "蓝狮子", "debit"]
        if debitMarkers.contains(where: { rawLowercased.contains($0) }) {
            return .debit
        }
        if rawLowercased.contains("信用卡") || rawLowercased.contains("credit") {
            return .credit
        }
        return nil
    }

    private static func detectTier(in normalized: String) -> CardTier? {
        if normalized.contains("钻石") || normalized.contains("无限") || normalized.contains("世界之极") || normalized.contains("百夫长") {
            return .diamond
        }
        if normalized.contains("御玺") || normalized.contains("世界") || normalized.contains("signature") || normalized.contains("everymile") {
            return .signature
        }
        if normalized.contains("白金") {
            return .platinum
        }
        if normalized.contains("普卡") || normalized.contains("金卡") || normalized.contains("标准") {
            return .standard
        }
        return nil
    }

    static func normalize(_ value: String) -> String {
        value
            .lowercased()
            .replacingOccurrences(of: "信用卡", with: "")
            .replacingOccurrences(of: "（", with: "")
            .replacingOccurrences(of: "）", with: "")
            .replacingOccurrences(of: "(", with: "")
            .replacingOccurrences(of: ")", with: "")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: "·", with: "")
    }
}

public enum CardDealMatcher {
    private static let productKeywords: [[String]] = [
        ["pulse"],
        ["银联双币"],
        ["red"],
        ["everymile"],
        ["signature"],
        ["山姆"],
        ["经典版白金", "经典白"],
        ["自由人生"],
        ["百夫长"],
        ["卓隽"],
        ["全币种"],
    ]

    public static func matches(
        deal: Deal,
        card: UserCard,
        presets: [CardPreset] = CardCatalog.allPresets
    ) -> Bool {
        switch deal.institution.kind {
        case .bank:
            guard card.bank == deal.institution else { return false }
            return deal.applicableCards.contains { matchesBankRule($0, card: card, presets: presets) }
        case .cardNetwork:
            guard card.network == deal.institution else { return false }
            return deal.applicableCards.contains { matchesNetworkRule($0, card: card) }
        case .partner:
            return deal.applicableCards.contains { matchesPartnerRule($0, card: card) }
        }
    }

    public static func matchingCards(
        for deal: Deal,
        from cards: [UserCard],
        presets: [CardPreset] = CardCatalog.allPresets
    ) -> [UserCard] {
        cards.filter { matches(deal: deal, card: $0, presets: presets) }
    }

    private static func ruleAllowsCardType(_ rule: String, cardType: CardType) -> Bool {
        let hasDebit = rule.contains("借记卡") || rule.contains("储蓄卡") || rule.contains("扣账卡")
        let hasCredit = rule.contains("信用卡")
        switch cardType {
        case .credit:
            return !(hasDebit && !hasCredit)
        case .debit:
            return hasDebit || ((rule.contains("银联卡") || rule.contains("双币卡")) && !hasCredit)
        }
    }

    private static func matchesBankRule(_ rule: String, card: UserCard, presets: [CardPreset]) -> Bool {
        guard ruleAllowsCardType(rule, cardType: card.cardType) else { return false }
        let normalizedRule = CardCatalog.normalize(rule)
        let cardSearchCorpus = cardCorpus(for: card, presets: presets)

        if isBankWideRule(rule) {
            let allowedNetworks = mentionedNetworks(in: normalizedRule)
            if !allowedNetworks.isEmpty && !allowedNetworks.contains(card.network) {
                return false
            }
            return true
        }

        // Direct normalized substring match for custom names
        let normalizedCardName = CardCatalog.normalize(card.name)
        if !normalizedCardName.isEmpty && (normalizedRule.contains(normalizedCardName) || normalizedCardName.contains(normalizedRule)) {
            return true
        }

        // Product-specific rule check
        let requiredGroups = productKeywords.filter { group in
            group.contains { normalizedRule.contains(CardCatalog.normalize($0)) }
        }
        if !requiredGroups.isEmpty {
            let allGroupsMatch = requiredGroups.allSatisfy { group in
                group.contains { keyword in
                    let nkw = CardCatalog.normalize(keyword)
                    return cardSearchCorpus.contains(nkw)
                }
            }
            if allGroupsMatch {
                return true
            }
            return false
        }

        // Network + tier bank rules (e.g. "中行Visa/万事达白金卡")
        let allowedNetworks = mentionedNetworks(in: normalizedRule)
        if !allowedNetworks.isEmpty && !allowedNetworks.contains(card.network) {
            return false
        }
        let minTier = requiredTier(for: normalizedRule)
        return card.tier >= minTier
    }

    private static func matchesNetworkRule(_ rule: String, card: UserCard) -> Bool {
        guard ruleAllowsCardType(rule, cardType: card.cardType) else { return false }
        let normalizedRule = CardCatalog.normalize(rule)
        if normalizedRule.contains("中国大陆") && card.bank == .hsbcHK {
            return false
        }
        let minTier = requiredTier(for: normalizedRule)
        return card.tier >= minTier
    }

    private static func matchesPartnerRule(_ rule: String, card: UserCard) -> Bool {
        guard ruleAllowsCardType(rule, cardType: card.cardType) else { return false }
        if rule.contains("中银香港") {
            return false
        }
        let normalizedRule = CardCatalog.normalize(rule)
        let allowedNetworks = mentionedNetworks(in: normalizedRule)

        let mentionedBank: Institution?
        if rule.contains("汇丰") {
            mentionedBank = .hsbcHK
        } else if rule.contains("中国银行") || rule.contains("中行") {
            mentionedBank = .boc
        } else if rule.contains("招行") || rule.contains("招商") {
            mentionedBank = .cmb
        } else if rule.contains("民生") {
            mentionedBank = .cmbc
        } else {
            mentionedBank = nil
        }

        if let mentionedBank {
            guard card.bank == mentionedBank else { return false }
            if !allowedNetworks.isEmpty && !allowedNetworks.contains(card.network) {
                return false
            }
            return true
        }

        if !allowedNetworks.isEmpty {
            guard allowedNetworks.contains(card.network) else { return false }
            if normalizedRule.contains("中国大陆") && card.bank == .hsbcHK {
                return false
            }
            return true
        }

        return false
    }

    private static func isBankWideRule(_ rule: String) -> Bool {
        rule.contains("全卡种")
            || rule.contains("个人信用卡")
            || rule.contains("境内发行信用卡")
            || rule.contains("全等级")
    }

    private static func mentionedNetworks(in normalizedRule: String) -> Set<Institution> {
        var networks = Set<Institution>()
        if normalizedRule.contains("银联") || normalizedRule.contains("unionpay") {
            networks.insert(.unionpay)
        }
        if normalizedRule.contains("万事达") || normalizedRule.contains("mastercard") {
            networks.insert(.mastercard)
        }
        if normalizedRule.contains("visa") || normalizedRule.contains("维萨") {
            networks.insert(.visa)
        }
        return networks
    }

    private static func requiredTier(for normalizedRule: String) -> CardTier {
        if normalizedRule.contains("无限") || normalizedRule.contains("世界之极") || normalizedRule.contains("钻石") {
            return .diamond
        }
        if normalizedRule.contains("御玺") || normalizedRule.contains("世界卡") || normalizedRule.contains("signature") {
            return .signature
        }
        if normalizedRule.contains("白金") {
            return .platinum
        }
        return .standard
    }

    private static func cardCorpus(for card: UserCard, presets: [CardPreset]) -> String {
        var parts = [card.name]
        if let preset = CardCatalog.preset(withID: card.presetID, in: presets) {
            parts.append(preset.name)
            parts.append(contentsOf: preset.aliases)
            parts.append(contentsOf: preset.keywords)
        }
        return parts.map(CardCatalog.normalize).joined(separator: " ")
    }
}
