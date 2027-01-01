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

struct Birthday: Equatable {
    var year = ""
    var month = 0
    var day = 0

    init(_ value: String? = nil) {
        guard let value else { return }
        var parts = value.components(separatedBy: "-")
        if parts.count == 3 { year = parts.removeFirst() }
        guard parts.count == 2 else { return }
        month = Int(parts[0]) ?? 0
        day = Int(parts[1]) ?? 0
    }

    var isEmpty: Bool { year.isEmpty && month == 0 && day == 0 }
    var value: String {
        if isEmpty { return "" }
        return (year.isEmpty ? "" : year + "-") + String(format: "%02d-%02d", month, day)
    }
    var label: String {
        if isEmpty { return "" }
        return (year.isEmpty ? "" : year + "年") + "\(month)月\(day)日"
    }
    var problem: String? {
        if isEmpty { return nil }
        if month == 0 || day == 0 { return "请选择生日的月份和日期" }
        if !year.isEmpty && year.count != 4 { return "请填写四位出生年份，或留空" }
        guard PartialDate.valid(year.isEmpty ? "2000-" + value : value) else { return "请检查生日日期" }
        if !year.isEmpty {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
            let now = Date()
            let today = String(format: "%04d-%02d-%02d", calendar.component(.year, from: now),
                               calendar.component(.month, from: now), calendar.component(.day, from: now))
            if value > today { return "生日不能晚于今天" }
        }
        return nil
    }
}

struct Friend: Decodable, Identifiable {
    let id: Int
    let name, avatarUrl, addedAt: String?
    let description, notes: String?
    private(set) var resume, workplace, city, birthday: String?
    private(set) var phones: [String]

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
        phones = Self.cleanPhones(try fields.decodeIfPresent([String].self, forKey: .phones) ?? [])
        birthday = text(.birthday)
        avatarUrl = text(.avatarUrl)
        addedAt = text(.addedAt)
        city = text(.city)
        description = text(.description)
        notes = text(.notes)
        resume = text(.resume)
        workplace = text(.workplace)
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, phones, birthday, avatarUrl, addedAt, city, description, notes, resume, workplace
    }

    var displayName: String {
        guard let name, !name.trimmed.isEmpty else { return "未命名" }
        return name.trimmed
    }

    var meetingPlace: String {
        Self.normalizedPlace(resume ?? "")
    }

    static func normalizedPlace(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    func editing(meetingPlace: String? = nil, workplace: String? = nil, city: String? = nil,
                 birthday: String? = nil, phones: [String]? = nil) -> Self {
        var copy = self
        if let birthday { copy.birthday = birthday.isEmpty ? nil : birthday }
        if let phones { copy.phones = Self.cleanPhones(phones) }
        if let meetingPlace { copy.resume = Self.normalizedPlace(meetingPlace) }
        if let workplace { copy.workplace = workplace.trimmed.isEmpty ? nil : workplace.trimmed }
        // 表单显示中文地名，未改动时保留共享资料里的原始值。
        if let value = city?.trimmed, value != cityLabel {
            copy.city = value.isEmpty ? nil : value
        }
        return copy
    }

    var initial: String {
        guard let letter = name?.first(where: { $0.isLetter || $0.isNumber }) else { return "#" }
        return String(letter).uppercased()
    }

    var cityLabel: String { city.map { regionNames[$0] ?? $0 } ?? "" }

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
            || workplace?.localizedCaseInsensitiveContains(query) == true
            || cityLabel.localizedCaseInsensitiveContains(query)
            || matchingPhone(query) != nil
    }

    func matchingPhone(_ query: String) -> String? {
        let term = Self.compactNumber(query)
        guard !term.isEmpty else { return nil }
        return phones.first { Self.compactNumber($0).contains(term) }
    }

    static func cleanPhones(_ values: [String]) -> [String] {
        values.map(\.trimmed).filter { !$0.isEmpty }
    }

    static func phoneProblem(_ values: [String]) -> String? {
        var seen = Set<String>()
        for phone in values {
            let number = compactNumber(phone)
            guard number.wholeMatch(of: #/\+?[0-9]+/#) != nil else { return "请检查电话号码格式" }
            if !seen.insert(number).inserted { return "电话号码不能重复" }
        }
        return nil
    }

    private static func compactNumber(_ text: String) -> String {
        text.filter { !" ()（）-".contains($0) }
    }
}

struct FriendGroup: Identifiable {
    let id: String
    var title: String { id.isEmpty ? "未分组" : id }
    private(set) var friends: [Friend]

    static func grouped(_ friends: [Friend], placeCities: [String: String] = [:]) -> [Self] {
        var positions: [String: Int] = [:]
        var result: [Self] = []
        var ungrouped: [Friend] = []
        for friend in friends {
            let key = friend.meetingPlace
            if key.isEmpty {
                ungrouped.append(friend)
            } else if let index = positions[key] {
                result[index].friends.append(friend)
            } else {
                positions[key] = result.count
                result.append(Self(id: key, friends: [friend]))
            }
        }
        // 组织所在地只决定组序，与联系人的现居城市无关。
        var cityIndices: [String: Int] = [:]
        var cities: [(groups: [Self], memberCount: Int)] = []
        var unknown: [Self] = []
        for group in result {
            guard let city = placeCities[group.id] ?? organizationCity(group.id) else {
                unknown.append(group)
                continue
            }
            let index = cityIndices[city] ?? cities.count
            if index == cities.count {
                cityIndices[city] = index
                cities.append(([], 0))
            }
            cities[index].groups.append(group)
            cities[index].memberCount += group.friends.count
        }
        // 城市先比组织数，再比总人数。同城按组织人数排序，平局保留首次出现顺序。
        cities.sort { a, b in
            if a.groups.count != b.groups.count { return a.groups.count > b.groups.count }
            return a.memberCount > b.memberCount
        }
        var ordered = cities.flatMap { city in
            city.groups.sorted { $0.friends.count > $1.friends.count }
        }
        ordered.append(contentsOf: unknown)
        if !ungrouped.isEmpty { ordered.append(Self(id: "", friends: ungrouped)) }
        return ordered
    }

    func matching(_ term: String) -> Self? {
        if term.isEmpty || title.localizedCaseInsensitiveContains(term) { return self }
        let matches = friends.filter { $0.matches(term) }
        return matches.isEmpty ? nil : Self(id: id, friends: matches)
    }

    static func regroup(_ groups: [Self], afterSaving friend: Friend, placeCities: [String: String] = [:]) -> [Self] {
        var rows = groups.flatMap(\.friends)
        guard let index = rows.firstIndex(where: { $0.id == friend.id }) else { return groups }
        rows[index] = rows[index].editing(meetingPlace: friend.meetingPlace, workplace: friend.workplace ?? "",
                                          city: friend.city ?? "", phones: friend.phones)
        return grouped(Friend.ordered(rows), placeCities: placeCities)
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

struct Portfolio: Decodable {
    let versions: [String: String]
    let products: [Product]
}

struct Product: Decodable, Identifiable {
    let name, genre, intro: String
    let title, start, icon, link, qr, douyinQr: String?
    let tags: [String]
    let images: [Screenshot]
    var id: String { name }
    var displayName: String { title ?? name }

    struct Screenshot: Decodable, Identifiable {
        let src: String
        let preview, alt: String?
        let width, height: Int?
        var id: String { src }
    }
}
