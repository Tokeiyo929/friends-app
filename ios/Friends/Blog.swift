import MarkdownUI
import SwiftUI

struct PostsView: View {
    @Environment(API.self) private var api
    @State private var data = Resource<[Post]>()

    var body: some View {
        List {
            if let posts = data.value {
                if posts.isEmpty { ContentUnavailableView("暂无文档", systemImage: "book.closed") }
                ForEach(posts) { post in
                    NavigationLink(value: post) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                if let project = post.project ?? post.category {
                                    Text(project).fontWeight(.medium).foregroundStyle(.tint)
                                }
                                Spacer()
                                if let date = post.date { Text(date).foregroundStyle(.secondary) }
                            }.font(.subheadline)
                            Text(post.title).font(.headline)
                            if let excerpt = post.excerpt, !excerpt.isEmpty {
                                Text(excerpt).font(.callout).lineLimit(3).foregroundStyle(.secondary)
                            }
                        }.padding(.vertical, 10)
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("技术文档")
        .loading(data) { try await api.posts() }
        .background {
            if data.value?.isEmpty == false { Color.clear.ready("posts") }
        }
    }
}

struct ArticleView: View {
    let post: Post
    @Environment(API.self) private var api
    @State private var article = Resource<String>()

    var body: some View {
        ScrollView {
            if let source = article.value {
                let images = BlogImages(session: api.session)
                VStack(alignment: .leading, spacing: 18) {
                    if !source.hasPrefix("# ") {
                        Text(post.title).font(.title.bold()).accessibilityAddTraits(.isHeader)
                    }
                    Markdown(source, baseURL: post.source.deletingLastPathComponent())
                        .markdownTheme(.gitHub)
                        .markdownImageProvider(images)
                        .markdownInlineImageProvider(images)
                        .markdownCodeSyntaxHighlighter(CodeColors())
                }
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding()
                .ready("article")
            }
        }
        .navigationTitle(post.project ?? "技术文档")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar { ShareLink(item: post.source) }
        .loading(article) { try await api.article(post.id) }
    }
}

private struct BlogImages: ImageProvider, InlineImageProvider {
    let session: URLSession

    func image(with url: URL, label: String) async throws -> Image {
        guard url.scheme == "https" else { throw URLError(.unsupportedURL) }
        let (data, _) = try await session.data(from: url)
        guard let image = UIImage(data: data) else { throw URLError(.cannotDecodeContentData) }
        return Image(uiImage: image)
    }

    func makeImage(url: URL?) -> some View { BlogImage(provider: self, url: url) }
}

private struct BlogImage: View {
    let provider: BlogImages
    let url: URL?
    @State private var image: Image?

    var body: some View {
        Group {
            if let image { image.resizable().scaledToFit() }
            else { Image(systemName: "photo").foregroundStyle(.secondary) }
        }.task(id: url) {
            if let url { image = try? await provider.image(with: url, label: "") }
        }
    }
}

private struct CodeColors: CodeSyntaxHighlighter {
    private static let tokens = try! NSRegularExpression(
        pattern: #"(//[^\n]*|/\*[\s\S]*?\*/)|("(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*')|\b(func|let|var|struct|class|enum|import|return|if|else|for|in|while|async|await|throw|try|const|function|public|private|static|void|int|bool|new|def|from|using|switch|case|break|true|false|null|nil|[0-9]+)\b"#
    )

    func highlightCode(_ code: String, language: String?) -> Text {
        var result = AttributedString(code)
        for match in Self.tokens.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
            guard let range = Range(match.range, in: code),
                  let slice = Range(range, in: result) else { continue }
            let color: Color = match.range(at: 1).location != NSNotFound ? .secondary :
                (match.range(at: 2).location != NSNotFound ? .red : .purple)
            result[slice].foregroundColor = color
        }
        return Text(result)
    }
}
