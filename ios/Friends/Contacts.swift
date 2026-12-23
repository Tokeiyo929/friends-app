import SwiftUI

struct ContactsView: View {
    @Environment(API.self) private var api
    @State private var data = Resource<[Friend]>()
    @State private var query = ""
    @State private var confirmLogout = false

    var body: some View {
        List {
            if let friends = data.value {
                let matches = friends.filter { $0.matches(query.trimmed) }
                if matches.isEmpty {
                    if query.trimmed.isEmpty {
                        ContentUnavailableView("暂无联系人", systemImage: "person.2")
                    } else {
                        ContentUnavailableView.search(text: query)
                    }
                } else {
                    Section {
                        ForEach(matches) { friend in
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
                    } header: {
                        Text(query.trimmed.isEmpty ? "共 \(friends.count) 位朋友" : "找到 \(matches.count) 位朋友")
                            .ready("contacts")
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("联系人")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "姓名或电话号码")
        .toolbar {
            Button("退出登录", systemImage: "rectangle.portrait.and.arrow.right") { confirmLogout = true }
                .confirmationDialog("退出后需要重新输入访问密码", isPresented: $confirmLogout, titleVisibility: .visible) {
                    Button("退出登录", role: .destructive) { api.logout() }
                }
        }
        .loading(data) { try await api.friends() }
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

struct FriendView: View {
    let id: Int
    @Environment(API.self) private var api
    @Environment(\.openURL) private var openURL
    @State private var data = Resource<Friend>()
    @State private var copied = false
    @State private var callFailed = false

    var body: some View {
        List {
            if let friend = data.value {
                VStack(spacing: 12) {
                    Avatar(friend: friend, size: 94)
                    Text(friend.displayName).font(.title2.bold()).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).listRowBackground(Color.clear).ready("detail")

                if let phone = friend.phone?.trimmed, !phone.isEmpty {
                    Section {
                        LabeledContent("电话", value: phone).textSelection(.enabled)
                        Button("拨打电话", systemImage: "phone") {
                            let digits = phone.filter { $0.isNumber || $0 == "+" }
                            guard !digits.isEmpty, let url = URL(string: "tel:\(digits)") else {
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
                paragraph("好友履历", friend.resume)
            }
        }
        .navigationTitle("联系人详情").navigationBarTitleDisplayMode(.inline)
        .loading(data) { try await api.friend(id) }
        .alert("无法拨打电话，请复制号码", isPresented: $callFailed) { Button("好") {} }
    }

    @ViewBuilder private func paragraph(_ title: String, _ text: String?) -> some View {
        if let text, !text.trimmed.isEmpty {
            Section(title) { Text(text).textSelection(.enabled) }
        }
    }
}
