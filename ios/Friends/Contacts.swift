import SwiftUI

struct ContactsView: View {
    @Environment(API.self) private var api
    @State private var data = Resource<[FriendGroup]>()
    @State private var query = ""
    @State private var collapsed: Set<String> = []
    @State private var confirmLogout = false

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
                                    ContactRow(friend: friend)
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
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "姓名、电话、学校或公司")
        .toolbar {
            Button("退出登录", systemImage: "rectangle.portrait.and.arrow.right") { confirmLogout = true }
                .confirmationDialog("退出后需要重新获取短信验证码", isPresented: $confirmLogout, titleVisibility: .visible) {
                    Button("退出登录", role: .destructive) { Task { await api.logout() } }
                }
        }
        .loading(data) { FriendGroup.grouped(try await api.friends()) }
        .navigationDestination(for: Int.self) { id in
            FriendView(id: id, groups: data) { updated in
                if let groups = data.value {
                    data.value = FriendGroup.regroup(groups, afterSaving: updated)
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

    var body: some View {
        NavigationLink(value: friend.id) {
            HStack(spacing: 14) {
                Avatar(friend: friend)
                VStack(alignment: .leading, spacing: 4) {
                    Text(friend.displayName).font(.headline)
                    if let phone = friend.phone, !phone.isEmpty {
                        Text(phone).font(.subheadline).foregroundStyle(.secondary)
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
    @Environment(\.openURL) private var openURL
    @State private var data = Resource<Friend>()
    @State private var copied = false
    @State private var callFailed = false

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
                    Button {
                        route.friendEditor = friend
                    } label: {
                        HStack(spacing: 10) {
                            Text("认识于").foregroundStyle(.primary)
                            Spacer()
                            Text(friend.meetingPlace.isEmpty ? "添加履历" : friend.meetingPlace)
                                .multilineTextAlignment(.trailing)
                            Image(systemName: "pencil").accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityHint("编辑联系人履历")
                    .disabled(data.loading || groups.loading)
                }

                if let phone = friend.phone?.trimmed, !phone.isEmpty {
                    Section {
                        LabeledContent("电话", value: phone).textSelection(.enabled)
                        Button("拨打电话", systemImage: "phone") {
                            guard let url = friend.dialURL else {
                                callFailed = true
                                return
                            }
                            openURL(url) { success in callFailed = !success }
                        }
                        Button(copied ? "已复制" : "复制号码", systemImage: copied ? "checkmark" : "doc.on.doc") {
                            UIPasteboard.general.string = phone
                            copied = true
                        }
                    }
                }
                Section {
                    if !friend.region.isEmpty { LabeledContent("地区", value: friend.region) }
                    if let date = friend.added {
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
            MeetingPlaceEditor(friend: friend, groups: groups.value ?? [], draft: friend.meetingPlace) { updated in
                data.value = updated
                saved(updated)
                route.friendEditor = nil
            }
        }
        .alert("无法拨打电话，请复制号码", isPresented: $callFailed) { Button("好") {} }
    }

    @ViewBuilder private func paragraph(_ title: String, _ text: String?) -> some View {
        if let text, !text.trimmed.isEmpty {
            Section(title) { Text(text).textSelection(.enabled) }
        }
    }
}

private struct MeetingPlaceEditor: View {
    let friend: Friend
    let groups: [FriendGroup]
    @State var draft: String
    let saved: (Friend) -> Void
    @Environment(API.self) private var api
    @Environment(\.dismiss) private var dismiss
    @State private var saving = false
    @State private var failure: String?

    private var place: String { Friend.normalizedPlace(draft) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("学校、公司或其他认识地点", text: $draft, axis: .vertical)
                            .lineLimit(1...5)
                        if !draft.isEmpty {
                            Button("清空履历", systemImage: "xmark.circle.fill") { draft = "" }
                                .labelStyle(.iconOnly).foregroundStyle(.secondary).buttonStyle(.borderless)
                        }
                    }
                } header: {
                    Text("\(friend.displayName) · 认识于")
                } footer: {
                    Text(place.isEmpty ? "保存后将移到“未分组”。" : "保存后将按此履历分组。清空后保存可移到“未分组”。")
                }
                if let failure {
                    Text(failure).foregroundStyle(.red).font(.callout)
                }
                let choices = groups.filter { !$0.id.isEmpty }
                if !choices.isEmpty {
                    Section("已有分组") {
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
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("编辑联系人履历")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { ProgressView() }
                    else { Button("保存", action: submit).disabled(place == friend.meetingPlace) }
                }
            }
        }
        .interactiveDismissDisabled(saving)
        .ready("friend-edit")
    }

    private func submit() {
        guard !saving, place != friend.meetingPlace else { return }
        saving = true
        failure = nil
        Task {
            defer { saving = false }
            do { saved(try await api.saveMeetingPlace(place, for: friend)) }
            catch is CancellationError {} catch { failure = error.localizedDescription }
        }
    }
}
