import SkillKit
import SwiftUI

struct RootView: View {
    @Environment(ShelfModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 220, ideal: 264, max: 360)
        } detail: {
            if let skill = model.selectedSkill {
                SkillPage(skill: skill).id(skill.id)
            } else if let plugin = model.selectedPlugin {
                PluginPage(plugin: plugin).id(plugin.id)
            } else {
                ShelfPage()
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Skills", systemImage: "plus") { model.startAdding() }
                    .help("Add skills from GitHub or from this Mac (⌘N)")
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Check for Updates", systemImage: "arrow.clockwise") {
                    Task { await model.checkAll() }
                }
                .symbolEffect(.rotate, isActive: model.isBusy)
                .disabled(model.isBusy)
                .help("Check every skill and plugin for updates (⌘R)")
            }
        }
        .sheet(item: $model.draft) { EditorSheet(draft: $0) }
        .sheet(item: $model.adding) { AddSheet(adding: $0) }
        .dropDestination(for: URL.self) { files, _ in
            guard files.count == 1, files[0].isFileURL else { return false }
            model.startAdding(files[0])
            return true
        }
        .confirmationDialog(
            "Remove “\(model.removing?.id ?? "")”?",
            isPresented: Binding(get: { model.removing != nil }, set: { if !$0 { model.removing = nil } }),
            presenting: model.removing
        ) { removal in
            Button("Remove", role: .destructive) { Task { await model.remove(removal) } }
        } message: { removal in
            Text(removal.explanation)
        }
        .alert(
            "The skill wasn’t removed",
            isPresented: Binding(get: { model.removalFailure != nil }, set: { if !$0 { model.dismissRemovalFailure() } })
        ) {
        } message: {
            Text(model.removalFailure ?? "")
        }
        .onChange(of: scenePhase) { _, phase in
            // Pick up skills added or changed elsewhere while this app was in the background.
            if phase == .active, model.hasLoaded, !model.isBusy, model.adding == nil { Task { await model.reload() } }
        }
    }
}

private struct Sidebar: View {
    @Environment(ShelfModel.self) private var model

    var body: some View {
        @Bindable var model = model
        List(selection: $model.selection) {
            Label("Shelf", systemImage: "books.vertical")
                .badge(model.updateCount)
                .tag(ShelfModel.Selection.shelf)
            if !model.visibleSkills.isEmpty {
                Section("Skills") {
                    ForEach(model.visibleSkills) { skill in
                        row(for: skill)
                            .tag(ShelfModel.Selection.skill(skill.id))
                            .contextMenu {
                                AvailabilityPicker(skill: skill).pickerStyle(.menu)
                                Divider()
                                Button("Update") { Task { await model.update(skill) } }
                                    .disabled(model.update(for: skill) == nil || model.isBusy(skill))
                                Button("Show in Finder") { model.showInFinder(skill) }
                                Divider()
                                Button("Remove…", role: .destructive) { model.askToRemove(skill) }
                                    .disabled(model.isBusy(skill))
                            }
                    }
                }
            }
            if !model.visiblePlugins.isEmpty {
                Section("Plugins") {
                    ForEach(model.visiblePlugins) { plugin in
                        row(for: plugin)
                            .tag(ShelfModel.Selection.plugin(plugin.id))
                            .contextMenu {
                                Button(model.isOn(plugin) ? "Turn Off" : "Turn On") {
                                    Task { await model.turn(plugin, on: !model.isOn(plugin)) }
                                }
                                .disabled(!model.canSwitch || model.isBusy(plugin))
                                Divider()
                                Button("Update") { Task { await model.update(plugin) } }
                                    .disabled(!plugin.hasUpdate || !model.busyPlugins.isEmpty)
                                Button("Show in Finder") { model.showInFinder(plugin) }
                            }
                    }
                }
            }
        }
        .searchable(text: $model.search, placement: .sidebar, prompt: "Find a skill or plugin")
        .overlay {
            if !model.search.isEmpty, model.visibleSkills.isEmpty, model.visiblePlugins.isEmpty {
                ContentUnavailableView.search(text: model.search)
            }
        }
    }

    private func row(for skill: Skill) -> some View {
        let availability = model.availability(of: skill)
        return SidebarRow(
            name: skill.id, source: model.sourceName(for: skill), state: availability == .on ? nil : availability.title,
            cloth: Cloth.of(skill, in: model), isListed: availability.isListed && !skill.isTypedOnly, isBusy: model.isBusy(skill),
            needsAttention: skill.issue != nil || model.failure(for: skill) != nil || model.problems[.skill(skill.id)] != nil,
            hasUpdate: model.update(for: skill) != nil)
    }

    private func row(for plugin: Plugin) -> some View {
        let isOn = model.isOn(plugin)
        return SidebarRow(
            name: plugin.name, source: model.sourceName(for: plugin), state: isOn ? nil : "Off",
            cloth: Cloth.of(plugin, in: model), isListed: isOn, isBusy: model.isBusy(plugin),
            needsAttention: model.problems[.plugin(plugin.id)] != nil, hasUpdate: plugin.hasUpdate)
    }
}

private struct SidebarRow: View {
    let name: String
    let source: String
    /// Shown when it isn't simply on.
    let state: LocalizedStringKey?
    let cloth: Cloth
    let isListed: Bool
    let isBusy: Bool
    let needsAttention: Bool
    let hasUpdate: Bool

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(cloth.fill)
                .frame(width: 7, height: 28)
                .opacity(isListed ? 1 : 0.35)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(isListed ? .primary : .secondary)
                HStack(spacing: 4) {
                    if let state {
                        Text(state).fontWeight(.medium).fixedSize()
                        Text(verbatim: "·").accessibilityHidden(true)
                    }
                    Text(source)
                }
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if isBusy {
                ProgressView().controlSize(.mini)
            } else if needsAttention {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .accessibilityLabel("Needs attention")
            } else if hasUpdate {
                Image(systemName: "bookmark.fill")
                    .foregroundStyle(Cloth.ribbon)
                    .accessibilityLabel("Update waiting")
            }
        }
        .padding(.vertical, 2)
        .help(name)
        .accessibilityElement(children: .combine)
    }
}
