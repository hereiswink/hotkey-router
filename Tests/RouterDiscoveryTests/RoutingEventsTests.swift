import AppKit
import RouterCore
import RouterDiscovery
import Testing
@testable import RouterMonitor

@Test func plainInputGateNeverDropsASupportedShortcut() {
    for code in UInt16(0)...127 {
        for flags: CGEventFlags in [[],.maskShift,.maskCommand,.maskAlternate,.maskControl,.maskSecondaryFn] {
            let key = Layout(id:"qa",labels:[:]).shortcut(code,flags:flags)
            if key != nil { #expect(InputGate.needsRouting(code:code,flags:flags)) }
        }
    }
    #expect(!InputGate.needsRouting(code:0,flags:[.maskShift]))
    #expect(InputGate.needsRouting(code:49,flags:.maskAlternate))
}

@Test @MainActor func inputWakeCoalescesAndNeverRunsInTheCallback() async {
    let wake = RoutingWake()
    var runs = 0
    for _ in 0..<6 { wake.schedule { runs += 1 } }
    #expect(runs == 0)
    for _ in 0..<100 where runs == 0 { await Task.yield() }
    #expect(runs == 1)
}

@Test func isolatedObservationsHaveIndependentLifetimes() {
    var sessions = DiscoverySessions<Int>()
    for value in 1...6 { sessions.freeze(value) }
    sessions.observing = 7
    #expect(sessions.sealed == [3,4,5,6])
    #expect(sessions.takeLatest { $0 < 6 } == 5)
    #expect(sessions.observing == 7 && sessions.sealed.isEmpty)
    sessions.freeze(8)
    sessions.invalidate()
    #expect(sessions.observing == nil && sessions.sealed.isEmpty)
}

@Test @MainActor func menuForecastNeverCreatesOrExecutesRules() throws {
    let layout = Layout(id:"qa",labels:[0:"A",8:"C"])
    let key = try #require(ShortcutForecast.parse("@$a",layout:layout))
    #expect(key == ShortcutForecast.parse("@A",layout:layout))
    #expect(key.modifiers == [.command,.shift])
    #expect(ShortcutForecast.parse("@@a",layout:layout) == nil)
    #expect(ShortcutForecast.parse("@a",layout:Layout(id:"qa",labels:[0:"A",2:"A"])) == nil)
    let copy = try #require(ShortcutForecast.parse("@c",layout:layout))
    let a = Command(key,title:"Search…")
    let model = Dashboard(nil)
    model.running = ["A","B","C","D"]
    model.catalogs["A"] = MenuResult(commands:[a,Command(copy,title:"Copy")],available:true)
    model.catalogs["B"] = MenuResult(commands:[Command(key,title:"Translate"),Command(copy,title:"复制")],available:true)
    model.catalogs["C"] = MenuResult(commands:[Command(key,title:"search...")],available:true)
    model.customKeys = ["A":[key],"D":[key],"stopped":[key]]
    #expect(model.candidates.isEmpty)
    #expect(model.shortcutRows("A", data: model.catalogs["A"]).first?.detail == "自定义菜单")
    #expect(model.book.history.isEmpty && model.book.rules.isEmpty && model.routable.isEmpty)
    model.running = ["A"]
    #expect(model.candidates.isEmpty)
}

@Test func stageMeasurementsAreBoundedAndExpire() {
    var samples = RouteDiagnostics.Measurements()
    for n in 1...200 { samples.append(n,at:Double(n)) }
    let summary = samples.summary(at:201)
    #expect(summary?.count == 128)
    #expect(summary?.p95Microseconds == 194)
    #expect(summary?.maxMicroseconds == 200)
    #expect(samples.summary(at:1400) == nil)
}

@Test @MainActor func replayOrdinaryInputAndCachedChords() throws {
    // Synthetic events are passed to the local filter, never posted to the OS.
    let layout = Layout(id:"qa",labels:[0:"A"])
    let key = try #require(layout.shortcut(0,flags:[.maskShift,.maskCommand]))
    let cache = [key:1]
    let plain = try #require(CGEvent(keyboardEventSource:nil,virtualKey:0,keyDown:true))
    plain.flags = []
    let monitor = Monitor()
    var plainTimes = [UInt64]()
    var lookupTimes = [UInt64]()
    var matched = 0
    for i in 0..<10_000 {
        let start = DispatchTime.now().uptimeNanoseconds
        let intercepted = monitor.handleInput(.keyDown,plain)
        let middle = DispatchTime.now().uptimeNanoseconds
        let sampled = layout.shortcut(UInt16(i % 2),flags:[.maskShift,.maskCommand])
        matched += sampled.flatMap { cache[$0] } ?? 0
        let end = DispatchTime.now().uptimeNanoseconds
        plainTimes.append(middle - start)
        lookupTimes.append(end - middle)
        if intercepted { Issue.record("Ordinary input was intercepted"); break }
    }
    #expect(matched == 5000)
    if plainTimes.count == 10_000 {
        print("10k synthetic P95 (ns): ordinary \(plainTimes.sorted()[9499]), layout + dictionary \(lookupTimes.sorted()[9499])")
    }
}

@Test @MainActor func sharedMacMenusDoNotCreatePhantomConflicts() throws {
    let model = Dashboard(nil)
    let force = try #require(Keys.make(53, [.command, .option], "qa"))
    let quit = Command(force, title: "强制退出…")
    let other = Command(force, title: "Force Quit…")
    model.running = ["A", "B"]
    model.catalogs["A"] = MenuResult(commands: [quit], available: true)
    model.catalogs["B"] = MenuResult(commands: [other], available: true)
    model.systems = [SystemBinding(id: 999, shortcut: force)]
    #expect(model.candidates.isEmpty)
    #expect(model.prediction(quit, in: "A", using: model.forecast) == nil)
    #expect(model.catalogs["A"]?.commands == [quit])

    let custom = Command(force, title: "停止调试")
    model.catalogs["B"] = MenuResult(commands: [custom], available: true)
    #expect(model.candidates.map(\.app) == ["B"])
    model.systems = []
    #expect(model.candidates.map(\.other) == ["macOS 菜单"])
    model.customKeys = ["B": [force]]
    #expect(model.prediction(quit, in: "A", using: model.forecast) == nil)
    #expect(model.book.rules.isEmpty)
}

@Test @MainActor func systemMenuOriginIsScopedToTheAction() throws {
    let model = Dashboard(nil)
    let key = try #require(Keys.make(0, [.control, .shift], "qa"))
    let system = Command(key, title: "系统操作")
    let app = Command(key, title: "应用操作")
    model.running = ["A"]
    model.catalogs["A"] = MenuResult(commands: [system, app], appleMenu: [key: [system.title]], available: true)
    model.systems = [SystemBinding(id: 60, shortcut: key)]
    #expect(model.candidates.map(\.command) == [app])
    #expect(model.candidates.first?.other == "切换输入源")
    #expect(model.catalogs["A"]?.commands.count == 2)
    #expect(!Command(key, title: "强制退出").isStandardMacAction)
}

@Test func commonMacActionsRequireMatchingShortcutAndTitle() throws {
    let cases: [(UInt16, Set<Shortcut.Modifier>, String)] = [
        (53, [.command, .option, .shift], "强制退出 Safari"),
        (12, [.command, .control], "锁定屏幕"),
        (12, [.command, .shift], "Log Out User…"),
        (4, [.command, .option], "Hide Others"),
        (3, [.command, .control], "退出全屏幕"),
        (49, [.command, .control], "Emoji & Symbols")
    ]
    for (code, modifiers, title) in cases {
        let key = try #require(Keys.make(code, modifiers, "qa"))
        #expect(Command(key, title: title).isStandardMacAction)
        #expect(!Command(key, title: "自定义命令").isStandardMacAction)
    }
}

@Test @MainActor func notesLocalShortcutsAndBackgroundAvailability() throws {
    let model = Dashboard(nil)
    let folder = Command(try #require(Keys.make(45, [.command, .shift], "qa")), title: "新建文件夹")
    let close = Command(try #require(Keys.make(13, [.command, .option], "qa")), title: "全部关闭")
    let font = Command(try #require(Keys.make(17, [.command], "qa")), title: "显示字体")
    model.running = ["Notes", "Terminal"]
    model.catalogs["Terminal"] = MenuResult(commands: [Command(folder.shortcut, title: "新建窗口"),
        Command(close.shortcut, title: "Close All")], available: true)
    model.systems = [SystemBinding(id: 999, shortcut: font.shortcut)]
    let front = MenuResult(commands: [folder, font], disabled: [close], available: true)
    model.updateCatalog("Notes", result: front, source: .foreground)
    #expect(model.shortcutRows("Notes", data: front).map(\.status) == [.available, .sameKey, .unavailable])
    #expect(model.candidates.map(\.command) == [font])
    model.onlyConflicts = true
    #expect(model.shortcutRows("Notes", data: front).map(\.command) == [font])
    let back = MenuResult(commands: [close], disabled: [folder, font], available: true)
    model.updateCatalog("Notes", result: back, source: .detail)
    #expect(model.shortcutRows("Notes", data: back).map(\.status) == [.unavailable])
    #expect(model.candidates.isEmpty)
    model.search = "新建"
    #expect(model.shortcutRows("Notes", data: back).isEmpty)
}
