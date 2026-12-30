import Foundation

public enum SkillInstallError: LocalizedError, Equatable {
    case nothingFound
    case nothingAtPath(String)
    case tooBig
    case unreadableArchive
    case notASkill
    case blocked(String, String)
    case changed

    public var errorDescription: String? {
        switch self {
        case .nothingFound: "There are no skills here. A skill is a folder with a SKILL.md file in it."
        case .nothingAtPath(let path): "There is no skill in “\(path)”. Try the address of the repository’s main page."
        case .tooBig: "This folder is too big to look through. Choose the skill’s own folder."
        case .unreadableArchive: "This file couldn’t be unpacked."
        case .notASkill: "Choose a skill’s folder, its SKILL.md, or a .skill or .zip file."
        case .blocked(let name, let reason): "“\(name)” wasn’t added. \(reason)"
        case .changed: "This skill changed since it was opened here. Check for updates, then try again."
        }
    }
}

/// What removing a skill does.
public struct SkillRemoval: Identifiable, Sendable {
    enum Effect: Equatable, Sendable {
        /// The skill's own folder goes to the Trash.
        case trashFolder
        /// Only the link goes. What it leads to stays.
        case unlink
        /// The link goes, and the download it came from goes to the Trash, because nothing here uses it any more.
        case unlinkAndTrash(checkout: URL)
    }

    public let skill: Skill
    let effect: Effect
    public var id: Skill.ID { skill.id }

    public var explanation: String {
        switch effect {
        case .trashFolder: "Its folder moves to the Trash, so you can still put it back."
        case .unlink where skill.issue == .brokenLink: "The folder it links to is already gone."
        case .unlink: "Claude stops seeing it. The original stays in \((skill.folder.path as NSString).abbreviatingWithTildeInPath)."
        case .unlinkAndTrash: "Claude stops seeing it, and its download moves to the Trash. You can add it again from its repository."
        }
    }
}

/// Adds skills to the skills folder and takes them out again.
public struct SkillInstaller: Sendable {
    let home: ClaudeHome
    let trash: @Sendable (URL) throws -> Void

    public init(home: ClaudeHome) {
        self.init(home: home) { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    }

    init(home: ClaudeHome, trash: @escaping @Sendable (URL) throws -> Void) {
        self.home = home
        self.trash = trash
    }

    private var library: URL { home.library.root }
    /// Downloads live here, and the skills folder holds links to them. That keeps each one updatable.
    var downloads: URL { home.folder.appending(path: "skill-sources", directoryHint: .isDirectory) }

    // MARK: Looking

    /// Downloads a repository to a temporary folder, or uses the copy that is already here.
    public func open(_ address: SkillAddress) async throws -> SkillPackage {
        if let checkout = await existingCheckout(of: address) {
            return try package(name: address.name, root: checkout, origin: .checkout, path: address.path)
        }
        let staging = try makeStaging()
        do {
            let root = staging.appending(path: "repository", directoryHint: .isDirectory)
            _ = try await Git.run(
                ["clone", "--quiet", "--depth", "1", "--single-branch", "--no-tags", "--origin", "origin"]
                    + (address.branch.map { ["--branch", $0] } ?? []) + ["--", address.remote, root.path],
                in: staging, timeout: 180)
            return try package(name: address.name, root: root, origin: .download(staging: staging), path: address.path)
        } catch {
            try? FileManager.default.removeItem(at: staging)
            throw error
        }
    }

    /// Opens a folder, a `.skill` or `.zip` file, or a single `SKILL.md`.
    public func open(_ file: URL) async throws -> SkillPackage {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: file.path, isDirectory: &isDirectory) else { throw SkillInstallError.notASkill }
        let name = file.deletingPathExtension().lastPathComponent
        if isDirectory.boolValue {
            let folder = file.resolvingSymlinksInPath()
            if [URL.homeDirectory.path, "/"].contains(folder.path) { throw SkillInstallError.tooBig }
            let repository = Repository.containing(folder, skillsRoot: library)
            return try package(name: file.lastPathComponent, root: folder, origin: .folder(isInRepository: repository != nil))
        }

        let staging = try makeStaging()
        do {
            switch file.pathExtension.lowercased() {
            case "skill", "zip":
                let output = try await Tool.run(
                    URL(filePath: "/usr/bin/ditto"), ["-x", "-k", "--", file.path, staging.path], in: staging, timeout: 60)
                guard output.succeeded else { throw SkillInstallError.unreadableArchive }
            case "md" where file.lastPathComponent == "SKILL.md":
                // Only the file itself. The folder around it could be the whole Downloads folder.
                try FileManager.default.copyItem(at: file, to: staging.appending(path: "SKILL.md"))
            default:
                throw SkillInstallError.notASkill
            }
            return try package(name: name == "SKILL" ? "new-skill" : name, root: staging, origin: .archive(staging: staging))
        } catch {
            try? FileManager.default.removeItem(at: staging)
            throw error
        }
    }

    /// Throws away what was downloaded or unpacked but not added.
    public func discard(_ package: SkillPackage) {
        switch package.origin {
        case .download(let staging), .archive(let staging): try? FileManager.default.removeItem(at: staging)
        case .checkout, .folder: break
        }
    }

    private func package(name: String, root: URL, origin: SkillPackage.Origin, path: String? = nil) throws -> SkillPackage {
        let willCopy = switch origin { case .folder, .archive: true; case .download, .checkout: false }
        let short = name.split(separator: "/").last.map(String.init) ?? name
        let skills = try SkillSearch(root: root, packageName: short, library: library, willCopy: willCopy).run(at: path)
        guard !skills.isEmpty else { throw path.map(SkillInstallError.nothingAtPath) ?? .nothingFound }
        let files = FileManager.default
        return SkillPackage(
            name: name, skills: skills,
            isPlugin: ["plugin.json", "marketplace.json"].contains {
                files.fileExists(atPath: root.appending(path: ".claude-plugin/\($0)").path)
            },
            root: root, origin: origin)
    }

    private func makeStaging() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "skill-shelf-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.resolvingSymlinksInPath()
    }

    private func existingCheckout(of address: SkillAddress) async -> URL? {
        let folders = (try? FileManager.default.contentsOfDirectory(
            at: downloads, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        for folder in folders where FileManager.default.fileExists(atPath: folder.appending(path: ".git").path) {
            guard let remote = try? await Git.run(["remote", "get-url", "origin"], in: folder), address.isSameRepository(as: remote.trimmed)
            else { continue }
            if let branch = address.branch {
                let current = try? await Git.run(["branch", "--show-current"], in: folder)
                guard current?.trimmed == branch else { continue }
            }
            return folder.resolvingSymlinksInPath()
        }
        return nil
    }

    // MARK: Adding

    /// Adds all of the skills or, if one fails, none.
    @discardableResult
    public func add(_ skills: [FoundSkill], from package: SkillPackage, linking: Bool = false) throws -> [Skill.ID] {
        let files = FileManager.default
        try files.createDirectory(at: library, withIntermediateDirectories: true)
        for skill in skills {
            if let reason = skill.blocker ?? SkillName.blocker(for: skill.name, in: library) {
                throw SkillInstallError.blocked(skill.name, reason)
            }
        }
        var root = package.root
        var links = linking && package.isFolder
        if case .checkout = package.origin { links = true }
        if case .download = package.origin {
            links = true
            root = try freeDownloadFolder(for: package.name)
            try files.moveItem(at: package.root, to: root)
        }

        var added: [URL] = []
        do {
            for skill in skills {
                let source = skill.id == "." ? root : root.appending(path: skill.id, directoryHint: .isDirectory)
                let entry = library.appending(path: skill.name)
                if links {
                    try files.createSymbolicLink(at: entry, withDestinationURL: source)
                } else {
                    // Claude Code watches this folder, so the copy only gets its name once it is complete.
                    let partial = library.appending(path: ".adding-\(UUID().uuidString)", directoryHint: .isDirectory)
                    defer { try? files.removeItem(at: partial) }
                    try files.copyItem(at: source, to: partial)
                    try? files.removeItem(at: partial.appending(path: ".git"))
                    try files.moveItem(at: partial, to: entry)
                }
                added.append(entry)
            }
        } catch {
            for entry in added { try? files.removeItem(at: entry) }
            if root != package.root { try? files.moveItem(at: root, to: package.root) }
            throw error
        }
        discard(package)
        // A switch left over from an earlier skill with the same name would hide this one.
        for skill in skills { try? home.settings.set(.on, for: skill.name) }
        return skills.map(\.name)
    }

    /// `skills`, then `anthropics-skills`, then `anthropics-skills-2`.
    private func freeDownloadFolder(for name: String) throws -> URL {
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        let parts = name.split(separator: "/").map(String.init)
        let long = parts.joined(separator: "-")
        for candidate in [parts.last ?? long, long] + (2...99).map({ "\(long)-\($0)" }) {
            let folder = downloads.appending(path: candidate, directoryHint: .isDirectory)
            if !FileManager.default.fileExists(atPath: folder.path) { return folder }
        }
        throw CocoaError(.fileWriteFileExists)
    }

    // MARK: Removing

    public func removal(of skill: Skill, among skills: [Skill]) -> SkillRemoval {
        guard isLink(skill.entry) else { return SkillRemoval(skill: skill, effect: .trashFolder) }
        if let root = skill.repository?.root,
            root.deletingLastPathComponent().path == downloads.resolvingSymlinksInPath().path,
            !skills.contains(where: { $0.id != skill.id && $0.repository == skill.repository }) {
            return SkillRemoval(skill: skill, effect: .unlinkAndTrash(checkout: root))
        }
        return SkillRemoval(skill: skill, effect: .unlink)
    }

    public func remove(_ removal: SkillRemoval) throws {
        let files = FileManager.default, entry = removal.skill.entry
        // What is on disk decides, not what the app remembers. A real folder is never deleted, only moved to the Trash.
        guard isLink(entry) == (removal.effect != .trashFolder),
            entry.deletingLastPathComponent().standardizedFileURL.path == library.standardizedFileURL.path
        else { throw SkillInstallError.changed }
        switch removal.effect {
        case .trashFolder:
            try trash(entry)
        case .unlink:
            try files.removeItem(at: entry)
        case .unlinkAndTrash(let checkout):
            let target = try files.destinationOfSymbolicLink(atPath: entry.path)
            try files.removeItem(at: entry)
            do { try trash(checkout) } catch {
                try? files.createSymbolicLink(atPath: entry.path, withDestinationPath: target)
                throw error
            }
        }
        try? home.settings.set(.on, for: removal.skill.id)
    }

    private func isLink(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeSymbolicLink
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
