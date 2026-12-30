import Foundation

/// The rules Claude Code has for skill names.
public enum SkillName {
    private static let reserved: Set<String> = ["synced", "ship", "ship-local", "steward", "anthropic-skills"]

    static func isValid(_ name: String) -> Bool {
        guard !name.isEmpty, name.first != ".", name.count <= 100, !name.contains("  "), name.first != " ", name.last != " "
        else { return false }
        return name.unicodeScalars.allSatisfy { scalar in
            if "<>/:\\".unicodeScalars.contains(scalar) { return false }
            switch scalar.properties.generalCategory {
            case .control, .format, .privateUse, .unassigned, .surrogate, .lineSeparator, .paragraphSeparator: return false
            case .spaceSeparator: return scalar == " "
            default: return true
            }
        }
    }

    /// Why a skill can't have this name, or `nil` if it can.
    static func blocker(for name: String, in root: URL) -> String? {
        if reserved.contains(name.lowercased()) { return "Claude Code keeps the name “\(name)” for itself." }
        if !isValid(name) { return "Claude Code doesn’t accept this name." }
        // Looks at the entry itself, so a link that leads nowhere counts too.
        let taken = (try? FileManager.default.attributesOfItem(atPath: root.appending(path: name).path)) != nil
        return taken ? "You already have a skill with this name." : nil
    }
}

/// A skill that could be added.
public struct FoundSkill: Identifiable, Hashable, Sendable {
    /// The path inside the package, or `.` when the package is the skill.
    public let id: String
    public let name: String
    public let summary: String
    public let issue: Skill.Issue?
    /// Why it can't be added.
    public let blocker: String?
    /// What it can do beyond telling Claude something. Worth knowing before trusting it.
    public let powers: [String]
    public let mainFile: SkillFile
    let folder: URL
    let text: String
    /// The folder has the name that the skill gives itself.
    let isInItsOwnFolder: Bool
}

/// Skills from one place, looked at but not added yet.
public struct SkillPackage: Sendable {
    enum Origin: Equatable, Sendable {
        /// A new download, waiting in a temporary folder.
        case download(staging: URL)
        /// A repository that is already on this Mac.
        case checkout
        /// A folder the person chose.
        case folder(isInRepository: Bool)
        /// An unpacked file, waiting in a temporary folder.
        case archive(staging: URL)
    }

    public let name: String
    public let skills: [FoundSkill]
    /// The repository is made to be installed as a plugin.
    public let isPlugin: Bool
    let root: URL
    let origin: Origin

    /// Only a folder can stay where it is or be copied. Everything else has one sensible way.
    public var isFolder: Bool { if case .folder = origin { true } else { false } }
    /// A link keeps following its repository. A copy would not.
    public var linksByDefault: Bool { if case .folder(let isInRepository) = origin { isInRepository } else { false } }
}

/// Looks through a folder for skills.
struct SkillSearch {
    static let skipped: Set<String> = [".git", "node_modules", ".build", "build", "DerivedData", "__MACOSX", ".Trash"]
    private static let folderLimit = 5000

    let root: URL
    let packageName: String
    let library: URL
    let willCopy: Bool

    /// Skills in `path`, or anywhere in the package. A folder inside a skill is part of that skill.
    func run(at path: String? = nil) throws -> [FoundSkill] {
        let start = path.map { root.appending(path: $0, directoryHint: .isDirectory) } ?? root
        let inside = root.resolvingSymlinksInPath().path
        guard start.resolvingSymlinksInPath().path == inside || start.resolvingSymlinksInPath().path.hasPrefix(inside + "/")
        else { return [] }
        var queue: [(folder: URL, path: [String])] = [(start, path?.split(separator: "/").map(String.init) ?? [])]
        var found: [(folder: URL, path: [String])] = []
        var visited = 0
        while !queue.isEmpty {
            let (folder, path) = queue.removeFirst()
            visited += 1
            if visited > Self.folderLimit { throw SkillInstallError.tooBig }
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { continue }
            if names.contains("SKILL.md") { found.append((folder, path)); continue }
            if path.count > 8 { continue }
            for name in names.sorted() where !Self.skipped.contains(name) {
                let child = folder.appending(path: name, directoryHint: .isDirectory)
                // A link could lead anywhere, so it is never followed.
                let kind = try? FileManager.default.attributesOfItem(atPath: child.path)[.type] as? FileAttributeType
                if kind == .typeDirectory { queue.append((child, path + [name])) }
            }
        }
        // Some repositories repeat the same skills in hidden folders for other tools. The visible one wins.
        found.sort { ($0.path.filter { $0.hasPrefix(".") }.count, $0.path.count) < ($1.path.filter { $0.hasPrefix(".") }.count, $1.path.count) }
        var names: Set<String> = []
        let skills = found.map { skill(in: $0.folder, path: $0.path) }.filter { names.insert($0.name.lowercased()).inserted }
        // Some also repeat one in a folder with another purpose, such as their website.
        let originals = Set(skills.filter(\.isInItsOwnFolder).map(\.text))
        return skills.filter { $0.isInItsOwnFolder || !originals.contains($0.text) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func skill(in folder: URL, path: [String]) -> FoundSkill {
        let file = SkillFile(path: "SKILL.md", url: folder.appending(path: "SKILL.md"))
        let text = (try? String(contentsOf: file.url, encoding: .utf8)) ?? ""
        let header = Frontmatter(text)
        let summary = header?.fields["description"] ?? ""
        let ownName = header?.fields["name"].flatMap { SkillName.isValid($0) ? $0 : nil }
        let name = path.last ?? ownName ?? packageName
        let contents = Contents(of: folder)
        return FoundSkill(
            id: path.isEmpty ? "." : path.joined(separator: "/"), name: name, summary: summary,
            issue: header == nil ? .missingHeader : summary.isEmpty ? .missingDescription : nil,
            blocker: SkillName.blocker(for: name, in: library)
                ?? (willCopy && contents.isTooBig ? "This folder holds too much to be a skill." : nil)
                ?? (contents.linksOutside ? "It contains a link to something outside its own folder." : nil),
            powers: Self.powers(text: text, header: header, contents: contents), mainFile: file, folder: folder,
            text: text, isInItsOwnFolder: name == ownName)
    }

    private struct Contents {
        var scripts = 0
        var isPlugin = false
        var isTooBig = false
        var linksOutside = false

        init(of folder: URL) {
            let extensions: Set<String> = ["sh", "bash", "zsh", "py", "js", "mjs", "cjs", "ts", "rb", "pl", "php", "command"]
            let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .isRegularFileKey, .isExecutableKey, .fileSizeKey]
            isPlugin = FileManager.default.fileExists(atPath: folder.appending(path: ".claude-plugin/plugin.json").path)
            let real = folder.resolvingSymlinksInPath().path + "/"
            let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys))
            var count = 0, size = 0
            while let url = walker?.nextObject() as? URL {
                if url.lastPathComponent == ".git" { walker?.skipDescendants(); continue }
                let values = try? url.resourceValues(forKeys: keys)
                count += 1
                size += values?.fileSize ?? 0
                if count > 5000 || size > 100_000_000 { isTooBig = true; return }
                if values?.isSymbolicLink == true {
                    if !url.resolvingSymlinksInPath().path.hasPrefix(real) { linksOutside = true }
                } else if values?.isRegularFile == true,
                    extensions.contains(url.pathExtension.lowercased()) || (values?.isExecutable == true && url.pathExtension.isEmpty) {
                    scripts += 1
                }
            }
        }
    }

    /// Zero-width, direction-changing and tag characters. Emoji and accents don't need these.
    private static func isInvisible(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x200B, 0x200E, 0x200F, 0x202A...0x202E, 0x2060...0x2069, 0xE0000...0xE007F: true
        default: false
        }
    }

    private static func powers(text: String, header: Frontmatter?, contents: Contents) -> [String] {
        var powers: [String] = []
        if contents.scripts > 0 { powers.append(contents.scripts == 1 ? "Contains a script" : "Contains \(contents.scripts) scripts") }
        // Claude Code runs these before Claude has read a word: !`command` or a ```! block.
        if text.contains(/(^|\s)!`[^`\n]+`/.anchorsMatchLineEndings()) || text.contains(/^```!/.anchorsMatchLineEndings()) {
            powers.append("Runs commands as soon as it opens")
        }
        if let tools = header?.fields["allowed-tools"], !tools.isEmpty { powers.append("Lets Claude use without asking: \(tools)") }
        if text.unicodeScalars.contains(where: isInvisible) { powers.append("Contains invisible characters, which can hide text from you") }
        if contents.isPlugin || header?.fields["hooks"] != nil { powers.append("Has parts that can run by themselves") }
        return powers
    }
}
