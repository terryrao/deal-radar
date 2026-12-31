import DealRadarCore
import SwiftUI

struct RadarView: View {
    @Environment(CatalogStore.self) private var catalogStore
    @Environment(WalletStore.self) private var walletStore
    @Environment(LocationService.self) private var locationService

    @State private var selectedScenario: ConsumptionScenario?
    @State private var regionFilter: DealRegion = .all
    @State private var benefitFilter: BenefitFilter = .all
    @State private var selectedCardFilter: UserCard?
    @State private var onlyHeld = false
    @State private var searchQuery = ""
    @State private var showLocationSheet = false
    @State private var showAddCardSheet = false

    private var rankedDeals: [RankedDeal] {
        let input = RecommendationInput(
            scenario: selectedScenario,
            regionFilter: regionFilter,
            location: locationService.locationContext,
            strictCityMatch: locationService.selectedCity != nil,
            heldInstitutions: walletStore.heldInstitutions,
            heldCards: walletStore.heldCards,
            selectedCardFilter: selectedCardFilter,
            cardPresets: catalogStore.availableCardPresets,
            onlyHeldInstitutions: onlyHeld,
            benefitFilter: benefitFilter,
            searchQuery: searchQuery,
            referenceDate: Date()
        )
        return RecommendationEngine.recommend(deals: catalogStore.allActiveDeals, input: input)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    #if os(macOS)
                    MacInlineSearchBar(text: $searchQuery, prompt: "搜银行、卡名、商圈、满减或返现")
                    #endif
                    headerStatusBar
                    regionSwitcher
                    scenarioStrip
                    filterControls
                    myCardsStrip

                    if let error = catalogStore.lastRefreshError {
                        refreshWarningBanner(error)
                    }

                    if case .loading = catalogStore.loadState {
                        ProgressView("正在加载优惠活动...")
                            .frame(maxWidth: .infinity)
                            .padding(.top, 48)
                    } else if rankedDeals.isEmpty {
                        emptyStateView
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
            .navigationTitle("卡惠雷达")
            .iosSearchable(text: $searchQuery, prompt: "搜银行、卡名、商圈、满减或返现")
            .toolbar {
                ToolbarItem(placement: PlatformToolbar.leading) {
                    Button {
                        showLocationSheet = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: locationService.coordinate != nil ? "location.fill" : "mappin.circle.fill")
                                .font(.subheadline)
                            Text(locationService.displayLocationLabel)
                                .font(.subheadline.weight(.semibold))
                            Image(systemName: "chevron.down")
                                .font(.caption2)
                        }
                    }
                }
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
            .sheet(isPresented: $showLocationSheet) {
                LocationPickerSheet()
            }
            .sheet(isPresented: $showAddCardSheet) {
                AddCardSheet { addedCard in
                    selectedCardFilter = addedCard
                    onlyHeld = false
                }
            }
            .onChange(of: walletStore.heldCards) { _, newCards in
                if let current = selectedCardFilter, !newCards.contains(where: { $0.id == current.id }) {
                    selectedCardFilter = nil
                }
            }
        }
    }

    private var headerStatusBar: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(catalogStore.isFreshForToday ? Color.green : Color.orange)
                .frame(width: 8, height: 8)

            if let catalog = catalogStore.currentCatalog {
                Text("数据日期 \(catalog.validForDate.isoString) · \(catalogStore.currentOrigin?.displayName ?? "") · 仅显示未过期活动")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text("等待加载官方核验目录")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text("\(rankedDeals.count) 项")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
    }

    private var regionSwitcher: some View {
        Picker("地区", selection: $regionFilter) {
            ForEach(DealRegion.allCases) { region in
                Text(region.displayName).tag(region)
            }
        }
        .pickerStyle(.segmented)
    }

    private var scenarioStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                scenarioChip(title: "全部场景", symbol: "sparkles", isSelected: selectedScenario == nil) {
                    selectedScenario = nil
                }
                ForEach(ConsumptionScenario.allCases) { scenario in
                    scenarioChip(
                        title: scenario.displayName,
                        symbol: scenario.sfSymbolName,
                        isSelected: selectedScenario == scenario
                    ) {
                        selectedScenario = selectedScenario == scenario ? nil : scenario
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var myCardsStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    showAddCardSheet = true
                } label: {
                    Label("添加信用卡", systemImage: "plus.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)

                if !walletStore.heldCards.isEmpty {
                    Button {
                        selectedCardFilter = nil
                    } label: {
                        Text("全部卡片")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(selectedCardFilter == nil ? Color.white : Color.primary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                selectedCardFilter == nil ? Color.teal : Color.appCardBackground,
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                }

                ForEach(walletStore.heldCards) { card in
                    let isSelected = selectedCardFilter?.id == card.id
                    Button {
                        selectedCardFilter = isSelected ? nil : card
                        if !isSelected { onlyHeld = false }
                    } label: {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(isSelected ? Color.white : card.bank.brandColor)
                                .frame(width: 7, height: 7)
                            Text(card.shortLabel)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            isSelected ? card.bank.brandColor : Color.appCardBackground,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func scenarioChip(
        title: String,
        symbol: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .background(
                    isSelected ? Color.accentColor : Color.appCardBackground,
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
                        if newValue { selectedCardFilter = nil }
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

    private func refreshWarningBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.exclamationmark")
                .foregroundStyle(.orange)
            Text("远程更新未成功，当前显示已验证本地数据。\(message)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var emptyStateView: some View {
        ContentUnavailableView {
            Label("当前筛选暂无活动", systemImage: "tray")
        } description: {
            if let selectedCardFilter {
                Text("「\(selectedCardFilter.name)」在当前城市或场景下暂无可用活动，可切换为「全国」或清除卡筛选。")
            } else if onlyHeld && !walletStore.hasAnyHeldSelection {
                Text("尚未添加任何信用卡，添加后即可自动过滤专属优惠。")
            } else {
                Text("可尝试切换为「全国」或取消部分筛选条件。")
            }
        } actions: {
            HStack(spacing: 10) {
                if onlyHeld && !walletStore.hasAnyHeldSelection {
                    Button("添加我的信用卡") {
                        showAddCardSheet = true
                    }
                    .buttonStyle(.borderedProminent)
                }
                Button("重置筛选") {
                    selectedScenario = nil
                    regionFilter = .all
                    benefitFilter = .all
                    selectedCardFilter = nil
                    onlyHeld = false
                    searchQuery = ""
                    locationService.selectCity(nil)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.top, 36)
    }
}

private struct LocationPickerSheet: View {
    @Environment(LocationService.self) private var locationService
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("实时定位") {
                    Button {
                        locationService.requestCurrentLocation()
                    } label: {
                        HStack {
                            Label("使用当前 GPS 位置智能匹配商圈", systemImage: "location.circle.fill")
                            Spacer()
                            if locationService.status == .locating {
                                ProgressView()
                            }
                        }
                    }

                    if case .denied = locationService.status {
                        Text("定位权限未开启，请前往系统设置开启，或直接在下方选择城市。")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    } else if case .failed(let msg) = locationService.status {
                        Text("定位失败：\(msg)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("手动切换城市") {
                    ForEach(LocationService.presetCities, id: \.self) { city in
                        let isSelected = (city == "全国" && locationService.selectedCity == nil)
                            || locationService.selectedCity == city
                        Button {
                            locationService.selectCity(city)
                            dismiss()
                        } label: {
                            HStack {
                                Text(city)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.tint)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("选择城市与位置")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        #if os(iOS)
        .presentationDetents([.medium, .large])
        #else
        .frame(minWidth: 360, minHeight: 460)
        #endif
    }
}
