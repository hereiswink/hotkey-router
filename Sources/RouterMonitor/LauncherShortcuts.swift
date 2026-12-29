import CoreGraphics
import Foundation
import RouterCore
import RouterDiscovery

// Preference matches are advisory only. They are neither AX commands nor proof of delivery.
enum Launcher: String, CaseIterable, Sendable {
    case skydive = "com.openai.sky.dive"
    case uTools = "org.yuanli.utools"

    var name: String {
        switch self {
        case .skydive: "Skydive"
        case .uTools: "uTools"
        }
    }

    static func active(in running: Set<String>) -> [Self] {
        allCases.filter { running.contains($0.rawValue) }
    }

    func settings() -> Data? {
        switch self {
        case .skydive:
            // The shared preference domain differs from the running app's bundle ID.
            return CFPreferencesCopyValue("skydive.launcherShortcut" as CFString,
                "com.openai.Tinysky" as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? Data
        case .uTools:
            guard let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
                .first?.appendingPathComponent("uTools/settings"),
                let file = try? FileHandle(forReadingFrom: url) else { return nil }
            defer { try? file.close() }
            return try? file.read(upToCount: 1_048_576)
        }
    }

    func shortcut(from data: Data, layout: Layout) -> Shortcut? {
        switch self {
        case .skydive:
            struct Binding: Decodable { let keyCode: UInt16; let modifiers: UInt64 }
            let supported: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate, .maskControl, .maskSecondaryFn]
            guard let binding = try? JSONDecoder().decode(Binding.self, from: data),
                  binding.modifiers & ~supported.rawValue == 0 else { return nil }
            return layout.shortcut(binding.keyCode, flags: CGEventFlags(rawValue: binding.modifiers))
        case .uTools:
            struct Settings: Decodable { let showHotKey: String }
            guard let settings = try? JSONDecoder().decode(Settings.self, from: data) else { return nil }
            return Self.accelerator(settings.showHotKey, layout: layout)
        }
    }

    private static func accelerator(_ value: String, layout: Layout) -> Shortcut? {
        let parts = value.lowercased().split(separator: "+", omittingEmptySubsequences: false)
        guard let key = parts.last else { return nil }
        var modifiers = Set<Shortcut.Modifier>()
        for part in parts.dropLast() {
            let modifier: Shortcut.Modifier
            switch part {
            case "alt", "option": modifier = .option
            case "cmd", "command", "cmdorctrl", "commandorcontrol": modifier = .command
            case "ctrl", "control": modifier = .control
            case "shift": modifier = .shift
            default: return nil
            }
            guard modifiers.insert(modifier).inserted else { return nil }
        }
        let code: UInt16
        switch key {
        case "space": code = 49
        case "tab": code = 48
        case "return", "enter": code = 36
        case "esc", "escape": code = 53
        default:
            if let index = Keys.functionCodes.indices.first(where: { key == "f\($0 + 1)" }) {
                code = Keys.functionCodes[index]
            } else {
                guard key.count == 1, let match = layout.lookup(String(key)) else { return nil }
                code = match
            }
        }
        return Keys.make(code, modifiers, layout.id)
    }
}

struct LauncherMatch: Equatable, Sendable {
    let shortcut: Shortcut
    let owners: [Launcher]
    var names: String { owners.map(\.name).joined(separator: "、") }
    var labHint: String {
        RouteDiagnostics.isCandidate(shortcut, known: false)
            ? "唤起快捷键设置" : "实验室检测需匹配唯一的前台菜单命令"
    }

    static func scan(running: Set<String>, layout: Layout,
                     read: (Launcher) -> Data? = { $0.settings() }) -> [Self] {
        let active = Launcher.active(in: running)
        guard active.count >= 2 else { return [] }
        var groups = [Shortcut: [Launcher]]()
        for app in active {
            guard let data = read(app), let key = app.shortcut(from: data, layout: layout) else { continue }
            groups[key, default: []].append(app)
        }
        return groups.compactMap { key, owners in
            owners.count > 1 ? Self(shortcut: key, owners: owners) : nil
        }
    }
}
