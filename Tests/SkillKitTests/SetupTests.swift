import Foundation
import Testing
@testable import SkillKit

/// A pretend home folder where tools can be put in any place.
private final class Mac: Sendable {
    let home: URL
    var claude: ClaudeHome { ClaudeHome(folder: home.appending(path: ".claude")) }
    var finder: ToolFinder { ToolFinder(user: home, path: "/usr/bin:/bin", shared: false) }

    init() throws {
        home = URL(filePath: NSTemporaryDirectory()).resolvingSymlinksInPath().appending(path: "skill-shelf-mac-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: home) }

    @discardableResult
    func tool(_ path: String, _ script: String) throws -> URL {
        let url = home.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try script.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    func claude(at path: String, version: String) throws -> URL { try tool(path, "#!/bin/sh\necho '\(version) (Claude Code)'") }

    func find(shell: ToolFinder? = nil) async throws -> ClaudeTool {
        try await ClaudeTool.find(home: claude, finder: finder, desktop: [home.appending(path: "Desktop App")], askShell: { shell })
    }
}

@Suite struct FindingTools {
    @Test(arguments: [
        ".local/bin/claude", ".claude/local/claude", ".npm-global/bin/claude", ".volta/bin/claude", ".bun/bin/claude",
        ".nvm/versions/node/v22.1.0/bin/claude", ".local/share/fnm/node-versions/v20.0.0/installation/bin/claude", ".asdf/shims/claude",
    ])
    func findsClaudeCode(path: String) async throws {
        let mac = try Mac()
        let tool = try mac.claude(at: path, version: "2.1.360")
        #expect(try await mac.find().executable.path == tool.path)
    }

    @Test func givesAScriptTheNodeNextToIt() async throws {
        let mac = try Mac()
        // As npm installs it: a script that needs `node`, which only that folder has.
        try mac.tool(".nvm/versions/node/v22.1.0/bin/node", "#!/bin/sh\necho '2.1.360 (Claude Code)'")
        try mac.tool(".nvm/versions/node/v22.1.0/bin/claude", "#!/usr/bin/env node\n")
        #expect(try await mac.find().searchPath?.contains("v22.1.0/bin") == true)
    }

    @Test func skipsOldAndBrokenCopies() async throws {
        let mac = try Mac()
        _ = try mac.claude(at: ".local/bin/claude", version: "2.0.9")
        await #expect(throws: ClaudeToolError.tooOld("2.0.9")) { try await mac.find() }
        try mac.tool(".volta/bin/claude", "#!/bin/sh\nexit 1")
        let good = try mac.claude(at: ".bun/bin/claude", version: "2.1.287")
        #expect(try await mac.find().executable.path == good.path)
        // An update in place is noticed.
        _ = try mac.claude(at: ".local/bin/claude", version: "2.1.400")
        #expect(try await mac.find().executable.path.hasSuffix(".local/bin/claude"))
    }

    @Test func asksTheShellLastAndSaysWhenThereIsNone() async throws {
        let mac = try Mac()
        await #expect(throws: ClaudeToolError.notFound) { try await mac.find() }
        let odd = try mac.claude(at: "odd place/claude", version: "2.1.360")
        #expect(try await mac.find(shell: ToolFinder(folders: [odd.deletingLastPathComponent()])).executable.path == odd.path)
    }

    @Test func readsThePathFromANoisyShell() async throws {
        let mac = try Mac()
        try FileManager.default.createDirectory(at: mac.home.appending(path: "special"), withIntermediateDirectories: true)
        let shell = try mac.tool("shell", "#!/bin/sh\necho Welcome!; export PATH=\"\(mac.home.path)/special:/usr/bin\"; exec /bin/sh -c \"$2\"")
        #expect(await ToolFinder.fromLoginShell(shell)?.folders.map(\.lastPathComponent) == ["special"])
    }

    @Test func neverUsesThePlaceholderForGit() async throws {
        let mac = try Mac()
        // What xcode-select says on a Mac without the developer tools.
        let none = try mac.tool("none", "#!/bin/sh\necho 'xcode-select: error: unable to get active developer directory' >&2; exit 2")
        #expect(await Git.search(finder: mac.finder, select: none) == nil)
        let own = try mac.tool(".local/bin/git", "#!/bin/sh")
        #expect(await Git.search(finder: mac.finder, select: none)?.path == own.path)
        let apple = try mac.tool("Tools/usr/bin/git", "#!/bin/sh")
        let some = try mac.tool("some", "#!/bin/sh\necho '\(mac.home.path)/Tools'")
        #expect(await Git.search(finder: mac.finder, select: some)?.path == apple.path)
    }

    @Test func worksWithoutGit() async throws {
        try await Git.$locate.withValue({ nil }) {
            let mac = try Mac()
            #expect(await !Git.isInstalled)
            await #expect(throws: GitMissing()) { try await SkillInstaller(home: mac.claude).open(SkillAddress(remote: "https://github.com/a/b.git")) }
            // Skills already here still show, and local ones can still be added.
            try mac.tool("Documents/mine/SKILL.md", "---\nname: mine\ndescription: x\n---\n")
            let package = try await SkillInstaller(home: mac.claude).open(mac.home.appending(path: "Documents/mine"))
            try SkillInstaller(home: mac.claude).add(package.skills, from: package)
            #expect(try mac.claude.library.load().map(\.id) == ["mine"])
        }
    }
}

@Suite struct OtherSetups {
    @Test func startsFromNothing() throws {
        let mac = try Mac()
        #expect(try mac.claude.library.load().isEmpty)
        #expect(try mac.claude.settings.availabilities().isEmpty)
        #expect(mac.claude.usage().skills.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: mac.claude.folder.path), "Looking must not create anything")
    }

    @Test func leavesSyncedSkillsToClaudeCode() throws {
        let mac = try Mac()
        try mac.tool(".claude/skills/synced/pdf/SKILL.md", "---\nname: pdf\n---\n")
        try mac.tool(".claude/skills/mine/SKILL.md", "---\nname: mine\ndescription: x\ndisable-model-invocation: True\n---\n")
        #expect(try mac.claude.library.load().map(\.id) == ["mine"])
        #expect(try mac.claude.library.load()[0].isTypedOnly)
    }

    @Test func treatsARepositoryWithoutARemoteAsLocal() throws {
        let mac = try Mac()
        try mac.tool(".claude/skills/mine/SKILL.md", "---\nname: mine\ndescription: x\n---\n")
        try mac.tool(".claude/skills/mine/.git/config", "[core]\n\tbare = false\n")
        #expect(try mac.claude.library.load()[0].isLocal)
        try mac.tool(".claude/skills/mine/.git/config", "[remote \"origin\"]\n\turl = x\n")
        #expect(try !mac.claude.library.load()[0].isLocal)
    }

    @Test(arguments: [("v1.3.0", "1.2", "1.3.0"), ("1.10", "1.9", "1.10"), ("v1.2", "1.2", nil), ("1.1.9", "1.2", nil)] as [(String, String, String?)])
    func noticesANewerRelease(tag: String, current: String, expected: String?) throws {
        let answer = Data(#"{"tag_name": "\#(tag)", "html_url": "https://github.com/a/b/releases/tag/x", "body": "text"}"#.utf8)
        #expect(try AppRelease.parse(answer, newerThan: current)?.version == expected)
    }

    @Test func opensOnlyGitHubForARelease() throws {
        let answer = Data(#"{"tag_name": "9", "html_url": "https://example.com/a/b"}"#.utf8)
        #expect(try AppRelease.parse(answer, newerThan: "1") == nil)
    }
}
