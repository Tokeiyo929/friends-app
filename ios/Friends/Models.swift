import Foundation

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

enum SMSLogin {
    static func number(_ input: String) -> String? {
        var digits = input.filter { !$0.isWhitespace && $0 != "-" }
        if digits.hasPrefix("+86") { digits.removeFirst(3) }
        else if digits.count == 13, digits.hasPrefix("86") { digits.removeFirst(2) }
        guard digits.wholeMatch(of: #/1[3-9][0-9]{9}/#) != nil else { return nil }
        return "+86" + digits
    }

    static func validCode(_ code: String) -> Bool {
        code.wholeMatch(of: #/[0-9]{6}/#) != nil
    }

    static func validToken(_ token: String) -> Bool {
        token.wholeMatch(of: #/[a-f0-9]{64}/#) != nil
    }
}

struct Friend: Decodable, Identifiable {
    let id: Int
    let name, phone, avatarUrl, addedAt: String?
    let province, city, description, notes, resume: String?

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        // Neon can return a big integer identifier as a decimal string.
        if let string = try? fields.decode(String.self, forKey: .id), let number = Int(string) {
            id = number
        } else {
            id = try fields.decode(Int.self, forKey: .id)
        }
        func text(_ key: CodingKeys) -> String? {
            (try? fields.decode(String.self, forKey: key))?.trimmed
        }
        name = text(.name)
        phone = text(.phone)
        avatarUrl = text(.avatarUrl)
        addedAt = text(.addedAt)
        province = text(.province)
        city = text(.city)
        description = text(.description)
        notes = text(.notes)
        resume = text(.resume)
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, phone, avatarUrl, addedAt, province, city, description, notes, resume
    }

    var displayName: String {
        guard let name, !name.trimmed.isEmpty else { return "未命名" }
        return name.trimmed
    }

    var initial: String {
        guard let letter = name?.first(where: { $0.isLetter || $0.isNumber }) else { return "#" }
        return String(letter).uppercased()
    }

    var region: String {
        let parts = [province, city].compactMap { $0?.trimmed }
            .filter { !$0.isEmpty }.map { regionNames[$0] ?? $0 }
        return parts.first == parts.last ? (parts.first ?? "") : parts.joined(separator: " · ")
    }

    var added: Date? {
        guard let addedAt else { return nil }
        return (try? Date(addedAt, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(addedAt, strategy: .iso8601))
            ?? (try? Date(addedAt, strategy: .iso8601.year().month().day()))
    }

    static func ordered(_ friends: [Self]) -> [Self] {
        friends.map { ($0, $0.added ?? .distantFuture) }.sorted { a, b in
            if a.1 != b.1 { return a.1 < b.1 }
            return a.0.displayName.compare(b.0.displayName, locale: Locale(identifier: "zh-Hans")) == .orderedAscending
        }.map { $0.0 }
    }

    func matches(_ query: String) -> Bool {
        query.isEmpty || displayName.localizedCaseInsensitiveContains(query)
            || Self.compactNumber(phone ?? "").contains(Self.compactNumber(query))
    }

    private static func compactNumber(_ text: String) -> String {
        text.filter { !$0.isWhitespace && !"()（）-".contains($0) }
    }

    var dialURL: URL? {
        let number = Self.compactNumber(phone ?? "")
        let digits = number.hasPrefix("+") ? number.dropFirst() : number[...]
        guard !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return URL(string: "tel:" + number)
    }
}

enum Kind: String, Codable, CaseIterable {
    case edu, work
    var label: String { self == .edu ? "教育经历" : "工作经历" }
}

struct Entry: Codable, Identifiable {
    var id: Int
    var kind: Kind
    var startDate: String = ""
    var endDate: String?
    var title = ""
    var subtitle = ""
    var detail = ""

    var range: String {
        PartialDate.label(startDate) + " – " + (endDate.map(PartialDate.label) ?? "至今")
    }

    var problem: String? {
        if title.trimmed.isEmpty { return "请填写名称" }
        guard PartialDate.valid(startDate) else { return "请填写有效的开始时间" }
        if let endDate {
            guard PartialDate.valid(endDate) else { return "请填写有效的结束时间" }
            // A year or month as the end date includes the entire period.
            if String(startDate.prefix(endDate.count)) > endDate { return "结束时间不能早于开始时间" }
        }
        return nil
    }

    static func newestFirst(_ a: Self, _ b: Self) -> Bool {
        (a.startDate, a.id) > (b.startDate, b.id)
    }
}

enum PartialDate {
    static func valid(_ value: String) -> Bool {
        guard value.wholeMatch(of: #/[12][0-9]{3}(-[0-9]{2}(-[0-9]{2})?)?/#) != nil else { return false }
        let parts = value.split(separator: "-").compactMap { Int($0) }
        let components = DateComponents(calendar: Calendar(identifier: .gregorian),
                                        year: parts[0], month: parts.count > 1 ? parts[1] : 1,
                                        day: parts.count > 2 ? parts[2] : 1)
        return components.isValidDate
    }

    static func label(_ value: String) -> String {
        guard valid(value) else { return value }
        return zip(value.split(separator: "-"), ["年", "月", "日"])
            .map { "\(Int($0)!)\($1)" }.joined()
    }
}

enum ServiceURL {
    static let base = URL(string: "https://friends.tuqingyu.xyz")!
    static let blog = base.appendingPathComponent("blog", isDirectory: true)

    static func asset(_ path: String?) -> URL? {
        guard let path, !path.isEmpty, let url = URL(string: path, relativeTo: blog)?.absoluteURL,
              url.scheme == "https", url.host == blog.host, url.path.hasPrefix("/blog/") else { return nil }
        return url
    }
}

struct Post: Decodable, Identifiable, Hashable {
    let id: Int
    let title: String
    let date, project, category: String?
    var source: URL { ServiceURL.blog.appendingPathComponent("post\(id).html") }
}

struct Product: Decodable, Identifiable {
    let name: String
    let title, start, intro, icon, link, qr, douyinQr, note: String?
    let tags, aliases: [String]?
    let postIds: [Int]
    let images: [Screenshot]?
    var id: String { name }
    var displayName: String { title ?? name }

    struct Screenshot: Decodable, Identifiable {
        let src: String
        let preview, alt: String?
        let width, height: Int?
        var id: String { src }
    }
}

struct BlogCatalog: Decodable {
    let versions: [String: String]
    let posts: [Post]
    let products: [Product]

    var groups: [PostGroup] {
        let byID = Dictionary(posts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var groups = products.map { product in
            PostGroup(product: product, posts: product.postIds.compactMap { byID[$0] })
        }
        let assigned = Set(products.flatMap(\.postIds))
        let remaining = posts.filter { !assigned.contains($0.id) }
        if !remaining.isEmpty { groups.append(PostGroup(product: nil, posts: remaining)) }
        return groups
    }
}

struct PostGroup: Identifiable {
    let product: Product?
    let posts: [Post]
    var id: String { product?.name ?? "" }
    var title: String { product?.displayName ?? "其他手记" }

    func matches(_ query: String) -> [Post] {
        if query.isEmpty || ([title, id] + (product?.aliases ?? [])).contains(where: { $0.localizedCaseInsensitiveContains(query) }) {
            return posts
        }
        return posts.filter { post in
            [post.title, post.project, post.category].compactMap { $0 }.contains { $0.localizedCaseInsensitiveContains(query) }
        }
    }
}

struct Reading: Hashable {
    let post: Post
    let scope: [Post]
    let product: String?

    func adjacent(_ offset: Int) -> Reading? {
        guard let index = scope.firstIndex(where: { $0.id == post.id }),
              scope.indices.contains(index + offset) else { return nil }
        return Reading(post: scope[index + offset], scope: scope, product: product)
    }
}

struct ArticleSection: Identifiable {
    let id: Int
    let title: String?
    let markdown: String
    var level: Int { title == nil ? 0 : markdown.prefix { $0 == "#" }.count }

    // 与网站相同，按中文字符和英文单词估算阅读时间。
    static func readingMinutes(_ text: String) -> Int {
        let count = text.matches(of: #/[\u{4e00}-\u{9fff}]|[A-Za-z0-9_]+/#).count
        return max(1, (count + 399) / 400)
    }

    // 只在代码围栏外的标题处分段，目录跳转用行号区分同名章节。
    static func split(_ source: String, pageTitle: String? = nil) -> [Self] {
        var lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        // 部分导入的文章首行包含与目录完全相同的标题。
        if let pageTitle, let first = lines.first?.trimmed,
           first == pageTitle || first == "# " + pageTitle {
            lines[0] = ""
        }
        var sections: [Self] = []
        var start = 0
        var title: String?
        var fence: Substring?
        func append(until end: Int) {
            let body = lines[start..<end].joined(separator: "\n").trimmed
            if !body.isEmpty { sections.append(Self(id: start, title: title, markdown: body)) }
        }
        for (index, line) in lines.enumerated() {
            let text = line.drop(while: { $0 == " " })
            if let marker = fence {
                if text.hasPrefix(marker), text.drop(while: { $0 == marker.first }).allSatisfy(\.isWhitespace) {
                    fence = nil
                }
            } else if text.hasPrefix("```") || text.hasPrefix("~~~") {
                fence = text.prefix(while: { $0 == text.first })
            } else if let prefix = ["# ", "## ", "### "].first(where: { line.hasPrefix($0) }) {
                append(until: index)
                start = index
                title = String(line.dropFirst(prefix.count)).trimmed
            }
        }
        append(until: lines.count)
        return sections
    }
}
