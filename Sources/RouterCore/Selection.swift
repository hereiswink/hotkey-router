/// The first row always belongs to the foreground app, even when the second is highlighted.
public enum Destination: Int, CaseIterable, Codable, Sendable {
    case foreground = 1
    case external = 2
}

public enum SelectionIntent: Equatable, Sendable {
    case once(Destination)
    case remember(Destination)
    case cancel
}

/// One instance belongs to exactly one presentation. A decision carries no authority to dispatch.
public struct SelectionSession: Sendable {
    public enum Input: Sendable {
        case highlight(Destination)
        case confirm
        case choose(Destination, remember: Bool)
        case cancel
    }

    public private(set) var highlighted: Destination = .foreground
    public private(set) var outcome: SelectionIntent?

    public init() {}

    /// Returns a new intent at most once. Callers must serialize inputs for the session.
    @discardableResult
    public mutating func accept(_ input: Input) -> SelectionIntent? {
        guard outcome == nil else { return nil }
        switch input {
        case .highlight(let target):
            highlighted = target
            return nil
        case .confirm:
            outcome = .once(highlighted)
        case .choose(let target, let remember):
            highlighted = target
            outcome = remember ? .remember(target) : .once(target)
        case .cancel:
            outcome = .cancel
        }
        return outcome
    }
}
