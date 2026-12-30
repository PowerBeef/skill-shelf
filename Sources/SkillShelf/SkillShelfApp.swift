import AppKit
import SkillKit
import SwiftUI

@main
struct SkillShelfApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = ShelfModel()

    init() {
        // Curly quotes and long dashes would break the code and headers inside skills.
        for key in [
            "NSAutomaticQuoteSubstitutionEnabled", "NSAutomaticDashSubstitutionEnabled",
            "NSAutomaticTextReplacementEnabled", "NSAutomaticSpellingCorrectionEnabled",
            "NSAutomaticPeriodSubstitutionEnabled", "NSAutomaticCapitalizationEnabled",
        ] { UserDefaults.standard.set(false, forKey: key) }
    }

    var body: some Scene {
        Window("Skill Shelf", id: "main") {
            RootView()
                .environment(model)
                .frame(minWidth: 760, minHeight: 480)
                .task {
                    delegate.model = model
                    await model.checkAll()
                }
        }
        .defaultSize(width: 1080, height: 800)
        .commands {
            SidebarCommands()
            SkillCommands(model: model)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: ShelfModel?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let draft = model?.draft, draft.hasChanges else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Quit without saving \(draft.file.path)?"
        alert.informativeText = "Your changes to \(draft.skill.id) will be lost."
        alert.addButton(withTitle: "Keep Editing")
        alert.addButton(withTitle: "Quit Without Saving").hasDestructiveAction = true
        return alert.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
    }
}

struct SkillCommands: Commands {
    let model: ShelfModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Add Skills…") { model.startAdding() }
                .keyboardShortcut("n")
                .disabled(model.adding != nil)
        }
        CommandGroup(after: .appInfo) {
            if let release = model.newRelease { Link("Get Skill Shelf \(release.version)…", destination: release.page) }
        }
        CommandMenu("Skill") {
            let skill = model.selectedSkill, plugin = model.selectedPlugin
            Button("Show the Shelf") { model.selection = .shelf }
                .keyboardShortcut("0")
            Divider()
            Button("Check for Updates") { Task { await model.checkAll() } }
                .keyboardShortcut("r")
                .disabled(model.isBusy)
            Button(plugin == nil ? "Update This Skill" : "Update This Plugin") {
                Task {
                    if let skill { await model.update(skill) } else if let plugin { await model.update(plugin) }
                }
            }
            .keyboardShortcut("u")
            .disabled(!canUpdate)
            Button("Update All") { Task { await model.updateAll() } }
                .keyboardShortcut("u", modifiers: [.command, .shift])
                .disabled(model.updateCount == 0 || model.isBusy)
            Divider()
            if let skill {
                AvailabilityPicker(skill: skill).environment(model)
            } else {
                Button(plugin.map(model.isOn) ?? true ? "Turn Off This Plugin" : "Turn On This Plugin") {
                    if let plugin { Task { await model.turn(plugin, on: !model.isOn(plugin)) } }
                }
                .disabled(plugin.map(model.isBusy) ?? true || !model.canSwitch)
            }
            Button("Edit SKILL.md…") { if let skill, let file = skill.mainFile { model.edit(file, in: skill) } }
                .keyboardShortcut("e")
                .disabled(skill?.isLocal != true || skill?.mainFile == nil)
            Button("Show in Finder") {
                if let skill { model.showInFinder(skill) } else if let plugin { model.showInFinder(plugin) }
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(skill == nil && plugin == nil)
            Divider()
            Button("Remove This Skill…") { if let skill { model.askToRemove(skill) } }
                .disabled(skill.map(model.isBusy) ?? true)
        }
    }

    private var canUpdate: Bool {
        if let skill = model.selectedSkill { return model.update(for: skill) != nil && !model.isBusy(skill) }
        if let plugin = model.selectedPlugin { return plugin.hasUpdate && model.busyPlugins.isEmpty }
        return false
    }
}
