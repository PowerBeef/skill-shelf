import Foundation

/// Where to get skills from: a repository, and maybe one branch and folder in it.
public struct SkillAddress: Equatable, Sendable {
    /// What Git downloads from.
    public let remote: String
    public let branch: String?
    public let path: String?

    init(remote: String, branch: String? = nil, path: String? = nil) {
        self.remote = remote
        self.branch = branch
        self.path = path
    }

    /// Understands what people copy: a GitHub page, one folder or file on it, `owner/repository`, or a Git address.
    public init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "<>\"'`")))
        guard !text.isEmpty, !text.contains(where: \.isWhitespace), !text.hasPrefix("-") else { return nil }

        if text.wholeMatch(of: /(ssh:\/\/)?git@[A-Za-z0-9][A-Za-z0-9.\-]*[:\/][^:].*/) != nil {
            self.init(remote: text)
            return
        }
        if let match = text.wholeMatch(of: /([A-Za-z0-9][A-Za-z0-9\-]*)\/([A-Za-z0-9_.\-]+)/) {
            self.init(remote: Self.gitHub(String(match.1), String(match.2)))
            return
        }
        guard let link = URLComponents(string: text.contains("://") ? text : "https://" + text),
            link.scheme == "https", let host = link.host?.lowercased(), host.contains(".")
        else { return nil }
        let parts = link.path.split(separator: "/").map(String.init)
        guard parts.count >= 2, !parts.contains("..") else { return nil }

        let isGitHub = host == "github.com" || host == "www.github.com"
        // GitHub puts the folder after /tree/branch/, and GitLab after /-/tree/branch/.
        let marker = isGitHub ? 2 : parts.firstIndex(of: "-").map { $0 + 1 } ?? parts.count
        let project = isGitHub ? Array(parts.prefix(2)) : Array(parts.prefix(max(marker - 1, 0)).filter { $0 != "-" })
        let whole = marker == parts.count && !isGitHub ? parts : project
        guard whole.count >= 2 else { return nil }
        let port = link.port.map { ":\($0)" } ?? ""
        let remote = isGitHub ? Self.gitHub(whole[0], whole[1]) : "https://\(host)\(port)/\(whole.joined(separator: "/"))"

        guard parts.count > marker + 1, ["tree", "blob"].contains(parts[marker]) else {
            self.init(remote: remote)
            return
        }
        let folder = parts[marker] == "blob" ? parts.dropFirst(marker + 2).dropLast() : parts.dropFirst(marker + 2)
        self.init(remote: remote, branch: parts[marker + 1], path: folder.isEmpty ? nil : folder.joined(separator: "/"))
    }

    private static func gitHub(_ owner: String, _ name: String) -> String {
        "https://github.com/\(owner)/\(name.replacing(/\.git$/, with: "")).git"
    }

    /// `anthropics/skills`
    public var name: String { Updater.displayName(of: remote) ?? remote }

    /// Whether another address leads to the same repository, whichever way it is written.
    func isSameRepository(as other: String) -> Bool { Self.key(remote) == Self.key(other) }

    private static func key(_ remote: String) -> String {
        remote.lowercased()
            .replacing(/^[a-z+]+:\/\//, with: "").replacing(/^[^@\/]*@/, with: "").replacing(/^www\./, with: "")
            .replacing(/(\.git)?\/?$/, with: "").replacing(":", with: "/")
    }
}
