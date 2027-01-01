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

        precondition(Birthday().isEmpty && Birthday().value == "" && Birthday().problem == nil)
        precondition(Birthday("02-29").label == "2月29日" && Birthday("02-29").problem == nil)
        precondition(Birthday("2000-02-29").label == "2000年2月29日" && Birthday("2000-02-29").problem == nil)
        for day in ["2023-02-29", "04-31", "12-00", "2999-01-01", "199-01-01"] {
            precondition(Birthday(day).problem != nil)
        }
        precondition(Birthday("1980").value == "1980" && Birthday("1980").label == "1980年" && Birthday("1980").problem == nil)
        var draft = Birthday("11-09")
        draft.year = "1999"
        precondition(draft.value == "1999-11-09")
        draft.year = ""
        precondition(draft.value == "11-09")
        draft.day = 0
        precondition(draft.problem != nil)
        print("Full and yearless birthdays OK")

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let rows = try decoder.decode([Friend].self, from: Data("""
        [{"id":"1","name":null,"phones":["100","200"]},{"id":2,"name":" Alice ","phones":["+1 (38) 12-34"],"added_at":"2025-01-01T01:00:00Z"},
         {"id":3,"name":"陈","province":"Shanghai","city":"Shanghai","added_at":"2024-02-01T01:23:45.100Z"}]
        """.utf8))
        precondition(Friend.ordered(rows).map(\.id) == [3, 2, 1])
        precondition(rows[0].displayName == "未命名" && rows[0].initial == "#")
        precondition(rows[1].matches("alice") && rows[1].matches("812") && !rows[1].matches("xxx"))
        precondition(rows[1].phones == ["+1 (38) 12-34"] && rows[1].matches("1381234"))
        let profile = try decoder.decode(Friend.self, from: Data("""
        {"id":2,"phones":["  010-1234 ","+1 202 555 0142","138 0000 0123"],"birthday":"09-18"}
        """.utf8))
        precondition(profile.phones.count == 3 && profile.matches("5550142") && profile.matches("1380000"))
        precondition(profile.matchingPhone("555-0142") == "+1 202 555 0142")
        precondition(!profile.matches("0142138") && profile.birthday == "09-18")
        precondition(PersonProfile.phoneProblem(profile.phones) == nil)
        precondition(PersonProfile.phoneProblem(["123-456", "123 456"]) != nil)
        precondition(PersonProfile.phoneProblem(["+1234a"]) != nil)
        let replaced = profile.editing(phones: ["  ", " 186 0000 0123 "])
        precondition(replaced.phones == ["186 0000 0123"] && replaced.birthday == profile.birthday)
        let removed = replaced.editing(birthday: "", phones: [])
        precondition(removed.birthday == nil && removed.phones.isEmpty)
        precondition(rows[2].cityLabel == "上海" && rows[2].matches("上海"))
        precondition(rows[2].editing(city: " 上海 ").city == "Shanghai")
        let cities = try decoder.decode([Friend].self, from: Data("""
        [{"id":4,"province":"江西","city":"Nanchang"},{"id":5,"province":"江西","city":"宜春"},
         {"id":6,"province":"江西"}]
        """.utf8))
        precondition(cities.filter { $0.matches("南昌") }.map(\.id) == [4])
        precondition(cities.allSatisfy { !$0.matches("江西") })
        precondition(cities[2].cityLabel.isEmpty)
        let relocated = cities[2].editing(city: " 赣州 ")
        precondition(relocated.cityLabel == "赣州" && relocated.editing(city: "").cityLabel.isEmpty)
        print("Contact decoding, sorting, search and city OK")

        let contacts = try decoder.decode([Friend].self, from: Data("""
        [{"id":1,"name":"陈一","resume":null},
         {"id":2,"name":"李二","resume":" 海滨大学 "},
         {"id":3,"name":"林三","resume":"North  Studio"},
         {"id":4,"name":"陈四","resume":"海滨大学","phones":["138 0000 1234"]},
         {"id":5,"name":"李五","resume":"  "},
         {"id":6,"name":"刘六","resume":"North Studio"},{"id":7}]
        """.utf8))
        let groups = FriendGroup.grouped(contacts)
        precondition(groups.map(\.title) == ["海滨大学", "North Studio", "未分组"])
        precondition(groups.map { $0.friends.map(\.id) } == [[2, 4], [3, 6], [1, 5, 7]])
        func search(_ term: String) -> [Int] {
            groups.compactMap { $0.matching(term) }.flatMap(\.friends).map(\.id)
        }
        precondition(search("大学") == [2, 4] && search("studio") == [3, 6])
        precondition(search("陈") == [4, 1] && search("0000-1234") == [4])
        precondition(search("未分组") == [1, 5, 7] && search("不存在").isEmpty)
        precondition(search("").count == contacts.count && FriendGroup.grouped([]).isEmpty)
        let added = contacts[0].editing(meetingPlace: "  New   Studio \n", workplace: "  远山互动  ")
        let regrouped = FriendGroup.regroup(groups, afterSaving: added)
        precondition(added.meetingPlace == "New Studio" && contacts[0].meetingPlace.isEmpty)
        precondition(regrouped.first { $0.id == "New Studio" }?.friends.map(\.id) == [1])
        precondition(added.workplace == "远山互动" && added.matches("远山"))
        let merged = FriendGroup.regroup(regrouped, afterSaving: added.editing(meetingPlace: "海滨大学"))
        precondition(!merged.contains { $0.id == "New Studio" })
        precondition(merged.first { $0.id == "海滨大学" }?.friends.count == 3)
        precondition(merged.flatMap(\.friends).map(\.id).sorted() == contacts.map(\.id))
        precondition(merged.compactMap { $0.matching("远山") }.map(\.title) == ["海滨大学"])
        let cleared = added.editing(workplace: "  ")
        precondition(cleared.workplace == nil && cleared.meetingPlace == "New Studio")
        print("Contact grouping and section search OK")

        let locations = try decoder.decode([Friend].self, from: Data("""
        [{"id":1,"resume":"广州星河","city":"南昌","added_at":"2019-01-01"},
         {"id":2,"resume":"南昌市青山学校","city":"广州","added_at":"2020-01-01"},
         {"id":3,"resume":" 广州星河 ","added_at":"2021-01-01"},
         {"id":4,"resume":"广州星河","added_at":"2022-01-01"},
         {"id":5,"resume":"摄影社","added_at":"2023-01-01"},
         {"id":6,"resume":"上海青禾","added_at":"2024-01-01"},
         {"id":7,"resume":"江畔学院","added_at":"2025-01-01"},
         {"id":8,"resume":null}]
        """.utf8))
        let overrides = ["江畔学院": "南昌"]
        let ranked = FriendGroup.grouped(locations, placeCities: overrides)
        precondition(ranked.map(\.title) == ["南昌市青山学校", "江畔学院", "广州星河", "上海青禾", "摄影社", "未分组"])
        precondition(ranked[2].friends.map(\.id) == [1, 3, 4])
        precondition(organizationCity("江西省南昌市青山学校") == "南昌")
        precondition(organizationCity("江西某学院") == nil)
        let newOrg = locations[4].editing(meetingPlace: "广州市远山工作室")
        let tied = FriendGroup.regroup(ranked, afterSaving: newOrg, placeCities: overrides)
        precondition(tied.map(\.title) == ["广州星河", "广州市远山工作室", "南昌市青山学校", "江畔学院", "上海青禾", "未分组"])
        precondition(FriendGroup.regroup(tied, afterSaving: locations[4], placeCities: overrides).map(\.id) == ranked.map(\.id))
        print("Flat organization ranking by city OK")

        // 单组织城市比人数。同城内即使人数较少的组织先出现，也应让人数较多的排在前面。
        let places = ["上海星河", "南昌青山学校", "广州青禾", "广州青禾", "南昌青山学校",
                      "南昌云帆", "南昌云帆", "南昌云帆"] + Array(repeating: "福州海风", count: 8)
        let records = places.enumerated().map { ["id": String($0.offset + 1), "resume": $0.element] }
        let members = try decoder.decode([Friend].self, from: JSONEncoder().encode(records))
        let bySize = FriendGroup.grouped(members)
        precondition(bySize.map(\.title) == ["南昌云帆", "南昌青山学校", "福州海风", "广州青禾", "上海星河"])
        precondition(bySize.map { $0.friends.count } == [3, 2, 8, 2, 1])
        precondition(bySize[0].friends.map(\.id) == [6, 7, 8])
        let switched = FriendGroup.regroup(bySize, afterSaving: members[5].editing(meetingPlace: "南昌青山学校"))
        precondition(switched.prefix(2).map(\.title) == ["南昌青山学校", "南昌云帆"])

        // 两座城市各有两个组织时，按总人数比较，即使另一座城市有更大的单个组织。
        let paired = ["广州星河", "广州星河", "广州星河", "广州星河", "广州青禾",
                      "南昌云帆", "南昌云帆", "南昌云帆", "南昌青山学校", "南昌青山学校", "南昌青山学校"]
        let peers = zip(members, paired).map { $0.editing(meetingPlace: $1) }
        let byTotal = FriendGroup.grouped(peers)
        precondition(byTotal.map(\.title) == ["南昌云帆", "南昌青山学校", "广州星河", "广州青禾"])
        let equalTotals = FriendGroup.grouped(Array(peers.dropLast()))
        precondition(equalTotals.map(\.title) == ["广州星河", "广州青禾", "南昌云帆", "南昌青山学校"])
        print("Organization size, city totals and stable ties OK")

        let portfolio = try decoder.decode(Portfolio.self, from: Data("""
        {"versions":{"images/a_b.png":"abc"},"products":[
          {"name":"游戏","title":"游戏名","genre":"塔防","intro":"守卫防线","tags":["douyin:1"],
           "images":[{"src":"images/a_b.png","width":540,"height":960}],"douyin_qr":"assets/code.png"}]}
        """.utf8))
        let game = portfolio.products[0]
        precondition(game.displayName == "游戏名" && game.genre == "塔防")
        precondition(portfolio.versions[game.images[0].src] == "abc")
        precondition(ServiceURL.asset(game.douyinQr)?.path == "/blog/assets/code.png")
        precondition(ServiceURL.asset("https://example.org/img.png") == nil)
        print("Portfolio decoding, screenshots and links OK")
    }
}
