import DealRadarCore
import SwiftUI

struct DealDetailView: View {
    let deal: Deal

    @Environment(WalletStore.self) private var walletStore
    @Environment(LocationService.self) private var locationService
    @State private var activeSafariURL: URL?

    private var daysRemaining: Int? {
        ActiveDealFilter.daysRemaining(for: deal, on: Date())
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                summaryHeader

                infoCard(title: "活动时间") {
                    HStack {
                        Text("\(deal.validity.validFrom.isoString) 至 \(deal.validity.validUntil.isoString)")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        if let daysRemaining {
                            Text(daysRemaining == 0 ? "今日截止" : "剩余 \(daysRemaining) 天")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(daysRemaining <= 7 ? .orange : .secondary)
                        } else {
                            Text("已过期")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.red)
                        }
                    }
                }

                infoCard(title: "适用场景与卡种") {
                    VStack(alignment: .leading, spacing: 10) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(deal.scenarios) { scenario in
                                    Label(scenario.displayName, systemImage: scenario.sfSymbolName)
                                        .font(.caption.weight(.medium))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(Color(.tertiarySystemFill), in: Capsule())
                                }
                            }
                        }

                        ForEach(deal.applicableCards, id: \.self) { card in
                            HStack(spacing: 6) {
                                Image(systemName: "creditcard")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(card)
                                    .font(.subheadline)
                            }
                        }
                    }
                }

                if deal.requiresEnrollment {
                    infoCard(title: "需要提前报名") {
                        Label(
                            deal.enrollmentHint ?? "消费前请通过官方渠道完成活动登记。",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                    }
                }

                infoCard(title: "覆盖地区与推荐商圈") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(deal.geo.regionLabel)
                            .font(.subheadline.weight(.medium))

                        if !deal.geo.hotspots.isEmpty {
                            ForEach(deal.geo.hotspots) { spot in
                                HStack {
                                    Text("\(spot.city) · \(spot.name)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    if let coord = locationService.coordinate {
                                        let km = coord.distanceKm(to: spot.coordinate)
                                        Text(km < 1 ? "\(Int((km * 1000).rounded()))m" : String(format: "%.1fkm", km))
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.blue)
                                    }
                                }
                            }
                        }
                    }
                }

                infoCard(title: "细则与合法来源说明") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(deal.termsSummary)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Divider()
                        HStack {
                            Text("来源：\(deal.sourceName)")
                            Spacer()
                            Text("核验日期：\(deal.verifiedAt.isoString)")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }

                Button {
                    activeSafariURL = deal.sourceURL
                } label: {
                    Label("前往官方活动页核验与参与", systemImage: "safari.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(deal.institution.brandColor)
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("优惠详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    walletStore.toggleFavorite(deal.id)
                } label: {
                    Image(systemName: walletStore.isFavorite(deal.id) ? "bookmark.fill" : "bookmark")
                }
                .accessibilityLabel("收藏活动")
            }
        }
        .sheet(item: $activeSafariURL) { url in
            SafariSheetView(url: url)
                .ignoresSafeArea()
        }
    }

    private var summaryHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(deal.institution.displayName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(deal.institution.brandColor, in: Capsule())

                Spacer()

                Text(deal.benefit.summary)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(deal.benefit.kind == .perk ? Color.indigo : Color.red)
            }

            Text(deal.title)
                .font(.title2.weight(.bold))

            Text(deal.subtitle)
                .font(.body)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func infoCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
