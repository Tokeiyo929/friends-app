import SwiftUI

struct ContactsView: View {
    @Environment(API.self) private var api
    @State private var data = Resource<[FriendGroup]>()
    @State private var query = ""
    @State private var collapsed: Set<String> = []

    var body: some View {
        List {
            if let groups = data.value {
                let term = query.trimmed
                let visible = groups.compactMap { $0.matching(term) }
                if visible.isEmpty {
                    if term.isEmpty {
                        ContentUnavailableView("暂无联系人", systemImage: "person.2")
                    } else {
                        ContentUnavailableView.search(text: query)
                    }
                } else {
                    let count = visible.reduce(0) { $0 + $1.friends.count }
                    Text(term.isEmpty ? "共 \(count) 位朋友" : "找到 \(count) 位朋友")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .listRowSeparator(.hidden)
                        .ready("contacts")
                    ForEach(visible) { group in
                        let folded = term.isEmpty && collapsed.contains(group.id)
                        Section {
                            if !folded {
                                ForEach(group.friends) { friend in
                                    ContactRow(friend: friend, query: term)
                                }
                            }
                        } header: {
                            if term.isEmpty {
                                Button {
                                    withAnimation {
                                        if folded { collapsed.remove(group.id) }
                                        else { collapsed.insert(group.id) }
                                    }
                                } label: {
                                    groupLabel(group, folded: folded)
                                }
                                .buttonStyle(.plain)
                                .accessibilityHint(folded ? "展开分组" : "收起分组")
                            } else {
                                groupLabel(group, folded: nil)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("联系人")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "姓名、电话、分组、单位或城市")
        .loading(data) {
            let rows = try await api.friends()
            return FriendGroup.grouped(rows, placeCities: api.placeCities)
        }
        .navigationDestination(for: Int.self) { id in
            FriendView(id: id, groups: data) { updated in
                if let groups = data.value {
                    data.value = FriendGroup.regroup(groups, afterSaving: updated, placeCities: api.placeCities)
                }
                collapsed.remove(updated.meetingPlace)
            }
        }
    }

    private func groupLabel(_ group: FriendGroup, folded: Bool?) -> some View {
        HStack(spacing: 8) {
            if let folded {
                Image(systemName: folded ? "chevron.right" : "chevron.down")
                    .font(.caption.bold()).foregroundStyle(.secondary).frame(width: 14)
                    .accessibilityHidden(true)
            }
            Text(group.title).font(.headline).foregroundStyle(.primary).multilineTextAlignment(.leading)
            Spacer()
            Text("\(group.friends.count) 人").font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary).fixedSize()
        }
        .textCase(nil)
        .frame(minHeight: 36)
        .contentShape(Rectangle())
    }
}

private struct ContactRow: View {
    let friend: Friend
    let query: String

    var body: some View {
        NavigationLink(value: friend.id) {
            HStack(spacing: 14) {
                Avatar(friend: friend)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(friend.displayName).font(.headline).layoutPriority(1)
                        if !friend.cityLabel.isEmpty {
                            Spacer()
                            Text(friend.cityLabel).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    if let workplace = friend.workplace, !workplace.isEmpty {
                        Text(workplace).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    }
                    if let phone = friend.matchingPhone(query) ?? friend.phones.first {
                        HStack(spacing: 6) {
                            Text(phone)
                            if friend.phones.count > 1 {
                                Text("等 \(friend.phones.count) 个号码").font(.caption)
                            }
                        }
                        .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }
}

private struct Avatar: View {
    let friend: Friend
    var size: CGFloat = 46
    @Environment(API.self) private var api
    @State private var photo: UIImage?
    private let colors: [Color] = [.indigo, .blue, .teal, .purple, .orange, .pink, .green]

    var body: some View {
        let color = colors[abs(friend.id % colors.count)]
        Circle().fill(color.opacity(0.16))
            .overlay {
                if let photo {
                    Image(uiImage: photo).resizable().scaledToFill()
                } else {
                    Text(friend.initial).font(.system(size: size * 0.43, weight: .semibold))
                        .foregroundStyle(.primary)
                }
            }
            .frame(width: size, height: size).clipShape(Circle()).accessibilityHidden(true)
            .task(id: friend.avatarUrl) {
                photo = nil
                guard let path = friend.avatarUrl, let url = URL(string: path), url.scheme == "https",
                      let (bytes, _) = try? await api.session.data(from: url), !Task.isCancelled else { return }
                photo = UIImage(data: bytes)
            }
    }
}

private struct FriendView: View {
    let id: Int
    let groups: Resource<[FriendGroup]>
    let saved: (Friend) -> Void
    @Environment(Routes.self) private var route
    @Environment(API.self) private var api
    @State private var data = Resource<Friend>()

    var body: some View {
        @Bindable var route = route
        List {
            if let friend = data.value {
                VStack(spacing: 12) {
                    Avatar(friend: friend, size: 94)
                    Text(friend.displayName).font(.title2.bold()).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).listRowBackground(Color.clear).ready("detail")

                Section {
                    editRow("认识于", value: friend.meetingPlace, placeholder: "添加履历", friend: friend)
                    editRow("当前工作单位", value: friend.workplace ?? "", placeholder: "添加单位", friend: friend)
                    editRow("城市", value: friend.cityLabel, placeholder: "添加城市", friend: friend)
                    editRow("生日", value: Birthday(friend.birthday).label, placeholder: "添加生日", friend: friend)
                    editRow("电话", value: friend.phones.joined(separator: "\n"), placeholder: "添加号码", friend: friend)
                }
                .disabled(data.loading || groups.loading)

                if let date = friend.added {
                    Section {
                        LabeledContent("添加时间") { Text(date, style: .date) }
                    }
                }
                paragraph("描述", friend.description)
                paragraph("备注", friend.notes)
            }
        }
        .navigationTitle("联系人详情").navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .loading(data) { try await api.friend(id) }
        .sheet(item: $route.friendEditor) { friend in
            FriendEditor(friend: friend, groups: groups.value ?? [], draft: friend.meetingPlace,
                         workplace: friend.workplace ?? "", city: friend.cityLabel, birthday: Birthday(friend.birthday),
                         phoneRows: friend.phones.map { PhoneRow(value: $0) }) { updated in
                data.value = updated
                saved(updated)
                route.friendEditor = nil
            }
        }
    }

    private func editRow(_ title: String, value: String, placeholder: String, friend: Friend) -> some View {
        Button { route.friendEditor = friend } label: {
            HStack(spacing: 10) {
                Text(title).foregroundStyle(Color.primary).layoutPriority(1)
                Spacer()
                Text(value.isEmpty ? placeholder : value).multilineTextAlignment(.trailing)
                Image(systemName: "pencil").accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .accessibilityHint("编辑联系人")
    }

    @ViewBuilder private func paragraph(_ title: String, _ text: String?) -> some View {
        if let text, !text.trimmed.isEmpty {
            Section(title) { Text(text).textSelection(.enabled) }
        }
    }
}

private struct PhoneRow: Identifiable, Equatable {
    let id = UUID()
    var value: String
}

private struct FriendEditor: View {
    let friend: Friend
    let groups: [FriendGroup]
    @State var draft: String
    @State var workplace: String
    @State var city: String
    @State var birthday: Birthday
    @State var phoneRows: [PhoneRow]
    @FocusState private var focusedPhone: UUID?
    let saved: (Friend) -> Void
    @Environment(API.self) private var api
    @Environment(\.dismiss) private var dismiss
    @State private var saving = false
    @State private var failure: String?

    private var place: String { Friend.normalizedPlace(draft) }
    private var phones: [String] { Friend.cleanPhones(phoneRows.map(\.value)) }
    private var phoneProblem: String? { phones == friend.phones ? nil : Friend.phoneProblem(phones) }
    private var changed: Bool {
        place != friend.meetingPlace || workplace.trimmed != (friend.workplace ?? "")
            || city.trimmed != friend.cityLabel
            || birthday.value != (friend.birthday ?? "") || phones != friend.phones
    }
    private var canSave: Bool { changed && birthday.problem == nil && phoneProblem == nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    field("学校、公司或其他认识地点", text: $draft, clear: "清空履历")
                } header: {
                    Text("\(friend.displayName) · 认识于")
                } footer: {
                    Text("按认识地点分组，留空表示未分组。")
                }
                Section {
                    field("公司、工作室或其他单位", text: $workplace, clear: "清空工作单位")
                } header: {
                    Text("当前工作单位")
                }
                Section("城市") {
                    field("所在城市", text: $city, clear: "清空城市")
                }
                birthdaySection
                phonesSection
                if let failure {
                    Text(failure).foregroundStyle(.red).font(.callout)
                }
                let choices = groups.filter { !$0.id.isEmpty }
                if !choices.isEmpty {
                    Section("选择认识地点") {
                        ForEach(choices) { group in
                            Button {
                                draft = group.id
                            } label: {
                                HStack {
                                    Text(group.title).foregroundStyle(.primary).multilineTextAlignment(.leading)
                                    Spacer()
                                    if place == group.id { Image(systemName: "checkmark") }
                                }
                                .contentShape(Rectangle())
                            }
                            .accessibilityAddTraits(place == group.id ? .isSelected : [])
                        }
                    }
                }
            }
            .disabled(saving)
            .onChange(of: draft) { failure = nil }
            .onChange(of: workplace) { failure = nil }
            .onChange(of: city) { failure = nil }
            .onChange(of: birthday) { failure = nil }
            .onChange(of: phoneRows) { failure = nil }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("编辑联系人")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { ProgressView() }
                    else { Button("保存", action: submit).disabled(!canSave) }
                }
            }
        }
        .interactiveDismissDisabled(saving)
        .ready("friend-edit")
    }

    private var birthdaySection: some View {
        Section {
            HStack {
                TextField("年份（选填）", text: $birthday.year)
                    .keyboardType(.numberPad).accessibilityLabel("出生年份，选填")
                    .onChange(of: birthday.year) {
                        birthday.year = String(birthday.year.filter { $0.isASCII && $0.isNumber }.prefix(4))
                    }
                dateMenu("月", value: $birthday.month, maximum: 12)
                dateMenu("日", value: $birthday.day, maximum: 31)
                if !birthday.isEmpty {
                    Button("清空生日", systemImage: "xmark.circle.fill") { birthday = Birthday() }
                        .labelStyle(.iconOnly).foregroundStyle(.secondary).buttonStyle(.borderless)
                }
            }
        } header: {
            Text("生日")
        } footer: {
            if let message = birthday.problem { Text(message).foregroundStyle(.red) }
        }
    }

    private func dateMenu(_ unit: String, value: Binding<Int>, maximum: Int) -> some View {
        Picker("生日" + unit, selection: value) {
            Text(unit).tag(0)
            ForEach(1...maximum, id: \.self) { n in Text("\(n)\(unit)").tag(n) }
        }
        .labelsHidden().pickerStyle(.menu).buttonStyle(.borderless).fixedSize()
    }

    private var phonesSection: some View {
        Section {
            ForEach($phoneRows) { $row in
                let id = row.id
                HStack {
                    TextField("电话号码", text: $row.value)
                        .keyboardType(.phonePad).focused($focusedPhone, equals: id)
                    Button("移除号码", systemImage: "minus.circle.fill") {
                        phoneRows.removeAll { $0.id == id }
                    }
                    .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.red)
                }
            }
            Button("添加号码", systemImage: "plus.circle.fill") {
                let row = PhoneRow(value: "")
                phoneRows.append(row)
                focusedPhone = row.id
            }
        } header: {
            Text("电话")
        } footer: {
            if let phoneProblem { Text(phoneProblem).foregroundStyle(.red) }
            else if phoneRows.count > 1 { Text("联系人列表默认显示第一个号码。") }
        }
    }

    private func field(_ prompt: String, text: Binding<String>, clear: String) -> some View {
        HStack {
            TextField(prompt, text: text, axis: .vertical).lineLimit(1...5)
            if !text.wrappedValue.isEmpty {
                Button(clear, systemImage: "xmark.circle.fill") { text.wrappedValue = "" }
                    .labelStyle(.iconOnly).foregroundStyle(.secondary).buttonStyle(.borderless)
            }
        }
    }

    private func submit() {
        guard !saving, canSave else { return }
        saving = true
        failure = nil
        Task {
            defer { saving = false }
            do {
                saved(try await api.saveContact(friend, meetingPlace: place, workplace: workplace, city: city,
                                                birthday: birthday.value, phones: phones))
            } catch is CancellationError {} catch { failure = error.localizedDescription }
        }
    }
}
