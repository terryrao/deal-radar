import DealRadarCore
import SwiftUI

struct DealCardView: View {
    let deal: Deal
    let daysRemaining: Int?
    let reasons: [RecommendationReason]
    let isHeld: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Text(deal.institution.shortName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(deal.institution.brandColor, in: Capsule())

                Text(deal.benefit.kindLabel)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color(.tertiarySystemFill), in: Capsule())

                if isHeld {
                    Image(systemName: "creditcard.fill")
                        .font(.caption2)
                        .foregroundStyle(.tint)
                        .accessibilityLabel("已持卡")
                }

                Spacer()

                Text(deal.benefit.summary)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(deal.benefit.kind == .perk ? Color.indigo : Color.red)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        (deal.benefit.kind == .perk ? Color.indigo : Color.red).opacity(0.11),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(deal.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                Text(deal.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            if !reasons.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(reasons.enumerated()), id: \.offset) { _, reason in
                            Text(reason.badgeText)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(reasonColor(reason))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(reasonColor(reason).opacity(0.12), in: Capsule())
                        }
                    }
                }
            }

            HStack(spacing: 10) {
                Label(deal.geo.regionLabel, systemImage: "mappin.and.ellipse")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer()

                if let daysRemaining {
                    Text(daysRemaining == 0 ? "今日截止" : "剩 \(daysRemaining) 天")
                        .font(.caption.weight(daysRemaining <= 7 ? .semibold : .regular))
                        .foregroundStyle(daysRemaining <= 7 ? Color.orange : Color.secondary)
                }
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color(.separator).opacity(0.18), lineWidth: 0.5)
        )
    }

    private func reasonColor(_ reason: RecommendationReason) -> Color {
        switch reason {
        case .endingSoon: .orange
        case .nearbyHotspot, .cityMatch, .crossBorderMatch: .blue
        case .heldInstitution: .teal
        case .highValue: .red
        case .scenarioMatch, .timeOfDayBoost: .indigo
        case .nationwideAvailable: .secondary
        }
    }
}
