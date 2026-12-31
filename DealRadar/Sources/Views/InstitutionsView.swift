import DealRadarCore
import SwiftUI

struct InstitutionsView: View {
    @Environment(CatalogStore.self) private var catalogStore
    @Environment(WalletStore.self) private var walletStore

    var body: some View {
        NavigationStack {
            List {
                Section("卡组织（3）") {
                    ForEach(Institution.cardNetworks) { institution in
                        institutionRow(institution)
                    }
                }

                Section("合作银行（4）") {
                    ForEach(Institution.banks) { institution in
                        institutionRow(institution)
                    }
                }

                Section("港澳出行平台（1）") {
                    ForEach(Institution.partners) { institution in
                        institutionRow(institution)
                    }
                }
            }
            .navigationTitle("卡组织与银行")
        }
    }

    private func institutionRow(_ institution: Institution) -> some View {
        let deals = catalogStore.activeDeals(for: institution)
        return NavigationLink {
            InstitutionDetailView(institution: institution)
        } label: {
            HStack(spacing: 12) {
                Text(institution.shortName)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 34)
                    .background(institution.brandColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(institution.displayName)
                            .font(.headline)
                        if walletStore.isHeld(institution) {
                            Text("已持卡")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tint)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.12), in: Capsule())
                        }
                    }

                    if let topDeal = deals.first {
                        Text("热门：\(topDeal.benefit.summary) · \(topDeal.title)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text("暂无未过期活动")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                Text("\(deals.count)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.appChipFill, in: Capsule())
            }
            .padding(.vertical, 2)
        }
    }
}

struct InstitutionDetailView: View {
    let institution: Institution

    @Environment(CatalogStore.self) private var catalogStore
    @Environment(WalletStore.self) private var walletStore
    @State private var benefitFilter: BenefitFilter = .all
    @State private var officialSheetURL: URL?

    private var filteredDeals: [Deal] {
        catalogStore.activeDeals(for: institution)
            .filter { benefitFilter.matches($0.benefit) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(institution.kind.displayName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("\(filteredDeals.count) 项进行中活动")
                            .font(.headline)
                    }
                    Spacer()
                    Button {
                        walletStore.toggleInstitution(institution)
                    } label: {
                        Label(
                            walletStore.isHeld(institution) ? "已持卡" : "加入卡包",
                            systemImage: walletStore.isHeld(institution) ? "checkmark.circle.fill" : "plus.circle"
                        )
                        .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                }

                Picker("优惠类型", selection: $benefitFilter) {
                    ForEach(BenefitFilter.allCases) { filter in
                        Text(filter.displayName).tag(filter)
                    }
                }
                .pickerStyle(.segmented)

                Button {
                    PlatformBrowser.open(institution.officialHomeURL, sheetBinding: $officialSheetURL)
                } label: {
                    Label("打开\(institution.displayName)官方活动页", systemImage: "safari")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(institution.brandColor)

                ForEach(filteredDeals) { deal in
                    NavigationLink {
                        DealDetailView(deal: deal)
                    } label: {
                        DealCardView(
                            deal: deal,
                            daysRemaining: ActiveDealFilter.daysRemaining(for: deal, on: Date()),
                            reasons: [],
                            isHeld: walletStore.isHeld(institution)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .background(Color.appGroupedBackground)
        .navigationTitle(institution.displayName)
        .officialBrowserSheet(url: $officialSheetURL)
    }
}

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}
