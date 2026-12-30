import Foundation

public enum SettingsError: LocalizedError, Equatable {
    case unreadable

    public var errorDescription: String? {
        "Claude’s settings file isn’t valid JSON, so nothing was changed. Fix settings.json, then try again."
    }
}

/// Claude Code's `settings.json`. Changes only the skill switches and leaves every other character alone.
public struct SettingsFile: Sendable {
    public let url: URL
    private static let key = "skillOverrides"
    private static let backupsKept = 20

    public init(url: URL) { self.url = url }

    public var backups: URL {
        url.deletingLastPathComponent().appending(path: "skill-shelf-backups", directoryHint: .isDirectory)
    }

    /// Skills that aren't simply on, by folder name.
    public func availabilities() throws -> [Skill.ID: Availability] {
        let overrides = try Self.object(in: read())[Self.key] as? [String: Any] ?? [:]
        return overrides.compactMapValues { ($0 as? String).flatMap(Availability.init) }
    }

    public func set(_ availability: Availability, for skill: Skill.ID) throws {
        let text = try read()
        let before = try Self.object(in: text)
        var overrides = before[Self.key] as? [String: Any] ?? [:]
        guard (overrides[skill] as? String ?? Availability.on.rawValue) != availability.rawValue else { return }
        overrides[skill] = availability == .on ? nil : availability.rawValue

        let edited = try JSONText(text).settingMember(Self.key, to: overrides.isEmpty ? nil : Self.json(overrides))

        // Read the result back, and refuse to save it if anything else would change.
        var expected = before
        expected[Self.key] = overrides.isEmpty ? nil : overrides
        guard try NSDictionary(dictionary: Self.object(in: edited)).isEqual(to: expected) else { throw SettingsError.unreadable }

        try backUp()
        // Writing through a link would replace it with a plain file.
        try edited.write(to: url.resolvingSymlinksInPath(), atomically: true, encoding: .utf8)
    }

    /// Copies the current settings aside, and keeps the most recent copies.
    public func backUp(now: Date = .now) throws {
        let files = FileManager.default
        guard files.fileExists(atPath: url.path) else { return }
        try files.createDirectory(at: backups, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let stamp = now.formatted(.verbatim(
            "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits).\(secondFraction: .fractional(3))",
            locale: Locale(identifier: "en_US_POSIX"), timeZone: .current, calendar: Calendar(identifier: .gregorian)))
        let copy = backups.appending(path: "settings \(stamp).json")
        guard !files.fileExists(atPath: copy.path) else { return }
        try files.copyItem(at: url.resolvingSymlinksInPath(), to: copy)

        let old = try files.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("settings ") && $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
            .dropFirst(Self.backupsKept)
        for file in old { try files.removeItem(at: file) }
    }

    /// A missing file is the same as empty settings.
    private func read() throws -> String {
        guard FileManager.default.fileExists(atPath: url.path) else { return "{}\n" }
        let text = try String(contentsOf: url, encoding: .utf8)
        return text.allSatisfy(\.isWhitespace) ? "{}\n" : text
    }

    private static func object(in text: String) throws -> [String: Any] {
        guard let value = try? JSONSerialization.jsonObject(with: Data(text.utf8)), let object = value as? [String: Any]
        else { throw SettingsError.unreadable }
        return object
    }

    /// The switches, indented to sit inside the settings.
    private static func json(_ object: [String: Any]) throws -> String {
        let data = try JSONSerialization.data(
            withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
            .replacing("\" : ", with: "\": ")
            .replacing("\n", with: "\n  ")
    }
}

/// Edits one member of a JSON object as text, so the rest keeps its order, spacing and spelling.
struct JSONText {
    private struct Member {
        let key: String
        /// From the first quote of the key to the end of the value.
        let range: Range<Int>
        let value: Range<Int>
    }

    private let bytes: [UInt8]

    /// `text` must already be known to be a valid JSON object.
    init(_ text: String) { bytes = Array(text.utf8) }

    /// Replaces, adds or, with `nil`, removes a member.
    func settingMember(_ key: String, to json: String?) throws -> String {
        let (members, close) = try scan()
        var result = bytes
        let index = members.lastIndex { $0.key == key }
        switch (index, json) {
        case (let index?, let json?):
            result.replaceSubrange(members[index].value, with: Array(json.utf8))
        case (let index?, nil):
            // Take the comma too: the one before, or the one after when this member comes first.
            let member = members[index]
            if index > 0 {
                result.removeSubrange(members[index - 1].range.upperBound..<member.range.upperBound)
            } else if members.count > 1 {
                result.removeSubrange(member.range.lowerBound..<members[1].range.lowerBound)
            } else {
                result.removeSubrange(member.range)
            }
        case (nil, let json?):
            let entry = "\n  \"\(key)\": \(json)"
            if let last = members.last {
                result.insert(contentsOf: Array(("," + entry).utf8), at: last.range.upperBound)
            } else {
                result.insert(contentsOf: Array((entry + "\n").utf8), at: close)
            }
        case (nil, nil):
            break
        }
        return String(decoding: result, as: UTF8.self)
    }

    /// The members of the outermost object, and the position of its closing brace.
    private func scan() throws -> (members: [Member], close: Int) {
        var members: [Member] = []
        var position = try expect(UInt8(ascii: "{"), at: 0)
        while true {
            position = skipSpace(position)
            guard position < bytes.count else { throw SettingsError.unreadable }
            if bytes[position] == UInt8(ascii: "}") { return (members, position) }
            if bytes[position] == UInt8(ascii: ",") { position = skipSpace(position + 1) }
            let start = position
            let keyEnd = try endOfValue(start)
            guard let key = try? JSONDecoder().decode(String.self, from: Data(bytes[start..<keyEnd]))
            else { throw SettingsError.unreadable }
            let valueStart = skipSpace(try expect(UInt8(ascii: ":"), at: keyEnd))
            position = try endOfValue(valueStart)
            members.append(Member(key: key, range: start..<position, value: valueStart..<position))
        }
    }

    private func expect(_ byte: UInt8, at position: Int) throws -> Int {
        let position = skipSpace(position)
        guard position < bytes.count, bytes[position] == byte else { throw SettingsError.unreadable }
        return position + 1
    }

    private func skipSpace(_ position: Int) -> Int {
        var position = position
        while position < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[position]) { position += 1 }
        return position
    }

    /// Skips a string, a number or word, or everything up to the matching bracket.
    private func endOfValue(_ start: Int) throws -> Int {
        var position = start, depth = 0, inString = false
        while position < bytes.count {
            let byte = bytes[position]
            if inString {
                if byte == UInt8(ascii: "\\") {
                    position += 1
                } else if byte == UInt8(ascii: "\"") {
                    inString = false
                    if depth == 0 { return position + 1 }
                }
            } else {
                switch byte {
                case UInt8(ascii: "\""): inString = true
                case UInt8(ascii: "{"), UInt8(ascii: "["): depth += 1
                case UInt8(ascii: "}"), UInt8(ascii: "]"):
                    if depth == 0 { return position }
                    depth -= 1
                    if depth == 0 { return position + 1 }
                case UInt8(ascii: ","), UInt8(ascii: ":"), 0x20, 0x09, 0x0A, 0x0D:
                    if depth == 0 { return position }
                default: break
                }
            }
            position += 1
        }
        throw SettingsError.unreadable
    }
}
