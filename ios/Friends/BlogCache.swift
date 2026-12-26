import CryptoKit
import UIKit

// 只有公开目录登记的文件能进入缓存。相对路径用于查目录，指纹用于复用相同内容。
struct BlogFile: Hashable {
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

actor BlogCache {
    private let session: URLSession
    private let directory: URL
    private var catalogURL: URL { directory.appendingPathComponent("catalog.json") }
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
                throw ServiceError(error: "文档加载失败，请刷新目录后重试")
            }
            return data
        }
        transfers[url] = task
        defer { transfers[url] = nil }
        return try await task.value
    }

    private func decodeCatalog(_ data: Data) throws -> BlogCatalog {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let catalog = try? decoder.decode(BlogCatalog.self, from: data),
              catalog.posts.allSatisfy({ catalog.versions["post\($0.id).md"] != nil }) else {
            throw ServiceError.invalid
        }
        return catalog
    }

    func savedCatalog() -> BlogCatalog? {
        try? decodeCatalog(Data(contentsOf: catalogURL))
    }

    func refreshCatalog() async throws -> BlogCatalog {
        let data = try await fetch(ServiceURL.blog.appendingPathComponent("catalog.json"))
        let catalog = try decodeCatalog(data)
        if (try? Data(contentsOf: catalogURL)) != data {
            let manager = FileManager.default
            try? manager.createDirectory(at: directory, withIntermediateDirectories: true)
            if (try? data.write(to: catalogURL, options: .atomic)) != nil {
                let current = Set(catalog.versions.values)
                for name in (try? manager.contentsOfDirectory(atPath: directory.path)) ?? []
                    where name != "catalog.json" && !current.contains(name) {
                    try? manager.removeItem(at: directory.appendingPathComponent(name))
                }
            }
        }
        return catalog
    }

    private func read<Value>(_ file: BlogFile, decode: (Data) -> Value?) async throws -> Value {
        let local = directory.appendingPathComponent(file.digest)
        if let data = try? Data(contentsOf: local), file.matches(data), let value = decode(data) {
            return value
        }
        let data = try await fetch(file.url)
        guard file.matches(data), let value = decode(data) else { throw ServiceError.invalid }
        try? data.write(to: local, options: .atomic)
        return value
    }

    func article(_ file: BlogFile) async throws -> String {
        try await read(file) { data in
            guard let text = String(data: data, encoding: .utf8), !text.trimmed.isEmpty else { return nil }
            return text
        }
    }

    nonisolated func cachedImage(_ file: BlogFile) -> UIImage? {
        memory.images.object(forKey: file.digest as NSString)
    }

    func image(_ file: BlogFile) async throws -> UIImage {
        if let image = cachedImage(file) { return image }
        let image = try await read(file) { UIImage(data: $0) }
        let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
        memory.images.setObject(image, forKey: file.digest as NSString, cost: cost)
        return image
    }
}
