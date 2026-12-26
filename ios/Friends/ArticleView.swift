import MarkdownUI
import SwiftUI

private struct Document {
    struct Part: Identifiable {
        let id: Int
        let title: String?
        let level: Int
        let content: MarkdownContent
    }

    let parts: [Part]
    let minutes: Int

    init(_ source: String, title: String) {
        parts = ArticleSection.split(source, pageTitle: title).map { section in
            Part(id: section.id, title: section.title.map { MarkdownContent($0).renderPlainText() },
                 level: section.level, content: MarkdownContent(section.markdown))
        }
        minutes = ArticleSection.readingMinutes(source)
    }
}

struct ArticleView: View {
    let reading: Reading
    @Environment(API.self) private var api
    @Environment(Routes.self) private var route
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var article = Resource<Document>()
    @State private var showingContents = false
    @State private var position = ReaderPosition()
    @ScaledMetric(relativeTo: .body) private var bodySize: CGFloat = 17
    @AppStorage("articleTextSize") private var textSize = 0
    private var post: Post { reading.post }

    var body: some View {
        ScrollViewReader { proxy in
            GeometryReader { viewport in
                ScrollView {
                    if let document = article.value {
                        page(document)
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("reader")) } action: { rect in
                                let distance = rect.height - viewport.size.height
                                position.fraction = distance > 0 ? min(1, max(0, -rect.minY / distance)) : 0
                            }
                            .ready("article")
                    }
                }
                .overlay(alignment: .top) {
                    ProgressLine(position: position, width: viewport.size.width)
                }
            }
            .coordinateSpace(name: "reader")
            #if DEBUG
            .onChange(of: route.readerStep) {
                guard let document = article.value else { return }
                if route.readerStep == .code {
                    let part = document.parts.first { $0.content.renderMarkdown().contains("```") }
                    proxy.scrollTo(part?.id ?? document.parts.last?.id ?? -1, anchor: .top)
                }
                if route.readerStep == .contents { showingContents = true }
            }
            #endif
            .sheet(isPresented: $showingContents) {
                if let document = article.value {
                    ContentsSheet(document: document, current: position.passed.max() ?? -1) { id in
                        showingContents = false
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                            proxy.scrollTo(id, anchor: .top)
                        }
                    }
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("文章目录", systemImage: "list.bullet.indent") { showingContents = true }
                        .disabled(article.value == nil)
                    Menu("阅读选项", systemImage: "ellipsis") {
                        Picker("正文字号", selection: $textSize) {
                            Text("较小").tag(-1)
                            Text("标准").tag(0)
                            Text("较大").tag(1)
                        }.pickerStyle(.inline)
                        Divider()
                        ShareLink(item: post.source) { Label("分享文章", systemImage: "square.and.arrow.up") }
                        Link(destination: post.source) { Label("在浏览器中打开", systemImage: "safari") }
                    }
                }
            }
        }
        .navigationTitle(reading.product ?? post.project ?? "技术文档")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .loading(article) { refresh in
            Document(try await api.article(post.id, refresh: refresh), title: post.title)
        }
    }

    private func page(_ document: Document) -> some View {
        let images = api.images
        let theme = Theme.reader(size: bodySize * (1 + 0.12 * CGFloat(textSize)))
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                Text(post.title).font(.title.bold()).lineSpacing(4).accessibilityAddTraits(.isHeader)
                HStack(spacing: 10) {
                    if let category = post.category {
                        Text(category).fontWeight(.semibold).foregroundStyle(.tint)
                    }
                    if let date = post.date { Text(date).monospacedDigit() }
                    Label("约 \(document.minutes) 分钟", systemImage: "clock")
                }
                .font(.footnote).foregroundStyle(.secondary)
                Divider().padding(.top, 6)
            }
            .padding(.top, 14)
            .id(-1)
            ForEach(document.parts) { part in
                Markdown(part.content, baseURL: ServiceURL.blog)
                    .markdownTheme(theme)
                    .markdownImageProvider(images)
                    .markdownInlineImageProvider(images)
                    .markdownCodeSyntaxHighlighter(CodeColors())
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, part.title == nil ? 20 : (part.level == 3 ? 22 : 30))
                    .onGeometryChange(for: Bool.self) { geometry in
                        geometry.frame(in: .named("reader")).minY <= 50
                    } action: { passed in
                        guard part.title != nil else { return }
                        if passed { position.passed.insert(part.id) }
                        else { position.passed.remove(part.id) }
                    }
                    .id(part.id)
            }
            VStack(spacing: 0) {
                adjacent(-1, "上一篇")
                adjacent(1, "下一篇")
            }.padding(.top, 32)
        }
        .textSelection(.enabled)
        .frame(maxWidth: 680, alignment: .leading)
        .padding(.horizontal, 20).padding(.bottom, 30)
    }

    @ViewBuilder private func adjacent(_ offset: Int, _ title: String) -> some View {
        if let target = reading.adjacent(offset) {
            Divider()
            Button { route.articles = [target] } label: {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(title).font(.caption).foregroundStyle(.secondary)
                        Text(target.post.title).font(.headline).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: offset < 0 ? "arrow.backward" : "arrow.forward")
                }.padding(.vertical, 16).contentShape(Rectangle())
            }
        }
    }
}

// 只让进度条随滚动刷新，避免整篇 Markdown 每帧重新布局。
@Observable private final class ReaderPosition {
    var fraction: CGFloat = 0
    var passed: Set<Int> = []
}

private struct ProgressLine: View {
    let position: ReaderPosition
    let width: CGFloat

    var body: some View {
        Rectangle().fill(Color.accentColor)
            .frame(width: width * position.fraction, height: 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct ContentsSheet: View {
    let document: Document
    let current: Int
    let jump: (Int) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let headings = document.parts.filter { $0.title != nil }
        let base = headings.map(\.level).min() ?? 1
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    Button("回到顶部", systemImage: "arrow.up.to.line") { jump(-1) }
                    ForEach(headings) { heading in
                        Button { jump(heading.id) } label: {
                            HStack {
                                Text(heading.title ?? "")
                                    .font(heading.level == base ? .headline : .subheadline)
                                    .padding(.leading, CGFloat(heading.level - base) * 14)
                                    .multilineTextAlignment(.leading)
                                Spacer()
                                if current == heading.id { Image(systemName: "checkmark") }
                            }
                            .foregroundStyle(current == heading.id ? Color.accentColor : .primary)
                            .padding(.vertical, 4).contentShape(Rectangle())
                        }.id(heading.id)
                    }
                }
                .listStyle(.plain)
                .onAppear { if current >= 0 { proxy.scrollTo(current, anchor: .center) } }
            }
            .navigationTitle("文章目录")
            .ready("contents")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成") { dismiss() } }
        }
    }
}
