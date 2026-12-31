import DealRadarCore
import SwiftUI

struct OctopusDealsView: View {
    private enum OctopusCategory: String, CaseIterable, Identifiable {
        case all
        case topUp
        case autoReload
        case appRebate

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .all: "全部"
            case .topUp: "充值立减"
            case .autoReload: "自动增值"
            case .appRebate: "消费回赠"
            }
        }

        func matches(_ deal: Deal) -> Bool {
            if self == .all { return true }
            let text = "\(deal.title) \(deal.subtitle) \(deal.geo.regionLabel)".lowercased()
            switch self {
            case .all:
                return true
            case .topUp:
                return text.contains("充值")
                    || text.contains("apple")
                    || text.contains("huawei")
                    || text.contains("手机八达通")
                    || text.contains("银联")
            case .autoReload:
                return text.contains("自动增值") || text.contains("aavs")
            case .appRebate:
                let isTopUp = OctopusCategory.topUp.matches(deal)
                let isAuto = OctopusCategory.autoReload.matches(deal)
                return (!isTopUp && !isAuto)
                    || text.contains("回赠")
                    || text.contains("qr")
                    || text.contains("旅游")
                    || text.contains("计程车")
            }
        }
    }

    private static let octopusOfficialURL = URL(string: "https://www.octopus.com.hk/sc/consumer/latest-promotions/index.html")!
    private static let unionPayHKURL = URL(string: "https://www.unionpayintl.com/cardholderServ/serviceCenter/merchant?language=cn&countryId=1006040")!

    @Environment(CatalogStore.self) private var catalogStore
    @Environment(WalletStore.self) private var walletStore

    @State private var selectedCategory: OctopusCategory = .all
    @State private var onlyHeld = false
    @State private var officialSheetURL: URL?
    @State private var showAddCardSheet = false

    private var allOctopusDeals: [Deal] {
        catalogStore.allActiveDeals.filter(\.isOctopusRelated)
    }

    private var filteredDeals: [Deal] {
        allOctopusDeals.filter { deal in
            guard selectedCategory.matches(deal) else { return false }
            guard onlyHeld else { return true }
            return isMatchedByWallet(deal)
        }
    }

    private func isMatchedByWallet(_ deal: Deal) -> Bool {
        let matchedCards = CardDealMatcher.matchingCards(
            for: deal,
            from: walletStore.heldCards,
            presets: catalogStore.availableCardPresets
        )
        if !matchedCards.isEmpty {
            return true
        }
        return walletStore.heldInstitutions.contains(deal.institution)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                summaryBanner
                filterRow

                if filteredDeals.isEmpty {
                    ContentUnavailableView {
                        Label("暂无匹配的八达通活动", systemImage: "wave.3.right.circle")
                    } description: {
                        Text("可切换分类或关闭「已持卡」筛选查看全部进行中活动。")
                    } actions: {
                        Button("重置筛选") {
                            selectedCategory = .all
                            onlyHeld = false
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(.top, 28)
                } else {
                    ForEach(filteredDeals) { deal in
                        NavigationLink {
                            DealDetailView(deal: deal)
                        } label: {
                            DealCardView(
                                deal: deal,
                                daysRemaining: ActiveDealFilter.daysRemaining(for: deal, on: Date()),
                                reasons: dealReasons(for: deal),
                                isHeld: isMatchedByWallet(deal)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                officialLinksCard
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(Color.appGroupedBackground)
        .navigationTitle("八达通专区")
        .inlineNavigationTitle()
        .officialBrowserSheet(url: $officialSheetURL)
        .sheet(isPresented: $showAddCardSheet) {
            AddCardSheet()
        }
    }

    private func dealReasons(for deal: Deal) -> [RecommendationReason] {
        let matched = CardDealMatcher.matchingCards(
            for: deal,
            from: walletStore.heldCards,
            presets: catalogStore.availableCardPresets
        )
        if let first = matched.first {
            return [.matchedCard(first.name)]
        }
        return []
    }

    private var summaryBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: "wave.3.right.circle.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Institution.octopus.brandColor, in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text("八达通充值与回赠（\(filteredDeals.count) 项）")
                        .font(.subheadline.weight(.semibold))
                    Text("支持匹配大陆银联借记卡（如中行借记卡）及信用卡参与的 Apple Pay / 华为钱包充值立减与自动增值回赠。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
                Spacer(minLength: 0)
            }

            Text("提示：云闪付 App 与银行手机银行内专属名额无公开网页接口，请通过下方官方入口实时核对剩余名额。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(Color.appCardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var filterRow: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(OctopusCategory.allCases) { category in
                        let isSelected = selectedCategory == category
                        Button {
                            selectedCategory = category
                        } label: {
                            Text(category.displayName)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .foregroundStyle(isSelected ? Color.white : Color.primary)
                                .background(
                                    isSelected ? Institution.octopus.brandColor : Color.appCardBackground,
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }

            Toggle(isOn: Binding(
                get: { onlyHeld },
                set: { newValue in
                    if newValue && !walletStore.hasAnyHeldSelection {
                        showAddCardSheet = true
                    } else {
                        onlyHeld = newValue
                    }
                }
            )) {
                Text("已持卡")
                    .font(.caption.weight(.semibold))
            }
            .toggleStyle(.button)
            .tint(.accentColor)
            .fixedSize()
        }
    }

    private var officialLinksCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("官方核验与名额入口")
                .font(.subheadline.weight(.semibold))

            Button {
                PlatformBrowser.open(Self.octopusOfficialURL, sheetBinding: $officialSheetURL)
            } label: {
                Label("打开香港八达通官方优惠页", systemImage: "safari")
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Institution.octopus.brandColor)

            Button {
                PlatformBrowser.open(Self.unionPayHKURL, sheetBinding: $officialSheetURL)
            } label: {
                Label("打开银联国际香港优惠页", systemImage: "safari")
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(Institution.unionpay.brandColor)
        }
        .padding(14)
        .background(Color.appCardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
