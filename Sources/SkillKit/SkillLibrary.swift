import Foundation

public enum SkillError: LocalizedError, Equatable {
    case changedOnDisk
    case notEditable

    public var errorDescription: String? {
        switch self {
        case .changedOnDisk:
            "This file changed on disk after you opened it. Copy your edits, then close and open it again."
        case .notEditable:
            "This skill comes from a repository. Editing it here would block its next update."
        }
    }
}

/// Reads the skills folder. It never changes anything except through `save`.
public struct SkillLibrary: Sendable {
    public let root: URL

    public init(root: URL) { self.root = root }

    public func load() throws -> [Skill] {
        guard FileManager.default.fileExists(atPath: root.path) else { return [] }
        return try FileManager.default
            .contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            // Claude Code keeps skills from the claude.ai account in here, and manages them itself.
            .filter { $0.lastPathComponent.lowercased() != "synced" }
            .compactMap(skill(at:))
            .sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    private func skill(at entry: URL) -> Skill? {
        let id = entry.lastPathComponent
        let folder = entry.resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory) else {
            return Skill(
                id: id, summary: "", entry: entry, folder: folder, repository: nil, files: [],
                wordCount: 0, modified: nil, issue: .brokenLink, listing: "", isTypedOnly: false)
        }
        guard isDirectory.boolValue else { return nil }

        let files = textFiles(in: folder)
        let main = files.first { $0.path == "SKILL.md" }
        let header = main.flatMap { try? String(contentsOf: $0.url, encoding: .utf8) }.flatMap(Frontmatter.init)
        let summary = header?.fields["description"] ?? ""
        let issue: Skill.Issue? =
            if main == nil { .missingSkillFile }
            else if header == nil { .missingHeader }
            else if summary.isEmpty { .missingDescription }
            else { nil }
        let words = files.filter(\.isMarkdown).reduce(0) { total, file in
            total + ((try? String(contentsOf: file.url, encoding: .utf8))?.split(whereSeparator: \.isWhitespace).count ?? 0)
        }
        let modified = files.compactMap {
            try? $0.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        }.max()
        return Skill(
            id: id, summary: summary, entry: entry, folder: folder,
            repository: Repository.containing(folder, skillsRoot: root),
            files: files, wordCount: words, modified: modified, issue: issue,
            listing: [summary, header?.fields["when_to_use"] ?? ""].filter { !$0.isEmpty }.joined(separator: " "),
            isTypedOnly: header?.fields["disable-model-invocation"]?.lowercased() == "true")
    }

    /// Text files that can be shown, with SKILL.md first.
    private func textFiles(in folder: URL) -> [SkillFile] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        guard let walker = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
        else { return [] }
        let extensions: Set<String> = [
            "md", "markdown", "txt", "json", "yaml", "yml", "toml", "py", "sh", "js", "ts", "swift", "rb", "html", "css", "",
        ]
        var files: [SkillFile] = []
        for case let url as URL in walker where files.count < 300 {
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true,
                (values.fileSize ?? 0) < 1_000_000, extensions.contains(url.pathExtension.lowercased())
            else { continue }
            let path = url.resolvingSymlinksInPath().path
            guard path.hasPrefix(folder.path + "/") else { continue }
            files.append(SkillFile(path: String(path.dropFirst(folder.path.count + 1)), url: url))
        }
        return files.sorted {
            if ($0.path == "SKILL.md") != ($1.path == "SKILL.md") { return $0.path == "SKILL.md" }
            return $0.path.localizedStandardCompare($1.path) == .orderedAscending
        }
    }

    /// Saves an edit to a local skill. Refuses if the file no longer matches what the editor opened.
    public func save(_ text: String, replacing original: String, to file: SkillFile, in skill: Skill) throws {
        guard skill.isLocal else { throw SkillError.notEditable }
        guard try String(contentsOf: file.url, encoding: .utf8) == original else { throw SkillError.changedOnDisk }
        try text.write(to: file.url, atomically: true, encoding: .utf8)
    }
}
