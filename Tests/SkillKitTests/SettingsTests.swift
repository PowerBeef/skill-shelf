import Foundation
import Testing
@testable import SkillKit

/// A throwaway configuration folder.
private final class Home {
    let home: ClaudeHome
    var settings: SettingsFile { home.settings }

    init(_ text: String? = nil) throws {
        let base = URL(filePath: NSTemporaryDirectory()).resolvingSymlinksInPath()
            .appending(path: "skill-shelf-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        home = ClaudeHome(folder: base)
        if let text { try text.write(to: settings.url, atomically: true, encoding: .utf8) }
    }

    deinit { try? FileManager.default.removeItem(at: home.folder) }

    var text: String { get throws { try String(contentsOf: settings.url, encoding: .utf8) } }
    var backups: [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: settings.backups.path).sorted()) ?? []
    }
}

@Suite struct SwitchingSkills {
    /// Odd spacing, an unusual order, escapes and brackets inside strings: all of it has to survive.
    static let original = """
        {
          "zebra": "a \\"quoted\\" } , ] value",   "url":"https:\\/\\/example.com/é",
            "enabledPlugins": { "b@m": true, "a@m": false },
          "list": [1, 2.50, {"x": "}"}],
          "last": null
        }
        """

    @Test func changesNothingElse() throws {
        let home = try Home(Self.original)
        try home.settings.set(.off, for: "one")
        #expect(try home.settings.availabilities() == ["one": .off])
        #expect(try home.text == Self.original.replacing(
            "\"last\": null", with: "\"last\": null,\n  \"skillOverrides\": {\n    \"one\": \"off\"\n  }"))

        try home.settings.set(.nameOnly, for: "two")
        #expect(try home.settings.availabilities() == ["one": .off, "two": .nameOnly])

        try home.settings.set(.on, for: "one")
        try home.settings.set(.on, for: "two")
        #expect(try home.text == Self.original, "Turning everything back on should leave no trace")
    }

    @Test(arguments: [
        #"{"skillOverrides":{"one":"off"},"b":1}"#, #"{"a":1,"skillOverrides":{"one":"off"},"b":1}"#,
        #"{"a":1,"skillOverrides":{"one":"off"}}"#, #"{"skillOverrides":{"one":"off"}}"#,
    ])
    func removesTheEntryWhereverItIs(text: String) throws {
        let home = try Home(text)
        try home.settings.set(.on, for: "one")
        #expect(try home.text == text.replacing(#/"skillOverrides":{"one":"off"},|,?"skillOverrides":{"one":"off"}/#, with: ""))
    }

    @Test(arguments: [nil, "", "{}", "{\n}\n"]) func startsFromNothing(text: String?) throws {
        let home = try Home(text)
        #expect(try home.settings.availabilities().isEmpty)
        try home.settings.set(.typedOnly, for: "one")
        #expect(try home.settings.availabilities() == ["one": .typedOnly])
        #expect(home.backups.count == (text == nil ? 0 : 1))
    }

    @Test func keepsStatesItDoesNotKnow() throws {
        let home = try Home(#"{"skillOverrides": {"future": "someday", "one": "on"}}"#)
        try home.settings.set(.off, for: "two")
        #expect(try home.text.contains(#""future": "someday""#))
        #expect(try home.settings.availabilities() == ["one": .on, "two": .off])
    }

    @Test(arguments: ["{ \"a\": 1", "[1]", "{\"a\": 1} // note", "nonsense"])
    func refusesSettingsItCannotRead(text: String) throws {
        let home = try Home(text)
        #expect(throws: SettingsError.unreadable) { try home.settings.set(.off, for: "one") }
        #expect(try home.text == text)
    }

    @Test func doesNothingWhenNothingChanges() throws {
        let home = try Home(Self.original)
        try home.settings.set(.on, for: "one")
        #expect(try home.text == Self.original)
        #expect(home.backups.isEmpty)
    }

    @Test func savesPrivateBackupsAndKeepsTheLatest() throws {
        let home = try Home(#"{"a": 1}"#)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: home.settings.url.path)
        for second in 0..<25 { try home.settings.backUp(now: Date(timeIntervalSince1970: TimeInterval(second))) }
        #expect(home.backups.count == 20)
        #expect(home.backups.last?.contains("24.000") == true)

        try home.settings.set(.off, for: "one")
        let mode = { try FileManager.default.attributesOfItem(atPath: $0)[.posixPermissions] as? Int }
        #expect(try mode(home.settings.url.path) == 0o600)
        #expect(try mode(home.settings.backups.appending(path: #require(home.backups.last)).path) == 0o600)
        #expect(try String(contentsOf: home.settings.backups.appending(path: #require(home.backups.last)), encoding: .utf8) == #"{"a": 1}"#)
    }

    @Test func writesThroughALink() throws {
        let home = try Home()
        let real = home.home.folder.appending(path: "dotfiles.json")
        try "{}".write(to: real, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: home.settings.url, withDestinationURL: real)
        try home.settings.set(.off, for: "one")
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: home.settings.url.path) == real.path)
        #expect(try String(contentsOf: real, encoding: .utf8).contains("\"one\": \"off\""))
    }
}

@Suite struct CostAndUse {
    @Test func countsWhatClaudeReads() {
        #expect(ListingCost.tokens(name: "axiom-networking", description: String(repeating: "x", count: 176)) == 48)
        #expect(ListingCost.tokens(name: "name", description: String(repeating: "x", count: 9000)) == 385)
        #expect(ListingCost.tokens(name: "name", description: "text", availability: .nameOnly) == 1)
        #expect(ListingCost.tokens(name: "name", description: "text", availability: .typedOnly) == 0)
        #expect(ListingCost.tokens(name: "name", description: "text", availability: .off) == 0)
    }

    @Test func readsTheHeader() throws {
        let home = try Home()
        for (name, extra) in [("auto", "when_to_use: Always"), ("typed", "disable-model-invocation: true")] {
            let folder = home.home.library.root.appending(path: name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try "---\ndescription: Eight by\n\(extra)\n---\n".write(to: folder.appending(path: "SKILL.md"), atomically: true, encoding: .utf8)
        }
        let skills = try home.home.library.load()
        #expect(skills.map { $0.cost(.on) } == [5, 0])
        #expect(skills.map(\.isTypedOnly) == [false, true])
    }

    @Test func readsUseAndSurvivesSurprises() throws {
        let home = try Home()
        #expect(home.home.usage().skills.isEmpty)
        let file = home.home.stateFile
        try #"{"other": [1], "pluginUsage": 1, "skillUsage": {"a:b": {"usageCount": 3, "lastUsedAt": 1798594714669}}}"#
            .write(to: file, atomically: true, encoding: .utf8)
        #expect(home.home.usage().skills["a:b"]?.count == 3)
        #expect(home.home.usage().skills["a:b"]?.lastUsed == Date(timeIntervalSince1970: 1_798_594_714.669))
        try #"{"skillUsage": ["changed"], "pluginUsage": {"a@b": {"usageCount": 1, "lastUsedAt": 0}}}"#
            .write(to: file, atomically: true, encoding: .utf8)
        #expect(home.home.usage().skills.isEmpty)
        #expect(home.home.usage().plugins["a@b"]?.count == 1)
    }
}
