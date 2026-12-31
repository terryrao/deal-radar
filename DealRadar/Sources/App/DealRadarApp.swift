import BackgroundTasks
import SwiftUI

@main
struct DealRadarApp: App {
    nonisolated static let dailyRefreshTaskIdentifier = "com.terryrao.dealradar.daily-refresh"

    @Environment(\.scenePhase) private var scenePhase
    @State private var catalogStore = CatalogStore()
    @State private var walletStore = WalletStore()
    @State private var locationService = LocationService()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(catalogStore)
                .environment(walletStore)
                .environment(locationService)
                .task {
                    await catalogStore.refreshIfStaleForToday()
                }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                Self.scheduleDailyRefresh()
            } else if newPhase == .active {
                Task {
                    await catalogStore.refreshIfStaleForToday()
                }
            }
        }
        .backgroundTask(.appRefresh(Self.dailyRefreshTaskIdentifier)) {
            await catalogStore.refresh(force: false)
            Self.scheduleDailyRefresh()
        }
    }

    nonisolated private static func scheduleDailyRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: dailyRefreshTaskIdentifier)
        request.earliestBeginDate = Calendar.current.date(byAdding: .hour, value: 12, to: Date())
        try? BGTaskScheduler.shared.submit(request)
    }
}
