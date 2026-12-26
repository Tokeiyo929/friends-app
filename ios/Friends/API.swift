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
        kSecAttrAccount as String: "contacts-pin"
    ]

    static func read() -> String? {
        var lookup = query
        lookup[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(lookup as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func replace(with pin: String?) throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw ServiceError(error: "无法清除钥匙串中的访问密码")
        }
        guard let pin else { return }
        var item = query
        item[kSecValueData as String] = Data(pin.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else {
            throw ServiceError(error: "无法保存访问密码，请检查应用签名和钥匙串权限")
        }
    }
}

// Never forward a PIN or login body through an HTTP redirect.
private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor @Observable
final class API {
    let session: URLSession
    private let persistent: Bool
    private var pin: String?
    private(set) var generation = 0
    var loggedIn: Bool { pin != nil }
    var notice: String?
    var signingIn = false

    init(testSession: URLSession? = nil) {
        persistent = testSession == nil
        session = testSession ?? URLSession(configuration: .ephemeral)
        pin = persistent ? Keychain.read() : nil
    }

    private struct OK: Decodable { let ok: Bool }
    private struct Contacts: Decodable { let friends: [Friend] }
    private struct Detail: Decodable { let friend: Friend }
    private struct Resume: Decodable { let resume: [Entry] }
    private struct Saved: Decodable { let entry: Entry }

    private func request<T: Decodable>(_ type: T.Type, _ path: String, method: String = "GET",
                                       body: Data? = nil) async throws -> T {
        let privateRoute = path.hasPrefix("api/") && path != "api/login"
        let stamp = generation
        var req = URLRequest(url: ServiceURL.base.appendingPathComponent(path), timeoutInterval: 20)
        req.httpMethod = method
        if privateRoute {
            guard let pin else { throw CancellationError() }
            req.setValue(pin, forHTTPHeaderField: "X-Pin")
        }
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: req, delegate: NoRedirect())
        try Task.checkCancellation()
        guard !path.hasPrefix("api/") || generation == stamp else { throw CancellationError() }
        guard let http = response as? HTTPURLResponse else { throw ServiceError.invalid }
        if privateRoute && http.statusCode == 401 {
            logout(expired: true)
            throw CancellationError()
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard 200..<300 ~= http.statusCode else {
            throw (try? decoder.decode(ServiceError.self, from: data)) ?? ServiceError(error: "请求失败，请稍后重试")
        }
        do { return try decoder.decode(type, from: data) }
        catch { throw ServiceError.invalid }
    }

    func login(_ password: String) async throws {
        guard !signingIn, !loggedIn else { return }
        signingIn = true
        defer { signingIn = false }
        let value = password.trimmed
        let data = try JSONEncoder().encode(["pin": value])
        let result = try await request(OK.self, "api/login", method: "POST", body: data)
        guard result.ok else { throw ServiceError(error: "登录失败") }
        if persistent { try Keychain.replace(with: value) }
        pin = value
        generation += 1
        notice = nil
    }

    func logout(expired: Bool = false) {
        pin = nil
        generation += 1
        notice = expired ? "访问密码已失效，请重新登录" : nil
        if persistent {
            do { try Keychain.replace(with: nil) }
            catch { notice = error.localizedDescription }
        }
    }

    func friends() async throws -> [Friend] {
        let result = try await request(Contacts.self, "api/friends")
        return Friend.ordered(result.friends)
    }

    func friend(_ id: Int) async throws -> Friend {
        try await request(Detail.self, "api/friends/\(id)").friend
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

    func catalog() async throws -> BlogCatalog {
        try await request(BlogCatalog.self, "blog/catalog.json")
    }

    func article(_ id: Int) async throws -> String {
        let url = ServiceURL.blog.appendingPathComponent("post\(id).md")
        let (data, response) = try await session.data(from: url, delegate: NoRedirect())
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let text = String(data: data, encoding: .utf8), !text.trimmed.isEmpty else {
            throw ServiceError(error: "文档加载失败，请刷新目录后重试")
        }
        return text
    }
}
