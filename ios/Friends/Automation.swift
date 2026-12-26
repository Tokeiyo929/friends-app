#if DEBUG
import Foundation

@MainActor
enum Automation {
    static let smoke = CommandLine.arguments.contains("-autoSmoke")
    static let enabled = smoke || CommandLine.arguments.contains("-autoTest")
    static var visible: Set<String> = []
    static let root = FileManager.default.temporaryDirectory.appendingPathComponent("autotest")

    static func run(_ api: API, _ route: Routes) async {
        guard enabled else { return }
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try await checkCache(relaunched: smoke)
            if smoke { try await tour(api, route) }
            else { try await regression(API(testSession: FixtureProtocol.session())) }
            finish("PASS")
        } catch {
            finish("FAIL \(error)")
        }
    }

    private static func finish(_ result: String) -> Never {
        try? result.write(to: root.appendingPathComponent("result.txt"), atomically: true, encoding: .utf8)
        try? "done".write(to: root.appendingPathComponent("done.txt"), atomically: true, encoding: .utf8)
        exit(result == "PASS" ? 0 : 1)
    }

    private static func wait(_ name: String, until condition: () -> Bool) async throws {
        for _ in 0..<300 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw ServiceError(error: "Timeout: \(name), visible: \(visible)")
    }

    private static func capture(_ name: String, waitingFor screen: String? = nil) async throws {
        try await wait(name) { visible.contains(screen ?? name) }
        try await Task.sleep(for: .milliseconds(850))
        try name.write(to: root.appendingPathComponent("now-\(name)"), atomically: true, encoding: .utf8)
        try await wait("ack-\(name)") {
            FileManager.default.fileExists(atPath: root.appendingPathComponent("ack-\(name)").path)
        }
    }

    private static func tour(_ api: API, _ route: Routes) async throws {
        try await capture("login")
        route.tab = .resume
        try await capture("locked")
        route.tab = .friends
        try await api.sendCode(to: "13000000000")
        try await api.login(phone: "13000000000", code: "012345")
        try await capture("contacts")
        route.contacts = [1]
        try await capture("detail")
        route.contacts = []
        try await Task.sleep(for: .milliseconds(600))
        route.tab = .resume
        try await capture("resume")
        route.editor = try await api.resume().first
        try await capture("edit")
        route.editor = nil
        try await Task.sleep(for: .seconds(1))
        route.editor = Entry(id: 0, kind: .work)
        try await capture("add")
        route.editor = nil
        try await Task.sleep(for: .seconds(1))
        route.tab = .blog
        try await capture("posts")
        guard let catalog = api.catalogData.value else { throw ServiceError.invalid }
        if let group = catalog.groups.first(where: { !$0.posts.isEmpty }), let first = group.posts.first {
            route.articles = [Reading(post: first, scope: group.posts, product: group.product?.displayName)]
        }
        try await capture("article")
        let article = route.articles
        route.articles = []
        try await wait("return to posts") { visible.contains("posts") && !visible.contains("article") }
        try await Task.sleep(for: .milliseconds(500))
        if let path = catalog.products.first?.images?.first,
           let url = ServiceURL.asset(path.preview ?? path.src), FixtureProtocol.requests(url) != 1 {
            throw ServiceError(error: "目录返回后首图请求次数异常")
        }
        route.articles = article
        try await wait("reopen article") { visible.contains("article") }
        try await Task.sleep(for: .milliseconds(600))
        route.readerStep = .code
        try await capture("code", waitingFor: "article")
        route.readerStep = .contents
        try await capture("contents")
    }

    private static func regression(_ api: API) async throws {
        func check(_ ok: Bool, _ label: String) throws {
            if !ok { throw ServiceError(error: label) }
        }
        let throttled = API(testSession: FixtureProtocol.session())
        do {
            try await throttled.sendCode(to: "13000000001")
            throw URLError(.badServerResponse)
        } catch is ServiceError {
            try check(throttled.resendAt.timeIntervalSinceNow > 60, "send limit")
        }
        let phone = "+8613000000000"
        try await api.sendCode(to: phone)
        try check(api.resendAt > Date() && !api.loggedIn, "SMS requested")
        do {
            try await api.login(phone: phone, code: "123456")
            throw URLError(.badServerResponse)
        } catch let error as ServiceError {
            try check(error.error.contains("验证码") && !api.loggedIn, "invalid SMS code")
        }
        try await api.login(phone: phone, code: "012345")
        let contacts = Resource<[Friend]>()
        await contacts.load { try await api.friends() }
        try check(contacts.value?.first?.id == 1, "contacts")
        try check(try await api.friend(1).region == "福建 · 福州", "region")
        let catalog = try await api.catalog()
        let ids = catalog.groups.flatMap(\.posts).map(\.id).sorted()
        try check(!ids.isEmpty && ids == catalog.posts.map(\.id).sorted(), "public catalog")
        for post in catalog.posts {
            let text = try await api.article(post.id)
            try check(!text.hasPrefix("---\n") && !ArticleSection.split(text, pageTitle: post.title).isEmpty, "article \(post.id)")
        }
        do {
            _ = try await api.friend(2)
            throw URLError(.badServerResponse)
        } catch is ServiceError {}
        let existing = try await api.resume()
        var entry = try await api.save(Entry(id: 0, kind: .work, startDate: "2024-02", title: "测试"))
        try check(existing.count == 3 && entry.id == 10, "create")
        entry.title = "修改"
        entry.endDate = "2025"
        try check(try await api.save(entry).endDate == "2025", "update")
        try await api.delete(entry.id)

        let old = Task { try await api.friend(3) }
        try await Task.sleep(for: .milliseconds(50))
        await api.logout()
        try check(!api.loggedIn, "logout")
        do {
            _ = try await old.value
            throw ServiceError(error: "accepted stale response")
        } catch is CancellationError {}
        try await api.login(phone: phone, code: "999999")
        do {
            _ = try await api.friends()
            throw ServiceError(error: "expected 401")
        } catch is CancellationError {}
        try check(!api.loggedIn && api.notice != nil, "401 logout")
    }
}
#endif
