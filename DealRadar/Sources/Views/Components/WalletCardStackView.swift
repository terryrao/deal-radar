import DealRadarCore
import SwiftUI

struct WalletCardStackView: View {
    let cards: [UserCard]
    let matchCountProvider: (UserCard) -> Int
    @Binding var isExpanded: Bool
    let onRemoveCard: (UserCard) -> Void

    private let cardHeight: CGFloat = 172
    private let collapsedOffset: CGFloat = 52
    private let expandedSpacing: CGFloat = 14
    private let stackSpring = Animation.spring(response: 0.42, dampingFraction: 0.82)

    private var totalHeight: CGFloat {
        guard !cards.isEmpty else { return 0 }
        if isExpanded {
            return CGFloat(cards.count) * cardHeight
                + CGFloat(max(0, cards.count - 1)) * expandedSpacing
        } else {
            return cardHeight + CGFloat(max(0, cards.count - 1)) * collapsedOffset
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                WalletBankCardFace(
                    card: card,
                    matchCount: matchCountProvider(card),
                    isExpanded: isExpanded,
                    isFrontmost: index == cards.count - 1,
                    totalCardCount: cards.count,
                    cardHeight: cardHeight,
                    onToggleExpand: {
                        withAnimation(stackSpring) {
                            isExpanded.toggle()
                        }
                    },
                    onRemove: {
                        onRemoveCard(card)
                    }
                )
                .offset(
                    y: isExpanded
                        ? CGFloat(index) * (cardHeight + expandedSpacing)
                        : CGFloat(index) * collapsedOffset
                )
                .zIndex(Double(index))
                .animation(stackSpring, value: isExpanded)
            }
        }
        .frame(maxWidth: .infinity, minHeight: totalHeight, maxHeight: totalHeight, alignment: .top)
        .padding(.vertical, 4)
        .animation(stackSpring, value: isExpanded)
    }
}

private struct BankCardTheme {
    let topColor: Color
    let bottomColor: Color
    let accentGlow: Color
    let monogramBackground: Color
    let monogramText: String

    static func resolve(for card: UserCard) -> BankCardTheme {
        let lowerName = card.name.lowercased()
        switch card.bank {
        case .hsbcHK:
            if lowerName.contains("red") || card.name.contains("红卡") {
                return BankCardTheme(
                    topColor: Color(hex: "D91920"),
                    bottomColor: Color(hex: "7A0A10"),
                    accentGlow: Color(hex: "FF6B6B"),
                    monogramBackground: Color.white.opacity(0.2),
                    monogramText: "汇"
                )
            }
            if card.tier == .diamond || lowerName.contains("pulse") {
                return BankCardTheme(
                    topColor: Color(hex: "20252E"),
                    bottomColor: Color(hex: "0D1117"),
                    accentGlow: Color(hex: "DB0011"),
                    monogramBackground: Color(hex: "DB0011"),
                    monogramText: "汇"
                )
            }
            if card.name.contains("蓝狮子") || (card.cardType == .debit && card.network == .mastercard) {
                return BankCardTheme(
                    topColor: Color(hex: "104282"),
                    bottomColor: Color(hex: "071E40"),
                    accentGlow: Color(hex: "3D8BFF"),
                    monogramBackground: Color(hex: "DB0011"),
                    monogramText: "汇"
                )
            }
            return BankCardTheme(
                topColor: Color(hex: "2C313C"),
                bottomColor: Color(hex: "181B22"),
                accentGlow: Color(hex: "DB0011"),
                monogramBackground: Color(hex: "DB0011"),
                monogramText: "汇"
            )

        case .boc:
            if card.cardType == .debit {
                return BankCardTheme(
                    topColor: Color(hex: "8E1B22"),
                    bottomColor: Color(hex: "4E0A10"),
                    accentGlow: Color(hex: "D4AF6A"),
                    monogramBackground: Color.white.opacity(0.2),
                    monogramText: "中"
                )
            }
            if card.tier == .diamond {
                return BankCardTheme(
                    topColor: Color(hex: "221E1A"),
                    bottomColor: Color(hex: "0F0D0B"),
                    accentGlow: Color(hex: "C8A15A"),
                    monogramBackground: Color(hex: "B81C22"),
                    monogramText: "中"
                )
            }
            return BankCardTheme(
                topColor: Color(hex: "B81C22"),
                bottomColor: Color(hex: "6A0E14"),
                accentGlow: Color(hex: "E06666"),
                monogramBackground: Color.white.opacity(0.2),
                monogramText: "中"
            )

        case .cmb:
            if card.cardType == .debit || card.name.contains("一卡通") {
                return BankCardTheme(
                    topColor: Color(hex: "B87B14"),
                    bottomColor: Color(hex: "6E4406"),
                    accentGlow: Color(hex: "F3C86A"),
                    monogramBackground: Color.white.opacity(0.22),
                    monogramText: "招"
                )
            }
            if card.tier >= .platinum {
                return BankCardTheme(
                    topColor: Color(hex: "2B2722"),
                    bottomColor: Color(hex: "141210"),
                    accentGlow: Color(hex: "D4AF6A"),
                    monogramBackground: Color(hex: "C8102E"),
                    monogramText: "招"
                )
            }
            return BankCardTheme(
                topColor: Color(hex: "C8102E"),
                bottomColor: Color(hex: "7A091B"),
                accentGlow: Color(hex: "FF5C77"),
                monogramBackground: Color.white.opacity(0.2),
                monogramText: "招"
            )

        case .cmbc:
            if card.name.contains("山姆") {
                return BankCardTheme(
                    topColor: Color(hex: "0B3C6E"),
                    bottomColor: Color(hex: "062040"),
                    accentGlow: Color(hex: "009B77"),
                    monogramBackground: Color(hex: "007A5E"),
                    monogramText: "民"
                )
            }
            return BankCardTheme(
                topColor: Color(hex: "007A5E"),
                bottomColor: Color(hex: "004236"),
                accentGlow: Color(hex: "0B5AA2"),
                monogramBackground: Color.white.opacity(0.2),
                monogramText: "民"
            )

        default:
            return BankCardTheme(
                topColor: card.bank.brandColor,
                bottomColor: card.bank.brandColor.opacity(0.72),
                accentGlow: Color.white.opacity(0.35),
                monogramBackground: Color.white.opacity(0.2),
                monogramText: String(card.bank.shortName.prefix(1))
            )
        }
    }
}

private struct WalletBankCardFace: View {
    let card: UserCard
    let matchCount: Int
    let isExpanded: Bool
    let isFrontmost: Bool
    let totalCardCount: Int
    let cardHeight: CGFloat
    let onToggleExpand: () -> Void
    let onRemove: () -> Void

    private var theme: BankCardTheme {
        BankCardTheme.resolve(for: card)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        VStack(alignment: .leading, spacing: 0) {
            headerRow
            Spacer(minLength: 8)
            middleRow
            Spacer(minLength: 10)
            footerRow
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 13)
        .frame(maxWidth: .infinity, minHeight: cardHeight, maxHeight: cardHeight, alignment: .topLeading)
        .background {
            ZStack {
                LinearGradient(
                    colors: [theme.topColor, theme.bottomColor],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                RadialGradient(
                    colors: [theme.accentGlow.opacity(0.36), Color.clear],
                    center: .topTrailing,
                    startRadius: 8,
                    endRadius: 190
                )

                LinearGradient(
                    colors: [
                        Color.white.opacity(0.14),
                        Color.white.opacity(0.02),
                        Color.clear,
                    ],
                    startPoint: .topLeading,
                    endPoint: .center
                )
            }
        }
        .clipShape(shape)
        .overlay {
            shape.stroke(Color.white.opacity(0.22), lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.24), radius: isExpanded ? 8 : 6, x: 0, y: isExpanded ? 4 : -2)
        .contentShape(shape)
        .onTapGesture {
            onToggleExpand()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(card.bank.displayName) \(card.name)，\(matchCount) 项可用优惠")
        .accessibilityHint(isExpanded ? "点击收起银行卡" : "点击展开全部银行卡")
    }

    private var headerRow: some View {
        HStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(theme.monogramBackground)
                Text(theme.monogramText)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 24, height: 24)

            Text(card.bank.displayName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)

            Text(card.cardType == .debit ? "借记卡" : card.tier.shortName)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.92))
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(Color.white.opacity(0.18), in: Capsule())

            Spacer(minLength: 6)

            networkEmblem
        }
    }

    private var middleRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                emvChip
                Image(systemName: "wave.3.right")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.68))
            }

            Text(card.name)
                .font(.headline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
        }
    }

    private var footerRow: some View {
        HStack(spacing: 8) {
            Text("\(matchCount) 项可用优惠")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.16), in: Capsule())

            Spacer()

            if isExpanded {
                Button(role: .destructive) {
                    onRemove()
                } label: {
                    Label("移除", systemImage: "trash")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.28), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("移除\(card.name)")
            } else if isFrontmost {
                if totalCardCount > 1 {
                    HStack(spacing: 3) {
                        Text("点击展开全部 \(totalCardCount) 张")
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                    }
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.22), in: Capsule())
                } else {
                    Text("点击管理")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.22), in: Capsule())
                }
            }
        }
    }

    private var emvChip: some View {
        let chipShape = RoundedRectangle(cornerRadius: 4.5, style: .continuous)
        return ZStack {
            chipShape
                .fill(
                    LinearGradient(
                        colors: [Color(hex: "F1DFB6"), Color(hex: "C9AD6E"), Color(hex: "E6D19E")],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            chipShape
                .stroke(Color.black.opacity(0.22), lineWidth: 0.7)
            HStack(spacing: 0) {
                Rectangle().fill(Color.black.opacity(0.18)).frame(width: 0.6)
                Spacer()
                Rectangle().fill(Color.black.opacity(0.18)).frame(width: 0.6)
            }
            .padding(.horizontal, 9)
            Rectangle()
                .fill(Color.black.opacity(0.18))
                .frame(height: 0.6)
        }
        .frame(width: 30, height: 22)
    }

    @ViewBuilder
    private var networkEmblem: some View {
        switch card.network {
        case .unionpay:
            HStack(spacing: 0) {
                Color(hex: "E21836")
                Color(hex: "00447C")
                Color(hex: "007B84")
            }
            .frame(width: 40, height: 22)
            .overlay {
                Text("银联")
                    .font(.system(size: 9.5, weight: .heavy))
                    .foregroundStyle(.white)
            }
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(Color.white.opacity(0.35), lineWidth: 0.6)
            }

        case .mastercard:
            ZStack {
                Circle()
                    .fill(Color(hex: "EB001B"))
                    .frame(width: 20, height: 20)
                    .offset(x: -6)
                Circle()
                    .fill(Color(hex: "F79E1B").opacity(0.92))
                    .frame(width: 20, height: 20)
                    .offset(x: 6)
            }
            .frame(width: 36, height: 22)

        case .visa:
            Text("VISA")
                .font(.system(size: 16, weight: .black))
                .italic()
                .foregroundStyle(.white)
                .shadow(color: Color.black.opacity(0.25), radius: 1, x: 0, y: 1)

        default:
            Text(card.network.shortName)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white)
        }
    }
}
