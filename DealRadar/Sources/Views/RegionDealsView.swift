import DealRadarCore
import SwiftUI

struct RegionDealsView: View {
    let region: DealRegion

    @Environment(CatalogStore.self) private var catalogStore
    @Environment(WalletStore.self) private var walletStore
    @Environment(LocationService.self) private var locationService

    @State private var selectedInstitution: Institution?
    @State private var benefitFilter: BenefitFilter = .all
    @State private var onlyHeld = false
    @State private var searchQuery = ""
    @State private var showAddCardSheet = false

    private var octopusDealsCount: Int {
        catalogStore.allActiveDeals.filter(\.isOctopusRelated).count
    }

    private var availableInstitutions: [Institution] {
        let present = Set(
            catalogStore.allActiveDeals
                .filter { $0.regions.contains(region) }
                .map(\.institution)
        )
        return Institution.allCases.filter { present.contains($0) }
    }

    private var rankedDeals: [RankedDeal] {
        let input = RecommendationInput(
            regionFilter: region,
            location: locationService.locationContext,
            strictCityMatch: false,
            heldInstitutions: walletStore.heldInstitutions,
            heldCards: walletStore.heldCards,
            cardPresets: catalogStore.availableCardPresets,
            onlyHeldInstitutions: onlyHeld,
            benefitFilter: benefitFilter,
            searchQuery: searchQuery,
            referenceDate: Date()
        )
        return RecommendationEngine.recommend(deals: catalogStore.allActiveDeals, input: input)
            .filter { item in
                guard let selectedInstitution else { return true }
                return item.deal.institution == selectedInstitution
            }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    #if os(macOS)
                    MacInlineSearchBar(text: $searchQuery, prompt: "搜商户、银行、卡名或返现")
                    #endif
                    headerBanner
                    if region == .hongKongMacau {
                        NavigationLink {
                            OctopusDealsView()
                        } label: {
                            octopusEntryCard
                        }
                        .buttonStyle(.plain)
                    }
                    institutionStrip
                    filterControls

                    if rankedDeals.isEmpty {
                        ContentUnavailableView {
                            Label("暂无匹配的\(region.displayName)活动", systemImage: region.sfSymbolName)
                        } description: {
                            Text("可尝试切换机构或取消部分筛选条件。")
                        } actions: {
                            Button("重置筛选") {
                                selectedInstitution = nil
                                benefitFilter = .all
                                onlyHeld = false
                                searchQuery = ""
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .padding(.top, 36)
                    } else {
                        ForEach(rankedDeals) { item in
                            NavigationLink {
                                DealDetailView(deal: item.deal)
                            } label: {
                                DealCardView(
                                    deal: item.deal,
                                    daysRemaining: item.daysRemaining,
                                    reasons: item.reasons,
                                    isHeld: !CardDealMatcher.matchingCards(
                                        for: item.deal,
                                        from: walletStore.heldCards,
                                        presets: catalogStore.availableCardPresets
                                    ).isEmpty
                                        || walletStore.heldInstitutions.contains(item.deal.institution)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .background(Color.appGroupedBackground)
            .navigationTitle(region.navigationTitle)
            .iosSearchable(text: $searchQuery, prompt: "搜商户、银行、卡名或返现")
            .toolbar {
                ToolbarItem(placement: PlatformToolbar.trailing) {
                    Button {
                        Task { await catalogStore.refresh(force: true) }
                    } label: {
                        if catalogStore.isRefreshing {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .accessibilityLabel("更新优惠目录")
                }
            }
            .refreshable {
                await catalogStore.refresh(force: true)
            }
            .sheet(isPresented: $showAddCardSheet) {
                AddCardSheet()
            }
        }
    }

    private var headerBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: region.sfSymbolName)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(region == .hongKongMacau ? Color.red : Color.indigo, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text("共 \(rankedDeals.count) 项\(region.displayName)优惠")
                    .font(.subheadline.weight(.semibold))
                Text(region.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer()
        }
        .padding(12)
        .background(Color.appCardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var octopusEntryCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "wave.3.right.circle.fill")
                .font(.title2.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(Institution.octopus.brandColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text("八达通充值与回赠专区")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text("银联 Apple Pay / 华为钱包充值立减、自动增值与官方回赠（支持大陆银联借记卡）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 6)

            HStack(spacing: 4) {
                Text("\(octopusDealsCount) 项")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Institution.octopus.brandColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Institution.octopus.brandColor.opacity(0.12), in: Capsule())
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(Color.appCardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var institutionStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                institutionChip(title: "全部机构", color: .accentColor, isSelected: selectedInstitution == nil) {
                    selectedInstitution = nil
                }
                ForEach(availableInstitutions) { institution in
                    institutionChip(
                        title: institution.shortName,
                        color: institution.brandColor,
                        isSelected: selectedInstitution == institution
                    ) {
                        selectedInstitution = selectedInstitution == institution ? nil : institution
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func institutionChip(
        title: String,
        color: Color,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .background(
                    isSelected ? color : Color.appCardBackground,
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
    }

    private var filterControls: some View {
        HStack(spacing: 8) {
            Picker("优惠类型", selection: $benefitFilter) {
                ForEach(BenefitFilter.allCases) { filter in
                    Text(filter.displayName).tag(filter)
                }
            }
            .pickerStyle(.segmented)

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
}
