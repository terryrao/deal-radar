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
    private var activeRefreshTask: Task<Void, Never>?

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
        if let existing = activeRefreshTask {
            await existing.value
            return
        }

        let feedURL = feedURLString
        isRefreshing = true
        lastRefreshError = nil

        let task = Task { @MainActor in
            defer {
                self.activeRefreshTask = nil
                self.isRefreshing = false
            }

            do {
                let result = try await self.service.fetchRemoteCatalog(from: feedURL, force: force)
                self.loadState = .loaded(result.catalog, origin: result.origin)
                self.droppedDealCount = result.droppedDealCount
                let now = Date()
                self.lastSyncDate = now
                self.defaults.set(now.timeIntervalSince1970, forKey: self.lastSyncKey)
            } catch {
                if Self.isCancellation(error) {
                    return
                }
                self.lastRefreshError = error.localizedDescription
                if self.currentCatalog == nil, let fallback = await self.service.loadBundledCatalog() {
                    self.loadState = .loaded(fallback.catalog, origin: .bundled)
                    self.droppedDealCount = fallback.droppedDealCount
                }
            }
        }

        activeRefreshTask = task
        await task.value
    }

    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError {
            return true
        }
        if let urlError = error as? URLError, urlError.code == .cancelled {
            return true
        }
        let nsError = error as NSError
        return nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled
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
