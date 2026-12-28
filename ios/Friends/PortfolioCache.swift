import CryptoKit
import UIKit

// 只有公开目录登记的文件能进入缓存。相对路径用于查目录，指纹用于复用相同内容。
struct PortfolioFile: Hashable {
    let url: URL
    let digest: String

    init?(_ url: URL?, versions: [String: String]) {
        guard let url = url?.absoluteURL.standardized,
              url.absoluteString.hasPrefix(ServiceURL.blog.absoluteString),
              let digest = versions[String(url.path.dropFirst("/blog/".count))],
              digest.wholeMatch(of: #/[0-9a-f]{64}/#) != nil else { return nil }
        self.url = url
        self.digest = digest
    }

    func matches(_ data: Data) -> Bool {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == digest
    }
}

// NSCache 支持并发读写。构建视图时可以同步命中，无需先显示占位图。
private final class ImageMemory: @unchecked Sendable {
    let images = NSCache<NSString, UIImage>()

    init() {
        images.totalCostLimit = 64 * 1024 * 1024
    }
}

actor PortfolioCache {
    private let session: URLSession
    private let directory: URL
    private var catalogURL: URL { directory.appendingPathComponent("portfolio.json") }
    private nonisolated let memory = ImageMemory()
    private var transfers: [URL: Task<Data, Error>] = [:]

    init(session: URLSession, directory: URL) {
        self.session = session
        self.directory = directory
    }

    private func fetch(_ url: URL) async throws -> Data {
        if let task = transfers[url] { return try await task.value }
        // 列表滚出屏幕时，其他视图仍可等待同一次下载。
        let task = Task { [session] in
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
            let (data, response) = try await session.data(for: request, delegate: NoRedirect())
            guard (response as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty else {
                throw ServiceError(error: "作品加载失败，请下拉刷新后重试")
            }
            return data
        }
        transfers[url] = task
        defer { transfers[url] = nil }
        return try await task.value
    }

    private func decodeCatalog(_ data: Data) throws -> Portfolio {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let catalog = try? decoder.decode(Portfolio.self, from: data),
              catalog.products.allSatisfy({ product in
                  !product.images.isEmpty && product.images.allSatisfy { catalog.versions[$0.src] != nil }
              }) else {
            throw ServiceError.invalid
        }
        return catalog
    }

    func savedCatalog() -> Portfolio? {
        try? decodeCatalog(Data(contentsOf: catalogURL))
    }

    func refreshCatalog() async throws -> Portfolio {
        let data = try await fetch(ServiceURL.blog.appendingPathComponent("portfolio.json"))
        let catalog = try decodeCatalog(data)
        if (try? Data(contentsOf: catalogURL)) != data {
            let manager = FileManager.default
            try? manager.createDirectory(at: directory, withIntermediateDirectories: true)
            if (try? data.write(to: catalogURL, options: .atomic)) != nil {
                let current = Set(catalog.versions.values)
                for name in (try? manager.contentsOfDirectory(atPath: directory.path)) ?? []
                    where name != "portfolio.json" && !current.contains(name) {
                    try? manager.removeItem(at: directory.appendingPathComponent(name))
                }
            }
        }
        return catalog
    }

    private func read(_ file: PortfolioFile) async throws -> UIImage {
        let local = directory.appendingPathComponent(file.digest)
        if let data = try? Data(contentsOf: local), file.matches(data), let value = UIImage(data: data) {
            return value
        }
        let data = try await fetch(file.url)
        guard file.matches(data), let value = UIImage(data: data) else { throw ServiceError.invalid }
        try? data.write(to: local, options: .atomic)
        return value
    }

    nonisolated func cachedImage(_ file: PortfolioFile) -> UIImage? {
        memory.images.object(forKey: file.digest as NSString)
    }

    func image(_ file: PortfolioFile) async throws -> UIImage {
        if let image = cachedImage(file) { return image }
        let image = try await read(file)
        let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
        memory.images.setObject(image, forKey: file.digest as NSString, cost: cost)
        return image
    }
}
