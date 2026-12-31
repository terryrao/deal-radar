import DealRadarCore
import Foundation

public struct CatalogFetchResult: Sendable {
    public let catalog: DealCatalog
    public let origin: CatalogOrigin
    public let droppedDealCount: Int
    public let usedNotModifiedCache: Bool
}

public enum CatalogServiceError: LocalizedError, Sendable {
    case invalidFeedURL
    case badHTTPStatus(Int)
    case bundledCatalogMissing
    case invalidCatalogData

    public var errorDescription: String? {
        switch self {
        case .invalidFeedURL: "远程目录地址必须是有效的 HTTPS 链接。"
        case .badHTTPStatus(let code): "远程更新失败（HTTP \(code)）。"
        case .bundledCatalogMissing: "未找到内置离线优惠目录。"
        case .invalidCatalogData: "目录数据格式校验未通过。"
        }
    }
}

public actor CatalogService {
    public static let defaultFeedURLString = "https://raw.githubusercontent.com/terryrao/deal-radar/master/data/catalog.json"

    private let session: URLSession
    private let fileManager: FileManager
    private let defaults: UserDefaults
    private let etagKey = "dealradar.catalog.etag"

    public init(
        session: URLSession = .shared,
        fileManager: FileManager = .default,
        defaults: UserDefaults = .standard
    ) {
        self.session = session
        self.fileManager = fileManager
        self.defaults = defaults
    }

    public func loadInitialCatalog() -> CatalogFetchResult? {
        let cached = loadDiskCache()
        let bundled = loadBundledCatalog()
        switch (cached, bundled) {
        case (let c?, let b?):
            return c.catalog.generatedAt >= b.catalog.generatedAt ? c : b
        case (let c?, nil):
            return c
        case (nil, let b?):
            return b
        case (nil, nil):
            return nil
        }
    }

    public func loadBundledCatalog() -> CatalogFetchResult? {
        guard let url = Bundle.main.url(forResource: "BundledCatalog", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let parsed = try? CatalogParser.parseResilient(data: data)
        else {
            return nil
        }
        return CatalogFetchResult(
            catalog: parsed.catalog,
            origin: .bundled,
            droppedDealCount: parsed.droppedDealCount,
            usedNotModifiedCache: false
        )
    }

    public func fetchRemoteCatalog(from urlString: String, force: Bool) async throws -> CatalogFetchResult {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https",
              url.host != nil
        else {
            throw CatalogServiceError.invalidFeedURL
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("DealRadar-iOS/1.0", forHTTPHeaderField: "User-Agent")
        if !force, let etag = defaults.string(forKey: etagKey), !etag.isEmpty {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw CatalogServiceError.invalidCatalogData
        }

        if http.statusCode == 304, let cached = loadDiskCache() {
            return CatalogFetchResult(
                catalog: cached.catalog,
                origin: .diskCache,
                droppedDealCount: cached.droppedDealCount,
                usedNotModifiedCache: true
            )
        }

        guard (200...299).contains(http.statusCode) else {
            throw CatalogServiceError.badHTTPStatus(http.statusCode)
        }

        let parsed: CatalogParseResult
        do {
            parsed = try CatalogParser.parseResilient(data: data)
        } catch {
            throw CatalogServiceError.invalidCatalogData
        }

        try saveDiskCache(data: data)
        if let newETag = http.value(forHTTPHeaderField: "ETag") {
            defaults.set(newETag, forKey: etagKey)
        }

        return CatalogFetchResult(
            catalog: parsed.catalog,
            origin: .remote,
            droppedDealCount: parsed.droppedDealCount,
            usedNotModifiedCache: false
        )
    }

    private func loadDiskCache() -> CatalogFetchResult? {
        guard let cacheURL = cacheFileURL(),
              fileManager.fileExists(atPath: cacheURL.path),
              let data = try? Data(contentsOf: cacheURL),
              let parsed = try? CatalogParser.parseResilient(data: data)
        else {
            return nil
        }
        return CatalogFetchResult(
            catalog: parsed.catalog,
            origin: .diskCache,
            droppedDealCount: parsed.droppedDealCount,
            usedNotModifiedCache: false
        )
    }

    private func saveDiskCache(data: Data) throws {
        guard let cacheURL = cacheFileURL() else { return }
        let directory = cacheURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: cacheURL, options: [.atomic])
    }

    private func cacheFileURL() -> URL? {
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("DealRadar", isDirectory: true)
            .appendingPathComponent("catalog-cache.json", isDirectory: false)
    }
}
