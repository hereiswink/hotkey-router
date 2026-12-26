import AppKit
import Carbon
import Security
import RouterDiscovery

/// The default monitor is listen-only. Routing is explicitly enabled by the user.
@MainActor final class Signals {
    private var ports: [(CFMachPort, CFRunLoopSource)] = []
    weak var owner: Monitor?

    var active: Bool {
        ports.count == 2 && ports.allSatisfy { CGEvent.tapIsEnabled(tap: $0.0) }
    }

    func start(_ monitor: Monitor, routing: Bool) {
        guard !active else { return }
        stop()
        owner = monitor
        let keyMask = [CGEventType.keyDown, .keyUp, .flagsChanged, .leftMouseDown, .rightMouseDown,
                       .otherMouseDown, .scrollWheel].reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let taps: [(CGEventTapLocation, CGEventMask)] = [
            (.cgSessionEventTap, keyMask), (.cgAnnotatedSessionEventTap, 1 << 14)
        ]
        for (point, mask) in taps {
            guard let tap = CGEvent.tapCreate(tap: point, place: .headInsertEventTap,
                options: routing ? .defaultTap : .listenOnly, eventsOfInterest: mask, callback: { _, type, event, info in
                    if let info {
                        let consumed: Bool = MainActor.assumeIsolated {
                            let input = Unmanaged<Signals>.fromOpaque(info).takeUnretainedValue()
                            guard let owner = input.owner else { return false }
                            return owner.handleInput(type, event)
                        }
                        if consumed { return nil }
                    }
                    return Unmanaged.passUnretained(event)
                }, userInfo: Unmanaged.passUnretained(self).toOpaque()),
                let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else { stop(); return }
            ports.append((tap, source))
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
        }
    }

    func stop() {
        for (tap, source) in ports {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            CFMachPortInvalidate(tap)
        }
        ports.removeAll()
        owner = nil
    }
}

struct Overlay: Hashable {
    static func belongsToReceiver(_ layers: Set<Overlay>, verify: (Overlay) -> Bool) -> Bool {
        !layers.isEmpty && layers.allSatisfy(verify)
    }

    let number: Int
    let pid: pid_t
}

// A registered key may raise a panel or activate an existing application window.
// An unchanged background window never counts. Only the receiving process is
// eligible here; helpers still need the stricter signed overlay path.
enum ReceiverInterface: Equatable {
    case panel, activated

    static func match(before: Set<Overlay>, visible: Set<Overlay>, receiver: pid_t,
                      active: pid_t?, focused: Set<pid_t>, evidence: ObservationWindow,
                      verify: (Overlay) -> Bool) -> Self? {
        guard receiver == evidence.notificationTarget,
              focused.isSubset(of: [receiver]), active == evidence.front || active == receiver,
              let own = visible.first(where: { $0.pid == receiver }) else { return nil }
        let added = visible.subtracting(before)
        guard added.allSatisfy({ $0.pid == receiver }) else { return nil }
        if active == receiver, focused.contains(receiver), verify(own) { return .activated }
        guard let panel = added.first, verify(panel) else { return nil }
        return .panel
    }
}

extension NSScreen {
    // WindowServer rows and display bounds share a top-left origin, unlike NSScreen.frame.
    var displayBounds: CGRect? {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        else { return nil }
        return CGDisplayBounds(number.uint32Value)
    }

    static func forWindow(_ bounds: CGRect?) -> NSScreen? {
        guard let bounds else { return main }
        let displays = screens
        guard let index = WindowSnapshot.displayIndex(for: bounds, screens: displays.map { $0.displayBounds ?? .null })
        else { return main }
        return displays[index]
    }
}

@MainActor
func screenBounds() -> [CGRect] {
    NSScreen.screens.compactMap { $0.displayBounds }
}

func sampleWindows(screens: [CGRect], rows: [[String: Any]]? = WindowSnapshot.rows(),
                   inspect: ((Set<Overlay>) -> Void)? = nil) -> Set<Overlay>? {
    guard let rows, !rows.isEmpty else { return nil }
    guard !screens.isEmpty else { return nil }
    var result: Set<Overlay> = []
    var ordinary: Set<Overlay> = []
    for row in rows {
        guard let pid = row[kCGWindowOwnerPID as String] as? Int32, pid != getpid(),
              let id = row[kCGWindowNumber as String] as? Int,
              let values = row[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: values) else { continue }
        let window = Overlay(number: id, pid: pid)
        let coversScreen = screens.contains {
            let hit = $0.intersection(bounds)
            return !hit.isNull && hit.width * hit.height >= $0.width * $0.height * 0.80
        }
        if coversScreen { result.insert(window) }
        // Include normal windows of all sizes (including maximized ones) in
        // both samples. A resize across the overlay threshold is not a new panel.
        if inspect != nil, bounds.width >= 160, bounds.height >= 45,
           let layer = row[kCGWindowLayer as String] as? Int, (0...3).contains(layer),
           (row[kCGWindowAlpha as String] as? Double ?? 1) > 0,
           screens.contains(where: { $0.intersects(bounds) }) {
            ordinary.insert(window)
        }
    }
    inspect?(ordinary)
    return result
}

struct SignedProcess: Equatable {
    let birth: Birth
    let team: String
    let executable: URL
    let unique: Data

    private static func publisher(_ guest: SecCode, info: [String: Any]) -> String? {
        if let team = info[kSecCodeInfoTeamIdentifier as String] as? String, !team.isEmpty { return team }
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString("anchor apple" as CFString, [], &requirement) == errSecSuccess,
              let requirement, SecCodeCheckValidity(guest, [], requirement) == errSecSuccess else { return nil }
        return "apple-platform"
    }

    init?(_ pid: pid_t) {
        // A restarted copy can have the same PID, path and signature.
        guard let start = Birth.read(pid) else { return nil }
        var guest: SecCode?
        let attrs = [kSecGuestAttributePid as String: pid] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attrs, [], &guest) == errSecSuccess,
              let guest, SecCodeCheckValidity(guest, [], nil) == errSecSuccess else { return nil }
        var raw: CFDictionary?
        var code: SecStaticCode?
        guard SecCodeCopyStaticCode(guest, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation),
                                           &raw) == errSecSuccess,
              let info = raw as? [String: Any],
              let team = Self.publisher(guest, info: info),
              let exe = info[kSecCodeInfoMainExecutable as String] as? URL,
              let unique = info[kSecCodeInfoUnique as String] as? Data,
              Birth.read(pid) == start else { return nil }
        birth = start
        self.team = team
        executable = exe.resolvingSymlinksInPath()
        self.unique = unique
    }
}

@MainActor
func verifiedOwner(_ overlay: Overlay, receiver: NSRunningApplication) -> SignedProcess? {
    guard !receiver.isTerminated, let url = receiver.bundleURL?.resolvingSymlinksInPath(),
          let main = SignedProcess(receiver.processIdentifier),
          let helper = SignedProcess(overlay.pid), helper.team == main.team,
          main.executable == receiver.executableURL?.resolvingSymlinksInPath(),
          helper.executable.path.hasPrefix(url.path + "/Contents/"),
          !receiver.isTerminated else { return nil }
    return helper
}

// Request a fresh list on every call. Never share a stale window list across dispatches.
enum WindowSnapshot {
    struct Route: Sendable {
        let layers: Set<Overlay>
        let local: Set<Int>
        let frontWindow: CGRect?
    }

    static func displayIndex(for window: CGRect, screens: [CGRect]) -> Int? {
        var best: Int?
        var area: CGFloat = 0
        for (index, screen) in screens.enumerated() {
            let hit = screen.intersection(window)
            if !hit.isNull, hit.width * hit.height > area {
                best = index
                area = hit.width * hit.height
            }
        }
        return best
    }

    // Rows are front to back. Skip menus and overlays when locating keyboard feedback.
    static func frontWindow(_ pid: pid_t, rows: [[String: Any]]) -> CGRect? {
        for row in rows {
            guard row[kCGWindowOwnerPID as String] as? Int32 == pid,
                  row[kCGWindowLayer as String] as? Int == 0,
                  (row[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let values = row[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: values),
                  bounds.width >= 160, bounds.height >= 45 else { continue }
            return bounds
        }
        return nil
    }

    // Both checks must describe the same instant. Local windows include
    // auxiliary panels outside the ordinary discovery layer range.
    static func route(_ pid: pid_t, screens: [CGRect], rows: [[String: Any]]? = rows()) -> Route? {
        guard let rows, let layers = sampleWindows(screens: screens, rows: rows) else { return nil }
        let ids = rows.compactMap { row -> Int? in
            guard row[kCGWindowOwnerPID as String] as? Int32 == pid,
                  let values = row[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: values), bounds.width >= 160,
                  bounds.height >= 45 else { return nil }
            return row[kCGWindowNumber as String] as? Int
        }
        return Route(layers: layers, local: Set(ids),
                     frontWindow: screens.count > 1 ? frontWindow(pid, rows: rows) : nil)
    }

    static func rows() -> [[String: Any]]? {
        let flags: CGWindowListOption = [.excludeDesktopElements, .optionOnScreenOnly]
        let listing = CGWindowListCopyWindowInfo(flags, kCGNullWindowID)
        return listing as? [[String: Any]]
    }
}
