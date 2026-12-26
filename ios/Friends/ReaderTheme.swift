import MarkdownUI
import SwiftUI

struct CodeColors: CodeSyntaxHighlighter {
    private static let tokens = try! NSRegularExpression(
        pattern: #"(//[^\n]*|/\*[\s\S]*?\*/)|("(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*')|\b(func|let|var|struct|class|enum|import|return|if|else|for|in|while|async|await|throw|try|const|function|public|private|static|void|int|bool|new|def|from|using|switch|case|break|true|false|null|nil|[0-9]+)\b"#
    )

    func highlightCode(_ code: String, language: String?) -> Text {
        var result = AttributedString(code)
        for match in Self.tokens.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
            guard let range = Range(match.range, in: code),
                  let slice = Range(range, in: result) else { continue }
            let color: Color
            if match.range(at: 1).location != NSNotFound {
                color = .secondary
            } else if match.range(at: 2).location != NSNotFound {
                let key = code[range.upperBound...].drop(while: { $0.isWhitespace }).first == ":"
                color = key ? .indigo : Color(uiColor: .init { traits in
                    traits.userInterfaceStyle == .dark ? .systemMint : UIColor(red: 0, green: 0.4, blue: 0.36, alpha: 1)
                })
            } else {
                color = .purple
            }
            result[slice].foregroundColor = color
        }
        return Text(result)
    }
}

// DocC 的正文层次与段落节奏，配合 VitePress 的局部滚动表格、代码工具栏。
extension Theme {
    static func reader(size: CGFloat) -> Theme {
        Theme.docC
            .text {
                FontSize(size)
                ForegroundColor(.primary)
            }
            .code {
                FontFamilyVariant(.monospaced)
                FontSize(.em(0.88))
                ForegroundColor(Color(uiColor: .systemIndigo))
                BackgroundColor(Color(uiColor: .secondarySystemBackground))
            }
            .heading1 { heading($0, scale: 1.34) }
            .heading2 { heading($0, scale: 1.18) }
            .heading3 { heading($0, scale: 1.05) }
            .heading4 { heading($0, scale: 1) }
            .heading5 { heading($0, scale: 1) }
            .heading6 { heading($0, scale: 1) }
            .paragraph { block in
                block.label
                    .fixedSize(horizontal: false, vertical: true)
                    .relativeLineSpacing(.em(0.38))
                    .markdownMargin(top: .em(0.9))
            }
            .listItem { block in
                block.label.markdownMargin(top: .em(0.42))
            }
            .blockquote { block in
                block.label
                    .markdownTextStyle { ForegroundColor(Color(uiColor: .secondaryLabel)) }
                    .padding(.leading, 14)
                    .overlay(alignment: .leading) { Capsule().fill(.tint).frame(width: 3) }
                    .markdownMargin(top: .em(1), bottom: .em(1))
            }
            .codeBlock { CodePanel(block: $0) }
            .table { block in
                ReaderTable(content: block.label)
                    .markdownMargin(top: .em(1), bottom: .em(1))
            }
            .tableCell { cell in
                cell.label
                    .markdownTextStyle {
                        FontSize(.em(0.87))
                        if cell.row == 0 { FontWeight(.semibold) }
                    }
                    .relativeLineSpacing(.em(0.25))
                    .fixedSize(horizontal: false, vertical: true)
                    // 先给文本确定的换行宽度，再让 Grid 测量每一行的实际高度。
                    .frame(width: size * (cell.column == 0 ? 5.1 : 11), alignment: .leading)
                    .padding(.horizontal, 12).padding(.vertical, 10)
            }
    }

    private static func heading(_ block: BlockConfiguration, scale: CGFloat) -> some View {
        block.label
            .markdownTextStyle {
                FontSize(.em(scale))
                FontWeight(.bold)
            }
            .fixedSize(horizontal: false, vertical: true)
            .relativeLineSpacing(.em(0.2))
            .accessibilityAddTraits(.isHeader)
            .markdownMargin(top: .em(1.2), bottom: .em(0.65))
    }
}

private struct ReaderTable<Content: View>: View {
    let content: Content
    @State private var tableWidth: CGFloat = 0
    @State private var viewport: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ScrollView(.horizontal) {
                content
                    .markdownTableBorderStyle(.init(color: Color(uiColor: .separator), width: 0.5))
                    .markdownTableBackgroundStyle(.alternatingRows(
                        Color(uiColor: .systemBackground), Color(uiColor: .secondarySystemBackground),
                        header: Color.accentColor.opacity(0.09)))
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { tableWidth = $0 }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { viewport = $0 }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            if tableWidth > viewport + 1 {
                Label("左右滑动查看完整表格", systemImage: "arrow.left.and.right")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct CodePanel: View {
    let block: CodeBlockConfiguration
    @State private var copied = false

    private var language: String {
        let key = block.language?.lowercased().trimmed ?? ""
        switch key {
        case "csharp", "cs": return "C#"
        case "js", "javascript": return "JavaScript"
        case "ts", "typescript": return "TypeScript"
        case "powershell": return "PowerShell"
        case "python", "java", "kotlin", "swift", "bash": return key.capitalized
        case "text": return "纯文本"
        case "": return "代码"
        default: return key.uppercased()
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(language)
                    .font(.caption.monospaced().weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Button {
                    UIPasteboard.general.string = block.content
                    copied = true
                } label: {
                    Label(copied ? "已复制" : "复制", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.caption.weight(.medium)).frame(minHeight: 44)
                }
                .sensoryFeedback(.success, trigger: copied) { _, new in new }
                .task(id: copied) {
                    guard copied else { return }
                    try? await Task.sleep(for: .seconds(2))
                    if !Task.isCancelled { copied = false }
                }
            }
            .padding(.horizontal, 14)
            Divider()
            ScrollView(.horizontal) {
                block.label
                    .markdownTextStyle {
                        FontFamilyVariant(.monospaced)
                        FontSize(.em(0.83))
                    }
                    .fixedSize(horizontal: true, vertical: true)
                    .relativeLineSpacing(.em(0.29))
                    .padding(14)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
        .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 12))
        .clipShape(.rect(cornerRadius: 12))
        .markdownMargin(top: .em(1), bottom: .em(1))
    }
}
