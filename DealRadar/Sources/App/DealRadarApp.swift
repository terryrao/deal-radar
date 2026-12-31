import SwiftUI

#if os(iOS)
import BackgroundTasks
#endif

@main
struct DealRadarApp: App {
    #if os(iOS)
    nonisolated static let dailyRefreshTaskIdentifier = "com.terryrao.dealradar.daily-refresh"
    #endif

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
        #if os(macOS)
        .defaultSize(width: 440, height: 820)
        #endif
        .onChange(of: scenePhase) { _, newPhase in
            #if os(iOS)
            if newPhase == .background {
                Self.scheduleDailyRefresh()
            } else if newPhase == .active {
                Task {
                    await catalogStore.refreshIfStaleForToday()
                }
            }
            #else
            if newPhase == .active {
                Task {
                    await catalogStore.refreshIfStaleForToday()
                }
            }
            #endif
        }
        #if os(iOS)
        .backgroundTask(.appRefresh(Self.dailyRefreshTaskIdentifier)) {
            await catalogStore.refresh(force: false)
            Self.scheduleDailyRefresh()
        }
        #endif
    }

    #if os(iOS)
    nonisolated private static func scheduleDailyRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: dailyRefreshTaskIdentifier)
        request.earliestBeginDate = Calendar.current.date(byAdding: .hour, value: 12, to: Date())
        try? BGTaskScheduler.shared.submit(request)
    }
    #endif
}
