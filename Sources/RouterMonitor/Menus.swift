import AppKit
import Carbon
import RouterCore
import RouterDiscovery

@MainActor
enum Keyboard {
    static func sourceID() -> String? {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return nil }
        return Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
    }

    static func layout() -> Layout? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let identifier = TISGetInputSourceProperty(source, kTISPropertyInputSourceID),
              let data = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let id = Unmanaged<CFString>.fromOpaque(identifier).takeUnretainedValue() as String
        guard !id.isEmpty else { return nil }
        let bytes = Unmanaged<CFData>.fromOpaque(data).takeUnretainedValue()
        guard let ptr = CFDataGetBytePtr(bytes) else { return nil }
        let layout = UnsafeRawPointer(ptr).assumingMemoryBound(to: UCKeyboardLayout.self)
        var labels: [UInt16: String] = [:]
        let kind = UInt32(LMGetKbdType())
        withExtendedLifetime(source) {
            for code in UInt16(0)...127 {
                var dead: UInt32 = 0
                var count = 0
                var chars = [UniChar](repeating: 0, count: 8)
                let err = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDisplay), 0, kind,
                                         OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 8, &count, &chars)
                if err == noErr, count > 0 {
                    labels[code] = String(decoding: chars.prefix(count), as: UTF16.self).uppercased()
                }
            }
        }
        return Layout(id: id, labels: labels)
    }
}

struct Layout: Sendable {
    let id: String
    let labels: [UInt16: String]
    private let uniqueCodes: [String: UInt16]

    init(id: String, labels: [UInt16: String]) {
        self.id = id
        self.labels = labels
        uniqueCodes = Dictionary(grouping: labels.keys, by: { labels[$0] ?? "" })
            .compactMapValues { $0.count == 1 ? $0.first : nil }
    }

    func lookup(_ char: String) -> UInt16? {
        guard !char.isEmpty else { return nil }
        return uniqueCodes[char.uppercased()]
    }

    func display(_ shortcut: Shortcut) -> String { caps(shortcut).joined(separator: " + ") }

    func caps(_ shortcut: Shortcut) -> [String] {
        let glyphs: [(Shortcut.Modifier, String)] = [
            (.fn, "Fn"), (.control,"⌃"), (.option,"⌥"), (.shift,"⇧"), (.command,"⌘")
        ]
        let code = shortcut.code
        let names: [UInt16:String] = [36:"回车",48:"Tab",49:"空格",51:"⌫",53:"Esc",123:"←",124:"→",125:"↓",126:"↑"]
        let f = Keys.functionCodes.firstIndex(of: code).map { "F\($0 + 1)" }
        let label = f ?? names[code] ?? labels[code] ?? "键 \(code)"
        return (glyphs.compactMap { shortcut.modifiers.contains($0.0) ? $0.1 : nil } + [label])

    }

    func systemBindings() -> [SystemBinding] {
        guard let entries = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString,
            "com.apple.symbolichotkeys" as CFString) as? [String: [String: Any]] else { return [] }
        return systemBindings(from: entries)
    }

    func systemBindings(from entries: [String: [String: Any]]) -> [SystemBinding] {
        return entries.compactMap { key, entry in
            guard let id = Int(key), entry["enabled"] as? Bool == true,
                  let value = entry["value"] as? [String: Any],
                  let parts = value["parameters"] as? [NSNumber], parts.count == 3,
                  let code = UInt16(exactly: parts[1].int64Value), parts[2].int64Value >= 0,
                  let key = shortcut(code, flags: CGEventFlags(rawValue: parts[2].uint64Value)) else { return nil }
            return SystemBinding(id: id, shortcut: key)
        }
    }

    func shortcut(_ code: UInt16, flags: CGEventFlags) -> Shortcut? {
        var mods = Set<Shortcut.Modifier>()
        if flags.contains(.maskCommand) { mods.insert(.command) }
        if flags.contains(.maskControl) { mods.insert(.control) }
        if flags.contains(.maskAlternate) { mods.insert(.option) }
        if flags.contains(.maskShift) { mods.insert(.shift) }
        if flags.contains(.maskSecondaryFn) { mods.insert(.fn) }
        return Keys.make(code, mods, id)
    }
}

struct MenuResult: Sendable {
    var commands: [Command] = []
    var disabled: [Command] = []
    // Forecast metadata only. Keep the full command list for dispatch revalidation.
    var appleMenu: [Shortcut: Set<String>] = [:]

    func isSystemMenu(_ command: Command) -> Bool {
        appleMenu[command.shortcut]?.contains(command.title) == true || command.isStandardMacAction
    }

    var partial = false
    var available = false
    var generation: UInt64 = 0
    var windowChanged = false

    func rejection(for command: Command, windowID: UInt64) -> RouteDiagnostics.Step? {
        if windowChanged { return .windowRejected }
        guard available else { return .menuUnavailable }
        guard !partial else { return .menuIncomplete }
        guard generation != 0, generation == windowID else { return .windowRejected }
        let matches = commands.filter { $0.shortcut == command.shortcut }
        guard let first = matches.first else { return .menuMissing }
        guard matches.count == 1 else { return .menuAmbiguous }
        return first == command ? nil : .menuChanged
    }
}

/// Handles never escape this actor. Inspect only menu fields and focused window identity.
actor MenuReader {
    private var lastPID: pid_t?
    private var lastWindow: AXUIElement?
    private var generation: UInt64 = 0

    private func get(_ item: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(item, key as CFString, &value) == .success else { return nil }
        return value
    }

    private func element(_ item: AXUIElement, _ key: String) -> AXUIElement? {
        guard let value = get(item, key), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    func window(_ pid: pid_t) -> UInt64? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        guard let current = element(app, kAXFocusedWindowAttribute) else {
            lastWindow = nil
            return nil
        }
        var same = false
        if let previous = lastWindow { same = CFEqual(previous, current) }
        if lastPID != pid || !same {
            generation &+= 1
            lastPID = pid
            lastWindow = current
        }
        return generation
    }

    private var pressable: AXUIElement?

    private func checkedItem(_ pid: pid_t, layout: Layout, windowID: UInt64,
                             command: Command) -> (AXUIElement?, RouteDiagnostics.Step?) {
        let result = scan(pid, layout: layout, selecting: command)
        defer { pressable = nil }
        if let reason = result.rejection(for: command, windowID: windowID) { return (nil, reason) }
        guard let item = pressable, canPress(item) else { return (nil, .menuUnpressable) }
        guard window(pid) == windowID else { return (nil, .windowRejected) }
        return (item, nil)
    }

    func validationFailure(_ pid: pid_t, layout: Layout, windowID: UInt64, command: Command) -> RouteDiagnostics.Step? {
        checkedItem(pid, layout: layout, windowID: windowID, command: command).1
    }

    private func canPress(_ item: AXUIElement) -> Bool {
        var actions: CFArray?
        return AXUIElementCopyActionNames(item, &actions) == .success &&
            (actions as? [String])?.contains(kAXPressAction) == true
    }

    func press(_ pid: pid_t, layout: Layout, windowID: UInt64, command: Command) -> (DispatchReceipt, RouteDiagnostics.Step?) {
        let (candidate, reason) = checkedItem(pid, layout: layout, windowID: windowID, command: command)
        guard let item = candidate else { return (.rejected, reason) }
        guard let focused = get(AXUIElementCreateApplication(pid), kAXFrontmostAttribute) as? Bool,
              focused, !IsSecureEventInputEnabled(), !Task.isCancelled else { return (.rejected, .focusRejected) }
        let result = AXUIElementPerformAction(item, kAXPressAction as CFString)
        return (result == .success ? .accepted : .unknown, nil)
    }

    func scan(_ pid: pid_t, layout: Layout, selecting: Command? = nil) -> MenuResult {
        pressable = nil
        var result = MenuResult()
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        guard let menu = element(app, kAXMenuBarAttribute) else { return result }
        let start = window(pid)
        let fields = [kAXChildrenAttribute, kAXMenuItemCmdModifiersAttribute,
                      kAXMenuItemCmdVirtualKeyAttribute, kAXMenuItemCmdCharAttribute,
                      kAXEnabledAttribute] as CFArray
        var stack = [(menu, 0, false)]
        var inspected = 0
        let deadline = ContinuousClock.now + .seconds(3)
        // Depth first in menu order. Never read window titles or editor contents.
        while let (item, depth, inAppleMenu) = stack.popLast() {
            if Task.isCancelled { return MenuResult(partial: true) }
            if ContinuousClock.now > deadline || inspected >= 2200 {
                result.partial = true
                break
            }
            inspected += 1
            var raw: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(item, fields, [], &raw) == .success,
                  let values = raw as? [Any], values.count == 5 else {
                result.partial = true
                continue
            }
            if let children = values[0] as? [AnyObject], !children.isEmpty {
                if depth >= 12 { result.partial = true; continue }
                for (index, child) in children.enumerated().reversed() where CFGetTypeID(child) == AXUIElementGetTypeID() {
                    let element = child as! AXUIElement
                    var apple = inAppleMenu
                    if depth == 0, index == 0, selecting == nil {
                        // Some applications omit the Apple menu. Position alone is insufficient.
                        let title = get(element, kAXTitleAttribute) as? String ?? ""
                        apple = ["Apple", "", "苹果", "蘋果"].contains(title)
                    }
                    stack.append((element, depth + 1, apple))
                }
            }
            guard let rawMods = values[1] as? NSNumber,
                  let mods = Keys.menuModifiers(rawMods.intValue),
                  let enabled = (values[4] as? NSNumber)?.boolValue else { continue }
            let char = values[3] as? String ?? ""
            let virtual = (values[2] as? NSNumber).flatMap { UInt16(exactly: $0.intValue) }
            guard let code = virtual ?? layout.lookup(char),
                  let key = Keys.make(code, mods, layout.id) else { continue }
            // Traverse every branch to detect duplicates, but only query titles
            // and actions for enabled matches when validating one shortcut.
            if let selecting, !enabled || key != selecting.shortcut { continue }
            let title = get(item, kAXTitleAttribute) as? String ?? ""
            let unnamed = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            var identifier: String?
            if unnamed, enabled, canPress(item) {
                identifier = get(item, kAXIdentifierAttribute) as? String
            }
            let command = Command(key, title: unnamed ? "" : title,
                                  opaqueID: identifier?.trimmingCharacters(in: .whitespacesAndNewlines))
            if !enabled { result.disabled.append(command); continue }
            if inAppleMenu { result.appleMenu[key, default: []].insert(command.title) }
            result.commands.append(command)
            if command == selecting { pressable = item }
        }
        guard !Task.isCancelled else { return MenuResult(partial: true) }
        guard window(pid) == start else { return MenuResult(windowChanged: true) }
        result.available = inspected > 1
        result.generation = start ?? 0
        return result
    }
}
