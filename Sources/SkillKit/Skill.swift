import Foundation

/// One standalone skill: a folder in `~/.claude/skills`, or a link to one.
public struct Skill: Identifiable, Hashable, Sendable {
    public enum Issue: Hashable, Sendable {
        case brokenLink
        case missingSkillFile
        case missingHeader
        case missingDescription

        public var message: String {
            switch self {
            case .brokenLink: "The folder this skill links to is gone."
            case .missingSkillFile: "There is no SKILL.md file in this folder."
            case .missingHeader: "SKILL.md has no valid header, so Claude can’t tell when to use it."
            case .missingDescription: "The header has no description, so Claude can’t tell when to use it."
            }
        }
    }

    /// The folder name, which is also what you type after `/` in Claude Code.
    public let id: String
    public let summary: String
    /// The entry in the skills folder. It may be a link.
    public let entry: URL
    /// The real folder, with links resolved.
    public let folder: URL
    /// The Git checkout this skill comes from. `nil` for a skill kept only on this Mac.
    public let repository: Repository?
    public let files: [SkillFile]
    public let wordCount: Int
    public let modified: Date?
    public let issue: Issue?
    /// The text Claude reads in every session to decide when to use the skill.
    let listing: String
    /// The skill's own header says that only you can start it.
    public let isTypedOnly: Bool

    /// What the skill adds to every session, in tokens.
    public func cost(_ availability: Availability) -> Int {
        isTypedOnly ? 0 : ListingCost.tokens(name: id, description: listing, availability: availability)
    }

    public var isLocal: Bool { repository == nil }
    public var mainFile: SkillFile? { files.first { $0.path == "SKILL.md" } }
}

public struct SkillFile: Identifiable, Hashable, Sendable {
    /// The path relative to the skill's folder.
    public let path: String
    public let url: URL

    public var id: String { path }
    public var isMarkdown: Bool { ["md", "markdown"].contains(url.pathExtension.lowercased()) }
}

public struct Repository: Identifiable, Hashable, Sendable {
    public let root: URL
    public var id: URL { root }

    /// Finds the checkout that contains `folder`. It ignores a checkout that also contains the
    /// skills folder, so someone who keeps `~/.claude` in Git never has it pulled by this app.
    static func containing(_ folder: URL, skillsRoot: URL) -> Repository? {
        let rootPath = skillsRoot.resolvingSymlinksInPath().path + "/"
        var candidate = folder
        while candidate.path != "/" {
            if rootPath.hasPrefix(candidate.path + "/") { return nil }
            if FileManager.default.fileExists(atPath: candidate.appending(path: ".git").path) {
                // Without a remote there is nothing to update from, so it counts as kept on this Mac.
                let settings = try? String(contentsOf: candidate.appending(path: ".git/config"), encoding: .utf8)
                return settings?.contains("[remote ") == false ? nil : Repository(root: candidate)
            }
            candidate.deleteLastPathComponent()
        }
        return nil
    }

    /// `skills/mlx-swift` for a skill inside this checkout, or `.` when the checkout is the skill.
    func relativePath(of folder: URL) -> String {
        guard folder.path.hasPrefix(root.path + "/") else { return "." }
        return String(folder.path.dropFirst(root.path.count + 1))
    }
}
