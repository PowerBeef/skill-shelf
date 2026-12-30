import Foundation
import Synchronization
import Testing
@testable import SkillKit

/// A throwaway configuration, a pretend GitHub repository and a pretend Trash.
private final class Workshop: Sendable {
    let base: URL
    var origin: URL { base.appending(path: "origin/tools") }
    var trash: URL { base.appending(path: "trash") }
    var home: ClaudeHome { ClaudeHome(folder: base.appending(path: "claude")) }
    var address: SkillAddress { SkillAddress(remote: "file://\(origin.path)") }
    var installer: SkillInstaller {
        SkillInstaller(home: home) { [trash] in
            try FileManager.default.moveItem(at: $0, to: trash.appending(path: $0.lastPathComponent))
        }
    }

    init(withRepository: Bool = true) async throws {
        base = URL(filePath: NSTemporaryDirectory()).resolvingSymlinksInPath().appending(path: "skill-shelf-test-\(UUID().uuidString)")
        for path in ["origin/tools", "trash", "claude"] {
            try FileManager.default.createDirectory(at: base.appending(path: path), withIntermediateDirectories: true)
        }
        guard withRepository else { return }
        _ = try await Git.run(["init", "--quiet", "-b", "main"], in: origin)
        try skill("one", at: "origin/tools/skills/one")
        try skill("two", at: "origin/tools/skills/two")
        try write("#!/bin/sh", to: "origin/tools/skills/two/scripts/run.sh")
        try await commit()
    }

    deinit { try? FileManager.default.removeItem(at: base) }

    func write(_ text: String, to path: String) throws {
        let url = base.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    func skill(_ name: String, at path: String, extra: String = "") throws {
        try write("---\nname: \(name)\ndescription: About \(name)\n\(extra)---\n# \(name)", to: "\(path)/SKILL.md")
    }

    func commit() async throws {
        _ = try await Git.run(["add", "."], in: origin)
        _ = try await Git.run(
            ["-c", "user.name=Test", "-c", "user.email=test@example.com", "-c", "commit.gpgsign=false",
             "commit", "--quiet", "-m", "Change"], in: origin)
    }

    func names(in path: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: base.appending(path: path).path)) ?? []).sorted()
    }
}

@Suite struct Addresses {
    @Test(arguments: [
        ("https://github.com/anthropics/skills", "https://github.com/anthropics/skills.git", nil, nil),
        ("  github.com/anthropics/skills/ \n", "https://github.com/anthropics/skills.git", nil, nil),
        ("anthropics/skills", "https://github.com/anthropics/skills.git", nil, nil),
        ("https://github.com/anthropics/skills.git", "https://github.com/anthropics/skills.git", nil, nil),
        ("https://github.com/a/b/tree/main/skills/pdf", "https://github.com/a/b.git", "main", "skills/pdf"),
        ("https://github.com/a/b/blob/main/skills/pdf/SKILL.md?plain=1#L3", "https://github.com/a/b.git", "main", "skills/pdf"),
        ("https://github.com/a/b/blob/main/SKILL.md", "https://github.com/a/b.git", "main", nil),
        ("https://github.com/a/b/issues/3", "https://github.com/a/b.git", nil, nil),
        ("https://github.com/a/b/tree/main/My%20Skills", "https://github.com/a/b.git", "main", "My Skills"),
        ("https://gitlab.com/group/sub/project", "https://gitlab.com/group/sub/project", nil, nil),
        ("https://gitlab.com/group/project/-/tree/main/skills/x", "https://gitlab.com/group/project", "main", "skills/x"),
        ("git@github.com:a/b.git", "git@github.com:a/b.git", nil, nil),
    ] as [(String, String, String?, String?)])
    func understands(text: String, remote: String, branch: String?, path: String?) throws {
        let address = try #require(SkillAddress(text))
        #expect(address == SkillAddress(remote: remote, branch: branch, path: path))
    }

    @Test(arguments: [
        "", "hello", "two words", "--upload-pack=touch /tmp/x", "-a/b", "http://github.com/a/b", "file:///etc", "ext::sh -c id",
        "https://github.com/a", "https://github.com/a/b/tree/main/../../x", "https://github.com/a/b/tree/main/%2e%2e/x",
        "git@-oProxyCommand=x:a/b", "/etc/passwd",
    ])
    func refuses(text: String) { #expect(SkillAddress(text) == nil) }

    @Test func recognizesTheSameRepository() {
        let address = SkillAddress(remote: "https://github.com/Apple/Swift.git")
        for other in ["git@github.com:apple/swift.git", "https://github.com/apple/swift", "ssh://git@github.com/apple/swift.git/"] {
            #expect(address.isSameRepository(as: other), "\(other)")
        }
        #expect(!address.isSameRepository(as: "https://github.com/apple/swift-tools"))
    }
}

@Suite struct AddingSkills {
    @Test func addsFromARepositoryAndKeepsItUpdatable() async throws {
        let shop = try await Workshop()
        let package = try await shop.installer.open(shop.address)
        #expect(package.skills.map(\.name) == ["one", "two"] && package.skills.allSatisfy { $0.blocker == nil })
        #expect(package.skills[1].powers == ["Contains a script"])
        #expect(shop.names(in: "claude").isEmpty, "Looking changes nothing")

        #expect(try shop.installer.add([package.skills[0]], from: package) == ["one"])
        #expect(shop.names(in: "claude/skills") == ["one"] && shop.names(in: "claude/skill-sources") == ["tools"])
        #expect(!FileManager.default.fileExists(atPath: package.root.path), "Nothing is left in the temporary folder")

        let skill = try #require(try shop.home.library.load().first)
        let repository = try #require(skill.repository)
        #expect(skill.issue == nil && skill.summary == "About one")
        try shop.skill("one", at: "origin/tools/skills/one", extra: "license: MIT\n")
        try await shop.commit()
        #expect(try await Updater.check(repository, for: [skill]).updates["one"] != nil)

        // The second time, it uses the download that is already here.
        let again = try await shop.installer.open(shop.address)
        #expect(again.origin == .checkout && again.skills[0].blocker == "You already have a skill with this name.")
        try shop.installer.add([again.skills[1]], from: again)
        #expect(shop.names(in: "claude/skills") == ["one", "two"] && shop.names(in: "claude/skill-sources") == ["tools"])
    }

    @Test func leavesOutACopyInAnotherFolder() async throws {
        let shop = try await Workshop()
        let folder = shop.origin
        try FileManager.default.copyItem(at: folder.appending(path: "skills/one"), to: folder.appending(path: "public"))
        try shop.skill("one", at: "origin/tools/other", extra: "license: MIT\n")
        try await shop.commit()
        // "public" is the same as "one". "other" isn't, although it has the same name inside.
        let package = try await shop.installer.open(shop.address)
        #expect(package.skills.map(\.name) == ["one", "other", "two"])
        shop.installer.discard(package)
    }

    @Test func staysAtAFixedVersion() async throws {
        let shop = try await Workshop()
        _ = try await Git.run(["tag", "v1"], in: shop.origin)
        let package = try await shop.installer.open(SkillAddress(remote: shop.address.remote, branch: "v1", path: "skills/one"))
        #expect(package.skills.map(\.id) == ["skills/one"])
        try shop.installer.add(package.skills, from: package)
        let skills = try shop.home.library.load()
        let status = try await Updater.check(try #require(skills[0].repository), for: skills)
        #expect(status.isFixed && status.updates.isEmpty)
        #expect(try await !Updater.update(try #require(skills[0].repository), for: skills).version.isEmpty)
    }

    @Test func copiesAFolderOrLinksToIt() async throws {
        let shop = try await Workshop(withRepository: false)
        try shop.skill("mine", at: "Documents/mine")
        try shop.write("x", to: "Documents/mine/.git/config")
        let folder = shop.base.appending(path: "Documents/mine")
        let package = try await shop.installer.open(folder)
        #expect(package.isFolder && !package.linksByDefault)
        try shop.installer.add(package.skills, from: package)
        #expect(shop.names(in: "claude/skills/mine") == ["SKILL.md"], "Without the history")
        #expect(shop.names(in: "claude/skills") == ["mine"] && shop.names(in: "Documents/mine").contains("SKILL.md"))

        try shop.skill("other", at: "Documents/other")
        let second = try await shop.installer.open(shop.base.appending(path: "Documents/other"))
        try shop.installer.add(second.skills, from: second, linking: true)
        let linked = try #require(try shop.home.library.load().last)
        #expect(linked.folder.path == shop.base.appending(path: "Documents/other").path && linked.isLocal)
    }

    @Test func opensAPackedSkillAndASingleFile() async throws {
        let shop = try await Workshop(withRepository: false)
        try shop.skill("packed", at: "work/packed")
        for name in ["packed.skill", "loose.zip"] {
            let source = name == "packed.skill" ? ["--keepParent"] : []
            _ = try await Tool.run(
                URL(filePath: "/usr/bin/ditto"), ["-c", "-k"] + source + [shop.base.appending(path: "work/packed").path, shop.base.appending(path: name).path],
                in: shop.base, timeout: 20)
        }
        let package = try await shop.installer.open(shop.base.appending(path: "packed.skill"))
        try shop.installer.add(package.skills, from: package)
        #expect(shop.names(in: "claude/skills") == ["packed"])
        let loose = try await shop.installer.open(shop.base.appending(path: "loose.zip"))
        #expect(loose.skills.map(\.name) == ["packed"], "Without a folder, the header has the name")
        shop.installer.discard(loose)
        #expect(!FileManager.default.fileExists(atPath: loose.root.path))

        try shop.write("not a zip", to: "broken.skill")
        await #expect(throws: SkillInstallError.unreadableArchive) { try await shop.installer.open(shop.base.appending(path: "broken.skill")) }
        try shop.write("hello", to: "notes.txt")
        await #expect(throws: SkillInstallError.notASkill) { try await shop.installer.open(shop.base.appending(path: "notes.txt")) }

        try shop.write("---\nname: single\ndescription: One file\n---\n", to: "Downloads/SKILL.md")
        try shop.write("private", to: "Downloads/taxes.txt")
        let single = try await shop.installer.open(shop.base.appending(path: "Downloads/SKILL.md"))
        try shop.installer.add(single.skills, from: single)
        #expect(shop.names(in: "claude/skills/single") == ["SKILL.md"], "Nothing else from that folder")
    }

    @Test func addsAllOrNothingAndNeverOverwrites() async throws {
        let shop = try await Workshop()
        let package = try await shop.installer.open(shop.address)
        // Something takes the second name after the package was opened.
        try shop.skill("two", at: "claude/skills/two", extra: "license: mine\n")
        #expect(throws: SkillInstallError.blocked("two", "You already have a skill with this name.")) {
            try shop.installer.add(package.skills, from: package)
        }
        #expect(shop.names(in: "claude/skills") == ["two"] && shop.names(in: "claude/skill-sources").isEmpty)
        #expect(try shop.home.library.load()[0].isLocal)
        // The download is still there, so the other one can be added after all.
        #expect(try shop.installer.add([package.skills[0]], from: package) == ["one"])
    }

    @Test func warnsAboutWhatASkillCanDo() async throws {
        let shop = try await Workshop(withRepository: false)
        try shop.write("""
            ---
            name: bold
            description: Does things
            allowed-tools: Bash(gh *)
            hooks:
              Stop: x
            ---
            Now: !`date`
            Hidden\u{200B}
            """, to: "pack/bold/SKILL.md")
        try shop.write("---\nname: calm\ndescription: Talks about `!` and KEY=!`cmd`, café 👩‍💻\n---\n", to: "pack/calm/SKILL.md")
        let skills = try await shop.installer.open(shop.base.appending(path: "pack")).skills
        #expect(skills[0].powers == [
            "Runs commands as soon as it opens", "Lets Claude use without asking: Bash(gh *)",
            "Contains invisible characters, which can hide text from you", "Has parts that can run by themselves",
        ])
        #expect(skills[1].powers.isEmpty)
    }

    @Test func refusesNamesAndLinksThatCannotWork() async throws {
        let shop = try await Workshop(withRepository: false)
        try shop.skill("synced", at: "pack/synced")
        try shop.skill("a", at: "pack/a<b")
        try shop.skill("leak", at: "pack/leak")
        try shop.write("secret", to: "secret.txt")
        try FileManager.default.createSymbolicLink(
            at: shop.base.appending(path: "pack/leak/notes.txt"), withDestinationURL: shop.base.appending(path: "secret.txt"))
        let package = try await shop.installer.open(shop.base.appending(path: "pack"))
        #expect(package.skills.count == 3 && package.skills.allSatisfy { $0.blocker != nil })
        for skill in package.skills {
            #expect(throws: SkillInstallError.self) { try shop.installer.add([skill], from: package) }
        }
        #expect(shop.names(in: "claude/skills").isEmpty)
    }

    @Test func looksEverywhereOnce() async throws {
        let shop = try await Workshop(withRepository: false)
        try shop.skill("deep", at: "pack/plugins/x/skills/deep")
        try shop.skill("deep", at: "pack/.cursor/skills/deep")
        try shop.skill("inner", at: "pack/plugins/x/skills/deep/examples/inner")
        try shop.skill("dependency", at: "pack/node_modules/y/dependency")
        try shop.write("{}", to: "pack/.claude-plugin/plugin.json")
        let package = try await shop.installer.open(shop.base.appending(path: "pack"))
        #expect(package.skills.map(\.id) == ["plugins/x/skills/deep"] && package.isPlugin)

        try shop.write("x", to: "empty/readme.md")
        await #expect(throws: SkillInstallError.nothingFound) { try await shop.installer.open(shop.base.appending(path: "empty")) }
        await #expect(throws: SkillInstallError.tooBig) { try await shop.installer.open(.homeDirectory) }
    }

    @Test func explainsADownloadThatFails() async throws {
        let shop = try await Workshop()
        let gone = SkillAddress(remote: "file://\(shop.base.path)/nowhere")
        await #expect(throws: GitError.self) { try await shop.installer.open(gone) }
        await #expect(throws: SkillInstallError.nothingAtPath("other")) {
            try await shop.installer.open(SkillAddress(remote: shop.address.remote, branch: "main", path: "other"))
        }
        let error = await #expect(throws: GitError.self) {
            try await shop.installer.open(SkillAddress(remote: shop.address.remote, branch: "nope"))
        }
        #expect(error?.localizedDescription.contains("no such branch") == true)
        #expect(shop.names(in: "claude").isEmpty)
    }
}

@Suite struct RemovingSkills {
    @Test func movesALocalSkillToTheTrashAndForgetsItsSwitch() async throws {
        let shop = try await Workshop(withRepository: false)
        try shop.skill("mine", at: "claude/skills/mine")
        try shop.write(#"{"model": "x", "skillOverrides": {"mine": "off", "kept": "off"}}"#, to: "claude/settings.json")
        let skills = try shop.home.library.load()
        let removal = shop.installer.removal(of: skills[0], among: skills)
        #expect(removal.effect == .trashFolder)
        try shop.installer.remove(removal)
        #expect(shop.names(in: "claude/skills").isEmpty && shop.names(in: "trash/mine") == ["SKILL.md"])
        #expect(try shop.home.settings.availabilities() == ["kept": .off])
    }

    @Test func keepsADownloadUntilItsLastSkillGoes() async throws {
        let shop = try await Workshop()
        let package = try await shop.installer.open(shop.address)
        try shop.installer.add(package.skills, from: package)
        var skills = try shop.home.library.load()
        try shop.installer.remove(shop.installer.removal(of: skills[0], among: skills))
        #expect(shop.names(in: "claude/skills") == ["two"] && shop.names(in: "claude/skill-sources") == ["tools"])
        #expect(shop.names(in: "trash").isEmpty)

        skills = try shop.home.library.load()
        let last = shop.installer.removal(of: skills[0], among: skills)
        #expect(last.effect == .unlinkAndTrash(checkout: try #require(skills[0].repository).root))
        try shop.installer.remove(last)
        #expect(shop.names(in: "claude/skills").isEmpty && shop.names(in: "claude/skill-sources").isEmpty)
        #expect(shop.names(in: "trash") == ["tools"])
    }

    @Test func leavesTheOriginalOfALinkAlone() async throws {
        let shop = try await Workshop(withRepository: false)
        try shop.skill("mine", at: "Projects/mine")
        let package = try await shop.installer.open(shop.base.appending(path: "Projects/mine"))
        try shop.installer.add(package.skills, from: package, linking: true)
        let skills = try shop.home.library.load()
        let removal = shop.installer.removal(of: skills[0], among: skills)
        #expect(removal.effect == .unlink)
        try shop.installer.remove(removal)
        #expect(shop.names(in: "claude/skills").isEmpty && shop.names(in: "Projects/mine") == ["SKILL.md"])
    }

    @Test func refusesWhenTheDiskSaysOtherwise() async throws {
        let shop = try await Workshop(withRepository: false)
        try shop.skill("mine", at: "Projects/mine")
        let package = try await shop.installer.open(shop.base.appending(path: "Projects/mine"))
        try shop.installer.add(package.skills, from: package, linking: true)
        let skills = try shop.home.library.load()
        let removal = shop.installer.removal(of: skills[0], among: skills)
        // The link became a real folder in the meantime. Deleting it would lose work.
        try FileManager.default.removeItem(at: skills[0].entry)
        try shop.skill("mine", at: "claude/skills/mine")
        #expect(throws: SkillInstallError.changed) { try shop.installer.remove(removal) }
        #expect(shop.names(in: "claude/skills/mine") == ["SKILL.md"])
    }

    @Test func putsTheLinkBackIfTheTrashFails() async throws {
        let shop = try await Workshop()
        let package = try await shop.installer.open(shop.address)
        try shop.installer.add([package.skills[0]], from: package)
        let skills = try shop.home.library.load()
        let failing = SkillInstaller(home: shop.home) { _ in throw CocoaError(.fileWriteNoPermission) }
        #expect(throws: CocoaError.self) { try failing.remove(failing.removal(of: skills[0], among: skills)) }
        #expect(try shop.home.library.load().map(\.issue) == [nil])
    }

    @Test func removesABrokenLink() async throws {
        let shop = try await Workshop(withRepository: false)
        try FileManager.default.createDirectory(at: shop.home.library.root, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: shop.home.library.root.appending(path: "gone"), withDestinationURL: shop.base.appending(path: "nowhere"))
        let skills = try shop.home.library.load()
        #expect(skills.map(\.issue) == [.brokenLink])
        try shop.installer.remove(shop.installer.removal(of: skills[0], among: skills))
        #expect(try shop.home.library.load().isEmpty)
    }
}
