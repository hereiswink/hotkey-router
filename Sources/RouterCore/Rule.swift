import Foundation

private func stable(_ id: String) -> Bool {
    !id.isEmpty && id == id.trimmingCharacters(in: .whitespacesAndNewlines)
}

public struct ApplicationID: Hashable, Codable, Sendable {
    public let bundle: String
    public let publisher: String

    public init(bundle: String, publisher: String) {
        self.bundle = bundle
        self.publisher = publisher
    }

    var valid: Bool { stable(bundle) && stable(publisher) }
}

public struct CommandScope: Hashable, Codable, Sendable {
    public let app: ApplicationID
    /// A stable command context such as compose, never a window title or handle.
    public let scopeID: String

    public init(app: ApplicationID, scopeID: String) {
        self.app = app
        self.scopeID = scopeID
    }
}

public struct Shortcut: Hashable, Codable, Sendable {
    public enum Area: String, Codable, Sendable { case main, keypad, function, media }
    public enum Modifier: String, Codable, Sendable { case shift, control, option, command, fn }

    public let code: UInt16
    public let area: Area
    public let modifiers: Set<Modifier>
    public let layoutID: String

    public init(code: UInt16, area: Area, modifiers: Set<Modifier>, layoutID: String) {
        self.code = code
        self.area = area
        self.modifiers = modifiers
        self.layoutID = layoutID
    }

    var valid: Bool {
        // Never learn plain text, including Shift-only letters.
        stable(layoutID) && (area == .function || area == .media ||
            !modifiers.isDisjoint(with: [.command, .control, .option, .fn]))
    }
}

public struct RuleKey: Hashable, Codable, Sendable {
    public let scope: CommandScope
    public let shortcut: Shortcut

    public init(scope: CommandScope, shortcut: Shortcut) {
        self.scope = scope
        self.shortcut = shortcut
    }
}

public enum ExternalAction: Hashable, Codable, Sendable {
    case application(owner: ApplicationID, commandID: String)
    case system(commandID: String)
}

/// Only stable identifiers. The frontend command belongs to key.scope.app.
public struct Binding: Hashable, Codable, Sendable {
    public let key: RuleKey
    public let localCommandID: String
    public let external: ExternalAction

    public init(key: RuleKey, localCommandID: String, external: ExternalAction) {
        self.key = key
        self.localCommandID = localCommandID
        self.external = external
    }

    public var isValid: Bool {
        guard key.scope.app.valid, stable(key.scope.scopeID), key.shortcut.valid,
              stable(localCommandID) else { return false }
        switch external {
        case .application(let owner, let command):
            return owner.valid && owner != key.scope.app && stable(command)
        case .system(let command):
            return stable(command)
        }
    }
}

// The preference describes a physical chord between two signed apps. Keep
// independent evidence (layout, scope and menu ID) for each dispatchable variant.
package enum ConflictID: Hashable, Sendable {
    case registered(ApplicationID, ApplicationID, Shortcut.Area, UInt16, Set<Shortcut.Modifier>)
    case exact(Binding)
}

extension Binding {
    package var conflictID: ConflictID {
        guard case .application(let owner, let action) = external,
              ["registered.capture", "registered.overlay", "registered.pair"].contains(action),
              localCommandID == "menu.findAction" || (key.scope.scopeID == localCommandID &&
                ["ax.", "axid.", "aliases:"].contains(where: { localCommandID.hasPrefix($0) }))
        else { return .exact(self) }
        let keypress = key.shortcut
        return .registered(key.scope.app, owner, keypress.area, keypress.code, keypress.modifiers)
    }
}

public enum Policy: Equatable, Codable, Sendable {
    case ask
    case always(Destination)
}

public struct Rule: Equatable, Codable, Sendable {
    public let binding: Binding
    public internal(set) var enabled = true
    public internal(set) var policy: Policy = .ask

    public init(binding: Binding) {
        self.binding = binding
    }
}

/// Only generated for accepted requests. No live context or raw events.
public struct RouteRecord: Equatable, Codable, Sendable {
    public let date: Date
    public let binding: Binding
    public let destination: Destination
    public let automatic: Bool
}

public struct HistorySettings: Equatable, Codable, Sendable {
    public enum Limit: Int, Codable, Sendable {
        case small = 25, medium = 50, large = 100
    }

    public var enabled: Bool
    public var limit: Limit

    public init(enabled: Bool = true, limit: Limit = .large) {
        self.enabled = enabled
        self.limit = limit
    }
}

public struct RuleBook: Equatable, Codable, Sendable {
    public internal(set) var rules: [Rule] = []
    public internal(set) var history: [RouteRecord] = []
    public internal(set) var settings = HistorySettings()

    public init() {}

    public var isValid: Bool {
        Set(rules.map { $0.binding.key }).count == rules.count &&
            rules.allSatisfy { $0.binding.isValid } &&
            history.count <= settings.limit.rawValue &&
            history.allSatisfy { $0.binding.isValid }
    }
}

public enum StorageFailure: Error, Equatable {
    case corrupted
    case unsupportedVersion(Int)
    case changedOnDisk
}

/// The engine is the single writer. A failed save must leave the old book intact.
public protocol RuleStore: Sendable {
    func load() throws -> RuleBook
    func save(_ next: RuleBook, replacing previous: RuleBook) throws
}
