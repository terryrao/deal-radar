import DealRadarCore
import SwiftUI

struct RootTabView: View {
    private enum Tab: Hashable {
        case radar
        case institutions
        case wallet
    }

    @Environment(WalletStore.self) private var walletStore
    @State private var selectedTab: Tab = .radar

    var body: some View {
        #if os(iOS)
        TabView(selection: $selectedTab) {
            RadarView()
                .tag(Tab.radar)
                .tabItem {
                    Label("推荐", systemImage: "location.magnifyingglass")
                }

            InstitutionsView()
                .tag(Tab.institutions)
                .tabItem {
                    Label("卡组织与银行", systemImage: "building.columns.fill")
                }

            WalletView()
                .tag(Tab.wallet)
                .tabItem {
                    Label("我的卡包", systemImage: "creditcard.and.123")
                }
        }
        #else
        VStack(spacing: 0) {
            Group {
                switch selectedTab {
                case .radar:
                    RadarView()
                case .institutions:
                    InstitutionsView()
                case .wallet:
                    WalletView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            HStack(spacing: 0) {
                macTabButton(
                    tab: .radar,
                    title: "推荐",
                    symbol: "location.magnifyingglass",
                    badge: nil
                )
                macTabButton(
                    tab: .institutions,
                    title: "卡组织与银行",
                    symbol: "building.columns.fill",
                    badge: nil
                )
                macTabButton(
                    tab: .wallet,
                    title: "我的卡包",
                    symbol: "creditcard.and.123",
                    badge: walletStore.heldCards.isEmpty ? nil : walletStore.heldCards.count
                )
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.appCardBackground)
        }
        #endif
    }

    #if os(macOS)
    private func macTabButton(tab: Tab, title: String, symbol: String, badge: Int?) -> some View {
        let isSelected = selectedTab == tab
        return Button {
            selectedTab = tab
        } label: {
            VStack(spacing: 3) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: symbol)
                        .font(.system(size: 16, weight: isSelected ? .semibold : .regular))
                    if let badge {
                        Text("\(badge)")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color.red, in: Capsule())
                            .offset(x: 10, y: -6)
                    }
                }
                Text(title)
                    .font(.caption2.weight(isSelected ? .semibold : .regular))
            }
            .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
    #endif
}
