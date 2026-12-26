import MarkdownUI
import SwiftUI

struct PostsView: View {
    @Environment(API.self) private var api
    private var data: Resource<BlogCatalog> { api.catalogData }
    @State private var search = ""

    var body: some View {
        ScrollViewReader { proxy in
            let groups = data.value?.groups ?? []
            let visible = groups.filter { search.trimmed.isEmpty || !$0.matches(search.trimmed).isEmpty }
            List {
                if let catalog = data.value {
                    if visible.isEmpty {
                        if search.isEmpty { ContentUnavailableView("暂无文档", systemImage: "book.closed") }
                        else { ContentUnavailableView.search(text: search) }
                    }
                    ForEach(visible) { group in
                        ProductSection(group: group, all: catalog.posts, query: search.trimmed)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("产品目录", systemImage: "list.bullet") {
                        ForEach(visible) { group in
                            Button(group.title) {
                                withAnimation { proxy.scrollTo(group.id, anchor: .top) }
                            }
                        }
                        Divider()
                        Link("在浏览器中打开", destination: ServiceURL.blog)
                    }
                }
            }
        }
        .navigationTitle("技术文档")
        .searchable(text: $search, prompt: "产品、手记或分类")
        .loading(data) { refresh in try await api.catalog(refresh: refresh) }
        .background {
            if data.value != nil { Color.clear.ready("posts") }
        }
    }
}

private struct ProductSection: View {
    let group: PostGroup
    let all: [Post]
    let query: String
    @State private var expanded = false

    var body: some View {
        let posts = group.matches(query)
        let collapsed = !expanded && query.isEmpty && posts.count > 3
        Section {
            if let product = group.product, query.isEmpty {
                ProductOverview(product: product).id(group.id)
            } else {
                Text(group.title).font(.title3.bold()).id(group.id)
            }
            ForEach(Array(posts.prefix(collapsed ? 3 : posts.count))) { post in
                let reading = Reading(post: post, scope: group.product == nil ? all : group.posts,
                                      product: group.product?.displayName)
                NavigationLink(value: reading) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(post.title).font(.headline)
                        HStack {
                            if group.product == nil, let project = post.project { Text(project) }
                            if let category = post.category { Text(category).foregroundStyle(.tint) }
                            Spacer()
                            if let date = post.date { Text(date).monospacedDigit() }
                        }
                        .font(.caption).foregroundStyle(.secondary)
                    }.padding(.vertical, 5)
                }
            }
            if posts.count > 3 && query.isEmpty {
                Button(expanded ? "收起手记" : "查看全部 \(posts.count) 篇手记",
                       systemImage: expanded ? "chevron.up" : "chevron.down") {
                    withAnimation { expanded.toggle() }
                }.font(.subheadline)
            }
        }
    }
}

private struct ProductOverview: View {
    let product: Product
    @Environment(API.self) private var api
    @State private var selected: Product.Screenshot?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if let icon = ServiceURL.asset(product.icon) {
                    api.images.thumbnail(icon)
                        .frame(width: 38, height: 38).clipShape(.rect(cornerRadius: 9))
                }
                Text(product.displayName).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                if let start = product.start {
                    Text(start).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            if let tags = product.tags, !tags.isEmpty {
                ViewThatFits(in: .horizontal) {
                    HStack { platforms(tags) }
                    VStack(alignment: .leading) { platforms(tags) }
                }
            }
            if let intro = product.intro { Text(intro).font(.subheadline).lineSpacing(3) }
            if let images = product.images, !images.isEmpty {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 9) {
                        ForEach(images) { shot in
                            Button { selected = shot } label: {
                                api.images.thumbnail(ServiceURL.asset(shot.preview ?? shot.src),
                                                     fallback: ServiceURL.asset(shot.src))
                                    .frame(width: shot.previewWidth, height: 172)
                                    .background(.quaternary)
                                    .clipShape(.rect(cornerRadius: 10))
                            }
                            .accessibilityLabel(shot.alt ?? "查看截图")
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .sheet(item: $selected) { shot in
                    Gallery(images: images, selection: shot.id)
                }
            }
            if let note = product.note { Text(note).font(.footnote).foregroundStyle(.secondary) }
            if product.link != nil || product.qr != nil || product.douyinQr != nil {
                HStack(spacing: 16) {
                    if let link = product.link, let url = URL(string: link), url.scheme == "https" {
                        Link(url.host == "play.google.com" ? "Google Play" : "产品主页", destination: url)
                    }
                    if let url = ServiceURL.asset(product.qr) { Link("微信码", destination: url) }
                    if let url = ServiceURL.asset(product.douyinQr) { Link("抖音码", destination: url) }
                }.font(.subheadline)
            }
            if !product.postIds.isEmpty {
                Text("相关手记 · \(product.postIds.count)").font(.subheadline.bold()).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.borderless)
        .padding(.vertical, 8)
    }

    private func platforms(_ tags: [String]) -> some View {
        ForEach(tags, id: \.self) { tag in
            let key = String(tag.prefix { $0 != ":" })
            let name = ["googleplay": "Google Play", "wechat": "微信小游戏", "douyin": "抖音小游戏"][key] ?? key
            let planned = tag.hasSuffix(":0")
            Text(planned ? "\(name) · 计划上架" : name)
                .font(.caption.weight(.medium)).fixedSize()
                .foregroundStyle(planned ? Color.secondary : Color.accentColor)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background((planned ? Color.secondary : Color.accentColor).opacity(0.1), in: Capsule())
        }
    }
}

private extension Product.Screenshot {
    var previewWidth: CGFloat {
        min(255, max(78, 172 * CGFloat(width ?? 1) / CGFloat(max(height ?? 2, 1))))
    }
}

private struct Gallery: View {
    @Environment(API.self) private var api
    let images: [Product.Screenshot]
    @State var selection: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            TabView(selection: $selection) {
                ForEach(images) { shot in
                    VStack(spacing: 12) {
                        api.images.thumbnail(ServiceURL.asset(shot.src))
                        if let alt = shot.alt { Text(alt).font(.footnote).padding(.horizontal) }
                    }.padding(.bottom, 52).tag(shot.id)
                }
            }
            .tabViewStyle(.page)
            .navigationTitle("产品截图")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成") { dismiss() } }
        }.preferredColorScheme(.dark)
    }
}

struct BlogImages: ImageProvider, InlineImageProvider {
    let cache: BlogCache
    let versions: [String: String]

    func image(with url: URL, label: String) async throws -> Image {
        guard let file = BlogFile(url, versions: versions) else { throw URLError(.unsupportedURL) }
        return Image(uiImage: try await cache.image(file))
    }

    func makeImage(url: URL?) -> some View {
        let file = BlogFile(url, versions: versions)
        return ArticleFigure(cache: cache, file: file).id(file)
    }

    func thumbnail(_ url: URL?, fallback: URL? = nil) -> some View {
        let files = [url, fallback == url ? nil : fallback].compactMap { BlogFile($0, versions: versions) }
        return BlogImage(cache: cache, files: files).id(files)
    }
}

private struct BlogImage: View {
    let cache: BlogCache
    let files: [BlogFile]
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let current = image ?? files.first.flatMap(cache.cachedImage) {
                Image(uiImage: current).resizable().scaledToFit()
            }
            else { Image(systemName: "photo").foregroundStyle(.secondary) }
        }.task {
            guard image == nil else { return }
            for file in files {
                guard !Task.isCancelled else { return }
                if let result = try? await cache.image(file) {
                    image = result
                    return
                }
            }
        }
    }
}
