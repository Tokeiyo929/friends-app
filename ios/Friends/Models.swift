import Foundation

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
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

struct Post: Decodable, Identifiable, Hashable {
    let id: Int
    let title: String
    let date, project, category, excerpt: String?
    var source: URL { URL(string: "https://tokeiyo929.github.io/blog/post\(id).html")! }
}
