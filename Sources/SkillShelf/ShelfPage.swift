import SkillKit
import SwiftUI

/// THE QUESTION: are my skills up to date, and is each one worth its place?
/// THE METAPHOR: a bookshelf. A skill is a book and a plugin is a boxed set. Thickness is how much is inside,
/// cloth is the source, a ribbon means an update is waiting, and a faded one is put away.
struct ShelfPage: View {
    @Environment(ShelfModel.self) private var model
    @State private var width: CGFloat = 0

    private var isEmpty: Bool { model.skills.isEmpty && model.plugins.isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                if let release = model.newRelease { releaseNotice(release) }
                if !headline.isEmpty { header }
                Group {
                    if !model.skills.isEmpty {
                        section("Skills", cost: model.skillsCost, volumes: model.skills.map(Volume.skill))
                    }
                    if !model.plugins.isEmpty {
                        section("Plugins", cost: model.pluginsCost, volumes: model.plugins.map(Volume.plugin))
                    }
                }
                if !isEmpty { notes }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .padding(.horizontal, 40)
            .padding(.vertical, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .overlay { if model.hasLoaded, !model.isBusy, isEmpty { empty } }
        .navigationTitle("Shelf")
    }

    private func section(_ title: LocalizedStringKey, cost: Int, volumes: [Volume]) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(.title2, design: .serif, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 16)
                Text(Phrase.cost(cost))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .help("What Claude reads about these in every session, even when none is used")
            }
            Bookshelf(volumes: volumes, width: width)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 6) {
                Text(headline)
                    .font(.system(.largeTitle, design: .serif, weight: .semibold))
                    .contentTransition(.numericText())
                    .accessibilityAddTraits(.isHeader)
                if let detail { Text(detail).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 24)
            if model.updateCount > 0 {
                Button("Update All") { Task { await model.updateAll() } }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(model.isBusy)
            }
        }
        .animation(.spring(duration: 0.4), value: headline)
    }

    private func releaseNotice(_ release: AppRelease) -> some View {
        HStack(spacing: 12) {
            Label("Skill Shelf \(release.version) is available", systemImage: "arrow.down.app")
            Link("See What’s New", destination: release.page)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.quinary, in: .rect(cornerRadius: 10))
    }

    private var headline: String {
        let waiting = model.updateCount
        if !model.hasLoaded || (model.lastChecked == nil && model.isBusy) { return "Checking your shelf…" }
        if isEmpty { return "" }
        if waiting > 0 { return waiting == 1 ? "One update is waiting" : "\(waiting) updates are waiting" }
        if !model.failures.isEmpty || !model.problems.isEmpty || model.pluginsFailure != nil { return "Not everything could be checked" }
        if model.skills.contains(where: { $0.issue != nil }) { return "Some skills need attention" }
        return "Everything is up to date"
    }

    private var detail: String? {
        if !model.justUpdated.isEmpty {
            let names = model.skills.filter { model.justUpdated.contains(.skill($0.id)) }.map(\.id)
                + model.plugins.filter { model.justUpdated.contains(.plugin($0.id)) }.map(\.name)
            return "Updated \(names.formatted(.list(type: .and))). Start a new Claude session to use the latest version."
        }
        if let change = model.lastChange { return change }
        guard let checked = model.lastChecked else { return nil }
        return "Checked at \(checked.formatted(date: .omitted, time: .shortened))"
    }

    @ViewBuilder private var notes: some View {
        if !troubles.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(troubles, id: \.message) { trouble in
                    Notice(title: trouble.names.formatted(.list(type: .and)), message: trouble.message)
                    if trouble.message == ShelfModel.gitMissing { GitButton() }
                }
            }
        }
        if model.isClaudeCodeMissing {
            Label("Claude Code isn’t on this Mac, so only skills are shown. Plugins appear once it is.", systemImage: "info.circle")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        Text("Thicker books hold more. Colored cloth shows the repository, plain paper means it’s only on this Mac, a ribbon marks an update, and Claude can’t pick a faded one.")
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: 560, alignment: .leading)
    }

    /// Grouped by message, because one lost connection stops everything at once.
    private var troubles: [(message: String, names: [String])] {
        var found: [(name: String, message: String)] = []
        for repository in model.repositories {
            guard let failure = model.failures[repository.id] else { continue }
            found.append((model.statuses[repository.id]?.name ?? repository.root.lastPathComponent, failure))
        }
        for skill in model.skills {
            if let issue = skill.issue { found.append((skill.id, issue.message)) }
        }
        for plugin in model.plugins {
            if let problem = model.problems[.plugin(plugin.id)] { found.append((plugin.name, problem)) }
        }
        if let failure = model.pluginsFailure { found.append(("Plugins", failure)) }

        var groups: [(message: String, names: [String])] = []
        for (name, message) in found {
            if let index = groups.firstIndex(where: { $0.message == message }) {
                groups[index].names.append(name)
            } else {
                groups.append((message, [name]))
            }
        }
        return groups
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("Your shelf is empty", systemImage: "books.vertical")
        } description: {
            Text(model.loadFailure ?? model.pluginsFailure ?? "Skills teach Claude how to do something your way. Add some from GitHub or from this Mac.")
            if model.isClaudeCodeMissing {
                Text("Claude Code isn’t on this Mac yet. Skills you add now are ready for when it is.")
            }
        } actions: {
            Button("Add Skills…") { model.startAdding() }.buttonStyle(.borderedProminent).controlSize(.large)
        }
    }
}

struct Notice: View {
    let title: String
    let message: String

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium)
                Text(message).foregroundStyle(.secondary).textSelection(.enabled)
            }
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
        .accessibilityElement(children: .combine)
    }
}
