import Foundation

struct Birthday: Equatable {
    var year = ""
    var month = 0
    var day = 0

    init(_ value: String? = nil) {
        guard let value else { return }
        if value.count == 4 { year = value; return }
        var parts = value.components(separatedBy: "-")
        if parts.count == 3 { year = parts.removeFirst() }
        guard parts.count == 2 else { return }
        month = Int(parts[0]) ?? 0
        day = Int(parts[1]) ?? 0
    }

    var isEmpty: Bool { year.isEmpty && month == 0 && day == 0 }
    var value: String {
        if isEmpty { return "" }
        if month == 0 && day == 0 { return year }
        return (year.isEmpty ? "" : year + "-") + String(format: "%02d-%02d", month, day)
    }
    var label: String {
        if isEmpty { return "" }
        if month == 0 && day == 0 { return year + "年" }
        return (year.isEmpty ? "" : year + "年") + "\(month)月\(day)日"
    }
    var problem: String? {
        if isEmpty { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let today = calendar.startOfDay(for: Date())
        let yearNumber = Int(year) ?? 2000
        if !year.isEmpty {
            guard year.count == 4, Int(year) != nil, yearNumber >= 1000 else { return "请填写四位出生年份，或留空" }
            if yearNumber > calendar.component(.year, from: today) { return "出生年份不能晚于今年" }
        }
        if month == 0 && day == 0 { return nil }
        if month == 0 || day == 0 { return "请同时选择月份和日期" }
        let parts = DateComponents(calendar: calendar, year: yearNumber, month: month, day: day)
        guard parts.isValidDate, let date = parts.date else { return "请检查生日日期" }
        if !year.isEmpty && date > today { return "生日不能晚于今天" }
        return nil
    }
}

enum PersonProfile {
    static func cleanPhones(_ values: [String]) -> [String] {
        values.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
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

    static func compactNumber(_ text: String) -> String {
        text.filter { !" ()（）-".contains($0) }
    }
}
