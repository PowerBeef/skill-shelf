import Foundation

public struct ClaudeToolError: LocalizedError, Equatable {
    public let message: String
    public var errorDescription: String? { message }

    public static let notFound = ClaudeToolError(message: "Claude Code isn’t on this Mac, so there are no plugins to show.")
    static let timedOut = ClaudeToolError(message: "Claude Code took too long to answer. Try again in a moment.")
    static func tooOld(_ version: String) -> ClaudeToolError {
        ClaudeToolError(message: "Managing plugins needs Claude Code \(ClaudeTool.oldestVersion) or later, and you have \(version). Update Claude Code, then check again.")
    }
}

/// Manages plugins through the `claude` command line tool, so Claude Code makes every change itself.
public struct ClaudeTool: Sendable {
    /// The first version whose plugin commands all give answers that a program can read.
    static let oldestVersion = "2.1.287"

    let executable: URL
    let home: ClaudeHome
    let searchPath: String?

    init(executable: URL, home: ClaudeHome, searchPath: String? = nil) {
        self.executable = executable
        self.home = home
        self.searchPath = searchPath
    }

    /// Looks for the installed command, then the copy inside the Claude desktop app, then asks the login shell.
    public static func find(home: ClaudeHome) async throws -> ClaudeTool {
        let support = URL.homeDirectory.appending(path: "Library/Application Support/Claude")
        return try await find(
            home: home, finder: ToolFinder(), desktop: ["claude-code", "claude-code-fixed"].map { support.appending(path: $0) },
            askShell: { await shell.answer })
    }

    static func find(
        home: ClaudeHome, finder: ToolFinder, desktop: [URL], askShell: () async -> ToolFinder?
    ) async throws -> ClaudeTool {
        var tooOld: [String] = []
        func usable(in finder: ToolFinder) async -> ClaudeTool? {
            for tool in finder.all("claude") {
                let path = finder.searchPath(for: tool)
                guard let version = await versions.version(of: tool, searchPath: path) else { continue }
                if isRecent(version) { return ClaudeTool(executable: tool, home: home, searchPath: path) }
                tooOld.append(version)
            }
            return nil
        }
        if let tool = await usable(in: finder) { return tool }
        if let copy = newest(in: desktop) {
            if isRecent(copy.version) {
                return ClaudeTool(executable: copy.url, home: home, searchPath: finder.searchPath(for: copy.url))
            }
            tooOld.append(copy.version)
        }
        if tooOld.isEmpty, let shell = await askShell(), let tool = await usable(in: shell) { return tool }
        let newest = tooOld.max { $0.compare($1, options: .numeric) == .orderedAscending }
        throw newest.map(ClaudeToolError.tooOld) ?? .notFound
    }

    private static func isRecent(_ version: String) -> Bool {
        version.compare(oldestVersion, options: .numeric) != .orderedAscending
    }

    private static let shell = Shell()

    /// Starting a login shell can take seconds, so it is asked only once.
    private actor Shell {
        private var question: Task<ToolFinder?, Never>?
        var answer: ToolFinder? {
            get async {
                let question = question ?? Task { await ToolFinder.fromLoginShell() }
                self.question = question
                return await question.value
            }
        }
    }

    private static let versions = Versions()

    /// Asks each tool for its version once, and again after it changes.
    private actor Versions {
        private var known: [String: String] = [:]

        func version(of tool: URL, searchPath: String) async -> String? {
            let real = tool.resolvingSymlinksInPath()
            let changed = try? real.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            let key = "\(real.path) \(changed?.timeIntervalSince1970 ?? 0)"
            if let version = known[key] { return version }
            let output = try? await Tool.run(
                tool, ["--version"], in: FileManager.default.temporaryDirectory, environment: ["PATH": searchPath], timeout: 20)
            guard let output, output.succeeded, let match = output.text.firstMatch(of: /\d+\.\d+\.\d+/) else { return nil }
            known[key] = String(match.0)
            return known[key]
        }
    }

    /// The desktop app keeps each version in its own folder, a few levels down.
    static func newest(in folders: [URL]) -> (url: URL, version: String)? {
        var found: [(url: URL, version: String)] = []
        for folder in folders {
            let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            while let url = walker?.nextObject() as? URL {
                if url.lastPathComponent == "claude.app" {
                    walker?.skipDescendants()
                    let tool = url.appending(path: "Contents/MacOS/claude")
                    let version = Bundle(url: url)?.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
                    if FileManager.default.isExecutableFile(atPath: tool.path) { found.append((tool, version)) }
                } else if (walker?.level ?? 0) >= 4 {
                    walker?.skipDescendants()
                }
            }
        }
        return found.max { $0.version.compare($1.version, options: .numeric) == .orderedAscending }
    }

    // MARK: Reading

    private struct Installed: Decodable {
        let id: String
        let version: String?
        let scope: String?
        let enabled: Bool?
        let installPath: String?
        let projectPath: String?
        let readFromFolder: String?
        let folderVersion: String?
    }

    private struct Source: Decodable {
        let name: String
        let source: String
        let repo: String?
        let url: String?
        let installLocation: String?

        var remote: String? { repo.map { "https://github.com/\($0)" } ?? url }
    }

    /// The plugins installed for every project. `known` saves asking again about versions already seen.
    public func plugins(known: [Plugin] = []) async throws -> [Plugin] {
        async let list = decode([Installed].self, from: run(["list", "--json"]))
        async let marketplaces = decode([Source].self, from: run(["marketplace", "list", "--json"]))
        let (all, sources) = try await (list, marketplaces)

        return try await withThrowingTaskGroup(of: Plugin?.self) { group in
            // A skill folder that doubles as a plugin is already on the shelf as a skill.
            for item in all where item.scope == "user" && !item.id.hasSuffix("@skills-dir") {
                group.addTask {
                    // Plugins built into Claude Code have no folder, and aren't the user's to manage.
                    guard let path = item.readFromFolder ?? item.installPath else { return nil }
                    let folder = URL(filePath: path, directoryHint: .isDirectory)
                    let version = item.folderVersion ?? item.version ?? "unknown"
                    let earlier = known.first { $0.id == item.id && $0.version == version && !$0.isLocal }
                    let name = String(item.id.prefix { $0 != "@" }), market = item.id.drop { $0 != "@" }.dropFirst()
                    let source = sources.first { $0.name == market }
                    let contents: PluginContents = if let earlier { earlier.contents }
                        else { PluginContents(report: try await run(["details", item.id]), folder: folder) }
                    return Plugin(
                        id: item.id, version: version, isOn: item.enabled ?? true, folder: folder,
                        isLocal: item.readFromFolder != nil,
                        sourceName: source?.remote.flatMap(Updater.displayName) ?? String(market),
                        webPage: source?.remote.flatMap(Updater.webPage),
                        latestVersion: source?.installLocation.flatMap {
                            Marketplace.version(of: name, in: URL(filePath: $0, directoryHint: .isDirectory))
                        },
                        projects: all.filter { $0.id == item.id && $0.scope != "user" }
                            .compactMap { $0.projectPath.map { URL(filePath: $0).lastPathComponent } }.sorted(),
                        contents: contents)
                }
            }
            var plugins: [Plugin] = []
            for try await plugin in group { if let plugin { plugins.append(plugin) } }
            return plugins.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
        }
    }

    // MARK: Changing

    /// Downloads the marketplace's current list. Doesn't change any installed plugin.
    public func refresh(marketplace: String) async throws {
        guard await Git.isInstalled else { throw GitMissing() }
        try await change(["marketplace", "update", marketplace, "--json"])
    }

    public func update(_ plugin: Plugin.ID) async throws {
        guard await Git.isInstalled else { throw GitMissing() }
        try await change(["update", plugin, "--scope", "user", "--json"])
    }

    public func turn(_ plugin: Plugin.ID, on: Bool) async throws {
        try home.settings.backUp()
        try await change([on ? "enable" : "disable", plugin, "--scope", "user", "--json"])
    }

    private struct Outcome: Decodable {
        let outcome: String
        let message: String?
        let alreadyInGoalState: Bool?
    }

    private func change(_ arguments: [String]) async throws {
        let output = try await output(of: arguments, timeout: 180)
        // The result is the last line that is JSON. Progress may come before it.
        let result = output.text.split(separator: "\n").reversed().lazy
            .compactMap { try? JSONDecoder().decode(Outcome.self, from: Data($0.utf8)) }.first
        if output.succeeded || result?.outcome == "ok" || result?.alreadyInGoalState == true { return }
        // Most failures come from Git, which already has readable explanations here.
        throw GitError(output: result?.message ?? output.errors, timedOut: false)
    }

    private func run(_ arguments: [String]) async throws -> String {
        let output = try await output(of: arguments, timeout: 45)
        guard output.succeeded else {
            throw ClaudeToolError(message: output.errors.split(separator: "\n").last.map(String.init) ?? "Claude Code stopped without saying why.")
        }
        return output.text
    }

    private func output(of arguments: [String], timeout: TimeInterval) async throws -> Tool.Output {
        // A neutral folder, so the settings of a project can't change the answer.
        let output = try await Tool.run(
            executable, ["plugin"] + arguments, in: FileManager.default.temporaryDirectory,
            environment: home.environment.merging(searchPath.map { ["PATH": $0] } ?? [:]) { $1 }, timeout: timeout)
        if output.timedOut { throw ClaudeToolError.timedOut }
        return output
    }

    private func decode<T: Decodable>(_ type: T.Type, from text: String) throws -> T {
        do { return try JSONDecoder().decode(type, from: Data(text.utf8)) }
        catch { throw ClaudeToolError(message: "Claude Code described your plugins in a way this version of Skill Shelf can’t read.") }
    }
}
