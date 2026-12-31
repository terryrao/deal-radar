import DealRadarCore
import Foundation
import Observation

@MainActor
@Observable
public final class CatalogStore {
    public private(set) var loadState: CatalogLoadState = .idle
    public private(set) var isRefreshing = false
    public private(set) var lastSyncDate: Date?
    public private(set) var lastRefreshError: String?
    public private(set) var droppedDealCount = 0
    public var feedURLString: String

    private let service: CatalogService
    private let defaults: UserDefaults
    private let feedURLKey = "dealradar.feed.url"
    private let lastSyncKey = "dealradar.last.sync.timestamp"

    public init(service: CatalogService = CatalogService(), defaults: UserDefaults = .standard) {
        self.service = service
        self.defaults = defaults
        self.feedURLString = defaults.string(forKey: feedURLKey) ?? CatalogService.defaultFeedURLString
        let savedTimestamp = defaults.double(forKey: lastSyncKey)
        if savedTimestamp > 0 {
            self.lastSyncDate = Date(timeIntervalSince1970: savedTimestamp)
        }
    }

    public var currentCatalog: DealCatalog? {
        if case .loaded(let catalog, _) = loadState {
            return catalog
        }
        return nil
    }

    public var currentOrigin: CatalogOrigin? {
        if case .loaded(_, let origin) = loadState {
            return origin
        }
        return nil
    }

    public var allActiveDeals: [Deal] {
        guard let catalog = currentCatalog else { return [] }
        return ActiveDealFilter.activeDeals(from: catalog.deals, on: Date())
    }

    public var availableCardPresets: [CardPreset] {
        currentCatalog?.cardPresets ?? CardCatalog.allPresets
    }

    public func activeDeals(for institution: Institution) -> [Deal] {
        allActiveDeals.filter { $0.institution == institution }
    }

    public var isFreshForToday: Bool {
        guard let catalog = currentCatalog else { return false }
        let today = CalendarDay.today()
        return catalog.validForDate >= today
    }

    public func loadInitialIfNeeded() async {
        guard case .idle = loadState else { return }
        loadState = .loading
        if let initial = await service.loadInitialCatalog() {
            loadState = .loaded(initial.catalog, origin: initial.origin)
            droppedDealCount = initial.droppedDealCount
        } else {
            loadState = .failed("无法加载优惠目录，请检查网络或重新安装。")
        }
    }

    public func refreshIfStaleForToday() async {
        await loadInitialIfNeeded()
        if let lastSyncDate {
            let lastDay = CalendarDay.today(from: lastSyncDate)
            if lastDay == CalendarDay.today() && isFreshForToday {
                return
            }
        }
        await refresh(force: false)
    }

    public func refresh(force: Bool) async {
        guard !isRefreshing else { return }
        isRefreshing = true
        lastRefreshError = nil
        defer { isRefreshing = false }

        do {
            let result = try await service.fetchRemoteCatalog(from: feedURLString, force: force)
            loadState = .loaded(result.catalog, origin: result.origin)
            droppedDealCount = result.droppedDealCount
            let now = Date()
            lastSyncDate = now
            defaults.set(now.timeIntervalSince1970, forKey: lastSyncKey)
        } catch {
            lastRefreshError = error.localizedDescription
            if currentCatalog == nil, let fallback = await service.loadBundledCatalog() {
                loadState = .loaded(fallback.catalog, origin: .bundled)
                droppedDealCount = fallback.droppedDealCount
            }
        }
    }

    public func saveFeedURL(_ newValue: String) {
        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        feedURLString = trimmed
        defaults.set(trimmed, forKey: feedURLKey)
    }

    public func resetFeedURL() {
        feedURLString = CatalogService.defaultFeedURLString
        defaults.removeObject(forKey: feedURLKey)
    }
}
