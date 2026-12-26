#if DEBUG
import CryptoKit
import UIKit

extension Automation {
    // autoTest 和 autoSmoke 分两次启动，只有磁盘缓存可以跨进程保留。
    static func checkCache(relaunched: Bool) async throws {
        func check(_ passed: Bool, _ reason: String) throws {
            if !passed { throw ServiceError(error: "Blog cache: " + reason) }
        }
        let directory = root.appendingPathComponent("cache-test")
        if !relaunched { try? FileManager.default.removeItem(at: directory) }
        let cache = BlogCache(session: FixtureProtocol.session(), directory: directory)
        let catalog: BlogCatalog
        if relaunched {
            guard let saved = await cache.savedCatalog() else { throw ServiceError(error: "missing disk catalog") }
            catalog = saved
        } else {
            catalog = try await cache.refreshCatalog()
        }
        let path = "cache-probe.png"
        let url = ServiceURL.blog.appendingPathComponent(path)
        let fixture = root.appendingPathComponent("blog/" + path)
        guard let first = catalog.posts.first,
              let post = BlogFile(ServiceURL.asset("post\(first.id).md"), versions: catalog.versions),
              let shots = catalog.products.first?.images, shots.count >= 2 else { throw ServiceError.invalid }
        func sample(_ name: String) throws -> BlogFile {
            guard let version = catalog.versions[name],
                  let file = BlogFile(url, versions: [path: version]) else { throw ServiceError.invalid }
            return file
        }
        let image = try sample(shots[0].src)
        _ = try await cache.article(post)
        _ = try await cache.article(post)
        try check(FixtureProtocol.requests(post.url) == (relaunched ? 0 : 1), "repeated article")
        if relaunched {
            _ = try await cache.image(image)
            try check(FixtureProtocol.requests(url) == 0, "image after relaunch")
            return
        }

        let invalid = Data("not an image".utf8)
        try invalid.write(to: fixture)
        let digest = SHA256.hash(data: invalid).map { String(format: "%02x", $0) }.joined()
        let bad = BlogFile(url, versions: [path: digest])!
        try check((try? await cache.image(bad)) == nil, "invalid image accepted")
        try check(!FileManager.default.fileExists(atPath: directory.appendingPathComponent(digest).path), "cached bad bytes")
        try check((try? await cache.image(image)) == nil, "wrong version accepted")
        let before = FixtureProtocol.requests(url)
        try Data(contentsOf: root.appendingPathComponent("blog/" + shots[0].src)).write(to: fixture)
        async let a = cache.image(image)
        async let b = cache.image(image)
        _ = try await (a, b)
        try check(cache.cachedImage(image) != nil, "missing synchronous memory hit")
        _ = try await cache.image(image)
        try check(FixtureProtocol.requests(url) == before + 1, "concurrent or memory hit downloaded twice")
        let changed = try sample(shots[1].src)
        try Data(contentsOf: root.appendingPathComponent("blog/" + shots[1].src)).write(to: fixture)
        _ = try await cache.image(changed)
        try check(FixtureProtocol.requests(url) == before + 2, "replacement not loaded")
        try FileManager.default.removeItem(at: fixture)
    }
}
#endif
