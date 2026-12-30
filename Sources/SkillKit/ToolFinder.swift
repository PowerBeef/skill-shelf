import Foundation

/// Finds command line tools. An app opened from Finder doesn't know the folders that a terminal does.
struct ToolFinder: Sendable {
    /// Where installers put commands, most likely first. Only folders that exist.
    let folders: [URL]

    init(user: URL = .homeDirectory, path: String? = ProcessInfo.processInfo.environment["PATH"], shared: Bool = true) {
        let inherited = Self.split(path).filter { !Self.system.contains($0.path) }
        let personal = [
            ".local/bin", ".claude/local", ".claude/local/node_modules/.bin", ".npm-global/bin", ".volta/bin", ".bun/bin",
            "Library/pnpm", ".local/share/pnpm", ".asdf/shims", ".local/share/mise/shims", "n/bin", ".nix-profile/bin",
        ].map { user.appending(path: $0) }
        let everyone = !shared ? [] : [
            "/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", "/run/current-system/sw/bin",
        ].map { URL(filePath: $0) }
        // Node version managers keep one folder per version.
        let versions = [
            (".nvm/versions/node", "bin"), (".local/share/fnm/node-versions", "installation/bin"),
            ("Library/Application Support/fnm/node-versions", "installation/bin"),
        ].flatMap { parent, child in
            let names = (try? FileManager.default.contentsOfDirectory(atPath: user.appending(path: parent).path)) ?? []
            return names.sorted { $0.compare($1, options: .numeric) == .orderedDescending }
                .map { user.appending(path: "\(parent)/\($0)/\(child)") }
        }
        self.init(folders: inherited + personal + everyone + versions)
    }

    init(folders: [URL]) {
        var seen: Set<String> = []
        self.folders = folders.filter { folder in
            var isDirectory: ObjCBool = false
            return seen.insert(folder.path).inserted
                && FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory) && isDirectory.boolValue
        }
    }

    func all(_ name: String) -> [URL] {
        folders.map { $0.appending(path: name) }.filter { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// A search path for `tool`, so that it finds its own helpers, such as Node next to a script.
    func searchPath(for tool: URL) -> String {
        ([tool.deletingLastPathComponent()] + folders).map(\.path).joined(separator: ":") + ":" + Self.system.joined(separator: ":")
    }

    private static let system = ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]

    private static func split(_ path: String?) -> [URL] {
        (path ?? "").split(separator: ":").filter { $0.hasPrefix("/") }.map { URL(filePath: String($0)) }
    }

    /// Asks the person's own shell which folders it knows. Slow and unpredictable, so only a last resort.
    static func fromLoginShell(_ shell: URL? = nil) async -> ToolFinder? {
        let known = getpwuid(getuid()).flatMap { $0.pointee.pw_shell }.map { String(cString: $0) }
        let shell = shell ?? URL(filePath: known ?? "/bin/zsh")
        // A file instead of a pipe: a profile may print anything, or leave something running.
        let answer = FileManager.default.temporaryDirectory.appending(path: "skill-shelf-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: answer) }
        _ = try? await Tool.run(
            shell, ["-ilc", "/usr/bin/printenv PATH > \"$SKILL_SHELF_ANSWER\""], in: .homeDirectory,
            environment: ["SKILL_SHELF_ANSWER": answer.path], timeout: 8, discardsOutput: true)
        guard let path = try? String(contentsOf: answer, encoding: .utf8) else { return nil }
        return ToolFinder(folders: split(path.trimmingCharacters(in: .whitespacesAndNewlines)).filter { !system.contains($0.path) })
    }
}
