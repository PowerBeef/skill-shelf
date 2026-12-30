import SkillKit
import SwiftUI

/// Shows one file: Markdown as a page, anything else as plain code.
struct FileView: View {
    private enum Content {
        case page([MarkdownBlock])
        case code(String, isCut: Bool)
        case failed(String)
    }

    let file: SkillFile
    /// Changes when the file does, which reads it again.
    let modified: Date?
    /// Shows Markdown exactly as written. A page leaves out the header and any comments.
    var isExact = false
    @State private var content: Content?

    var body: some View {
        Group {
            switch content {
            case .page(let blocks):
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in BlockView(block: block) }
                }
            case .code(let text, let isCut):
                CodeBlock(text: text, wraps: file.isMarkdown)
                if isCut { Text("Only the beginning is shown.").font(.callout).foregroundStyle(.secondary) }
            case .failed(let message):
                Notice(title: "Couldn’t open \(file.path)", message: message)
            case nil:
                Color.clear.frame(height: 200)
            }
        }
        .textSelection(.enabled)
        .task(id: modified) { content = await Self.read(file, asPage: file.isMarkdown && !isExact) }
    }

    @concurrent private static func read(_ file: SkillFile, asPage: Bool) async -> Content {
        do {
            let text = try String(contentsOf: file.url, encoding: .utf8)
            if asPage { return .page(MarkdownBlock.parse(Frontmatter(text)?.body ?? text)) }
            return .code(String(text.prefix(100_000)), isCut: text.count > 100_000)
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}

private struct BlockView: View {
    let block: MarkdownBlock

    var body: some View {
        switch block {
        case .heading(let level, let text):
            Text(inline(text))
                .font(.system(level == 1 ? .title : level == 2 ? .title2 : .headline,
                    design: level < 3 ? .serif : .default, weight: .semibold))
                .padding(.top, level == 1 ? 4 : level == 2 ? 18 : 10)
                .accessibilityAddTraits(.isHeader)
        case .paragraph(let text):
            Text(inline(text)).lineSpacing(4)
        case .item(let marker, let depth, let text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(marker).foregroundStyle(.secondary).monospacedDigit().frame(minWidth: 14, alignment: .trailing)
                Text(inline(text)).lineSpacing(4)
            }
            .padding(.leading, CGFloat(depth) * 20)
            .padding(.vertical, -3)
        case .quote(let text):
            Text(inline(text)).lineSpacing(4).foregroundStyle(.secondary)
                .padding(.leading, 14)
                .overlay(alignment: .leading) { Capsule().fill(.tertiary).frame(width: 3) }
        case .code(let text):
            CodeBlock(text: text)
        case .table(let header, let rows):
            TableBlock(header: header, rows: rows)
        case .rule:
            Divider().padding(.vertical, 8)
        }
    }
}

private struct CodeBlock: View {
    let text: String
    /// Prose is easier to read when its long lines wrap. Code isn't.
    var wraps = false

    var body: some View {
        Group {
            if wraps {
                label.fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView(.horizontal) { label.fixedSize() }
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quinary, in: .rect(cornerRadius: 8))
    }

    private var label: some View {
        Text(text).font(.callout.monospaced()).lineSpacing(3).padding(14)
    }
}

private struct TableBlock: View {
    let header: [String]
    let rows: [[String]]

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 20, verticalSpacing: 8) {
            GridRow { cells(header).fontWeight(.semibold) }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                Divider().gridCellUnsizedAxes(.horizontal)
                GridRow { cells(row) }
            }
        }
        .font(.callout)
        .padding(.vertical, 4)
    }

    private func cells(_ row: [String]) -> some View {
        ForEach(header.indices, id: \.self) { index in
            Text(inline(index < row.count ? row[index] : ""))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Bold, italics, links and `code` inside a line of text.
private func inline(_ text: String) -> AttributedString {
    let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
    guard var line = try? AttributedString(markdown: text, options: options) else { return AttributedString(text) }
    for run in line.runs {
        if let link = run.link, link.scheme == nil { line[run.range].link = SkillLink.url(for: link) }
    }
    return line
}

/// A link from one file of a skill to another. These get the app's own scheme, which Info.plist registers:
/// a link pressed through accessibility skips `openURL` and goes to macOS, which then sends it back here.
enum SkillLink {
    private static let scheme = "skillshelf-file"

    /// `nil` for a link to a heading in the same file, which then shows as plain text.
    static func url(for link: URL) -> URL? {
        var parts = URLComponents()
        parts.scheme = scheme
        parts.path = "/" + link.path(percentEncoded: false)
        return parts.path == "/" ? nil : parts.url
    }

    /// The path as written in the file, relative to that file's folder.
    static func path(in url: URL) -> String? {
        url.scheme == scheme ? String(url.path(percentEncoded: false).dropFirst()) : nil
    }
}
