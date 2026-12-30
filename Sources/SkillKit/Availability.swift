/// Who can use a skill. These are the four states of Claude Code's `skillOverrides` setting.
public enum Availability: String, CaseIterable, Identifiable, Sendable {
    case on
    case nameOnly = "name-only"
    case typedOnly = "user-invocable-only"
    case off

    public var id: Self { self }
    /// Whether Claude can pick the skill without being told to.
    public var isListed: Bool { self == .on || self == .nameOnly }
}

/// What a skill's entry in the list that every session starts with costs.
public enum ListingCost {
    /// Claude Code estimates four characters to a token, and cuts descriptions at 1,536 characters.
    public static func tokens(name: String, description: String, availability: Availability = .on) -> Int {
        switch availability {
        case .on: Int((Double(name.count + min(description.count, 1536)) / 4).rounded())
        case .nameOnly: Int((Double(name.count) / 4).rounded())
        case .typedOnly, .off: 0
        }
    }
}
