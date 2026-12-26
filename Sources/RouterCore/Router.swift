import Foundation

public struct Observation: Equatable, Sendable {
    fileprivate let id = UUID()
    fileprivate let key: RuleKey
}

public enum LearningResult: Equatable, Sendable {
    case saved, unchanged, ignored
}

public enum RuleEdit: Sendable {
    case policy(Policy)
    case enabled(Bool)
    case forget
}

public enum EditFailure: Error, Equatable {
    case staleBinding, confirmationRequired
}

public struct Ticket: Equatable, Sendable {
    fileprivate let id = UUID()
    fileprivate let evidence: Evidence
    fileprivate let decision: RouteDecision
}

public enum TriggerResult: Equatable, Sendable {
    case pass(PassReason)
    case ask(Ticket)
    case automatic(Ticket, Destination)
}

public enum Submission: Sendable {
    case selection(SelectionIntent)
    case automatic
}

public struct DispatchRequest: Sendable {
    public let context: Context
    public let binding: Binding
    public let destination: Destination
}

public enum DispatchReceipt: Sendable { case accepted, rejected, unknown }

public enum Completion: Equatable, Sendable {
    case ignored, cancelled
    case rejected, unknown
    case rememberedWithoutReceipt, rememberedUnavailable
    case unknownNotSaved, rejectedNotSaved
    case accepted, acceptedButNotSaved, acceptedAfterInvalidation
}

/// Serialize decisions and writes away from the event tap. Only delivery may suspend.
/// The adapter must recheck live target identity at the actual point of dispatch.
public actor Router {
    private let store: any RuleStore
    public private(set) var book: RuleBook
    public private(set) var snapshot: RoutingSnapshot
    private var observations: [RuleKey: Observation] = [:]
    private var pending: Ticket?
    private var delivering = false

    public init(store: any RuleStore) throws {
        let loaded = try store.load()
        guard loaded.isValid else { throw StorageFailure.corrupted }
        self.store = store
        book = loaded
        snapshot = RoutingSnapshot(loaded)
    }

    public func invalidateContext() {
        snapshot.context = nil
        pending = nil
        observations.removeAll()
    }

    public func setPaused(_ paused: Bool) {
        guard paused != snapshot.paused else { return }
        invalidateContext()
        snapshot.paused = paused
    }

    /// Call for every new window/instance/command generation, including a return to the same app.
    public func activate(_ scope: CommandScope) -> Context? {
        guard !snapshot.paused, !snapshot.storageInvalid else { return nil }
        invalidateContext()
        let context = Context(scope: scope)
        snapshot.context = context
        return context
    }

    /// The original press is never held while waiting for discovery.
    public func observe(_ key: RuleKey, in context: Context) -> Observation? {
        guard context == snapshot.context, key.scope == context.scope,
              key.shortcut.valid, snapshot.index[key]?.enabled != false else { return nil }
        let observation = Observation(key: key)
        observations[key] = observation
        return observation
    }

    @discardableResult
    public func learn(_ observation: Observation, evidence: Evidence) throws -> LearningResult {
        let key = observation.key
        guard observations[key] == observation else { return .ignored }
        observations[key] = nil
        guard evidence.binding.key == key, evidence.failure(in: snapshot.context) == nil,
              snapshot.index[key]?.enabled != false else { return .ignored }
        if snapshot.index[key]?.binding == evidence.binding { return .unchanged }
        let conflict = evidence.binding.conflictID
        guard !book.rules.contains(where: { $0.binding.conflictID == conflict && !$0.enabled }) else {
            return .ignored
        }
        var next = book
        // A newly confirmed pair always starts in ask mode.
        next.rules.removeAll { $0.binding.key == key }
        next.rules.append(Rule(binding: evidence.binding))
        try save(next)
        invalidate(key)
        return .saved
    }

    public func edit(_ binding: Binding, _ change: RuleEdit) throws {
        var next = book
        guard next.rules.contains(where: { $0.binding == binding }) else { throw EditFailure.staleBinding }
        let conflict = binding.conflictID
        let indices = next.rules.indices.filter { next.rules[$0].binding.conflictID == conflict }
        let keys = indices.map { next.rules[$0].binding.key }
        for i in indices.reversed() {
            switch change {
            case .policy(let value): next.rules[i].policy = value
            case .enabled(let flag): next.rules[i].enabled = flag
            case .forget: next.rules.remove(at: i)
            }
        }
        try save(next)
        for key in keys { invalidate(key) }
    }

    public func configureHistory(_ settings: HistorySettings, confirmRemoval: Bool = false) throws {
        var next = book
        next.settings = settings
        if next.history.count > settings.limit.rawValue {
            guard confirmRemoval else { throw EditFailure.confirmationRequired }
            next.history = Array(next.history.prefix(settings.limit.rawValue))
        }
        try save(next)
    }

    public func clearHistory() throws {
        var next = book
        next.history.removeAll()
        try save(next)
    }

    /// One invocation for each new, non-repeated trigger. Never grant authority from an old snapshot.
    public func begin(_ evidence: Evidence) -> TriggerResult {
        let decision = snapshot.decide(evidence)
        if case .pass(let reason) = decision { return .pass(reason) }
        guard pending == nil, !delivering else { return .pass(.busy) }
        let ticket = Ticket(evidence: evidence, decision: decision)
        pending = ticket
        if case .automatic(let direction) = decision { return .automatic(ticket, direction) }
        return .ask(ticket)
    }

    public func cancel(_ ticket: Ticket) {
        if pending == ticket && !delivering { pending = nil }
    }

    public func submit(_ ticket: Ticket, _ submission: Submission, rechecked current: Evidence,
                       perform: @Sendable (DispatchRequest) async -> DispatchReceipt) async -> Completion {
        guard pending == ticket, !delivering else { return .ignored }
        guard !Task.isCancelled, ticket.evidence == current,
              snapshot.decide(current) == ticket.decision else {
            pending = nil
            return .cancelled
        }
        let target: Destination
        let remember: Bool
        let automatic: Bool
        switch (ticket.decision, submission) {
        case (.ask, .selection(.once(let choice))):
            (target, remember, automatic) = (choice, false, false)
        case (.ask, .selection(.remember(let choice))):
            (target, remember, automatic) = (choice, true, false)
        case (.automatic(let choice), .automatic):
            (target, remember, automatic) = (choice, false, true)
        default:
            pending = nil
            return .cancelled
        }

        // Reserve before crossing the actor boundary, even when keyboard and mouse race.
        delivering = true
        defer { delivering = false; pending = nil }
        let request = DispatchRequest(context: current.context, binding: current.binding,
                                      destination: target)
        let receipt = await perform(request)
        // Remember is an explicit policy edit. Only acceptance creates history.
        let valid = pending == ticket && snapshot.decide(current) == ticket.decision
        switch receipt {
        case .unknown where !remember || !valid: return .unknown
        case .rejected where !remember || !valid: return .rejected
        case .accepted where !valid: return .acceptedAfterInvalidation
        default: break
        }
        var next = book
        if remember {
            let conflict = current.binding.conflictID
            for i in next.rules.indices where next.rules[i].binding.conflictID == conflict {
                next.rules[i].policy = .always(target)
            }
        }
        if receipt == .accepted && next.settings.enabled {
            let record = RouteRecord(date: Date(), binding: current.binding,
                                     destination: target, automatic: automatic)
            next.history.insert(record, at: 0)
            if next.history.count > next.settings.limit.rawValue { next.history.removeLast() }
        }
        do {
            try save(next)
            switch receipt {
            case .accepted: return .accepted
            case .unknown: return .rememberedWithoutReceipt
            case .rejected: return .rememberedUnavailable
            }
        } catch {
            // Delivery is final. Retrying a write must never execute the action again.
            switch receipt {
            case .accepted: return .acceptedButNotSaved
            case .unknown: return .unknownNotSaved
            case .rejected: return .rejectedNotSaved
            }
        }
    }

    private func invalidate(_ key: RuleKey) {
        observations[key] = nil
        if pending?.evidence.binding.key == key { pending = nil }
    }

    private func save(_ next: RuleBook) throws {
        guard !snapshot.storageInvalid else { throw StorageFailure.changedOnDisk }
        guard next != book else { return }
        guard next.isValid else { throw StorageFailure.corrupted }
        do {
            try store.save(next, replacing: book)
        } catch let failure as StorageFailure {
            // Never keep routing from a superseded or unreadable version.
            snapshot.storageInvalid = true
            invalidateContext()
            throw failure
        }
        if next.rules != book.rules {
            snapshot.index = Dictionary(uniqueKeysWithValues: next.rules.map { ($0.binding.key, $0) })
        }
        book = next
    }
}
