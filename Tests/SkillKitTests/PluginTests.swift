import Foundation
import Testing
@testable import SkillKit

/// A configuration folder with a stand-in for the `claude` tool that answers like the real one and logs each call.
private final class Stage {
    let base: URL
    let tool: ClaudeTool
    var log: String { (try? String(contentsOf: base.appending(path: "log"), encoding: .utf8)) ?? "" }

    static let report = """
        demo 1.0.0
          Description: Does demos
          Source: demo@market

        Component inventory
          Skills (3)  first, second, quick
          Agents (2)  helper, first
          Hooks (2)  SessionStart, Stop  (harness-only — no model context cost)
          MCP servers (0)

        Projected token cost
          Always-on:   ~3,867 tok   added to every session

        Per-component (rounded)
          component   always-on  on-invoke
          first            ~100      ~1.5k
          helper            ~90       ~550
          second          ~1.2k        ~6k

          On-invoke cost is paid each time a skill or agent fires.
        """

    init() throws {
        base = URL(filePath: NSTemporaryDirectory()).resolvingSymlinksInPath()
            .appending(path: "skill-shelf-\(UUID().uuidString)", directoryHint: .isDirectory)
        let script = base.appending(path: "claude")
        tool = ClaudeTool(executable: script, home: ClaudeHome(folder: base))
        try write("---\ndescription: The first one\n---\n", to: "installed/skills/first/SKILL.md")
        try write("---\ndescription: A command\n---\n", to: "installed/commands/quick.md")
        try write(#"{"plugins": [{"name": "demo", "version": "0.9", "source": "./here"}, {"name": "far", "version": "9", "source": {"source": "github", "repo": "a/b"}}]}"#,
            to: "market/.claude-plugin/marketplace.json")
        try write(#"{"version": "1.1.0"}"#, to: "market/here/.claude-plugin/plugin.json")
        try write(Self.report, to: "report")
        try write("""
            [{"id": "demo@market", "version": "1.0.0", "scope": "user", "enabled": true, "installPath": "\(base.path)/installed"},
             {"id": "demo@market", "version": "1.0.0", "scope": "project", "enabled": true, "installPath": "x", "projectPath": "/Users/me/Project"},
             {"id": "far@market", "version": "8", "scope": "user", "enabled": false, "installPath": "\(base.path)/installed"},
             {"id": "mine@folder", "version": "1.0.0", "scope": "user", "enabled": true, "installPath": "x", "readFromFolder": "\(base.path)/installed", "folderVersion": "1.2.0"},
             {"id": "core@builtin", "version": "unknown", "scope": "user", "enabled": true}]
            """, to: "list")
        try write(#"[{"name": "market", "source": "github", "repo": "me/demo", "installLocation": "\#(base.path)/market"}, {"name": "folder", "source": "directory", "path": "/x", "installLocation": "/x"}]"#, to: "markets")
        try write(#"{}"#, to: "settings.json")
        try write("""
            #!/bin/sh
            cd "$CLAUDE_CONFIG_DIR"; echo "$*" >> log
            case "$2 $3" in
              "list --json") cat list;;
              "marketplace list") cat markets;;
              "details "*) cat report;;
              "disable demo@market") echo 'Working…'; echo '{"outcome":"ok"}';;
              "enable demo@market") echo '{"outcome":"failed","alreadyInGoalState":true}'; exit 1;;
              *) echo '{"outcome":"failed","message":"Could not resolve host: github.com"}'; echo oops >&2; exit 1;;
            esac
            """, to: "claude")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    }

    deinit { try? FileManager.default.removeItem(at: base) }

    func write(_ text: String, to path: String) throws {
        let url = base.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
}

@Suite struct Plugins {
    @Test func describesWhatIsInstalled() async throws {
        let stage = try Stage()
        let plugins = try await stage.tool.plugins()
        #expect(plugins.map(\.id) == ["demo@market", "far@market", "mine@folder"])

        let demo = plugins[0]
        #expect(demo.name == "demo" && demo.marketplace == "market" && demo.isOn)
        #expect(demo.sourceName == "me/demo" && demo.webPage?.absoluteString == "https://github.com/me/demo")
        #expect(demo.projects == ["Project"])
        #expect(demo.latestVersion == "1.1.0" && demo.hasUpdate, "The manifest wins over the marketplace entry")
        #expect(demo.contents.summary == "Does demos")
        #expect(demo.contents.tokens == 3867 && demo.contents.agentCount == 2 && demo.contents.runsAtSessionStart)
        #expect(demo.contents.skills == [
            PluginSkill(name: "first", summary: "The first one", tokens: 100),
            PluginSkill(name: "second", summary: "", tokens: 1200),
            PluginSkill(name: "quick", summary: "A command", tokens: nil),
        ])

        #expect(!plugins[1].isOn && plugins[1].latestVersion == nil && !plugins[1].hasUpdate, "Kept in another repository")
        #expect(plugins[2].version == "1.2.0" && plugins[2].isLocal && !plugins[2].hasUpdate)
    }

    @Test func asksOnceAboutEachVersion() async throws {
        let stage = try Stage()
        let first = try await stage.tool.plugins()
        let again = try await stage.tool.plugins(known: first)
        #expect(again == first)
        #expect(stage.log.components(separatedBy: "details demo@market").count == 2)
        #expect(stage.log.components(separatedBy: "details mine@folder").count == 3, "A folder can change at any time")
    }

    @Test func switchesAndExplainsFailures() async throws {
        let stage = try Stage()
        try await stage.tool.turn("demo@market", on: false)
        #expect(stage.log.contains("plugin disable demo@market --scope user --json"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: stage.tool.home.settings.backups.path).count == 1)
        try await stage.tool.turn("demo@market", on: true)
        let error = await #expect(throws: GitError.self) { try await stage.tool.update("demo@market") }
        #expect(error?.localizedDescription.contains("internet connection") == true)
    }

    @Test func survivesAReportItCannotRead() {
        let contents = PluginContents(report: "Something new", folder: URL(filePath: "/nowhere"))
        #expect(contents == PluginContents())
    }

    @Test func findsTheNewestCopyInTheDesktopApp() throws {
        let stage = try Stage()
        for (path, version) in [("a/2.1.99/x/claude.app", "2.1.99"), ("a/2.1.358/claude.app", "2.1.358"), ("b/claude.app", "2.0.1")] {
            try stage.write("""
                <?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleShortVersionString</key><string>\(version)</string></dict></plist>
                """, to: "\(path)/Contents/Info.plist")
            try stage.write("#!/bin/sh", to: "\(path)/Contents/MacOS/claude")
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o755], ofItemAtPath: stage.base.appending(path: "\(path)/Contents/MacOS/claude").path)
        }
        let found = ClaudeTool.newest(in: ["a", "b", "missing"].map { stage.base.appending(path: $0) })
        #expect(found?.url.path.hasSuffix("a/2.1.358/claude.app/Contents/MacOS/claude") == true)
    }
}
