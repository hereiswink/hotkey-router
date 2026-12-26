import AppKit
import Carbon
import CryptoKit
import RouterCore
import RouterDiscovery

enum RouteIdentity {
    static func commandID(_ command: Command) -> String {
        // Menu titles can contain private data. Store only a stable digest.
        let value = command.opaqueID ?? command.title
        let bytes = SHA256.hash(data: Data(value.precomposedStringWithCanonicalMapping.utf8))
        return (command.opaqueID == nil ? "ax." : "axid.") + Data(bytes).base64EncodedString()
    }

    static func binding(_ app: ApplicationID, _ menu: Command, _ external: ExternalAction) -> Binding {
        let id = commandID(menu)
        return Binding(key: RuleKey(scope: .init(app: app, scopeID: id), shortcut: menu.shortcut),
                       localCommandID: id, external: external)
    }

    static func matches(_ binding: Binding, _ menu: Command) -> Bool {
        guard menu.identifiable, binding.key.shortcut == menu.shortcut else { return false }
        // A migrated action may have a small allow-list of localized menu digests.
        // Never recover a route using only the virtual key or application name.
        if binding.localCommandID.hasPrefix("aliases:") {
            guard !menu.title.isEmpty, binding.localCommandID == binding.key.scope.scopeID else { return false }
            let names = binding.localCommandID.dropFirst(8).split(separator: ",")
            guard (1...16).contains(names.count) else { return false }
            let label = menu.title.trimmingCharacters(in: CharacterSet(charactersIn: " .…"))
            let digest = commandID(Command(menu.shortcut, title: label))
            return names.contains(Substring(digest))
        }
        if binding.localCommandID == "menu.findAction" {
            // Read-only compatibility for the first persisted 0.3 rule.
            return binding.key.scope.app.bundle == "com.jetbrains.intellij" &&
                ["查找操作","Find Action"].contains(menu.title.trimmingCharacters(in: CharacterSet(charactersIn: " .…")))
        }
        return binding.localCommandID == commandID(menu)
    }

    static func candidates(_ rules: [Rule], app: ApplicationID, commands: [Command],
                           system: [SystemBinding]) -> [(Binding, Command)] {
        let byKey = Dictionary(grouping: commands, by: \.shortcut)
        let eligible = rules.compactMap { rule -> (Rule, Command)? in
            let b = rule.binding
            guard b.key.scope.app == app, let rows = byKey[b.key.shortcut],
                  rows.count == 1, matches(b, rows[0]) else { return nil }
            let bindings = system.filter { $0.shortcut == b.key.shortcut }
            switch b.external {
            case .system(let id):
                guard bindings.count == 1, bindings[0].switchesSource,
                      id == "source.\(bindings[0].id)" else { return nil }
            case .application(_, let id):
                guard bindings.isEmpty, ["registered.capture", "registered.overlay", "registered.pair"].contains(id)
                else { return nil }
            }
            return (rule, rows[0])
        }
        let grouped = Dictionary(grouping: eligible, by: { $0.0.binding.key.shortcut })
        // A migrated alias and an exact digest may match the same live command.
        // Do not pick between different owners or conflicting saved decisions.
        var handled = Set<Shortcut>()
        return eligible.compactMap { entry in
            let key = entry.0.binding.key.shortcut
            guard handled.insert(key).inserted, let group = grouped[key],
                  group.allSatisfy({ $0.0.enabled && $0.0.policy == entry.0.policy &&
                    $0.0.binding.conflictID == entry.0.binding.conflictID }) else { return nil }
            let exact = group.first { $0.0.binding.localCommandID == commandID(entry.1) }
            return ((exact ?? entry).0.binding, entry.1)
        }
    }
}

extension ExternalAction {
    var ownerBundle: String? {
        if case .application(let app, _) = self { return app.bundle }
        return nil
    }
    var observationOnly: Bool {
        if case .application(_,let id) = self { return id.hasPrefix("observe.") }
        return false
    }
    var label: String {
        switch self {
        case .system: return "切换输入源"
        case .application(_, let id):
            if id == "observe.system" { return "保留系统行为" }
            return id == "registered.capture" ? "截图" : ""
        }
    }
}

// Extracted from P0 Native.swift and Review.swift. With >2 selectable sources,
// "previous" cannot be inferred reliably, so keep the candidate observation-only.
@MainActor
enum InputSources {
    static func identifier(_ source: TISInputSource) -> String {
        guard let p = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return "" }
        return Unmanaged<CFString>.fromOpaque(p).takeUnretainedValue() as String
    }
    static func alternate(current: String?) -> TISInputSource? {
        let query = [kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as Any,
                     kTISPropertyInputSourceIsSelectCapable as String: true]
        guard let current, let list = TISCreateInputSourceList(query as CFDictionary, false)?
            .takeRetainedValue() as? [TISInputSource], list.count == 2 else { return nil }
        let ids = Set(list.map { identifier($0) })
        guard ids.count == 2, !ids.contains(""), ids.contains(current) else { return nil }
        return list.first { identifier($0) != current }
    }
    static func available() -> Bool { alternate(current: Keyboard.sourceID()) != nil }
    static func select(from current: String?) -> DispatchReceipt {
        guard current == Keyboard.sourceID(), let next = alternate(current: current) else { return .rejected }
        return TISSelectInputSource(next) == noErr ? .accepted : .unknown
    }
}
