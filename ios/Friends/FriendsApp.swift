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
    @State private var password = ""
    @State private var failure: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image("FriendsMark")
                    .resizable().frame(width: 82, height: 82)
                    .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
                    .accessibilityHidden(true)
                Text("朋友").font(.largeTitle.bold())
                Text("输入访问密码，查看联系人和个人履历。")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
                SecureField("访问密码", text: $password)
                    .textContentType(.password).submitLabel(.go).onSubmit(submit)
                    .padding().background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                if let message = failure ?? api.notice {
                    Text(message).foregroundStyle(.red)
                }
                Button(action: submit) {
                    Group {
                        if api.signingIn { ProgressView() } else { Text("登录").bold() }
                    }.frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(password.trimmed.isEmpty || api.signingIn)
            }
            .frame(maxWidth: 400).padding(28)
            .frame(maxWidth: .infinity).padding(.top, 60)
        }
        .scrollDismissesKeyboard(.interactively)
        .ready("login")
    }

    private func submit() {
        guard !password.trimmed.isEmpty, !api.signingIn else { return }
        failure = nil
        Task {
            do { try await api.login(password) }
            catch { failure = error.localizedDescription }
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
        self.task { await resource.load(fetch) }
            .refreshable { await resource.load(force: true, fetch) }
            .overlay {
                if resource.value == nil && resource.failure == nil { ProgressView("正在加载…") }
            }
            .safeAreaInset(edge: .top) {
                if let message = resource.failure {
                    HStack {
                        Text(message).font(.callout)
                        Spacer()
                        Button("重试") { Task { await resource.load(force: true, fetch) } }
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
