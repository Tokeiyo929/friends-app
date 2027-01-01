import Foundation
import Observation
import Security

struct ServiceError: LocalizedError, Decodable {
    let error: String
    var errorDescription: String? { error }
    static let invalid = ServiceError(error: "服务器返回的数据不完整，请重试")
}

private enum Keychain {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: Bundle.main.bundleIdentifier ?? "xyz.tuqingyu.friends",
        kSecAttrAccount as String: "friends-session"
    ]

    static func read() -> String? {
        var obsolete = query
        obsolete[kSecAttrAccount as String] = "contacts-pin"
        SecItemDelete(obsolete as CFDictionary)
        var lookup = query
        lookup[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(lookup as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, let token = String(data: data, encoding: .utf8),
              SMSLogin.validToken(token) else { return nil }
        return token
    }

    static func replace(with token: String?) throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw ServiceError(error: "无法清除钥匙串中的登录会话")
        }
        guard let token else { return }
        var item = query
        item[kSecValueData as String] = Data(token.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else {
            throw ServiceError(error: "无法保存登录会话，请检查应用签名和钥匙串权限")
        }
    }
}

// Never forward a session or SMS credentials through a redirect.
final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor @Observable
final class API {
    let session: URLSession
    private let cache: PortfolioCache
    let catalogData = Resource<Portfolio>()
    var images: PortfolioImages { PortfolioImages(cache: cache, versions: catalogData.value?.versions ?? [:]) }
    private let persistent: Bool
    private var token: String?
    private(set) var generation = 0
    var loggedIn: Bool { token != nil }
    var notice: String?
    private(set) var signingIn = false
    private(set) var sendingCode = false
    private(set) var resendAt = Date.distantPast

    init(testSession: URLSession? = nil) {
        persistent = testSession == nil
        session = testSession ?? URLSession(configuration: .ephemeral)
        let directory = testSession == nil
            ? URL.cachesDirectory.appendingPathComponent("PublicBlog")
            : URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        cache = PortfolioCache(session: testSession ?? URLSession(configuration: .ephemeral), directory: directory)
        token = persistent ? Keychain.read() : nil
    }

    private struct OK: Decodable { let ok: Bool }
    private struct Verified: Decodable { let ok: Bool; let token: String }
    private struct Throttle: Decodable { let retryAfter: Int }
    private struct Contacts: Decodable {
        let friends: [Friend]
        let placeCities: [String: String]
    }
    private struct Detail: Decodable { let friend: Friend }
    private struct Resume: Decodable { let resume: [Entry] }
    private struct Saved: Decodable { let entry: Entry }

    private func request<T: Decodable>(_ type: T.Type, _ path: String, method: String = "GET",
                                       body: Data? = nil) async throws -> T {
        let privateRoute = path.hasPrefix("api/")
        let auth = path.hasPrefix("auth/")
        let stamp = generation
        var req = URLRequest(url: ServiceURL.base.appendingPathComponent(path), timeoutInterval: 20)
        req.httpMethod = method
        if privateRoute {
            guard let token else { throw CancellationError() }
            req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: req, delegate: NoRedirect())
        try Task.checkCancellation()
        guard !(privateRoute || auth) || generation == stamp else { throw CancellationError() }
        guard let http = response as? HTTPURLResponse else { throw ServiceError.invalid }
        if privateRoute && http.statusCode == 401 {
            expireSession()
            throw CancellationError()
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard 200..<300 ~= http.statusCode else {
            if auth {
                switch http.statusCode {
                case 401:
                    throw ServiceError(error: path == "auth/send" ? "请使用机主手机号" : "手机号或验证码有误，或验证码已失效")
                case 429:
                    let wait = max(1, (try? decoder.decode(Throttle.self, from: data).retryAfter) ?? 60)
                    resendAt = Date().addingTimeInterval(TimeInterval(wait))
                    throw ServiceError(error: wait > 60 ? "短信已达发送上限，请稍后再试" : "发送过于频繁，请稍后重试")
                default: throw ServiceError(error: "登录服务暂不可用，请稍后重试")
                }
            }
            throw (try? decoder.decode(ServiceError.self, from: data)) ?? ServiceError(error: "请求失败，请稍后重试")
        }
        do { return try decoder.decode(type, from: data) }
        catch { throw ServiceError.invalid }
    }

    func sendCode(to phone: String) async throws {
        guard let number = SMSLogin.number(phone) else { throw ServiceError(error: "请填写正确的手机号") }
        guard !sendingCode, !signingIn, !loggedIn, resendAt <= Date() else { throw CancellationError() }
        sendingCode = true
        defer { sendingCode = false }
        let data = try JSONEncoder().encode(["phone": number])
        let result = try await request(OK.self, "auth/send", method: "POST", body: data)
        guard result.ok else { throw ServiceError.invalid }
        resendAt = Date().addingTimeInterval(60)
        notice = nil
    }

    func login(phone: String, code: String) async throws {
        guard !signingIn, !sendingCode, !loggedIn else { throw CancellationError() }
        guard let number = SMSLogin.number(phone), SMSLogin.validCode(code) else {
            throw ServiceError(error: "请填写手机号和 6 位验证码")
        }
        signingIn = true
        defer { signingIn = false }
        let data = try JSONEncoder().encode(["phone": number, "code": code])
        let result = try await request(Verified.self, "auth/verify", method: "POST", body: data)
        guard result.ok, SMSLogin.validToken(result.token) else { throw ServiceError.invalid }
        if persistent {
            do { try Keychain.replace(with: result.token) }
            catch { await revokeUnsavedToken(result.token); throw error }
        }
        token = result.token
        generation += 1
        notice = nil
    }

    private func expireSession() {
        token = nil
        placeCities = [:]
        generation += 1
        notice = "登录已失效，请重新登录"
        if persistent {
            do { try Keychain.replace(with: nil) }
            catch { notice = error.localizedDescription }
        }
    }

    private func revokeUnsavedToken(_ token: String) async {
        var request = URLRequest(url: ServiceURL.base.appendingPathComponent("auth/logout"), timeoutInterval: 10)
        request.httpMethod = "POST"
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        _ = try? await session.data(for: request, delegate: NoRedirect())
    }

    private(set) var placeCities: [String: String] = [:]

    func friends() async throws -> [Friend] {
        let result = try await request(Contacts.self, "api/friends")
        placeCities = result.placeCities
        return Friend.ordered(result.friends)
    }

    func friend(_ id: Int) async throws -> Friend {
        try await request(Detail.self, "api/friends/\(id)").friend
    }

    private struct ContactChanges: Encodable, Equatable {
        var resume, workplace, city, birthday: String?
        var phones: [String]?
    }

    func saveContact(_ friend: Friend, meetingPlace: String? = nil, workplace: String? = nil,
                     city: String? = nil, birthday: String? = nil, phones: [String]? = nil) async throws -> Friend {
        let updated = friend.editing(meetingPlace: meetingPlace, workplace: workplace, city: city,
                                     birthday: birthday, phones: phones)
        var changes = ContactChanges()
        if updated.meetingPlace != friend.meetingPlace { changes.resume = updated.meetingPlace }
        if updated.workplace != friend.workplace { changes.workplace = updated.workplace ?? "" }
        if updated.city != friend.city { changes.city = updated.city ?? "" }
        if updated.birthday != friend.birthday { changes.birthday = updated.birthday ?? "" }
        if updated.phones != friend.phones { changes.phones = updated.phones }
        guard changes != ContactChanges() else { return friend }
        let body = try JSONEncoder().encode(changes)
        let result = try await request(OK.self, "api/friends/\(friend.id)", method: "PATCH", body: body)
        guard result.ok else { throw ServiceError.invalid }
        return updated
    }

    func resume() async throws -> [Entry] {
        try await request(Resume.self, "api/resume").resume
    }

    func save(_ entry: Entry) async throws -> Entry {
        if let problem = entry.problem { throw ServiceError(error: problem) }
        let create = entry.id == 0
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let result = try await request(Saved.self, create ? "api/resume" : "api/resume/\(entry.id)",
                                       method: create ? "POST" : "PUT", body: encoder.encode(entry))
        guard result.entry.id > 0, create || result.entry.id == entry.id else { throw ServiceError.invalid }
        return result.entry
    }

    func delete(_ id: Int) async throws {
        let result = try await request(OK.self, "api/resume/\(id)", method: "DELETE")
        guard result.ok else { throw ServiceError.invalid }
    }

    func catalog(refresh: Bool = false) async throws -> Portfolio {
        if catalogData.value == nil { catalogData.value = await cache.savedCatalog() }
        do {
            let catalog = try await cache.refreshCatalog()
            catalogData.value = catalog
            return catalog
        } catch {
            if !refresh, let saved = catalogData.value { return saved }
            throw error
        }
    }
}
