import SkillKit
import SwiftUI

/// Bookcloth colours. A colour always means one thing: which repository a skill or plugin comes from.
/// `ColorBook` decides which source gets which one.
struct Cloth {
    let fill: Color
    let ink: Color

    /// Uncoloured paper, for skills kept only on this Mac.
    static let paper = Cloth(
        fill: Color(red: 0.90, green: 0.86, blue: 0.78), ink: Color(red: 0.25, green: 0.21, blue: 0.16))

    static let dyes: [Color] = [
        Color(red: 0.13, green: 0.29, blue: 0.45),
        Color(red: 0.56, green: 0.21, blue: 0.19),
        Color(red: 0.16, green: 0.38, blue: 0.30),
        Color(red: 0.58, green: 0.37, blue: 0.10),
        Color(red: 0.38, green: 0.22, blue: 0.41),
        Color(red: 0.10, green: 0.40, blue: 0.44),
        Color(red: 0.33, green: 0.34, blue: 0.38),
        Color(red: 0.36, green: 0.39, blue: 0.16),
        Color(red: 0.58, green: 0.27, blue: 0.36),
    ]

    static func of(_ skill: Skill, in model: ShelfModel) -> Cloth {
        skill.repository.map { dyed(model.colors.numbers[$0.colorKey]) } ?? paper
    }

    static func of(_ plugin: Plugin, in model: ShelfModel) -> Cloth {
        plugin.isLocal ? paper : dyed(model.colors.numbers[plugin.colorKey])
    }

    private static func dyed(_ number: Int?) -> Cloth {
        Cloth(fill: dyes[number ?? 0], ink: Color(red: 0.98, green: 0.95, blue: 0.88))
    }

    static let ribbon = Color(red: 0.88, green: 0.30, blue: 0.16)
}

extension Repository {
    var colorKey: String { root.path }
}

extension Plugin {
    var colorKey: String { "marketplace \(marketplace)" }
}

/// The ribbon that hangs out of a book with an update waiting.
nonisolated struct Ribbon: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - rect.width * 0.45))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}
