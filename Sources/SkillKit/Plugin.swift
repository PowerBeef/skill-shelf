import Foundation

/// A plugin installed for every project, with what it brings to Claude.
public struct Plugin: Identifiable, Hashable, Sendable {
    /// `axiom@axiom-marketplace`
    public let id: String
    /// The installed version, or the current one for a plugin read straight from a folder on this Mac.
    public let version: String
    public let isOn: Bool
    /// Where Claude reads the plugin from.
    public let folder: URL
    /// `true` when the plugin is read straight from a folder on this Mac, so it never needs an update.
    public let isLocal: Bool
    /// `CharlesWiltgen/Axiom`
    public let sourceName: String
    public let webPage: URL?
    /// The version its marketplace offered when last checked. `nil` when that can't be told in advance.
    public let latestVersion: String?
    /// Projects with their own installation, which this app doesn't change.
    public let projects: [String]
    public let contents: PluginContents

    public var name: String { id.split(separator: "@").first.map(String.init) ?? id }
    public var marketplace: String { id.split(separator: "@").last.map(String.init) ?? id }
    public var hasUpdate: Bool { !isLocal && latestVersion != nil && latestVersion != version }
}

public struct PluginContents: Hashable, Sendable {
    public var summary = ""
    public var skills: [PluginSkill] = []
    public var agentCount = 0
    /// What the plugin adds to every session, as Claude Code estimates it. `nil` if it didn't say.
    public var tokens: Int?
    /// Text that a plugin adds when a session starts isn't part of Claude Code's estimate.
    public var runsAtSessionStart = false
}

public struct PluginSkill: Identifiable, Hashable, Sendable {
    public let name: String
    public let summary: String
    public let tokens: Int?

    public var id: String { name }
}

extension PluginContents {
    /// Reads the report that `claude plugin details` prints. There is no machine-readable version of it,
    /// so anything it doesn't recognise is left out.
    init(report: String, folder: URL) {
        var costs: [String: Int] = [:]
        var names: [String] = []
        for line in report.split(separator: "\n") {
            if let match = line.firstMatch(of: /^  Description: (.+)$/) {
                summary = String(match.1)
            } else if let match = line.firstMatch(of: /^  Skills \(\d+\)  (.+)$/) {
                names = match.1.split(separator: ", ").map { $0.trimmingCharacters(in: .whitespaces) }
            } else if let match = line.firstMatch(of: /^  Agents \((\d+)\)/) {
                agentCount = Int(match.1) ?? 0
            } else if line.hasPrefix("  Hooks (") {
                runsAtSessionStart = line.contains("SessionStart")
            } else if let match = line.firstMatch(of: /^  Always-on:\s+~?([\d.,]+k?) tok/) {
                tokens = Self.number(match.1)
            } else if let match = line.firstMatch(of: /^  (\S+)\s+~?([\d.,]+k?)\s+~?[\d.,]+k?\s*$/) {
                costs[String(match.1)] = costs[String(match.1)] ?? Self.number(match.2)
            }
        }
        skills = names.map {
            PluginSkill(name: $0, summary: Self.summary(of: $0, in: folder), tokens: costs[$0])
        }
    }

    /// `3,867` or `1.5k`
    private static func number(_ text: Substring) -> Int? {
        let plain = text.replacing(",", with: "")
        if plain.hasSuffix("k") { return Double(plain.dropLast()).map { Int(($0 * 1000).rounded()) } }
        return Int(plain)
    }

    private static func summary(of skill: String, in folder: URL) -> String {
        for path in ["skills/\(skill)/SKILL.md", "commands/\(skill).md", "SKILL.md"] {
            guard let text = try? String(contentsOf: folder.appending(path: path), encoding: .utf8) else { continue }
            return Frontmatter(text)?.fields["description"] ?? ""
        }
        return ""
    }
}

/// The version of a plugin that a downloaded marketplace offers, following Claude Code's own order:
/// the plugin's manifest, then its marketplace entry.
enum Marketplace {
    static func version(of plugin: String, in folder: URL) -> String? {
        struct Catalog: Decodable {
            struct Metadata: Decodable { let pluginRoot: String? }
            struct Entry: Decodable {
                let name: String
                let version: String?
                /// The plugin's folder inside the marketplace. `nil` when it lives somewhere else.
                let path: String?

                private enum CodingKeys: String, CodingKey { case name, version, source }

                init(from decoder: any Decoder) throws {
                    let values = try decoder.container(keyedBy: CodingKeys.self)
                    name = try values.decode(String.self, forKey: .name)
                    version = try? values.decode(String.self, forKey: .version)
                    path = try? values.decode(String.self, forKey: .source)
                }
            }
            let metadata: Metadata?
            let plugins: [Entry]
        }
        struct Manifest: Decodable { let version: String? }

        guard let data = try? Data(contentsOf: folder.appending(path: ".claude-plugin/marketplace.json")),
            let catalog = try? JSONDecoder().decode(Catalog.self, from: data),
            let entry = catalog.plugins.first(where: { $0.name == plugin })
        else { return nil }
        // A plugin kept elsewhere can carry a newer version than its entry says.
        guard let path = entry.path else { return nil }
        let root = catalog.metadata?.pluginRoot.map { folder.appending(path: $0) } ?? folder
        let manifest = (try? Data(contentsOf: root.appending(path: path).appending(path: ".claude-plugin/plugin.json")))
            .flatMap { try? JSONDecoder().decode(Manifest.self, from: $0) }
        return manifest?.version ?? entry.version
    }
}
