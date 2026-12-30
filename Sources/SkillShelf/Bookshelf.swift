import SkillKit
import SwiftUI

/// Something that stands on the shelf: a skill is one book, a plugin is a boxed set.
enum Volume: Identifiable {
    case skill(Skill)
    case plugin(Plugin)

    var id: ShelfModel.Selection {
        switch self {
        case .skill(let skill): .skill(skill.id)
        case .plugin(let plugin): .plugin(plugin.id)
        }
    }

    var name: String {
        switch self {
        case .skill(let skill): skill.id
        case .plugin(let plugin): plugin.name
        }
    }

    /// On a square-root scale, so one huge volume doesn't dwarf the rest.
    var thickness: CGFloat {
        switch self {
        case .skill(let skill): 44 + 52 * min(1, (Double(skill.wordCount) / 20_000).squareRoot())
        case .plugin(let plugin): 58 + 74 * min(1, (Double(plugin.contents.skills.count) / 50).squareRoot())
        }
    }
}

/// Volumes in as many rows as the window needs.
struct Bookshelf: View {
    let volumes: [Volume]
    let width: CGFloat

    private static let gap: CGFloat = 5

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .bottom, spacing: Self.gap) {
                        ForEach(row) { Spine(volume: $0) }
                    }
                    .padding(.horizontal, 18)
                    UnevenRoundedRectangle(bottomLeadingRadius: 4, bottomTrailingRadius: 4)
                        .fill(Color(red: 0.55, green: 0.41, blue: 0.28))
                        .frame(height: 11)
                        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.22)).frame(height: 1) }
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var rows: [[Volume]] {
        var rows: [[Volume]] = [[]]
        var used: CGFloat = 0
        for volume in volumes {
            let needed = volume.thickness + Self.gap
            if used + needed > max(width - 36, 120), !rows[rows.count - 1].isEmpty {
                rows.append([])
                used = 0
            }
            rows[rows.count - 1].append(volume)
            used += needed
        }
        return rows
    }
}

private struct Spine: View {
    @Environment(ShelfModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false
    let volume: Volume

    private static let shape = UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4)

    var body: some View {
        let hasUpdate = hasUpdate, width = volume.thickness
        Button { model.selection = volume.id } label: {
            Self.shape
                .fill(cloth.fill)
                .overlay { face }
                .clipShape(Self.shape)
                .frame(width: width, height: height)
                .saturation(isListed ? 1 : 0.35)
                .opacity(isListed ? 1 : 0.3)
                .overlay { label }
                .overlay(alignment: .topTrailing) {
                    if hasUpdate {
                        Ribbon().fill(Cloth.ribbon)
                            .frame(width: 13, height: 46)
                            .shadow(color: .black.opacity(0.3), radius: 1.5, y: 1)
                            .offset(x: -8, y: -10)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .offset(y: isHovering && !reduceMotion ? -8 : 0)
        .animation(.spring(duration: 0.3), value: isHovering)
        .animation(.spring(duration: 0.4), value: hasUpdate)
        .animation(.spring(duration: 0.4), value: isListed)
        .onHover { isHovering = $0 }
        .help(summary.isEmpty ? volume.name : summary)
        .accessibilityLabel(volume.name)
        .accessibilityValue(value)
    }

    @ViewBuilder private var face: some View {
        switch volume {
        case .skill:
            Self.curve
            VStack { bands; Spacer(); bands }.padding(.vertical, 16)
        case .plugin(let plugin):
            // The spines of the set, held in a case with a paper label.
            HStack(spacing: 1.5) {
                ForEach(0..<min(max(plugin.contents.skills.count, 1), 9), id: \.self) { _ in
                    Rectangle().fill(cloth.fill).overlay { Self.curve }
                }
            }
            .background(.black.opacity(0.45))
            .clipShape(.rect(cornerRadius: 2))
            .padding(.horizontal, 6)
            .padding(.vertical, 9)
        }
    }

    /// The name, which stays readable when the cloth fades. A set has it on a paper label.
    private var label: some View {
        ZStack {
            if isSet {
                RoundedRectangle(cornerRadius: 2)
                    .fill(isListed ? AnyShapeStyle(Color(red: 0.97, green: 0.94, blue: 0.87)) : AnyShapeStyle(.background))
                    .strokeBorder(isListed ? Cloth.paper.ink.opacity(0.3) : .secondary.opacity(0.4), lineWidth: 1)
                    .frame(width: 30, height: height - 76)
            }
            title.foregroundStyle(!isListed ? Color.secondary : isSet ? Cloth.paper.ink : cloth.ink)
        }
    }

    /// The curve of a spine: light from the upper left, shade at both hinges.
    private static let curve = LinearGradient(
        stops: [
            .init(color: .black.opacity(0.22), location: 0), .init(color: .white.opacity(0.14), location: 0.2),
            .init(color: .clear, location: 0.5), .init(color: .black.opacity(0.24), location: 1),
        ], startPoint: .leading, endPoint: .trailing)

    private var title: some View {
        Text(volume.name)
            .font(.system(size: 15, weight: .medium, design: .serif))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: height - (isSet ? 88 : 60))
            .rotationEffect(.degrees(90))
            .fixedSize()
            .frame(width: volume.thickness, height: height)
    }

    private var bands: some View {
        VStack(spacing: 3) {
            Rectangle().frame(height: 2)
            Rectangle().frame(height: 0.75)
        }
        .foregroundStyle(cloth.ink.opacity(0.55))
    }

    /// Slightly different heights, fixed by the name, so the row looks like real books.
    private var height: CGFloat {
        272 + CGFloat(volume.name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 997 } % 5) * 11
    }

    private var isSet: Bool { if case .plugin = volume { true } else { false } }

    private var cloth: Cloth {
        switch volume {
        case .skill(let skill): Cloth.of(skill, in: model)
        case .plugin(let plugin): Cloth.of(plugin, in: model)
        }
    }

    private var hasUpdate: Bool {
        switch volume {
        case .skill(let skill): model.update(for: skill) != nil
        case .plugin(let plugin): plugin.hasUpdate
        }
    }

    /// Whether Claude can pick it.
    private var isListed: Bool {
        switch volume {
        case .skill(let skill): model.availability(of: skill).isListed && !skill.isTypedOnly
        case .plugin(let plugin): model.isOn(plugin)
        }
    }

    private var summary: String {
        switch volume {
        case .skill(let skill): skill.summary
        case .plugin(let plugin): plugin.contents.summary
        }
    }

    private var value: String {
        var parts: [String]
        switch volume {
        case .skill(let skill): parts = [model.sourceName(for: skill), "\(skill.wordCount) words"]
        case .plugin(let plugin): parts = ["Plugin", model.sourceName(for: plugin), "\(plugin.contents.skills.count) skills"]
        }
        if hasUpdate { parts.append("update waiting") }
        if !isListed { parts.append("Claude can’t pick it") }
        return parts.formatted(.list(type: .and, width: .narrow))
    }
}
