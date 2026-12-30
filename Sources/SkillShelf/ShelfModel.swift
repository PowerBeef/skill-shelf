import AppKit
import Observation
import SkillKit

@Observable
final class ShelfModel {
    enum Selection: Hashable {
        case shelf
        case skill(Skill.ID)
        case plugin(Plugin.ID)
    }

    static let gitMissing = GitMissing().localizedDescription

    let home = ClaudeHome.standard
    private(set) var skills: [Skill] = []
    private(set) var plugins: [Plugin] = []
    private(set) var availabilities: [Skill.ID: Availability] = [:]
    private(set) var usage = UsageRecord()
    private(set) var colors = ColorBook(UserDefaults.standard.dictionary(forKey: "SourceColors") as? [String: Int] ?? [:])

    private(set) var statuses: [Repository.ID: RepositoryStatus] = [:]
    private(set) var failures: [Repository.ID: String] = [:]
    private(set) var busy: Set<Repository.ID> = []
    private(set) var busyPlugins: Set<Plugin.ID> = []
    private(set) var isChecking = false
    private(set) var lastChecked: Date?
    private(set) var hasLoaded = false

    private(set) var loadFailure: String?
    private(set) var pluginsFailure: String?
    /// Not a problem: someone may only want to look after their skills.
    private(set) var isClaudeCodeMissing = false
    /// A newer version of this app.
    private(set) var newRelease: AppRelease?
    /// What went wrong with a plugin, or with a skill's switch.
    private(set) var problems: [Selection: String] = [:]

    /// Updated since the last check. Claude sessions already open may still use the old text.
    private(set) var justUpdated: Set<Selection> = []
    /// Switched since the app opened. Sessions already open keep what they started with.
    private(set) var justSwitched: Set<Selection> = []
    /// Added or removed last, in words.
    private(set) var lastChange: String?
    /// Shows a plugin's new position while Claude Code is still saving it.
    private var switching: [Plugin.ID: Bool] = [:]

    var selection: Selection? = .shelf
    var search = ""
    var draft: Draft?
    /// Whatever closes the window, even quitting, throws away a download that wasn't added.
    var adding: Adding? {
        didSet { if oldValue !== adding { oldValue?.startOver() } }
    }
    var removing: SkillRemoval?
    private(set) var removalFailure: String?

    // MARK: What to show

    var visibleSkills: [Skill] { skills.filter { matches($0.id, $0.summary) } }
    var visiblePlugins: [Plugin] {
        plugins.filter { plugin in
            matches(plugin.name, plugin.contents.summary) || plugin.contents.skills.contains { matches($0.name, "") }
        }
    }

    private func matches(_ name: String, _ summary: String) -> Bool {
        let query = search.trimmingCharacters(in: .whitespaces)
        return query.isEmpty || name.localizedStandardContains(query) || summary.localizedStandardContains(query)
    }

    var selectedSkill: Skill? {
        guard case .skill(let id) = selection else { return nil }
        return skills.first { $0.id == id }
    }

    var selectedPlugin: Plugin? {
        guard case .plugin(let id) = selection else { return nil }
        return plugins.first { $0.id == id }
    }

    var repositories: [Repository] {
        Set(skills.compactMap(\.repository)).sorted { $0.root.path < $1.root.path }
    }

    var skillsWithUpdates: [Skill] { skills.filter { update(for: $0) != nil } }
    var pluginsWithUpdates: [Plugin] { plugins.filter(\.hasUpdate) }
    var updateCount: Int { skillsWithUpdates.count + pluginsWithUpdates.count }
    var isBusy: Bool { isChecking || !busy.isEmpty || !busyPlugins.isEmpty }

    func status(for skill: Skill) -> RepositoryStatus? { skill.repository.flatMap { statuses[$0.id] } }
    func update(for skill: Skill) -> PendingUpdate? { status(for: skill)?.updates[skill.id] }
    func failure(for skill: Skill) -> String? { skill.repository.flatMap { failures[$0.id] } }
    func isBusy(_ skill: Skill) -> Bool { skill.repository.map { busy.contains($0.id) } ?? false }
    func isBusy(_ plugin: Plugin) -> Bool { busyPlugins.contains(plugin.id) }

    func sourceName(for skill: Skill) -> String {
        guard let repository = skill.repository else { return "On this Mac" }
        return statuses[repository.id]?.name ?? repository.root.lastPathComponent
    }

    func sourceName(for plugin: Plugin) -> String { plugin.isLocal ? "On this Mac" : plugin.sourceName }

    /// Other skills that come from the same repository, and so change at the same time.
    func companions(of skill: Skill) -> [Skill] {
        guard let repository = skill.repository else { return [] }
        return skills.filter { $0.repository == repository && $0.id != skill.id && update(for: $0) != nil }
    }

    // MARK: Switches, cost and use

    func availability(of skill: Skill) -> Availability { availabilities[skill.id] ?? .on }
    func isOn(_ plugin: Plugin) -> Bool { switching[plugin.id] ?? plugin.isOn }

    func cost(of skill: Skill) -> Int { skill.cost(availability(of: skill)) }
    var skillsCost: Int { skills.reduce(0) { $0 + cost(of: $1) } }
    var pluginsCost: Int { plugins.filter(isOn).reduce(0) { $0 + ($1.contents.tokens ?? 0) } }

    func usage(of skill: Skill) -> SkillUsage? { usage.skills[skill.id] }
    func usage(of skill: PluginSkill, in plugin: Plugin) -> SkillUsage? {
        usage.skills["\(plugin.name):\(skill.name)"]
    }

    // MARK: Loading and updating

    func reload() async {
        let home = home
        let (skills, availabilities, usage) = await Task.detached {
            (Result { try home.library.load() }, Result { try home.settings.availabilities() }, home.usage())
        }.value
        do {
            self.skills = try skills.get()
            loadFailure = nil
            colorSources()
        } catch {
            loadFailure = error.localizedDescription
        }
        // Settings that can't be read count as no switches. Trying to change one says why.
        self.availabilities = (try? availabilities.get()) ?? [:]
        self.usage = usage
        hasLoaded = true
        if case .skill = selection, selectedSkill == nil { selection = .shelf }
        await reloadPlugins()
    }

    private func reloadPlugins() async {
        do {
            plugins = try await tool().plugins(known: plugins)
            colorSources()
            pluginsFailure = nil
            isClaudeCodeMissing = false
        } catch let error as ClaudeToolError where error == .notFound {
            plugins = []
            pluginsFailure = nil
            isClaudeCodeMissing = true
        } catch {
            pluginsFailure = error.localizedDescription
        }
        if case .plugin = selection, selectedPlugin == nil { selection = .shelf }
    }

    private func colorSources() {
        let marketplaces = Set(plugins.filter { !$0.isLocal }.map(\.colorKey)).sorted()
        colors.include(repositories.map(\.colorKey) + marketplaces, colors: Cloth.dyes.count)
        UserDefaults.standard.set(colors.numbers, forKey: "SourceColors")
    }

    /// Looks for the tool each time, because the desktop app replaces it when it updates itself.
    private func tool() async throws -> ClaudeTool { try await ClaudeTool.find(home: home) }

    func checkAll() async {
        guard !isBusy else { return }
        isChecking = true
        defer { isChecking = false }
        justUpdated = []
        lastChange = nil
        await reload()
        async let repositories: Void = run(repositories, Updater.check)
        async let marketplaces: Void = refreshMarketplaces()
        async let release: Void = checkForNewRelease()
        _ = await (repositories, marketplaces, release)
        lastChecked = .now
    }

    private func refreshMarketplaces() async {
        let groups = Dictionary(grouping: plugins.filter { !$0.isLocal }, by: \.marketplace)
        guard !groups.isEmpty, let tool = try? await tool() else { return }
        busyPlugins.formUnion(groups.values.joined().map(\.id))
        // One at a time: they all write to the same list of marketplaces.
        for (marketplace, plugins) in groups.sorted(by: { $0.key < $1.key }) {
            var problem: String?
            do { try await tool.refresh(marketplace: marketplace) } catch { problem = error.localizedDescription }
            for plugin in plugins {
                problems[.plugin(plugin.id)] = problem
                busyPlugins.remove(plugin.id)
            }
        }
        await reloadPlugins()
    }

    func update(_ skill: Skill) async {
        guard let repository = skill.repository else { return }
        await update([repository])
    }

    func update(_ plugin: Plugin) async { await update([plugin]) }

    func updateAll() async {
        let repositories = Set(skillsWithUpdates.compactMap(\.repository)).sorted { $0.root.path < $1.root.path }
        let plugins = pluginsWithUpdates
        if !repositories.isEmpty { await update(repositories) }
        if !plugins.isEmpty { await update(plugins) }
    }

    private func update(_ repositories: [Repository]) async {
        let waiting = Set(skillsWithUpdates.map(\.id))
        await run(repositories, Updater.update)
        await reload()
        justUpdated.formUnion(waiting.subtracting(skillsWithUpdates.map(\.id)).map(Selection.skill))
    }

    private func update(_ plugins: [Plugin]) async {
        guard busyPlugins.isEmpty else { return }
        busyPlugins = Set(plugins.map(\.id))
        for plugin in plugins {
            do {
                try await tool().update(plugin.id)
                problems[.plugin(plugin.id)] = nil
                justUpdated.insert(.plugin(plugin.id))
            } catch {
                problems[.plugin(plugin.id)] = error.localizedDescription
            }
        }
        await reloadPlugins()
        busyPlugins = []
    }

    /// Runs one Git operation per repository, side by side, and never two on the same one.
    private func run(
        _ repositories: [Repository],
        _ operation: @escaping @Sendable (Repository, [Skill]) async throws -> RepositoryStatus
    ) async {
        let free = repositories.filter { !busy.contains($0.id) }
        busy.formUnion(free.map(\.id))
        let skills = skills
        await withTaskGroup(of: (Repository.ID, Result<RepositoryStatus, any Error>).self) { group in
            for repository in free {
                group.addTask {
                    do { return (repository.id, .success(try await operation(repository, skills))) }
                    catch { return (repository.id, .failure(error)) }
                }
            }
            for await (id, result) in group {
                switch result {
                case .success(let status):
                    statuses[id] = status
                    failures[id] = nil
                case .failure(let error):
                    failures[id] = error.localizedDescription
                }
                busy.remove(id)
            }
        }
    }

    /// Asks only when this copy says where its releases are published. A failure can wait until next time.
    private func checkForNewRelease() async {
        let info = Bundle.main.infoDictionary
        guard let repository = info?["SkillShelfRepository"] as? String, !repository.isEmpty,
            let version = info?["CFBundleShortVersionString"] as? String
        else { return }
        if let release = try? await AppRelease.newer(than: version, in: repository) { newRelease = release }
    }

    // MARK: Adding and removing

    func startAdding(_ file: URL? = nil) {
        guard adding == nil, draft == nil else { return }
        let adding = Adding(installer: SkillInstaller(home: home))
        self.adding = adding
        if let file { adding.look(at: file) }
    }

    func stopAdding() { adding = nil }

    func finishAdding() async {
        guard let adding, let package = adding.package else { return }
        let skills = adding.chosenSkills, links = adding.links, installer = adding.installer
        do {
            let added = try await Task.detached { try installer.add(skills, from: package, linking: links) }.value
            self.adding = nil
            lastChange = "Added \(added.formatted(.list(type: .and))). If an open Claude session doesn’t know about \(added.count == 1 ? "it" : "them") yet, start a new one."
            await reload()
            selection = added.count == 1 ? .skill(added[0]) : .shelf
            let new = Set(self.skills.filter { added.contains($0.id) }.compactMap(\.repository)).filter { statuses[$0.id] == nil }
            await run(Array(new), Updater.check)
        } catch {
            adding.fail(error)
        }
    }

    func askToRemove(_ skill: Skill) {
        removalFailure = nil
        removing = SkillInstaller(home: home).removal(of: skill, among: skills)
    }

    func remove(_ removal: SkillRemoval) async {
        let installer = SkillInstaller(home: home)
        do {
            try await Task.detached { try installer.remove(removal) }.value
            lastChange = "Removed \(removal.skill.id)."
            problems[.skill(removal.skill.id)] = nil
            selection = .shelf
        } catch {
            removalFailure = error.localizedDescription
        }
        await reload()
    }

    func dismissRemovalFailure() { removalFailure = nil }

    // MARK: Switching

    /// Two changes to the settings at once could undo each other, so the switches wait their turn.
    var canSwitch: Bool { switching.isEmpty }

    func turn(_ skill: Skill, _ availability: Availability) {
        guard canSwitch, availability != self.availability(of: skill) else { return }
        do {
            try home.settings.set(availability, for: skill.id)
            availabilities[skill.id] = availability
            problems[.skill(skill.id)] = nil
            justSwitched.insert(.skill(skill.id))
        } catch {
            problems[.skill(skill.id)] = error.localizedDescription
        }
    }

    func turn(_ plugin: Plugin, on: Bool) async {
        guard canSwitch, on != plugin.isOn else { return }
        switching[plugin.id] = on
        do {
            try await tool().turn(plugin.id, on: on)
            problems[.plugin(plugin.id)] = nil
            justSwitched.insert(.plugin(plugin.id))
        } catch {
            problems[.plugin(plugin.id)] = error.localizedDescription
        }
        await reloadPlugins()
        switching = [:]
    }

    // MARK: Editing

    func edit(_ file: SkillFile, in skill: Skill) {
        guard skill.isLocal, let text = try? String(contentsOf: file.url, encoding: .utf8) else { return }
        draft = Draft(skill: skill, file: file, original: text)
    }

    func save(_ draft: Draft) async throws {
        try home.library.save(draft.text, replacing: draft.original, to: draft.file, in: draft.skill)
        self.draft = nil
        await reload()
    }

    func showInFinder(_ skill: Skill) {
        NSWorkspace.shared.activateFileViewerSelecting([skill.issue == .brokenLink ? skill.entry : skill.folder])
    }

    func showInFinder(_ plugin: Plugin) { NSWorkspace.shared.activateFileViewerSelecting([plugin.folder]) }
}

/// A file being edited, together with the text it had when it was opened.
@Observable
final class Draft: Identifiable {
    let skill: Skill
    let file: SkillFile
    let original: String
    var text: String

    init(skill: Skill, file: SkillFile, original: String) {
        self.skill = skill
        self.file = file
        self.original = original
        self.text = original
    }

    var hasChanges: Bool { text != original }

    /// Something that would stop Claude from finding the skill.
    var warning: String? {
        guard file.path == "SKILL.md" else { return nil }
        guard let header = Frontmatter(text) else { return Skill.Issue.missingHeader.message }
        return header.fields["description", default: ""].isEmpty ? Skill.Issue.missingDescription.message : nil
    }
}
