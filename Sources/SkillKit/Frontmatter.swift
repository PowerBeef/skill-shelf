import Foundation

/// The `---` header at the top of a SKILL.md file. Reads only what this app shows.
public struct Frontmatter: Equatable, Sendable {
    public let fields: [String: String]
    public let body: String

    /// Returns `nil` when the text has no complete header.
    public init?(_ text: String) {
        let lines = text.replacing("\r\n", with: "\n").components(separatedBy: "\n")
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---",
            let end = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" })
        else { return nil }

        var fields: [String: String] = [:]
        var key: String?
        for line in lines[1..<end] {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            let isIndented = line.first == " " || line.first == "\t"
            if !isIndented, let colon = line.firstIndex(of: ":") {
                let name = String(line[..<colon])
                key = name
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                // `>` and `|` start a block whose text is on the next, indented lines.
                fields[name] = value.first == ">" || value.first == "|" ? "" : value
            } else if let key {
                fields[key] = [fields[key] ?? "", trimmed].filter { !$0.isEmpty }.joined(separator: " ")
            }
        }
        guard !fields.isEmpty else { return nil }
        self.fields = fields.mapValues(Self.unquoted)
        self.body = lines[(end + 1)...].joined(separator: "\n")
    }

    private static func unquoted(_ value: String) -> String {
        guard value.count >= 2, let quote = value.first, quote == value.last, quote == "\"" || quote == "'"
        else { return value }
        let inner = String(value.dropFirst().dropLast())
        return quote == "'" ? inner.replacing("''", with: "'") : inner.replacing("\\\"", with: "\"")
    }
}
