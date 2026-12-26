import Foundation
import RouterCore

/// Keep the original global registration intact. Only withhold the two registered
/// hotkey messages for this exact press. A missing or unrelated message passes.
struct RegisteredPress {
    enum Result { case pass, hold, abort }
    let down: UInt64
    let destination: Int32
    private(set) var up: UInt64?
    private(set) var receivedDown = false
    private(set) var receivedUp: UInt64?
    private(set) var invalid = false

    var complete: Bool {
        !invalid && receivedDown && up != nil && up == receivedUp
    }

    mutating func release(at stamp: UInt64) {
        if up != nil || stamp <= down { invalid = true }
        up = stamp
        if let receivedUp, receivedUp != stamp { invalid = true }
    }

    mutating func receive(_ subtype: Int, target: Int32, at stamp: UInt64) -> Result {
        guard subtype == 6 || subtype == 9 else { return .pass }
        guard destination > 0, target == destination else { invalid = true; return .pass }
        if subtype == 6 {
            guard stamp == down else { invalid = true; return .pass }
            guard !receivedDown else { invalid = true; return .abort }
            receivedDown = true
        } else {
            guard receivedDown, stamp > down, up == nil || up == stamp else {
                invalid = true
                return .pass
            }
            guard receivedUp == nil else { invalid = true; return .abort }
            receivedUp = stamp
        }
        return invalid ? .abort : .hold
    }
}

/// The caller supplies edges only for the original chord, Esc, 1 and 2.
/// No timer commits a choice, and repeats cannot produce a second intent.
struct ChoiceInput {
    private(set) var held: UInt16?
    private var eligible = false
    private var remember = false
    private(set) var committed = false

    static func supports(_ code: UInt16) -> Bool { [18, 19, 53].contains(code) }

    static func canCapture(_ code: UInt16, visible: Bool, unlocked: Bool,
                           clean: Bool, command: Bool) -> Bool {
        supports(code) && visible && unlocked && (clean || (command && code != 53))
    }

    mutating func feed(_ code: UInt16, down: Bool, clean: Bool, autoRepeat: Bool, command: Bool = false) -> SelectionIntent? {
        guard Self.supports(code), !committed, !autoRepeat else { return nil }
        if down {
            guard held == nil else { return nil }
            held = code
            eligible = clean || command || code == 53
            remember = command
            return nil
        }
        guard held == code else { return nil }
        held = nil
        guard eligible, clean || (command && remember) || code == 53 else { return nil }
        committed = true
        if code == 53 { return .cancel }
        let target: Destination = code == 18 ? .foreground : .external
        return remember ? .remember(target) : .once(target)
    }
}

struct LocalRoute {
    let binding: Binding
    let evidence: Evidence

    init(binding: Binding, context: Context) {
        self.binding = binding
        evidence = Evidence(context: context, binding: binding, attribution: .confirmed,
                            capabilities: [.authorized, .suppressOriginal, .uniqueLocal, .isolatedExternal])
    }

    static func learn(_ binding: Binding, using router: Router) async throws -> Bool {
        guard let context = await router.activate(binding.key.scope),
              let observation = await router.observe(binding.key, in: context) else { return false }
        let route = LocalRoute(binding: binding, context: context)
        let result = try await router.learn(observation, evidence: route.evidence)
        let snapshot = await router.snapshot
        return result != .ignored && snapshot.decide(route.evidence) == .ask
    }
}

/// A non-repeat down begins a new physical press, even when the previous up was lost.
struct HeldKeys {
    var system: UInt16?
    var choices = Set<UInt16>()

    mutating func recover(_ code: UInt16, down: Bool, repeating: Bool) -> Bool {
        guard down && !repeating else { return false }
        if system == code { system = nil; return true }
        return choices.remove(code) != nil
    }
}

/// Own only edges of a second physical press suppressed before global resolution.
/// Its release can arrive after the original selection has finished.
struct PendingChord {
    private(set) var code: UInt16?

    mutating func finish(_ key: UInt16, down: Bool, repeating: Bool) -> Bool {
        guard key == code else { return false }
        if !down || !repeating { code = nil }
        return !down || repeating
    }

    mutating func merge(_ incoming: Shortcut?, into original: Shortcut,
                        firstReleased: Bool, sameContext: Bool) -> Bool {
        guard firstReleased, sameContext, incoming == original else { return false }
        code = original.code
        return true
    }
}
