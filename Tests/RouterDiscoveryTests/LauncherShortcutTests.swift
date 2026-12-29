import Foundation
import RouterCore
import Testing
@testable import RouterMonitor

private let layout = Layout(id: "test", labels: [0: "A"])
private let both: Set<String> = [Launcher.skydive.rawValue, Launcher.uTools.rawValue]
private let optionSpace = Data(#"{"keyCode":49,"modifiers":524288,"key":"Space"}"#.utf8)
private let altSpace = Data(#"{"showHotKey":"Alt+Space","pluginDetachHotKey":"Command+D"}"#.utf8)

@Test func labHintMatchesTheCaptureFilterForLauncherShortcuts() throws {
    for (code, accelerator, requiresMenu) in [(48, "Alt+Tab", true), (49, "Alt+Space", false),
                                               (0, "Alt+A", true)] {
        let matches = LauncherMatch.scan(running: both, layout: layout) { owner in
            owner == .skydive
                ? Data(#"{"keyCode":\#(code),"modifiers":524288}"#.utf8)
                : Data(#"{"showHotKey":"\#(accelerator)"}"#.utf8)
        }
        let match = try #require(matches.first)
        #expect(match.labHint.contains("唯一的前台菜单命令") == requiresMenu)
        #expect(RouteDiagnostics.isCandidate(match.shortcut, known: false) == !requiresMenu)
        #expect(RouteDiagnostics.isCandidate(match.shortcut, known: true))
    }
    var lab = ShortcutLab()
    lab.start(at: 0)
    lab.expire(at: 30)
    #expect(lab.result.contains("检测范围") && !lab.result.contains("权限"))
    #expect(ShortcutLab.scopeHint.contains("⌥空格"))
}

@Test func launcherMatchNeedsNeitherMenuNorForegroundCommand() throws {
    let result = LauncherMatch.scan(running: both, layout: layout) { $0 == .skydive ? optionSpace : altSpace }
    let key = Shortcut(code: 49, area: .main, modifiers: [.option], layoutID: "test")
    #expect(result == [LauncherMatch(shortcut: key, owners: [.skydive, .uTools])])
    #expect(result.first?.names == "Skydive、uTools")
}

@Test func launcherScanRequiresTwoRunningOwnersAndMatchingSettings() {
    for app in Launcher.allCases {
        let result = LauncherMatch.scan(running: [app.rawValue, "other"], layout: layout) { _ in
            Issue.record("Unexpected preference read for a single launcher")
            return nil
        }
        #expect(result.isEmpty)
    }
    for settings in [nil, "{}", "bad JSON", #"{"showHotKey":"Command+Space","pluginDetachHotKey":"Alt+Space"}"#,
                     #"{"showHotKey":"Alt+Shift+Space"}"#, #"{"showHotKey":"Alt+Unknown+Space"}"#,
                     #"{"showHotKey":"Alt+Alt+Space"}"#, #"{"showHotKey":"Alt++Space"}"#] {
        let matches = LauncherMatch.scan(running: both, layout: layout) {
            $0 == .skydive ? optionSpace : settings.map { Data($0.utf8) }
        }
        #expect(matches.isEmpty)
    }
    for value in [#"{"keyCode":49,"modifiers":524289}"#, #"{"keyCode":200,"modifiers":524288}"#, "{}"] {
        #expect(Launcher.skydive.shortcut(from: Data(value.utf8), layout: layout) == nil)
    }
}

@Test func launcherScanUsesConfiguredKeyAndCurrentLayout() {
    let changed = Data(#"{"keyCode":0,"modifiers":1179648}"#.utf8)
    let accelerator = Data(#"{"showHotKey":"Command+Shift+A"}"#.utf8)
    let matches = LauncherMatch.scan(running: both, layout: layout) { $0 == .skydive ? changed : accelerator }
    #expect(matches.first?.shortcut == Shortcut(code: 0, area: .main, modifiers: [.command, .shift], layoutID: "test"))
    let ambiguous = Layout(id: "other", labels: [0: "A", 1: "A"])
    #expect(Launcher.uTools.shortcut(from: accelerator, layout: ambiguous) == nil)
}

@Test @MainActor func launcherRefreshDropsStaleHintsBeforeTheNextPress() async {
    let model = Dashboard(nil)
    model.layout = layout
    model.running = both
    model.visible = true
    let matching: @Sendable (Launcher) -> Data? = { $0 == .skydive ? optionSpace : altSpace }
    await model.refreshLaunchers(read: matching)?.value
    #expect(model.launcherMatches.count == 1)

    let changed = model.refreshLaunchers {
        $0 == .skydive ? optionSpace : Data(#"{"showHotKey":"Command+Space"}"#.utf8)
    }
    // No suspension on the main actor yet: the next press cannot use the previous scan.
    #expect(model.launcherMatches.isEmpty)
    await changed?.value
    #expect(model.launcherMatches.isEmpty)

    let obsolete = model.refreshLaunchers(read: matching)
    let latest = model.refreshLaunchers { _ in nil }
    await latest?.value
    await obsolete?.value
    #expect(model.launcherMatches.isEmpty)

    let closing = model.refreshLaunchers(read: matching)
    model.visible = false
    await closing?.value
    #expect(model.launcherMatches.isEmpty)
}
