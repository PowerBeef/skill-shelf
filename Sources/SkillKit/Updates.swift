import Foundation

public struct Change: Identifiable, Hashable, Sendable {
    public let id: String
    public let date: Date
    public let title: String
}

/// What a repository has for one skill that this Mac doesn't have yet.
public struct PendingUpdate: Hashable, Sendable {
    public let changes: [Change]
    public let files: [String]
}

/// Where a checkout stands compared with its repository.
public struct RepositoryStatus: Hashable, Sendable {
    /// `ml-explore/mlx-swift`
    public let name: String
    public let webPage: URL?
    public let version: String
    public let versionDate: Date
    /// It stays at one version, such as a tag, because it follows no branch.
    public let isFixed: Bool
    /// Waiting updates by skill ID. A skill with none is up to date.
    public let updates: [Skill.ID: PendingUpdate]
}

public enum Updater {
    /// Downloads news about the repository, without changing any skill file.
    public static func check(_ repository: Repository, for skills: [Skill]) async throws -> RepositoryStatus {
        if await followsBranch(repository) {
            _ = try await Git.run(["fetch", "--quiet", "--no-tags"], in: repository.root)
        }
        return try await status(of: repository, for: skills)
    }

    private static func followsBranch(_ repository: Repository) async -> Bool {
        (try? await Git.run(["rev-parse", "--abbrev-ref", "@{upstream}"], in: repository.root)) != nil
    }

    /// Brings the checkout up to date. Git refuses rather than overwrite local edits.
    public static func update(_ repository: Repository, for skills: [Skill]) async throws -> RepositoryStatus {
        if await followsBranch(repository) {
            _ = try await Git.run(["fetch", "--quiet", "--no-tags"], in: repository.root)
            _ = try await Git.run(["merge", "--quiet", "--ff-only", "@{upstream}"], in: repository.root)
        }
        return try await status(of: repository, for: skills)
    }

    /// Compares with what was last downloaded. Works offline.
    static func status(of repository: Repository, for skills: [Skill]) async throws -> RepositoryStatus {
        let root = repository.root
        let remote = try? await Git.run(["remote", "get-url", "origin"], in: root)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let head = changes(in: try await Git.run(["log", "-1", format, "HEAD"], in: root)).first

        let isFixed = await !followsBranch(repository)
        var updates: [Skill.ID: PendingUpdate] = [:]
        for skill in skills where !isFixed && skill.repository == repository {
            let path = repository.relativePath(of: skill.folder)
            let files = try await Git.run(
                ["diff", "--name-only", "--no-renames", "HEAD", "@{upstream}", "--", path], in: root
            ).split(separator: "\n").map(String.init)
            if files.isEmpty { continue }
            let log = try await Git.run(["log", format, "HEAD..@{upstream}", "--", path], in: root)
            updates[skill.id] = PendingUpdate(
                changes: changes(in: log),
                files: files.map { path != "." && $0.hasPrefix(path + "/") ? String($0.dropFirst(path.count + 1)) : $0 })
        }
        return RepositoryStatus(
            name: remote.flatMap(displayName) ?? root.lastPathComponent, webPage: remote.flatMap(webPage),
            version: head?.id ?? "", versionDate: head?.date ?? .now, isFixed: isFixed, updates: updates)
    }

    private static let format = "--format=%h%x1f%ct%x1f%s"

    private static func changes(in log: String) -> [Change] {
        log.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\u{1f}", maxSplits: 2, omittingEmptySubsequences: false)
            guard parts.count == 3, let seconds = TimeInterval(parts[1]) else { return nil }
            return Change(id: String(parts[0]), date: Date(timeIntervalSince1970: seconds), title: String(parts[2]))
        }
    }

    static func displayName(of remote: String) -> String? {
        let parts = remote.replacing(/\.git\/?$/, with: "").split(whereSeparator: { "/:".contains($0) })
        return parts.count < 2 ? nil : parts.suffix(2).joined(separator: "/")
    }

    static func webPage(of remote: String) -> URL? {
        let trimmed = remote.replacing(/\.git\/?$/, with: "")
        if let match = trimmed.wholeMatch(of: /(?:ssh:\/\/)?git@([^:\/]+)[:\/](.+)/) {
            return URL(string: "https://\(match.1)/\(match.2)")
        }
        guard let url = URL(string: trimmed), url.scheme == "https", url.user() == nil else { return nil }
        return url
    }
}
