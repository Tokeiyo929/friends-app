#if DEBUG
import Foundation

final class FixtureProtocol: URLProtocol, @unchecked Sendable {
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
        let pin = request.value(forHTTPHeaderField: "X-Pin")
        let path = url.path
        let auth = path.hasPrefix("/api/") && path != "/api/login"
        let response: (Int, String)
        if auth && pin != "fixture" {
            response = (401, #"{"error":"未登录"}"#)
        } else if !auth && pin != nil {
            response = (400, #"{"error":"公开请求携带了 PIN"}"#)
        } else {
            response = fixture(request.httpMethod ?? "", path)
        }
        let http = HTTPURLResponse(url: url, statusCode: response.0, httpVersion: nil,
                                   headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(response.1.utf8))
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
        case ("POST", "/api/login"):
            guard let password = body()["pin"] as? String, ["fixture", "expired"].contains(password) else {
                return (401, #"{"error":"PIN 错误"}"#)
            }
            return (200, #"{"ok":true}"#)
        case ("GET", "/api/friends"):
            return (200, """
            {"friends":[
                {"id":1,"name":"林晓雨","phone":"138 0000 0123","added_at":"2020-09-01T00:00:00.000Z"},
                {"id":2,"name":"陈言","phone":"135 0000 0793","avatar_url":"https://example.invalid/missing"},
                {"id":"3","name":"Alex Chen · 开源社区开发者大会志愿者小组","phone":"+1 202 555 0142","added_at":"2021-04-22T10:20:00Z"},
                {"id":4,"name":null},{"id":5,"name":"许嘉禾","phone":"186 0000 0306"},
                {"id":6,"name":"邹然"},{"id":7,"name":"周知遥","phone":"139 0000 0632"}]}
            """)
        case ("GET", "/api/friends/1"):
            return (200, """
            {"friend":{"id":1,"name":"林晓雨","phone":"138 0000 0123","province":"Fujian","city":"Fuzhou",
              "added_at":"2020-09-01T00:00:00.000Z","description":"产品设计师，喜欢摄影和徒步。",
              "notes":"在城市漫步活动中认识。\\n下次见面记得带上冲洗好的胶片照片。","resume":"交互设计 · 移动应用"}}
            """)
        case ("GET", "/api/friends/2"):
            return (200, "{}")
        case ("GET", "/api/friends/3"):
            Thread.sleep(forTimeInterval: 0.25)
            return (200, #"{"friend":{"id":3,"name":"旧会话"}}"#)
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
        case ("GET", "/blog/api/posts"):
            return (200, """
            {"products":[{"name":"开发笔记","start":"2026-11","tags":["iOS:1"],"post_ids":[1,2],
              "intro":"记录移动应用从离线写入、图片加载到服务端同步的实现过程。"},
              {"name":"服务端","start":"2026-10","tags":[],"post_ids":[3]}],"posts":[
              {"id":1,"title":"离线优先的移动应用如何同步数据","project":"开发笔记","date":"2026-12-20","excerpt":"从本地写入到网络恢复，处理重复请求和并发更新。"},
              {"id":2,"title":"SwiftUI 列表中的图片加载与缓存","project":"开发笔记","date":"2026-11-30"},
              {"id":3,"title":"用 Cloudflare Workers 构建轻量级文档服务","project":"服务端","date":"2026-10-04"},
              {"id":4,"title":"定位启动阶段的耗时操作","project":"性能优化","date":"2026-09-11"}]}
            """)
        case ("GET", "/blog/api/post/1"):
            return (200, ###"{"id":1,"markdown":"## 先保存，再上传\n\n用户点击**保存**时，先写入本地数据库，然后在网络恢复时上传。\n\n### 重试机制\n\n- 每次写入使用唯一标识\n- 服务端确认后再移出队列\n\n```swift\nfunc sync() async throws {\n    let rows = store.pending\n    try await upload(rows)\n}\n```\n\n> 网络不稳定时，保留尚未提交的编辑。\n\n| 状态 | 操作 |\n| --- | --- |\n| 等待 | 联网后重试 |\n| 完成 | 清理队列 |"}"###)
        default:
            return (404, #"{"error":"没有对应的测试数据"}"#)
        }
    }
}
#endif
