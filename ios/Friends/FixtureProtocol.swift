#if DEBUG
import Foundation
import os

final class FixtureProtocol: URLProtocol, @unchecked Sendable {
    private static let counts = OSAllocatedUnfairLock(initialState: [String: Int]())
    private static let profile = OSAllocatedUnfairLock(initialState: [
        "resume": "海滨大学", "workplace": "远山创意工作室", "city": "Fuzhou", "birthday": "09-18"
    ])
    private static let phones = OSAllocatedUnfairLock(initialState: ["138 0000 0123", "+1 202 555 0128"])
    private static let pending = OSAllocatedUnfairLock<FixtureProtocol?>(initialState: nil)

    static var hasPendingResponse: Bool { pending.withLock { $0 != nil } }

    static func finishPendingResponse() {
        let task = pending.withLock { value in
            defer { value = nil }
            return value
        }
        if let task { task.client?.urlProtocolDidFinishLoading(task) }
    }

    private func profileJSON(_ field: String) -> String {
        let value = Self.profile.withLock { $0[field] }
        return String(decoding: try! JSONEncoder().encode(value), as: UTF8.self)
    }

    private var phoneFields: String {
        let numbers = Self.phones.withLock { $0 }
        let primary = String(decoding: try! JSONEncoder().encode(numbers.first), as: UTF8.self)
        let extras = String(decoding: try! JSONEncoder().encode(Array(numbers.dropFirst())), as: UTF8.self)
        return #""phone":\#(primary),"extra_phones":\#(extras)"#
    }

    static func requests(_ url: URL) -> Int {
        counts.withLock { $0[url.path, default: 0] }
    }

    static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FixtureProtocol.self]
        return URLSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        let authorization = request.value(forHTTPHeaderField: "Authorization")
        let path = url.path
        Self.counts.withLock { $0[path, default: 0] += 1 }
        let auth = path.hasPrefix("/api/")
        let response: (Int, String)
        if auth && authorization != "Bearer " + String(repeating: "a", count: 64) {
            response = (401, #"{"error":"未登录"}"#)
        } else if !auth && authorization != nil {
            response = (400, #"{"error":"公开请求携带了登录会话"}"#)
        } else if path.hasPrefix("/blog/"), request.httpMethod == "GET" {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("autotest/blog")
            let file = root.appendingPathComponent(String(path.dropFirst(6))).standardizedFileURL
            guard file.path.hasPrefix(root.standardizedFileURL.path + "/"),
                  let data = try? Data(contentsOf: file) else {
                client?.urlProtocol(self, didFailWithError: URLError(.fileDoesNotExist))
                return
            }
            let http = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
            return
        } else {
            response = fixture(request.httpMethod ?? "", path)
        }
        let http = HTTPURLResponse(url: url, statusCode: response.0, httpVersion: nil,
                                   headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(response.1.utf8))
        // 等到另一个请求收到 401 后再完成这次请求，验证旧响应会被丢弃。
        if path == "/api/friends/4" && response.0 == 200 {
            Self.pending.withLock { $0 = self }
            return
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    private func body() -> [String: Any] {
        var data = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 1024)
            while true {
                let n = stream.read(&buffer, maxLength: 1024)
                if n <= 0 { break }
                data.append(contentsOf: buffer.prefix(n))
            }
        }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private func fixture(_ method: String, _ path: String) -> (Int, String) {
        switch (method, path) {
        case ("POST", "/auth/send"):
            guard body()["phone"] as? String == "+8613000000000" else {
                return (429, #"{"ok":false,"retryAfter":120}"#)
            }
            return (200, #"{"ok":true}"#)
        case ("POST", "/auth/verify"):
            let fields = body()
            guard fields["phone"] as? String == "+8613000000000", let code = fields["code"] as? String,
                  ["012345", "999999"].contains(code) else { return (401, #"{"ok":false}"#) }
            let value = String(repeating: code == "012345" ? "a" : "b", count: 64)
            return (200, #"{"ok":true,"token":"\#(value)"}"#)
        case ("GET", "/api/friends"):
            return (200, """
            {"place_cities":{"海滨大学":"广州","星图科技":"上海"},"friends":[
                {"id":1,"name":"林晓雨",\(phoneFields),"added_at":"2020-09-01T00:00:00.000Z","resume":\(profileJSON("resume")),"workplace":\(profileJSON("workplace")),
                 "city":\(profileJSON("city"))},
                {"id":2,"name":"陈言","phone":"135 0000 0793","avatar_url":"https://example.invalid/missing","resume":" 海滨大学 "},
                {"id":"3","name":"Alex Chen · 开源社区开发者大会志愿者小组","phone":"+1 202 555 0142","added_at":"2021-04-22T10:20:00Z","resume":"星图科技"},
                {"id":4,"name":null},{"id":5,"name":"许嘉禾","phone":"186 0000 0306","resume":"星图科技"},
                {"id":6,"name":"邹然","resume":"海滨大学"},{"id":7,"name":"周知遥","phone":"139 0000 0632","resume":null},
                {"id":8,"name":"林夕","resume":"广州青禾工作室","added_at":"2022-03-01T00:00:00Z"}]}
            """)
        case ("GET", "/api/friends/1"):
            return (200, """
            {"friend":{"id":1,"name":"林晓雨",\(phoneFields),"city":\(profileJSON("city")),"birthday":\(profileJSON("birthday")),
              "added_at":"2020-09-01T00:00:00.000Z","description":"产品设计师，喜欢摄影和徒步。",
              "notes":"大学摄影社同学。\\n下次见面记得带上冲洗好的胶片照片。","resume":\(profileJSON("resume")),"workplace":\(profileJSON("workplace"))}}
            """)
        case ("PATCH", "/api/friends/1"):
            var changes = body()
            guard !changes.isEmpty else { return (400, "{}") }
            let numbers = changes.removeValue(forKey: "phones")
            guard let fields = changes as? [String: String],
                  fields.keys.allSatisfy({ ["resume", "workplace", "city", "birthday"].contains($0) }) else { return (400, "{}") }
            if let numbers {
                guard let values = numbers as? [String] else { return (400, "{}") }
                Self.phones.withLock { $0 = values }
            }
            Self.profile.withLock { profile in
                for (key, value) in fields { profile[key] = value.isEmpty ? nil : value }
            }
            return (200, #"{"ok":true}"#)
        case ("GET", "/api/friends/2"):
            return (200, "{}")
        case ("GET", "/api/friends/3"):
            return (200, #"{"friend":{"id":3,"name":"测试联系人"}}"#)
        case ("GET", "/api/friends/4"):
            return (200, #"{"friend":{"id":4,"name":"旧会话"}}"#)
        case ("GET", "/api/friends/5"):
            return (401, #"{"error":"登录已失效"}"#)
        case ("GET", "/api/resume"):
            return (200, """
            {"resume":[
             {"id":7,"kind":"edu","start_date":"2016-09","end_date":"2020-06","title":"海滨大学","subtitle":"计算机科学与技术 · 本科","detail":"参与开源软件社团，负责移动端项目。"},
             {"id":8,"kind":"work","start_date":"2023","end_date":null,"title":"远山创意工作室","subtitle":"客户端工程师","detail":"开发面向旅行者的工具，维护 iOS 客户端和离线同步服务。"},
             {"id":9,"kind":"work","start_date":"2020-07-01","end_date":"2022-12","title":"星图科技","subtitle":"软件工程师","detail":""}]}
            """)
        case ("POST", "/api/resume"), ("PUT", "/api/resume/10"):
            var fields = body()
            guard fields["start_date"] != nil else { return (400, "{}") }
            fields["id"] = 10
            let data = try! JSONSerialization.data(withJSONObject: ["entry": fields])
            return (200, String(decoding: data, as: UTF8.self))
        case ("DELETE", "/api/resume/10"):
            return (200, #"{"ok":true}"#)
        default:
            return (404, #"{"error":"没有对应的测试数据"}"#)
        }
    }
}
#endif
