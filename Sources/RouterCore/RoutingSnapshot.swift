import Foundation

/// A fresh generation is required on every focus, instance or window transition.
public struct Context: Equatable, Sendable {
    let generation = UUID()
    public let scope: CommandScope
}

public struct Evidence: Equatable, Sendable {
    public enum Attribution: Sendable { case candidate, ambiguous, confirmed }
    public enum Capability: Hashable, Sendable {
        case authorized, suppressOriginal, uniqueLocal, isolatedExternal
    }

    public let context: Context
    public let binding: Binding
    public let attribution: Attribution
    public let capabilities: Set<Capability>

    public init(context: Context, binding: Binding, attribution: Attribution,
                capabilities: Set<Capability>) {
        self.context = context
        self.binding = binding
        self.attribution = attribution
        self.capabilities = capabilities
    }

    func failure(in active: Context?) -> PassReason? {
        guard context == active, binding.key.scope == context.scope else { return .staleContext }
        guard binding.isValid else { return .invalidBinding }
        guard attribution == .confirmed else { return .unconfirmed }
        guard capabilities.isSuperset(of: [.authorized, .suppressOriginal, .uniqueLocal,
                                           .isolatedExternal]) else { return .detectionOnly }
        return nil
    }
}

public enum PassReason: Equatable, Sendable {
    case paused, staleContext, invalidBinding, unconfirmed, detectionOnly
    case unknown, disabled, actionsChanged, busy, storageInvalid
}

public enum RouteDecision: Equatable, Sendable {
    case pass(PassReason)
    case ask
    case automatic(Destination)
}

/// A read-only, indexed decision. Never look up a menu or read a file on a key callback.
public struct RoutingSnapshot: Sendable {
    var context: Context?
    var paused = false
    var storageInvalid = false
    var index: [RuleKey: Rule]

    init(_ book: RuleBook) {
        index = Dictionary(uniqueKeysWithValues: book.rules.map { ($0.binding.key, $0) })
    }

    public func decide(_ evidence: Evidence) -> RouteDecision {
        if storageInvalid { return .pass(.storageInvalid) }
        if paused { return .pass(.paused) }
        if let reason = evidence.failure(in: context) { return .pass(reason) }
        guard let rule = index[evidence.binding.key] else { return .pass(.unknown) }
        guard rule.enabled else { return .pass(.disabled) }
        guard rule.binding == evidence.binding else { return .pass(.actionsChanged) }
        switch rule.policy {
        case .ask: return .ask
        case .always(let direction): return .automatic(direction)
        }
    }
}
