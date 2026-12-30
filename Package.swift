// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SkillShelf",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "SkillShelf", targets: ["SkillShelf"])],
    targets: [
        .target(name: "SkillKit"),
        .executableTarget(name: "SkillShelf", dependencies: ["SkillKit"],
            swiftSettings: [.defaultIsolation(MainActor.self)]),
        .testTarget(name: "SkillKitTests", dependencies: ["SkillKit"]),
    ]
)
