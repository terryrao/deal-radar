import DealRadarCore
import SwiftUI

struct RootTabView: View {
    var body: some View {
        TabView {
            RadarView()
                .tabItem {
                    Label("推荐", systemImage: "location.magnifyingglass")
                }

            InstitutionsView()
                .tabItem {
                    Label("卡组织与银行", systemImage: "building.columns.fill")
                }

            WalletView()
                .tabItem {
                    Label("我的卡包", systemImage: "creditcard.and.123")
                }
        }
    }
}
