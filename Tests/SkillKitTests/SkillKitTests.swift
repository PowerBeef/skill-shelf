import Foundation
import Testing
@testable import SkillKit

/// A throwaway folder with a pretend GitHub repository and a skills folder linked to a copy of it.
private final class Sandbox {
    let base: URL
    var origin: URL { base.appending(path: "origin/demo") }
    var clone: URL { base.appending(path: "sources/demo") }
    var library: SkillLibrary { SkillLibrary(root: base.appending(path: "skills")) }

    init() async throws {
        base = URL(filePath: NSTemporaryDirectory()).resolvingSymlinksInPath()
            .appending(path: "skill-shelf-\(UUID().uuidString)")
        let files = FileManager.default
        for path in ["origin/demo", "sources", "skills"] {
            try files.createDirectory(at: base.appending(path: path), withIntermediateDirectories: true)
        }
        _ = try await Git.run(["init", "--quiet", "-b", "main"], in: origin)
        try write("---\nname: one\ndescription: First skill\n---\n# One", to: "skills/one/SKILL.md")
        try write("---\nname: two\ndescription: Second skill\n---\n# Two", to: "skills/two/SKILL.md")
        try await commit("Start")
        // The same shape as the real ones: shallow, with only the skills folder.
        _ = try await Git.run(
            ["clone", "--quiet", "--depth", "1", "--sparse", "file://\(origin.path)", clone.path], in: base)
        _ = try await Git.run(["sparse-checkout", "set", "skills"], in: clone)
        for name in ["one", "two"] {
            try files.createSymbolicLink(
                at: library.root.appending(path: name), withDestinationURL: clone.appending(path: "skills/\(name)"))
        }
    }

    deinit { try? FileManager.default.removeItem(at: base) }

    func write(_ text: String, to path: String, in folder: URL? = nil) throws {
        let url = (folder ?? origin).appending(path: path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    func commit(_ message: String) async throws {
        _ = try await Git.run(["add", "."], in: origin)
        _ = try await Git.run(
            ["-c", "user.name=Test", "-c", "user.email=test@example.com", "-c", "commit.gpgsign=false",
             "commit", "--quiet", "-m", message], in: origin)
    }
}

@Suite struct Updating {
    @Test func findsAndAppliesAnUpdate() async throws {
        let box = try await Sandbox()
        let skills = try box.library.load()
        let repository = try #require(skills.first?.repository)
        #expect(skills.map(\.id) == ["one", "two"])
        #expect(skills[1].repository == repository)
        #expect(try await Updater.check(repository, for: skills).updates.isEmpty)

        try box.write("---\nname: one\ndescription: Better\n---\n# One", to: "skills/one/SKILL.md")
        try box.write("More", to: "skills/one/references/more.md")
        try await box.commit("Explain more")

        let status = try await Updater.check(repository, for: skills)
        let update = try #require(status.updates["one"])
        #expect(update.changes.map(\.title) == ["Explain more"])
        #expect(update.files.sorted() == ["SKILL.md", "references/more.md"])
        #expect(status.updates["two"] == nil)
        #expect(try box.library.load()[0].summary == "First skill", "Checking must not change the skill")

        #expect(try await Updater.update(repository, for: skills).updates.isEmpty)
        let updated = try box.library.load()[0]
        #expect(updated.summary == "Better")
        #expect(updated.files.map(\.path) == ["SKILL.md", "references/more.md"])
    }

    @Test func ignoresChangesOutsideTheSkill() async throws {
        let box = try await Sandbox()
        let skills = try box.library.load()
        let repository = try #require(skills.first?.repository)
        try box.write("code", to: "Sources/main.swift")
        try await box.commit("Unrelated")
        #expect(try await Updater.check(repository, for: skills).updates.isEmpty)
    }

    @Test func neverOverwritesLocalEdits() async throws {
        let box = try await Sandbox()
        let skills = try box.library.load()
        let repository = try #require(skills.first?.repository)
        try box.write("my notes", to: "skills/one/SKILL.md", in: box.clone)
        try box.write("their change", to: "skills/one/SKILL.md")
        try await box.commit("Change")
        let error = await #expect(throws: GitError.self) { try await Updater.update(repository, for: skills) }
        #expect(error?.localizedDescription.contains("You’ve edited files") == true)
        #expect(try String(contentsOf: skills[0].files[0].url, encoding: .utf8) == "my notes")
    }

    @Test func refusesARewrittenRepository() async throws {
        let box = try await Sandbox()
        let skills = try box.library.load()
        let repository = try #require(skills.first?.repository)
        _ = try await Git.run(["checkout", "--quiet", "--orphan", "fresh"], in: box.origin)
        try box.write("replaced", to: "skills/one/SKILL.md")
        try await box.commit("Rewritten")
        _ = try await Git.run(["branch", "-M", "fresh", "main"], in: box.origin)
        await #expect(throws: GitError.self) { try await Updater.update(repository, for: skills) }
        #expect(try box.library.load()[0].summary == "First skill")
    }

    @Test(arguments: [
        ("https://github.com/apple/container.git", "apple/container", "https://github.com/apple/container"),
        ("git@github.com:apple/container.git", "apple/container", "https://github.com/apple/container"),
    ])
    func namesRemotes(remote: String, name: String, page: String) {
        #expect(Updater.displayName(of: remote) == name)
        #expect(Updater.webPage(of: remote)?.absoluteString == page)
    }
}

@Suite struct Reading {
    @Test func reportsProblems() async throws {
        let box = try await Sandbox()
        let root = box.library.root
        try box.write("---\n# No closing line", to: "headless/SKILL.md", in: root)
        try box.write("hello", to: "empty/notes.txt", in: root)
        try FileManager.default.createSymbolicLink(
            at: root.appending(path: "gone"), withDestinationURL: box.base.appending(path: "nowhere"))
        let issues = Dictionary(uniqueKeysWithValues: try box.library.load().map { ($0.id, $0.issue) })
        #expect(issues == ["one": nil, "two": nil, "headless": .missingHeader, "empty": .missingSkillFile, "gone": .brokenLink])
    }

    @Test func leavesACheckoutOfTheWholeConfigurationAlone() async throws {
        let box = try await Sandbox()
        _ = try await Git.run(["init", "--quiet"], in: box.base)
        try box.write("---\ndescription: Mine\n---\n", to: "mine/SKILL.md", in: box.library.root)
        #expect(try #require(box.library.load().first { $0.id == "mine" }).isLocal)
    }

    @Test func savesOnlySafely() async throws {
        let box = try await Sandbox()
        let original = "---\ndescription: Mine\n---\n"
        try box.write(original, to: "mine/SKILL.md", in: box.library.root)
        let skills = try box.library.load()
        let mine = try #require(skills.first { $0.id == "mine" }), linked = skills[1]
        let file = try #require(mine.mainFile)
        try box.library.save("---\ndescription: New\n---\n", replacing: original, to: file, in: mine)
        #expect(try box.library.load().first { $0.id == "mine" }?.summary == "New")
        #expect(throws: SkillError.changedOnDisk) {
            try box.library.save("late", replacing: original, to: file, in: mine)
        }
        #expect(throws: SkillError.notEditable) {
            try box.library.save("x", replacing: "", to: linked.files[0], in: linked)
        }
    }

    @Test func savingKeepsAScriptRunnable() async throws {
        let box = try await Sandbox()
        try box.write("---\ndescription: Mine\n---\n", to: "mine/SKILL.md", in: box.library.root)
        try box.write("echo one", to: "mine/run.sh", in: box.library.root)
        let mine = try #require(box.library.load().first { $0.id == "mine" })
        let script = try #require(mine.files.first { $0.path == "run.sh" })
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.url.path)
        try box.library.save("echo two", replacing: "echo one", to: script, in: mine)
        #expect(FileManager.default.isExecutableFile(atPath: script.url.path))
    }

    @Test func readsHeaders() throws {
        let header = try #require(Frontmatter("---\nname: a\ndescription: >\n  Two\n  lines\nlist:\n  - x\n---\nBody"))
        #expect(header.fields["description"] == "Two lines")
        #expect(header.body == "Body")
        #expect(Frontmatter("---\ndescription: \"Say \\\"hi\\\": now\"\n---\n")?.fields["description"] == "Say \"hi\": now")
        #expect(Frontmatter("# Title") == nil)
    }

    @Test func parsesMarkdown() {
        let text = """
            # Title
            Some text
            that wraps

            - One
              more
              - Nested
            1. First

            | A | B |
            |---|---|
            | `x|y` | z \\| w |

            ```swift
            let a = 1

            # not a heading
            ```
            > Quote
            > goes on
            ---
            """
        #expect(MarkdownBlock.parse(text) == [
            .heading(level: 1, "Title"), .paragraph("Some text that wraps"),
            .item(marker: "•", depth: 0, "One more"), .item(marker: "•", depth: 1, "Nested"),
            .item(marker: "1.", depth: 0, "First"),
            .table(header: ["A", "B"], rows: [["`x|y`", "z | w"]]),
            .code("let a = 1\n\n# not a heading"), .quote("Quote goes on"), .rule,
        ])
    }
}
