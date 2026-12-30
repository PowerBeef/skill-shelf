import Foundation

public struct GitError: LocalizedError, Sendable {
    public let output: String
    public let timedOut: Bool

    public var errorDescription: String? {
        if timedOut { return "GitHub took too long to answer. Try again in a moment." }
        let text = output.lowercased()
        if text.contains("could not resolve host") || text.contains("failed to connect") {
            return "Couldn’t reach the repository. Check your internet connection."
        }
        if text.contains("repository not found") || text.contains("could not read username")
            || text.contains("authentication failed") || text.contains("permission denied (publickey") {
            return "There is no repository at this address, or it’s private and Git on this Mac isn’t signed in to it."
        }
        if text.contains("remote branch") && text.contains("not found") {
            return "This repository has no such branch. Try the address of its main page."
        }
        if text.contains("would be overwritten") {
            return "You’ve edited files that this update also changes. Undo your edits or move them elsewhere, then update again."
        }
        if text.contains("not possible to fast-forward") || text.contains("diverg") || text.contains("unrelated histories") {
            return "This copy no longer follows its repository, so it can’t be updated safely. Download it again."
        }
        if text.contains("no upstream") || text.contains("does not point to a branch") {
            return "This copy isn’t following a branch, so there is nothing to compare it with."
        }
        let line = output.split(separator: "\n").last { !$0.isEmpty }
        return line.map(String.init) ?? "Git stopped without saying why."
    }
}

/// Git isn't part of macOS. It comes with Apple's developer tools or an installer such as Homebrew.
public struct GitMissing: LocalizedError, Equatable {
    public init() {}

    public var errorDescription: String? {
        "This needs Git, which isn’t on this Mac yet. Apple’s free developer tools include it."
    }
}

public enum Git {
    /// Tests replace this to act like a Mac without Git.
    @TaskLocal static var locate: @Sendable () async -> URL? = { await located.value }

    private static let located = Lookup()

    /// Remembers Git once found, and keeps looking until then, so installing it doesn't need a restart.
    private actor Lookup {
        private var found: URL?
        var value: URL? {
            get async {
                if found.map({ !FileManager.default.isExecutableFile(atPath: $0.path) }) ?? true { found = await Git.search() }
                return found
            }
        }
    }

    public static var isInstalled: Bool { get async { await locate() != nil } }

    /// `/usr/bin/git` is only a placeholder that asks to install the developer tools, so this looks behind it.
    static func search(finder: ToolFinder = ToolFinder(), select: URL = URL(filePath: "/usr/bin/xcode-select")) async -> URL? {
        let answer = try? await Tool.run(select, ["-p"], in: FileManager.default.temporaryDirectory, timeout: 10)
        if let answer, answer.succeeded {
            let git = URL(filePath: answer.text.trimmingCharacters(in: .whitespacesAndNewlines)).appending(path: "usr/bin/git")
            if FileManager.default.isExecutableFile(atPath: git.path) { return git }
        }
        return finder.all("git").first
    }

    /// Opens Apple's own installer for its developer tools.
    public static func offerInstallation() async {
        _ = try? await Tool.run(
            URL(filePath: "/usr/bin/xcode-select"), ["--install"], in: FileManager.default.temporaryDirectory, timeout: 20)
    }

    static func run(_ arguments: [String], in folder: URL, timeout: TimeInterval = 45) async throws -> String {
        guard let git = await locate() else { throw GitMissing() }
        let output = try await Tool.run(
            git,
            // Never run hooks from a downloaded repository.
            ["-c", "core.hooksPath=/dev/null", "-c", "core.quotePath=false"] + arguments, in: folder,
            environment: [
                // Fail instead of waiting for a password nobody can type.
                "GIT_TERMINAL_PROMPT": "0", "GIT_SSH_COMMAND": "ssh -o BatchMode=yes", "LC_ALL": "C",
                // Skills are text. Large files stay on the server.
                "GIT_LFS_SKIP_SMUDGE": "1",
            ],
            timeout: timeout)
        guard output.succeeded else { throw GitError(output: output.errors, timedOut: output.timedOut) }
        return output.text
    }
}
