import Foundation

/// Where Claude Code keeps its configuration.
public struct ClaudeHome: Sendable {
    /// `~/.claude`
    public let folder: URL
    /// Claude Code's own record of its state, which includes how often each skill was used.
    let stateFile: URL
    /// What the `claude` tool needs to use this configuration.
    let environment: [String: String]

    /// `~/.claude`, or a folder with the same layout, such as a copy for trying things safely.
    public init(folder override: URL? = nil) {
        let home = URL.homeDirectory
        folder = override ?? home.appending(path: ".claude", directoryHint: .isDirectory)
        stateFile = (override ?? home).appending(path: ".claude.json")
        environment = override.map { ["CLAUDE_CONFIG_DIR": $0.path] } ?? [:]
    }

    /// Follows `CLAUDE_CONFIG_DIR`, as Claude Code does.
    public static var standard: ClaudeHome {
        let path = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] ?? ""
        return ClaudeHome(folder: path.isEmpty ? nil : URL(filePath: path, directoryHint: .isDirectory))
    }

    public var library: SkillLibrary { SkillLibrary(root: folder.appending(path: "skills", directoryHint: .isDirectory)) }
    public var settings: SettingsFile { SettingsFile(url: folder.appending(path: "settings.json")) }

    /// Empty if Claude Code's undocumented record is missing or has changed shape.
    public func usage() -> UsageRecord {
        guard let data = try? Data(contentsOf: stateFile) else { return UsageRecord() }
        return (try? JSONDecoder().decode(UsageRecord.self, from: data)) ?? UsageRecord()
    }
}

/// What Claude Code remembers about use. Check `skills.isEmpty` before saying that a skill was never used.
public struct UsageRecord: Sendable, Decodable {
    /// By name, with plugin skills as `plugin:skill`.
    public var skills: [String: SkillUsage] = [:]
    /// By plugin ID. Counts every part of a plugin, including hooks that run by themselves.
    public var plugins: [String: SkillUsage] = [:]

    private enum CodingKeys: String, CodingKey { case skillUsage, pluginUsage }

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        skills = (try? values.decode([String: SkillUsage].self, forKey: .skillUsage)) ?? [:]
        plugins = (try? values.decode([String: SkillUsage].self, forKey: .pluginUsage)) ?? [:]
    }
}

public struct SkillUsage: Hashable, Sendable, Decodable {
    public let count: Int
    public let lastUsed: Date

    private enum CodingKeys: String, CodingKey { case usageCount, lastUsedAt }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        count = try values.decode(Int.self, forKey: .usageCount)
        lastUsed = Date(timeIntervalSince1970: try values.decode(Double.self, forKey: .lastUsedAt) / 1000)
    }
}
