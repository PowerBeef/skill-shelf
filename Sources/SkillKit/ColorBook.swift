/// Remembers which colour each source has, so none changes when others come or go.
public struct ColorBook: Equatable, Sendable {
    /// Colour numbers, by source.
    public private(set) var numbers: [String: Int]

    public init(_ numbers: [String: Int] = [:]) { self.numbers = numbers }

    /// Gives each source without a colour the first one that the fewest others have.
    public mutating func include(_ sources: [String], colors: Int) {
        var uses = Array(repeating: 0, count: colors)
        for source in sources {
            if let number = numbers[source], uses.indices.contains(number) { uses[number] += 1 } else { numbers[source] = nil }
        }
        for source in sources where numbers[source] == nil {
            guard let number = uses.indices.min(by: { uses[$0] < uses[$1] }) else { return }
            numbers[source] = number
            uses[number] += 1
        }
    }
}
