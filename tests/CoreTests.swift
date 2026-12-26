import Foundation

@main
enum CoreTests {
    static func main() throws {
        precondition(SMSLogin.number("130 0000-0000") == "+8613000000000")
        precondition(SMSLogin.number("+86 13000000000") == "+8613000000000")
        precondition(SMSLogin.number("8613000000000") == "+8613000000000")
        for invalid in ["", "13000", "+1 13000000000", "12000000000", "a13000000000"] {
            precondition(SMSLogin.number(invalid) == nil)
        }
        precondition(SMSLogin.validCode("012345") && !SMSLogin.validCode("12345x"))
        precondition(SMSLogin.validToken(String(repeating: "a", count: 64)) && !SMSLogin.validToken("123456"))
        setvbuf(stdout, nil, _IOLBF, 0)
        for valid in ["2024", "2024-02", "2024-02-29", "2000-02-29"] {
            precondition(PartialDate.valid(valid), valid)
        }
        for invalid in ["", "0000", "2024-00", "2024-13", "2024-1", "2024-01-00", "2023-02-29", "2024-04-31"] {
            precondition(!PartialDate.valid(invalid), invalid)
        }
        var entry = Entry(id: 1, kind: .edu, startDate: "2024-02-29", endDate: "2024", title: "测试")
        precondition(entry.problem == nil && entry.range == "2024年2月29日 – 2024年")
        entry.endDate = "2024-01"
        precondition(entry.problem != nil)
        entry.endDate = nil
        precondition(entry.range.hasSuffix("至今"))
        print("Partial dates OK")

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let rows = try decoder.decode([Friend].self, from: Data("""
        [{"id":"1","name":null,"phone":"100 / 200"},{"id":2,"name":" Alice ","phone":"+1 (38) 12-34","added_at":"2025-01-01T01:00:00Z"},
         {"id":3,"name":"陈","province":"Shanghai","city":"Shanghai","added_at":"2024-02-01T01:23:45.100Z"}]
        """.utf8))
        precondition(Friend.ordered(rows).map(\.id) == [3, 2, 1])
        precondition(rows[0].displayName == "未命名" && rows[0].initial == "#")
        precondition(rows[1].matches("alice") && rows[1].matches("812") && !rows[1].matches("xxx"))
        precondition(rows[0].dialURL == nil && rows[1].dialURL?.absoluteString == "tel:+1381234")
        precondition(rows[2].region == "上海")
        print("Contact decoding, sorting, search and region OK")

        let catalog = try decoder.decode(BlogCatalog.self, from: Data("""
        {"versions":{"images/a_b.png":"abc"},"products":[{"name":"游戏","aliases":["旧名称"],"post_ids":[3,1],"douyin_qr":"assets/code.png"}],
         "posts":[{"id":3,"title":"绘制","project":"旧名称"},{"id":2,"title":"其他"},{"id":1,"title":"存档"}]}
        """.utf8))
        precondition(catalog.versions["images/a_b.png"] == "abc")
        let groups = catalog.groups
        precondition(groups.map(\.title) == ["游戏", "其他手记"])
        precondition(groups[0].matches("旧名称").map(\.id) == [3, 1])
        precondition(groups[0].matches("存档").map(\.id) == [1])
        precondition(groups[1].posts.map(\.id) == [2])
        let reading = Reading(post: groups[0].posts[0], scope: groups[0].posts, product: groups[0].title)
        precondition(reading.adjacent(-1) == nil && reading.adjacent(1)?.post.id == 1)
        precondition(reading.post.source.path == "/blog/post3.html")
        precondition(ServiceURL.asset(groups[0].product?.douyinQr)?.path == "/blog/assets/code.png")
        precondition(ServiceURL.asset("https://example.org/img.png") == nil)
        let sections = ArticleSection.split("导语\n## 同名\n~~~\n## 代码\n~~~\n## 同名\n正文")
        precondition(sections.compactMap(\.title) == ["同名", "同名"])
        precondition(sections.map(\.id) == [0, 1, 5])
        precondition(sections.map(\.level) == [0, 2, 2])
        let fenced = ArticleSection.split("# 引言\r\n```csharp\r\n## 示例\r\n```\r\n### 尾声")
        precondition(fenced.map(\.level) == [1, 3])
        for first in ["游戏开发", "# 游戏开发"] {
            let parts = ArticleSection.split(first + "\n正文\n## 游戏开发", pageTitle: "游戏开发")
            precondition(parts.first?.markdown == "正文" && parts.last?.title == "游戏开发")
        }
        precondition(ArticleSection.readingMinutes("Unity 2022 游戏") == 1)
        precondition(ArticleSection.readingMinutes(String(repeating: "画", count: 400) + " GPU") == 2)
        print("Blog catalog, search, links, reading scope and outline OK")
    }
}
