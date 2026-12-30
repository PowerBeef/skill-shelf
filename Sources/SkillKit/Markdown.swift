import Foundation

/// The parts of a Markdown file that skills use. Inline styles stay in the text.
public enum MarkdownBlock: Equatable, Sendable {
    case heading(level: Int, String)
    case paragraph(String)
    case item(marker: String, depth: Int, String)
    case quote(String)
    case code(String)
    case table(header: [String], rows: [[String]])
    case rule

    public static func parse(_ text: String) -> [MarkdownBlock] {
        let lines = text.replacing("\r\n", with: "\n").components(separatedBy: "\n")
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var index = 0

        func endParagraph() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: " "))) }
            paragraph = []
        }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let indent = line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
            index += 1

            if let fence = trimmed.prefixMatch(of: /`{3,}|~{3,}/).map({ String($0.output) }) {
                endParagraph()
                var code: [String] = []
                while index < lines.count {
                    let next = lines[index]
                    index += 1
                    let end = next.trimmingCharacters(in: .whitespaces)
                    if end.hasPrefix(fence), end.allSatisfy({ $0 == fence.first }) { break }
                    code.append(next.dropIndent(upTo: indent))
                }
                blocks.append(.code(code.joined(separator: "\n")))
            } else if trimmed.isEmpty {
                endParagraph()
            } else if trimmed.hasPrefix("<!--") {
                endParagraph()
                var end = trimmed
                while !end.contains("-->"), index < lines.count { end = lines[index]; index += 1 }
            } else if let match = trimmed.wholeMatch(of: /(#{1,6})\s+(.+?)\s*#*/) {
                endParagraph()
                blocks.append(.heading(level: match.1.count, String(match.2)))
            } else if trimmed.wholeMatch(of: /(\*\s*){3,}|(-\s*){3,}|(_\s*){3,}/) != nil {
                endParagraph()
                blocks.append(.rule)
            } else if trimmed.contains("|"), index < lines.count, isTableDivider(lines[index]) {
                endParagraph()
                index += 1
                var rows: [[String]] = []
                while index < lines.count, lines[index].contains("|") {
                    rows.append(cells(in: lines[index]))
                    index += 1
                }
                blocks.append(.table(header: cells(in: trimmed), rows: rows))
            } else if let match = trimmed.wholeMatch(of: /([-*+]|\d+[.)])\s+(.+)/) {
                endParagraph()
                let marker = match.1.first!.isNumber ? String(match.1) : "•"
                blocks.append(.item(marker: marker, depth: min(indent / 2, 4), String(match.2)))
            } else if trimmed.hasPrefix(">") {
                endParagraph()
                let text = trimmed.drop { $0 == ">" || $0 == " " }
                if case .quote(let previous)? = blocks.last, index > 1, lines[index - 2].trimmingCharacters(in: .whitespaces).hasPrefix(">") {
                    blocks[blocks.count - 1] = .quote(previous + " " + text)
                } else {
                    blocks.append(.quote(String(text)))
                }
            } else if paragraph.isEmpty, indent > 0, case .item(let marker, let depth, let text)? = blocks.last,
                index > 1, !lines[index - 2].trimmingCharacters(in: .whitespaces).isEmpty {
                blocks[blocks.count - 1] = .item(marker: marker, depth: depth, text + " " + trimmed)
            } else {
                paragraph.append(trimmed)
            }
        }
        endParagraph()
        return blocks
    }

    private static func isTableDivider(_ line: String) -> Bool {
        line.contains("|") && line.contains("-") && line.allSatisfy { "|-: \t".contains($0) }
    }

    /// Splits a table row, leaving `\|` and pipes inside `code` alone.
    private static func cells(in line: String) -> [String] {
        var cells = [""], isCode = false, isEscaped = false
        for character in line.trimmingCharacters(in: .whitespaces) {
            if character == "|", !isCode, !isEscaped {
                cells.append("")
            } else {
                if character == "|", isEscaped { cells[cells.count - 1].removeLast() }
                if character == "`" { isCode.toggle() }
                cells[cells.count - 1].append(character)
            }
            isEscaped = character == "\\" && !isEscaped
        }
        if cells.first == "" { cells.removeFirst() }
        if cells.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { cells.removeLast() }
        return cells.map { $0.trimmingCharacters(in: .whitespaces) }
    }
}

extension String {
    fileprivate func dropIndent(upTo count: Int) -> String {
        var dropped = 0
        return String(drop { character in
            guard dropped < count, character == " " else { return false }
            dropped += 1
            return true
        })
    }
}
