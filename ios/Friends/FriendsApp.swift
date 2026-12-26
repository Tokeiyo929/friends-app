import SwiftUI

@main
struct FriendsApp: App {
    @State private var api: API
    @State private var route = Routes()

    init() {
        #if DEBUG
        if Automation.enabled {
            _api = State(initialValue: API(testSession: FixtureProtocol.session()))
            return
        }
        #endif
        _api = State(initialValue: API())
    }

    var body: some Scene {
        WindowGroup {
            RootView(route: route)
                .environment(api)
                .environment(route)
                #if DEBUG
                .task { await Automation.run(api, route) }
                #endif
        }
    }
}

@MainActor @Observable
final class Routes {
    enum Tab { case friends, resume, blog }
    var tab = Tab.friends
    var contacts: [Int] = []
    var articles: [Reading] = []
    #if DEBUG
    enum ReaderStep { case start, code, contents }
    var readerStep = ReaderStep.start
    #endif
    var editor: Entry?
}

struct RootView: View {
    @Environment(API.self) private var api
    @Bindable var route: Routes

    var body: some View {
        TabView(selection: $route.tab) {
            NavigationStack(path: $route.contacts) {
                if api.loggedIn {
                    ContactsView()
                        .navigationDestination(for: Int.self) { FriendView(id: $0) }
                } else {
                    LoginView()
                }
            }
            .tabItem { Label("联系人", systemImage: "person.2") }.tag(Routes.Tab.friends)

            NavigationStack {
                if api.loggedIn {
                    ResumeView()
                } else {
                    ContentUnavailableView {
                        Label("登录后查看履历", systemImage: "lock")
                    } actions: {
                        Button("去登录") { route.tab = .friends }
                    }
                    .navigationTitle("个人履历")
                    .ready("locked")
                }
            }
            .tabItem { Label("履历", systemImage: "briefcase") }.tag(Routes.Tab.resume)

            NavigationStack(path: $route.articles) {
                PostsView()
                    .navigationDestination(for: Reading.self) { ArticleView(reading: $0).id($0.post.id) }
            }
            .tabItem { Label("技术文档", systemImage: "book") }.tag(Routes.Tab.blog)
        }
        .onChange(of: api.generation) {
            route.contacts = []
            route.editor = nil
            if !api.loggedIn { route.tab = .friends }
        }
    }
}

private struct LoginView: View {
    @Environment(API.self) private var api
    @State private var phone = ""
    @State private var code = ""
    @State private var sent = false
    @State private var failure: String?
    @FocusState private var enteringCode: Bool

    private var number: String? { SMSLogin.number(phone) }
    private var busy: Bool { api.signingIn || api.sendingCode }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 12) {
                    Image("FriendsMark")
                        .resizable().frame(width: 82, height: 82)
                        .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
                        .accessibilityHidden(true)
                    Text("朋友").font(.largeTitle.bold())
                    Text("使用机主手机号登录，查看联系人和个人履历。")
                        .foregroundStyle(.secondary).multilineTextAlignment(.center)
                }

                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        Text("+86").foregroundStyle(.secondary)
                        Divider().frame(height: 22)
                        TextField("手机号", text: $phone)
                            .keyboardType(.phonePad).textContentType(.telephoneNumber)
                            .onChange(of: phone) {
                                if let normalized = number { phone = String(normalized.dropFirst(3)) }
                            }
                            .onChange(of: number) { code = ""; sent = false; failure = nil }
                    }
                    .padding().background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 14))

                    HStack {
                        TextField("6 位验证码", text: $code)
                            .keyboardType(.numberPad).textContentType(.oneTimeCode)
                            .focused($enteringCode)
                            .onChange(of: code) {
                                code = String(code.filter { $0.isASCII && $0.isNumber }.prefix(6))
                                failure = nil
                            }
                        if api.sendingCode {
                            ProgressView()
                        } else {
                            TimelineView(.periodic(from: .now, by: 1)) { clock in
                                let wait = max(0, Int(ceil(api.resendAt.timeIntervalSince(clock.date))))
                                Button(wait > 60 ? "稍后再试" : wait > 0 ? "\(wait) 秒后重发" : "获取验证码",
                                       action: send)
                                    .disabled(number == nil || wait > 0)
                                    .font(.subheadline.weight(.medium))
                            }
                        }
                    }
                    .padding().background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 14))
                    if let message = failure ?? api.notice {
                        Text(message).font(.footnote).foregroundStyle(.red)
                    } else if sent {
                        Text("验证码已发送，5 分钟内有效。").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .disabled(busy)

                Button(action: submit) {
                    Group {
                        if api.signingIn { ProgressView() } else { Text("登录").bold() }
                    }.frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(number == nil || !SMSLogin.validCode(code) || busy)
            }
            .frame(maxWidth: 400).padding(28)
            .frame(maxWidth: .infinity).padding(.top, 44)
        }
        .scrollDismissesKeyboard(.interactively)
        .ready("login")
    }

    private func send() {
        guard let number, !busy else { return }
        code = ""
        failure = nil
        sent = false
        Task {
            do {
                try await api.sendCode(to: number)
                sent = true
                enteringCode = true
            } catch is CancellationError {} catch { failure = error.localizedDescription }
        }
    }

    private func submit() {
        guard let number, !busy else { return }
        enteringCode = false
        failure = nil
        Task {
            do { try await api.login(phone: number, code: code) }
            catch is CancellationError {} catch { failure = error.localizedDescription }
        }
    }
}

@MainActor @Observable
final class Resource<Value> {
    var value: Value?
    var failure: String?
    private(set) var loading = false
    private var lastLoad = Date.distantPast

    func load(force: Bool = false, _ fetch: () async throws -> Value) async {
        guard !loading, force || Date().timeIntervalSince(lastLoad) >= 60 else { return }
        loading = true
        failure = nil
        defer { loading = false }
        do {
            value = try await fetch()
            lastLoad = Date()
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }
}

@MainActor extension View {
    func loading<Value>(_ resource: Resource<Value>, fetch: @escaping () async throws -> Value) -> some View {
        loading(resource) { _ in try await fetch() }
    }

    func loading<Value>(_ resource: Resource<Value>, fetch: @escaping (Bool) async throws -> Value) -> some View {
        self.task { await resource.load { try await fetch(false) } }
            .refreshable { await resource.load(force: true) { try await fetch(true) } }
            .overlay {
                if resource.value == nil && resource.failure == nil { ProgressView("正在加载…") }
            }
            .safeAreaInset(edge: .top) {
                if let message = resource.failure {
                    HStack {
                        Text(message).font(.callout)
                        Spacer()
                        Button("重试") { Task { await resource.load(force: true) { try await fetch(true) } } }
                    }
                    .padding().background(.regularMaterial)
                }
            }
    }

    @ViewBuilder func ready(_ name: String) -> some View {
        #if DEBUG
        onAppear { Automation.visible.insert(name) }
            .onDisappear { Automation.visible.remove(name) }
        #else
        self
        #endif
    }
}
