import SkillKit
import SwiftUI

extension Availability {
    var title: LocalizedStringKey {
        switch self {
        case .on: "On"
        case .nameOnly: "Name only"
        case .typedOnly: "When I type it"
        case .off: "Off"
        }
    }

    func explanation(for skill: Skill) -> String {
        if skill.isTypedOnly, self != .off {
            return "The skill’s own header lets only you start it. Type /\(skill.id) to use it."
        }
        return switch self {
        case .on: "Claude picks this skill when it fits your request."
        case .nameOnly: "Claude sees the name but not the description, so it picks this skill less often."
        case .typedOnly: "Claude can’t pick this skill. Type /\(skill.id) to use it."
        case .off: "Hidden from Claude and from the / menu."
        }
    }
}

/// The four-way switch, for the page and for menus.
struct AvailabilityPicker: View {
    @Environment(ShelfModel.self) private var model
    let skill: Skill

    var body: some View {
        Picker("Use this skill", selection: Binding(
            get: { model.availability(of: skill) }, set: { model.turn(skill, $0) }
        )) {
            ForEach(Availability.allCases) { Text($0.title).tag($0) }
        }
        .disabled(!model.canSwitch)
    }
}

/// A switch with what it means, what it costs and how often it paid off.
struct SwitchPanel<Control: View>: View {
    let explanation: String
    let cost: String
    let use: String?
    let isNew: Bool
    @ViewBuilder let control: Control

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            control
            Text(explanation).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 18) {
                Label(cost, systemImage: "gauge.with.dots.needle.33percent")
                    .help("What Claude reads about it in every session, even when it isn’t used. This is Claude Code’s own way of estimating.")
                if let use { Label(use, systemImage: "clock.arrow.circlepath") }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            if isNew {
                Label("Saved. New Claude sessions will follow this.", systemImage: "checkmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(.green)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quinary, in: .rect(cornerRadius: 12))
        .animation(.spring(duration: 0.3), value: isNew)
    }
}

enum Phrase {
    static func cost(_ tokens: Int?) -> String {
        guard let tokens else { return "Cost unknown" }
        return tokens == 0 ? "Adds nothing to your sessions" : "Adds about \(rounded(tokens)) tokens to every session"
    }

    /// Estimates don't deserve four exact digits.
    static func rounded(_ tokens: Int) -> String {
        let step = tokens >= 1000 ? 100 : tokens >= 100 ? 10 : 1
        return (Int((Double(tokens) / Double(step)).rounded()) * step).formatted()
    }

    static func use(_ usage: SkillUsage?) -> String {
        usage.map { use(count: $0.count, last: $0.lastUsed) } ?? "Not used yet"
    }

    static func use(count: Int, last: Date) -> String {
        count == 1 ? "Used once, on \(day(last))" : "Used \(count.formatted()) times, last on \(day(last))"
    }

    static func day(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }
}

extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
