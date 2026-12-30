import SkillKit
import SwiftUI
import UniformTypeIdentifiers

/// Looking for skills to add: first an address or a file, then a choice of what was found there.
@Observable
final class Adding: Identifiable {
    let installer: SkillInstaller
    var text = ""
    private(set) var package: SkillPackage?
    var chosen: Set<FoundSkill.ID> = []
    var reading: FoundSkill.ID?
    /// Keep using the original folder instead of making a copy.
    var links = false
    private(set) var isLooking = false
    private(set) var failure: String?
    private var looking: Task<Void, Never>?

    init(installer: SkillInstaller) { self.installer = installer }

    var chosenSkills: [FoundSkill] { package?.skills.filter { chosen.contains($0.id) } ?? [] }
    var skillToRead: FoundSkill? { package?.skills.first { $0.id == reading } }

    func lookAtText() {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("/") || text.hasPrefix("~") {
            look(at: URL(filePath: (text as NSString).expandingTildeInPath))
        } else if let address = SkillAddress(text) {
            look { try await $0.open(address) }
        } else {
            failure = "That doesn’t look like an address. Paste a link to a GitHub page, or type owner/repository."
        }
    }

    func look(at file: URL) { look { try await $0.open(file) } }

    private func look(_ open: @escaping @Sendable (SkillInstaller) async throws -> SkillPackage) {
        startOver()
        isLooking = true
        looking = Task { [installer] in
            do {
                let found = try await open(installer)
                if Task.isCancelled { installer.discard(found); return }
                show(found)
            } catch {
                if Task.isCancelled { return }
                failure = error.localizedDescription
            }
            isLooking = false
        }
    }

    private func show(_ found: SkillPackage) {
        package = found
        links = found.linksByDefault
        let free = found.skills.filter { $0.blocker == nil }
        chosen = found.skills.count == 1 ? Set(free.map(\.id)) : []
        reading = (free.first ?? found.skills.first)?.id
    }

    func fail(_ error: any Error) { failure = error.localizedDescription }

    /// Also stops a download, and throws away what it brought.
    func startOver() {
        looking?.cancel()
        looking = nil
        if let package { installer.discard(package) }
        package = nil
        chosen = []
        reading = nil
        isLooking = false
        failure = nil
    }
}

struct AddSheet: View {
    @Environment(ShelfModel.self) private var model
    @Bindable var adding: Adding
    @State private var isChoosingFile = false
    @State private var isInstalling = false

    var body: some View {
        VStack(spacing: 0) {
            if let package = adding.package { choice(from: package) } else { start }
        }
        .frame(
            minWidth: adding.package == nil ? 520 : 720, idealWidth: adding.package == nil ? 520 : 860,
            minHeight: adding.package == nil ? nil : 460, idealHeight: adding.package == nil ? nil : 600)
        .presentationPreventsAppTermination(isInstalling)
        .fileImporter(
            isPresented: $isChoosingFile,
            allowedContentTypes: [.folder, .zip, UTType(filenameExtension: "skill"), UTType(filenameExtension: "md")].compactMap(\.self)
        ) { result in
            if let file = try? result.get() { adding.look(at: file) }
        }
    }

    // MARK: Where from

    private var start: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Add Skills").font(.system(.title, design: .serif, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Text("Paste a link to a GitHub page that has skills. They stay linked to it, so you can update them here.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            TextField("Address", text: $adding.text, prompt: Text("https://github.com/owner/repository"))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .onSubmit(look)
                .disabled(adding.isLooking)
            if let failure = adding.failure {
                Notice(title: "Nothing was added", message: failure)
                if failure == ShelfModel.gitMissing { GitButton() }
            }
            HStack(spacing: 12) {
                Button("Choose a File or Folder…") { isChoosingFile = true }.disabled(adding.isLooking)
                Spacer()
                if adding.isLooking { ProgressView().controlSize(.small).accessibilityLabel("Looking for skills") }
                Button("Cancel", role: .cancel) { model.stopAdding() }.keyboardShortcut(.cancelAction)
                Button("Look Inside", action: look)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(adding.isLooking || adding.text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.top, 4)
        }
        .padding(24)
    }

    private func look() { adding.lookAtText() }

    // MARK: Which ones

    @ViewBuilder private func choice(from package: SkillPackage) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(package.name).font(.system(.title2, design: .serif, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Text(package.skills.count == 1 ? "One skill here" : "\(package.skills.count) skills here").foregroundStyle(.secondary)
            }
            Spacer()
            if package.skills.count > 1 {
                let free = Set(package.skills.filter { $0.blocker == nil }.map(\.id))
                Button(adding.chosen == free ? "Select None" : "Select All") { adding.chosen = adding.chosen == free ? [] : free }
                    .disabled(free.isEmpty)
            }
        }
        .padding(20)
        Divider()
        HStack(spacing: 0) {
            List(package.skills, selection: $adding.reading) { FoundRow(skill: $0, chosen: $adding.chosen) }
                .frame(width: 280)
            Divider()
            if let skill = adding.skillToRead {
                Reader(skill: skill).id(skill.id)
            } else {
                Text("Select a skill to read it.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        Divider()
        VStack(alignment: .leading, spacing: 12) {
            if let failure = adding.failure { Notice(title: "Nothing was added", message: failure) }
            if package.isPlugin {
                Label("This repository is also a plugin. Adding skills here leaves out anything else the plugin brings.", systemImage: "shippingbox")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if package.isFolder {
                Picker("Folder", selection: $adding.links) {
                    Text("Copy into Claude’s skills folder").tag(false)
                    Text("Keep using the original folder").tag(true)
                }
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel("Copy or keep the original")
            }
            HStack(spacing: 12) {
                Label("Claude does what a skill says. Add only ones you trust.", systemImage: "hand.raised")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                if isInstalling { ProgressView().controlSize(.small) }
                Button("Back") { adding.startOver() }.disabled(isInstalling)
                Button("Cancel", role: .cancel) { model.stopAdding() }.keyboardShortcut(.cancelAction).disabled(isInstalling)
                Button(adding.chosen.count > 1 ? "Add \(adding.chosen.count) Skills" : "Add Skill") {
                    isInstalling = true
                    Task { await model.finishAdding(); isInstalling = false }
                }
                .buttonStyle(.borderedProminent)
                .disabled(adding.chosen.isEmpty || isInstalling)
            }
        }
        .padding(16)
    }
}

private struct FoundRow: View {
    let skill: FoundSkill
    @Binding var chosen: Set<FoundSkill.ID>

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Toggle(skill.name, isOn: Binding(
                get: { chosen.contains(skill.id) },
                set: { if $0 { chosen.insert(skill.id) } else { chosen.remove(skill.id) } }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(skill.blocker != nil)
            VStack(alignment: .leading, spacing: 2) {
                Text(skill.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(skill.blocker == nil ? .primary : .secondary)
                Text(skill.blocker ?? skill.summary).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 4)
            if !skill.powers.isEmpty {
                Image(systemName: "terminal").foregroundStyle(.secondary)
                    .help(skill.powers.joined(separator: "\n"))
                    .accessibilityLabel(skill.powers.joined(separator: ", "))
            }
        }
        .padding(.vertical, 4)
        .help(skill.name)
    }
}

/// Everything Claude would be told, before it is told.
private struct Reader: View {
    let skill: FoundSkill

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    Text(skill.name).font(.system(.title, design: .serif, weight: .semibold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Show All Files") { NSWorkspace.shared.activateFileViewerSelecting([skill.mainFile.url]) }
                        .help("Show this skill’s files in Finder")
                }
                if !skill.summary.isEmpty { Text(skill.summary).foregroundStyle(.secondary).textSelection(.enabled) }
                if let blocker = skill.blocker { Notice(title: "This one can’t be added", message: blocker) }
                if let issue = skill.issue { Notice(title: "Claude may miss this skill", message: issue.message) }
                if !skill.powers.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(skill.powers, id: \.self) { Label($0, systemImage: "terminal").textSelection(.enabled) }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quinary, in: .rect(cornerRadius: 10))
                }
                Divider()
                FileView(file: skill.mainFile, modified: nil, isExact: true)
            }
            .padding(24)
        }
        .environment(\.openURL, OpenURLAction { ["https", "http"].contains($0.scheme) ? .systemAction : .discarded })
    }
}

/// Opens Apple's own installer. Nothing is installed until the person agrees there.
struct GitButton: View {
    var body: some View {
        Button("Get Apple’s Developer Tools…") { Task { await Git.offerInstallation() } }
            .help("Opens Apple’s installer, which includes Git")
    }
}
