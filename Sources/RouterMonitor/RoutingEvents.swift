import AppKit
import RouterCore
import RouterDiscovery

// Coalesce edges delivered by the session and annotated taps. Work runs
// after both callbacks return, never inside the tap or a nested run loop.
@MainActor
final class RoutingWake {
    private var pending = false
    func schedule(_ work: @escaping @MainActor () -> Void) {
        guard !pending else { return }
        pending = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.pending = false
            work()
        }
    }
}

// AX registration can block on another process. Only the callback is
// delivered on the main run loop. Retire old observers before switching PID.
actor WindowEvents {
    static let changed = Notification.Name("HotkeyRouter.focusedWindowChanged")
    private var observer: AXObserver?
    private var generation = -1

    func watch(_ pid: pid_t?, generation next: Int) {
        guard next >= generation else { return }
        generation = next
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            self.observer = nil
        }
        guard let pid else { return }
        var result: AXObserver?
        guard AXObserverCreate(pid, { _, element, _, _ in
            var app: pid_t = 0
            guard AXUIElementGetPid(element, &app) == .success else { return }
            NotificationCenter.default.post(name: WindowEvents.changed, object: NSNumber(value:app))
        }, &result) == .success, let result else { return }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        guard AXObserverAddNotification(result, app, kAXFocusedWindowChangedNotification as CFString, nil)
                == .success else { return }
        observer = result
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(result), .commonModes)
    }
}

extension Command {
    // AX may flatten the Apple menu. Require both a standard chord and its
    // action, so an app-specific command on the same keys remains visible.
    var isStandardMacAction: Bool {
        let key = shortcut
        guard key.area == .main, key.modifiers.contains(.command), key.modifiers.count >= 2 else { return false }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: ".…")))
            .lowercased()
        switch key.code {
        case 53 where key.modifiers == [.option, .command] || key.modifiers == [.option, .command, .shift]:
            return name.isEmpty || name == "force quit" || name.hasPrefix("force quit ") ||
                name.hasPrefix("强制退出") || name.hasPrefix("強制結束") || name.hasPrefix("強制終了")
        case 12 where key.modifiers == [.control, .command]:
            return ["lock screen", "锁定屏幕", "鎖定螢幕", "锁屏"].contains(name)
        case 12 where key.modifiers == [.shift, .command] || key.modifiers == [.shift, .option, .command]:
            return name == "log out" || name.hasPrefix("log out ") || name.hasPrefix("退出登录") ||
                name.hasPrefix("注销") || name.hasPrefix("登出")
        case 4 where key.modifiers == [.option, .command]:
            return ["hide others", "隐藏其他", "隐藏其他应用", "隱藏其他"].contains(name)
        case 3 where key.modifiers == [.control, .command]:
            return ["enter full screen", "exit full screen", "toggle full screen", "进入全屏幕", "退出全屏幕",
                    "进入全屏", "退出全屏", "進入全螢幕", "離開全螢幕"].contains(name)
        case 49 where key.modifiers == [.control, .command]:
            return ["emoji & symbols", "emoji and symbols", "表情与符号", "表情和符号", "表情符號與特殊符號"].contains(name)
        default: return false
        }
    }
}

// The index stores only local menu equivalents. It never participates in
// attribution, suppression, or delivery. Unsupported encodings are skipped.
struct ShortcutForecast {
    private(set) var owners: [Shortcut:Set<String>] = [:]
    private(set) var appleKeys = Set<Shortcut>()
    private var menus: [Shortcut:[String:Set<String>]] = [:]

    static func parse(_ value: String, layout: Layout) -> Shortcut? {
        guard let key = value.last, value.count > 1, value.count <= 5 else { return nil }
        let symbols: [Character:Shortcut.Modifier] = ["@":.command,"~":.option,"^":.control,"$":.shift]
        var modifiers = Set<Shortcut.Modifier>()
        for symbol in value.dropLast() {
            guard let modifier = symbols[symbol], modifiers.insert(modifier).inserted else { return nil }
        }
        guard let code = key == " " ? 49 : layout.lookup(String(key)) else { return nil }
        if key.isUppercase { modifiers.insert(.shift) }
        return Keys.make(code, modifiers, layout.id)
    }

    static func read(_ bundle: String, layout: Layout) -> Set<Shortcut> {
        guard let values = CFPreferencesCopyValue("NSUserKeyEquivalents" as CFString,
              bundle as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String:Any] else { return [] }
        return Set(values.values.compactMap { ($0 as? String).flatMap { parse($0,layout:layout) } })
    }

    init(custom: [String:Set<Shortcut>], running: Set<String>, catalogs:[String:MenuResult] = [:]) {
        // Shared single-modifier menu shortcuts are ubiquitous. Suggest
        // multi-modifier cross-app matches only for different visible actions.
        for (id, result) in catalogs where running.contains(id) && result.available {
            appleKeys.formUnion(result.appleMenu.keys)
            for command in result.commands where command.shortcut.modifiers.count >= 2 && !command.title.isEmpty {
                if result.isSystemMenu(command) {
                    if command.shortcut.code == 53 { appleKeys.insert(command.shortcut) }
                    continue
                }
                let name = Self.normalized(command.title)
                if !name.isEmpty { menus[command.shortcut,default:[:]][id,default:[]].insert(name) }
            }
        }
        for (id, keys) in custom where running.contains(id) {
            for key in keys { owners[key,default:[]].insert(id) }
        }
    }

    private static func normalized(_ name: String) -> String {
        name.trimmingCharacters(in: CharacterSet(charactersIn:" .…")).lowercased()
    }

    func menuPeers(for command: Command, excluding app: String) -> [String] {
        let name = Self.normalized(command.title)
        guard !name.isEmpty, let matches = menus[command.shortcut] else { return [] }
        return matches.compactMap { id, titles in
            id != app && !titles.contains(name) && owners[command.shortcut]?.contains(id) != true ? id : nil
        }.sorted()
    }

    func peers(for key: Shortcut, excluding app: String) -> [String] {
        (owners[key] ?? []).subtracting([app]).sorted()
    }
}

// Unmodified typing cannot form a route. Never bypass releases being
// tracked by another state machine or a function-layer diagnostics page.
enum InputGate {
    static func needsRouting(code: UInt16, flags: CGEventFlags) -> Bool {
        !flags.intersection([.maskCommand,.maskControl,.maskAlternate,.maskSecondaryFn]).isEmpty ||
            Keys.functionCodes.contains(code)
    }
}

// At most one press may consume untagged window changes. Once interrupted,
// a fully paired press is sealed for manual review, never sampled again.
struct DiscoverySessions<Attempt> {
    var observing: Attempt?
    private(set) var sealed: [Attempt] = []

    mutating func freeze(_ attempt: Attempt) {
        if sealed.count == 4 { sealed.removeFirst() }
        sealed.append(attempt)
    }

    mutating func takeLatest(where valid: (Attempt) -> Bool) -> Attempt? {
        defer { sealed.removeAll(keepingCapacity:true) }
        return sealed.last(where:valid)
    }

    mutating func clearSealed() { sealed.removeAll(keepingCapacity:true) }

    mutating func invalidate() {
        observing = nil
        sealed.removeAll(keepingCapacity:true)
    }
}
