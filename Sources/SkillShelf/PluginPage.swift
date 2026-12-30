import SkillKit
import SwiftUI

struct PluginPage: View {
    @Environment(ShelfModel.self) private var model
    @Environment(\.openURL) private var openURL
    let plugin: Plugin

    private var selection: ShelfModel.Selection { .plugin(plugin.id) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                if let problem = model.problems[selection] { Notice(title: "Claude Code couldn’t do that", message: problem) }
                if plugin.hasUpdate { updateCard }
                if model.justUpdated.contains(selection) {
                    Label("Updated. Start a new Claude session to use the latest version.", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
                panel
                if !plugin.contents.skills.isEmpty { skills }
            }
            .frame(maxWidth: 720, alignment: .leading)
            .padding(.horizontal, 40)
            .padding(.vertical, 28)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(plugin.name)
        .toolbar {
            ToolbarItemGroup {
                Button("Show in Finder", systemImage: "folder") { model.showInFinder(plugin) }
                    .help("Show in Finder (⇧⌘R)")
            }
            ToolbarSpacer(.fixed)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(plugin.name)
                .font(.system(.largeTitle, design: .serif, weight: .semibold))
                .textSelection(.enabled)
                .accessibilityAddTraits(.isHeader)
            if !plugin.contents.summary.isEmpty {
                Text(plugin.contents.summary).font(.title3).foregroundStyle(.secondary).lineSpacing(3).textSelection(.enabled)
            }
            HStack(spacing: 18) {
                if let page = plugin.webPage {
                    Button { openURL(page) } label: { Label(plugin.sourceName, systemImage: "arrow.up.forward.square") }
                        .buttonStyle(.link)
                        .help(page.absoluteString)
                } else {
                    Label(model.sourceName(for: plugin), systemImage: "desktopcomputer")
                }
                Label("Version \(plugin.version)", systemImage: "tag")
                if plugin.contents.agentCount > 0 {
                    Label(plugin.contents.agentCount == 1 ? "1 agent" : "\(plugin.contents.agentCount) agents", systemImage: "person.2")
                        .help("Helpers that Claude can send off to do one job")
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.top, 4)
        }
    }

    private var panel: some View {
        SwitchPanel(
            explanation: explanation, cost: Phrase.cost(model.isOn(plugin) ? plugin.contents.tokens : 0), use: use,
            isNew: model.justSwitched.contains(selection)
        ) {
            Toggle("Use this plugin", isOn: Binding(
                get: { model.isOn(plugin) }, set: { on in Task { await model.turn(plugin, on: on) } }
            ))
            .toggleStyle(.switch)
            .font(.headline)
            .disabled(!model.canSwitch || model.isBusy(plugin))
        }
    }

    private var explanation: String {
        var sentences = [
            model.isOn(plugin)
                ? "Claude Code switches a plugin as a whole, so all its skills are on."
                : "All its skills are off. The plugin stays installed, so you can turn it back on at any time."
        ]
        if !plugin.projects.isEmpty {
            sentences.append("\(plugin.projects.formatted(.list(type: .and))) has its own installation, which this doesn’t change.")
        }
        if plugin.contents.runsAtSessionStart, model.isOn(plugin) {
            sentences.append("It also runs when a session starts. Any text it adds then isn’t counted below.")
        }
        return sentences.joined(separator: " ")
    }

    private var used: [(skill: PluginSkill, usage: SkillUsage)] {
        plugin.contents.skills.compactMap { skill in model.usage(of: skill, in: plugin).map { (skill, $0) } }
    }

    private var use: String? {
        if model.usage.skills.isEmpty { return nil }
        if let last = used.map(\.usage.lastUsed).max() {
            return "Skills " + Phrase.use(count: used.reduce(0) { $0 + $1.usage.count }, last: last).lowercasedFirst
        }
        // Some plugins earn their place with tools or hooks instead of skills.
        guard let other = model.usage.plugins[plugin.id], other.count > 0 else { return "Not used yet" }
        return "No skill used yet. Other parts last ran on \(Phrase.day(other.lastUsed))"
    }

    private var updateCard: some View {
        UpdateBanner(isBusy: !model.busyPlugins.isEmpty) {
            await model.update(plugin)
        } content: {
            Text("Version \(plugin.latestVersion ?? "") is waiting").font(.headline)
            Text("You have \(plugin.version).").font(.callout).foregroundStyle(.secondary)
        }
    }

    /// The ones that earned their place first, then the most expensive.
    private var sortedSkills: [PluginSkill] {
        plugin.contents.skills.sorted {
            let (first, second) = (model.usage(of: $0, in: plugin)?.lastUsed, model.usage(of: $1, in: plugin)?.lastUsed)
            if first != second { return first ?? .distantPast > second ?? .distantPast }
            if $0.tokens != $1.tokens { return $0.tokens ?? 0 > $1.tokens ?? 0 }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private var skills: some View {
        VStack(alignment: .leading, spacing: 0) {
            let count = plugin.contents.skills.count
            Text(count == 1 ? "1 skill" : "\(count) skills")
                .font(.system(.title2, design: .serif, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            if !model.usage.skills.isEmpty, count > 1 {
                Text(used.isEmpty ? "None used yet" : "\(used.count) used so far")
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
            }
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(sortedSkills) { skill in
                    Divider()
                    row(skill)
                }
            }
            .padding(.top, 12)
        }
    }

    private func row(_ skill: PluginSkill) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 20) {
            VStack(alignment: .leading, spacing: 3) {
                Text(skill.name).fontWeight(.medium).textSelection(.enabled)
                if !skill.summary.isEmpty {
                    Text(skill.summary).font(.callout).foregroundStyle(.secondary).lineLimit(2).help(skill.summary)
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 3) {
                if let tokens = skill.tokens { Text("\(tokens.formatted()) tokens").monospacedDigit() }
                if let usage = model.usage(of: skill, in: plugin) {
                    Text(usage.count == 1 ? "Used once" : "Used \(usage.count.formatted()) times")
                        .foregroundStyle(.secondary)
                        .help(Phrase.use(usage))
                }
            }
            .font(.callout)
            .fixedSize()
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }
}
