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

    private static func wait(_ name: String, seconds: Int = 30, until condition: () -> Bool) async throws {
        for _ in 0..<(seconds * 10) {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw ServiceError(error: "Timeout: \(name), visible: \(visible)")
    }

    private static func capture(_ name: String) async throws {
        try await wait(name) { visible.contains(name) }
        try await Task.sleep(for: .milliseconds(850))
        try name.write(to: root.appendingPathComponent("now-\(name)"), atomically: true, encoding: .utf8)
        try await wait("ack-\(name)", seconds: 120) {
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
        route.friendEditor = try await api.friend(1)
        try await capture("friend-edit")
        route.friendEditor = nil
        try await wait("close friend editor") { !visible.contains("friend-edit") }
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
        route.tab = .portfolio
        try await capture("portfolio")
        guard let game = api.catalogData.value?.products.first, let shot = game.images.first,
              let url = ServiceURL.asset(shot.preview ?? shot.src) else { throw ServiceError.invalid }
        route.gallery = GallerySelection(product: game, id: shot.id)
        try await capture("gallery")
        route.gallery = nil
        try await wait("close gallery") { !visible.contains("gallery") }
        route.tab = .resume
        try await Task.sleep(for: .milliseconds(500))
        route.tab = .portfolio
        try await wait("return to portfolio") { visible.contains("portfolio") }
        try await Task.sleep(for: .milliseconds(500))
        if FixtureProtocol.requests(url) != 1 {
            throw ServiceError(error: "作品集返回后首图请求次数异常")
        }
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
        let groups = FriendGroup.grouped(contacts.value ?? [], placeCities: api.placeCities)
        try check(groups.map(\.title) == ["海滨大学", "广州青禾工作室", "星图科技", "未分组"], "flat city order")
        try check(groups.map { $0.friends.count } == [3, 1, 2, 2], "section sizes")
        try check(groups.compactMap { $0.matching("大学") }.first?.friends.count == 3, "school search")
        let original = try await api.friend(1)
        try check(original.cityLabel == "福州", "city")
        try check(original.workplace == "远山创意工作室", "workplace in detail")
        try check(original.birthday == "09-18" && original.phones.count == 2, "birthday and multiple phones")
        let numbers = ["135 0000 0222", "+1 202 555 0139", "010-12345678"]
        let edited = try await api.saveContact(original, birthday: "2000-02-29", phones: numbers)
        let reloaded = try await api.friend(1)
        try check(reloaded.phones == numbers && reloaded.birthday == "2000-02-29", "reload birthday and phones")
        let updatedGroups = FriendGroup.regroup(groups, afterSaving: edited, placeCities: api.placeCities)
        try check(updatedGroups.first?.matching("5550139")?.friends.first?.id == 1, "search second phone")
        try check(updatedGroups.first?.matching("5550128") == nil, "old phone removed from search")
        let promoted = try await api.saveContact(edited, phones: Array(numbers.dropFirst()))
        try check(try await api.friends().first?.phones == Array(numbers.dropFirst()), "promote second phone")
        try check(try await api.friend(1).birthday == edited.birthday, "phone change preserves birthday")
        let removed = try await api.saveContact(promoted, birthday: "", phones: [])
        let empty = try await api.friend(1)
        try check(empty.phones.isEmpty && empty.birthday == nil, "clear birthday and phones")
        let restored = try await api.saveContact(removed, birthday: "02-29", phones: original.phones)
        let employed = try await api.saveContact(restored, workplace: "  新月工作室  ")
        try check(try await api.friend(1).birthday == "02-29", "yearless birthday survives workplace edit")
        let byWorkplace = FriendGroup.regroup(groups, afterSaving: employed, placeCities: api.placeCities)
        try check(byWorkplace.compactMap { $0.matching("新月") }.map(\.title) == ["海滨大学"], "workplace search")
        try check(try await api.friends().first?.workplace == "新月工作室", "workplace in list")
        let relocated = try await api.saveContact(employed, city: " 厦门 ")
        let detail = try await api.friend(1)
        try check(detail.city == "厦门" && detail.workplace == employed.workplace, "city preserves workplace")
        try check(detail.meetingPlace == original.meetingPlace && detail.notes == original.notes, "city edit preserves profile")
        let byCity = FriendGroup.regroup(byWorkplace, afterSaving: relocated, placeCities: api.placeCities)
        try check(byCity.map(\.id) == groups.map(\.id), "home city does not reorder organizations")
        try check(byCity.compactMap { $0.matching("厦门") }.map(\.title) == ["海滨大学"], "search after city edit")
        try check(byCity.allSatisfy { $0.matching("福州") == nil }, "old city removed from search")
        let changed = try await api.saveContact(relocated, meetingPlace: "  星图科技  ", city: "南昌")
        try check(try await api.friends().first?.cityLabel == "南昌", "city in list")
        try check(try await api.friend(1).workplace == "新月工作室", "place preserves workplace")
        try check(changed.meetingPlace == "星图科技" && changed.notes == original.notes, "edit friend resume")
        let moved = FriendGroup.regroup(groups, afterSaving: changed, placeCities: api.placeCities)
        try check(moved.map(\.id) == ["海滨大学", "广州青禾工作室", "星图科技", ""], "larger organization first within city")
        try check(moved.map { $0.friends.count } == [2, 1, 3, 2], "organization count outranks city population")
        try check(try await api.friends().first?.meetingPlace == "星图科技", "list after edit")
        let cleared = try await api.saveContact(changed, meetingPlace: "  ", workplace: "", city: " ")
        try check(FriendGroup.regroup(moved, afterSaving: cleared, placeCities: api.placeCities).last?.friends.count == 3, "move to ungrouped")
        let refreshed = try await api.friend(1)
        try check(refreshed.cityLabel.isEmpty && cleared.cityLabel.isEmpty, "clear city")
        try check(refreshed.meetingPlace.isEmpty && refreshed.workplace == nil, "detail after clearing")
        let added = try await api.saveContact(cleared, meetingPlace: "摄影社")
        try check(try await api.friend(1).meetingPlace == added.meetingPlace, "edit empty resume")
        let missing = try await api.friend(3)
        do {
            _ = try await api.saveContact(missing, meetingPlace: "测试")
            throw URLError(.badServerResponse)
        } catch is ServiceError {}
        let catalog = try await api.catalog()
        try check(!catalog.products.isEmpty, "empty portfolio")
        for product in catalog.products {
            try check(!product.intro.isEmpty && !product.genre.isEmpty, product.name)
            for shot in product.images {
                guard let file = PortfolioFile(ServiceURL.asset(shot.src), versions: catalog.versions) else {
                    throw ServiceError(error: shot.src)
                }
                _ = try await api.images.cache.image(file)
            }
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

        let old = Task { try await api.friend(4) }
        try await wait("pending detail") { FixtureProtocol.hasPendingResponse }
        do {
            _ = try await api.friend(5)
            throw ServiceError(error: "expected session expiry")
        } catch is CancellationError {}
        try check(!api.loggedIn && api.notice != nil && api.placeCities.isEmpty, "expired session")
        FixtureProtocol.finishPendingResponse()
        do {
            _ = try await old.value
            throw ServiceError(error: "accepted stale response")
        } catch is CancellationError {}
        try await api.login(phone: phone, code: "999999")
        do {
            _ = try await api.friends()
            throw ServiceError(error: "expected 401")
        } catch is CancellationError {}
        try check(!api.loggedIn && api.notice != nil, "401 from list")
        try await api.login(phone: phone, code: "012345")
        try check(api.loggedIn && api.notice == nil, "sign in again after expiry")
        try check(FixtureProtocol.requests(ServiceURL.base.appendingPathComponent("auth/logout")) == 0,
                  "unexpected session revocation")
    }
}
#endif
