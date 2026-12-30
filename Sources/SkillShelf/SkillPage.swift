import SkillKit
import SwiftUI

struct SkillPage: View {
    @Environment(ShelfModel.self) private var model
    @Environment(\.openURL) private var openURL
    let skill: Skill
    @State private var path = "SKILL.md"

    private var file: SkillFile? { skill.files.first { $0.path == path } ?? skill.files.first }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                if let issue = skill.issue { Notice(title: "Claude may miss this skill", message: issue.message) }
                if let failure = model.failure(for: skill) { Notice(title: "Couldn’t update", message: failure) }
                if let problem = model.problems[.skill(skill.id)] { Notice(title: "Couldn’t change the switch", message: problem) }
                if let update = model.update(for: skill) { UpdateCard(skill: skill, update: update) }
                if model.justUpdated.contains(.skill(skill.id)) {
                    Label("Updated. Start a new Claude session to use the latest version.", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
                panel
                if let file {
                    Divider()
                    if skill.files.count > 1 { filePicker(file) }
                    FileView(file: file, modified: skill.modified)
                        .id(file.id)
                }
            }
            .frame(maxWidth: 720, alignment: .leading)
            .padding(.horizontal, 40)
            .padding(.vertical, 28)
            .frame(maxWidth: .infinity)
        }
        .environment(\.openURL, OpenURLAction(handler: open))
        .onOpenURL { _ = open($0) }
        .navigationTitle(skill.id)
        .toolbar {
            ToolbarItemGroup {
                Button("Edit", systemImage: "square.and.pencil") { if let file { model.edit(file, in: skill) } }
                    .disabled(!skill.isLocal || file == nil)
                    .help(skill.isLocal ? "Edit \(file?.path ?? "this file")" : "This skill comes from a repository, so editing it would block updates")
                Button("Show in Finder", systemImage: "folder") { model.showInFinder(skill) }
                    .help("Show in Finder (⇧⌘R)")
                Button("Remove", systemImage: "trash") { model.askToRemove(skill) }
                    .disabled(model.isBusy(skill))
                    .help("Remove this skill")
            }
            ToolbarSpacer(.fixed)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(skill.id)
                .font(.system(.largeTitle, design: .serif, weight: .semibold))
                .textSelection(.enabled)
                .accessibilityAddTraits(.isHeader)
            if !skill.summary.isEmpty {
                Text(skill.summary).font(.title3).foregroundStyle(.secondary).lineSpacing(3).textSelection(.enabled)
            }
            HStack(spacing: 18) {
                let status = model.status(for: skill)
                if let status, let page = status.webPage {
                    Button { openURL(page) } label: { Label(status.name, systemImage: "arrow.up.forward.square") }
                        .buttonStyle(.link)
                        .help(page.absoluteString)
                } else {
                    Label(model.sourceName(for: skill), systemImage: skill.isLocal ? "desktopcomputer" : "arrow.triangle.branch")
                }
                if let status {
                    Label("\(status.isFixed ? "Fixed version" : "Version") from \(status.versionDate.formatted(date: .abbreviated, time: .omitted))", systemImage: "clock")
                        .help(status.isFixed ? "Commit \(status.version). It was added at one version, so it doesn’t get updates." : "Commit \(status.version)")
                } else if let modified = skill.modified {
                    Label("Changed \(modified.formatted(date: .abbreviated, time: .omitted))", systemImage: "clock")
                }
                Label("\(skill.wordCount.formatted()) words", systemImage: "text.alignleft")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.top, 4)
        }
    }

    private var panel: some View {
        SwitchPanel(
            explanation: model.availability(of: skill).explanation(for: skill), cost: Phrase.cost(model.cost(of: skill)),
            use: model.usage.skills.isEmpty ? nil : Phrase.use(model.usage(of: skill)),
            isNew: model.justSwitched.contains(.skill(skill.id))
        ) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Use this skill").font(.headline).accessibilityHidden(true)
                AvailabilityPicker(skill: skill).pickerStyle(.segmented).labelsHidden().fixedSize()
            }
        }
    }

    private func filePicker(_ file: SkillFile) -> some View {
        Picker("File", selection: Binding(get: { file.path }, set: { path = $0 })) {
            ForEach(skill.files) { Text($0.path).tag($0.path) }
        }
        .labelsHidden()
        .fixedSize()
        .accessibilityLabel("File")
    }

    /// Links to the skill's own files open here. Web links open in the browser. Nothing else opens.
    private func open(_ url: URL) -> OpenURLAction.Result {
        if ["https", "http"].contains(url.scheme) { return .systemAction }
        guard let file, let link = SkillLink.path(in: url) else { return .discarded }
        let target = file.url.deletingLastPathComponent().appending(path: link).standardizedFileURL.path
        guard let match = skill.files.first(where: { $0.url.standardizedFileURL.path == target }) else { return .discarded }
        path = match.path
        return .handled
    }
}

private struct UpdateCard: View {
    @Environment(ShelfModel.self) private var model
    let skill: Skill
    let update: PendingUpdate

    var body: some View {
        UpdateBanner(isBusy: model.isBusy(skill)) {
            await model.update(skill)
        } content: {
            Text(title).font(.headline)
            ForEach(update.changes.prefix(5)) { change in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(change.title).lineLimit(2)
                    Spacer(minLength: 8)
                    Text(change.date, format: .dateTime.day().month())
                        .foregroundStyle(.secondary).monospacedDigit()
                }
                .font(.callout)
            }
            if update.changes.count > 5 {
                Text("and \(update.changes.count - 5) more").font(.callout).foregroundStyle(.secondary)
            }
            Text(footnote).font(.callout).foregroundStyle(.secondary)
        }
    }

    private var title: String {
        update.changes.count == 1 ? "One change is waiting" : "\(update.changes.count) changes are waiting"
    }

    private var footnote: String {
        let files = update.files.count == 1 ? "Changes \(update.files[0])." : "Changes \(update.files.count) files."
        let others = model.companions(of: skill).map(\.id)
        return others.isEmpty ? files : files + " Also updates \(others.formatted(.list(type: .and)))."
    }
}

/// What a waiting update brings, with the button that installs it.
struct UpdateBanner<Content: View>: View {
    let isBusy: Bool
    let update: () async -> Void
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Ribbon().fill(Cloth.ribbon).frame(width: 16, height: 40).padding(.leading, 20).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 16)
            HStack(spacing: 10) {
                if isBusy { ProgressView().controlSize(.small) }
                Button("Update") { Task { await update() } }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(isBusy)
            }
            .padding(.vertical, 14)
            .padding(.trailing, 16)
        }
        .background(.quinary, in: .rect(cornerRadius: 12))
    }
}
