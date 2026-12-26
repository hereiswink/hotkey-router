import Foundation
import RouterDiscovery

/// Opt-in QA assertions only. Neither discovery nor attribution consults expectations.
/// Each case is a bundle identifier followed by acceptable localized command names.
struct DiscoveryCheck {
    private let shortcut: String
    private let cases: [[String]]
    private let peer: String?

    init?(arguments: [String]) {
        guard arguments.contains("--diagnostics") else { return nil }
        func value(_ name: String) -> String? {
            guard let i = arguments.firstIndex(of: name), i+1 < arguments.count else { return nil }
            return arguments[i+1]
        }
        guard let key = value("--check-key"), let list = value("--check-menus") else { return nil }
        let groups = list.split(separator: ";").map { $0.split(separator: "|").map(String.init) }
        guard !key.isEmpty, !groups.isEmpty, groups.allSatisfy({ $0.count > 1 }) else { return nil }
        shortcut = key
        cases = groups
        peer = value("--check-peer")
    }

    private func titleMatches(_ command: Command, group: [String]) -> Bool {
        let title = command.title.trimmingCharacters(in: CharacterSet(charactersIn: " .…"))
        return group.dropFirst().contains(title)
    }

    func evaluate(commands: [Command], layout: Layout, front: String?) -> [String:Int] {
        guard let number = cases.firstIndex(where: { $0.first == front }) else { return [:] }
        let group = cases[number]
        let hits = commands.filter { layout.display($0.shortcut) == shortcut }
        return ["caseIndex": number + 1, "keyCount": hits.count,
                "titleCount": commands.filter { titleMatches($0, group: group) }.count,
                "exactCount": hits.filter { titleMatches($0, group: group) }.count]
    }

    func matches(command: Command, layout: Layout, front: String?, receiver: String?) -> Bool {
        guard let peer, peer == receiver, let group = cases.first(where: { $0.first == front }) else {
            return false
        }
        return layout.display(command.shortcut) == shortcut && titleMatches(command, group: group)
    }
}
