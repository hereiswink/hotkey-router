import Foundation
import RouterCore
import Testing
@testable import RouterMonitor

private let layout = Layout(id: "test", labels: [0: "A"])
private let both: Set<String> = [Launcher.skydive.rawValue, Launcher.uTools.rawValue]
private let optionSpace = Data(#"{"keyCode":49,"modifiers":524288,"key":"Space"}"#.utf8)
private let altSpace = Data(#"{"showHotKey":"Alt+Space","pluginDetachHotKey":"Command+D"}"#.utf8)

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
