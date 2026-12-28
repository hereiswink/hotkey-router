import AppKit
import SwiftUI
import Foundation
import RouterCore
import RouterDiscovery
import Testing
import RouterDesign
@testable import RouterMonitor

@Test @MainActor func readableChordsKeepOrderAndLiteralKeys() {
    #expect(Keycaps(["⌘", "1"], interactive: true).spoken == "Command 加 1")
    #expect(Keycaps(["1"]).spoken == "1")
    #expect(Keycaps(["⇧", "⌘", "A"]).spoken == "Shift 加 Command 加 A")
    #expect(Keycaps(["⌃", "␣"]).spoken == "Control 加 空格")
    #expect(Keycaps(["⌥", "+"]).spoken == "Option 加 +")
    #expect(Keycaps([]).spoken.isEmpty)
}

@Test func permissionLinksHaveDistinctDestinations() {
    let base = "x-apple.systempreferences:com.apple.preference.security?"
    #expect(PrivacyPane.accessibility.destination?.absoluteString == base + "Privacy_Accessibility")
    #expect(PrivacyPane.inputMonitoring.destination?.absoluteString == base + "Privacy_ListenEvent")
}

@Test @MainActor func historyAdaptsWithoutGrowingPastFourRows() {
    #expect(HistoryPopover.height(0) == 292)
    #expect(HistoryPopover.height(1) == 268)
    #expect(HistoryPopover.height(2) > HistoryPopover.height(1))
    #expect(HistoryPopover.height(4) == 460)
    #expect(HistoryPopover.height(100) == HistoryPopover.height(4))
    #expect(HR.Space.history == NoticeLayout.topInset)
    #expect(HR.Window.noticeTop == 20)
}

@Test @MainActor func catalogShowsBothCountsAndKeepsTheLatestRead() {
    let model = Dashboard(nil)
    let item = Command(Shortcut(code: 0, area: .main, modifiers: [.command], layoutID: "test"), title: "Action")
    func snapshot(_ available: Int, _ disabled: Int) -> MenuResult {
        MenuResult(commands: Array(repeating: item, count: available),
                   disabled: Array(repeating: item, count: disabled), available: true)
    }
    let old = Date(timeIntervalSince1970: 100)
    let new = old.addingTimeInterval(2)
    model.updateCatalog("sample", result: snapshot(72,12), source: .foreground, at: old)
    model.updateCatalog("sample", result: snapshot(34,48), source: .detail, at: new)
    model.updateCatalog("sample", result: snapshot(72,12), source: .checkup, at: old)
    #expect(model.reads["sample"]?.change == "可用 72 → 34　不可用 12 → 48")
    #expect(model.catalogs["sample"]?.commands.count == 34)
}

@Test @MainActor func conflictRowsShareTheWidestKeyColumn() {
    let short = ["⇧", "⌘", "A"]
    let long = ["⌃", "⌥", "⌘", "空格"]
    let width = HomeView.chordColumn([short, long])
    #expect(width == HomeView.chordColumn([long, short]))
    #expect(width == HomeView.chordColumn([long]))
    #expect(width > HomeView.chordColumn([short]))
    #expect(HomeView.chordColumn([]) >= 112)
}

@Test func dashboardMetricsScaleWithinReadableBounds() {
    let narrow = PanelMetrics(size: .init(width: 820, height: 570))
    let normal = PanelMetrics()
    let wide = PanelMetrics(size: .init(width: 1440, height: 1000))
    #expect(narrow.compact && !normal.compact)
    #expect(narrow.button >= 32 && normal.button == HR.Control.button)
    #expect(wide.button > normal.button)
    #expect(narrow.sidebar < normal.sidebar && normal.sidebar < wide.sidebar)
    #expect(narrow.icon < normal.icon && normal.icon < wide.icon)
    #expect(narrow.font >= 13)
    #expect(PanelMetrics(size: .init(width: 3000, height: 2000)) == wide)
    #expect(PanelMetrics(size: .init(width: 1440, height: 570)).button == narrow.button)
}

@Test @MainActor func preferenceColumnsAlignRegardlessOfNameLengthAndOrder() {
    var columns = PreferenceColumns()
    columns.include(local: "IntelliJ IDEA", peer: "夸克")
    columns.include(local: "访达", peer: "macOS")
    let normal = columns.widths(in: 620)
    var reversed = PreferenceColumns()
    reversed.include(local: "访达", peer: "macOS")
    reversed.include(local: "IntelliJ IDEA", peer: "夸克")
    #expect(reversed.widths(in: 620) == normal)
    #expect(normal[1] > normal[2])

    columns.include(local: String(repeating: "长名称", count: 20), peer: "Lark")
    let narrow = columns.widths(in: 420)
    #expect(narrow[0] == normal[0])
    #expect(narrow[2] == normal[2])
    #expect(narrow.reduce(0, +) == 420)
    columns.include(local: "访达", peer: String(repeating: "接收应用", count: 20))
    let both = columns.widths(in: 420)
    #expect(both[1] == both[2])
    #expect(both.reduce(0, +) == 420)
}

@Test func noticeAttachesToMenuBarAndStaysOnActiveScreen() {
    let area = CGRect(x: -1440, y: 40, width: 1440, height: 845)
    let size = CGSize(width: 410, height: 132)
    let button = CGRect(x: -510, y: 885, width: 80, height: 24)
    let rect = NoticeLayout.frame(visible: area, button: button, size: size)
    #expect(rect.midX == button.midX)
    #expect(rect.maxY == area.maxY)
    #expect(NoticeLayout.topInset == 20)
    for x in [-1440.0, -30.0] {
        let edge = CGRect(x: x, y: 885, width: 30, height: 24)
        #expect(area.contains(NoticeLayout.frame(visible: area, button: edge, size: size)))
    }
    #expect(NoticeLayout.frame(visible: area, button: nil, size: size).midX == area.midX)
}

@Test func permissionPromptWithoutScreenshotFinishesOnlyTheVisibleCheck() throws {
    let key = Shortcut(code: 0, area: .main, modifiers: [.command,.shift], layoutID: "test")
    var observation = try #require(ObservationWindow(shortcut: key, commands: [Command(key,title:"Test")],
        system: [], front: 1, at: 100, source: nil))
    observation.receipt(pressed:true, at:100, pid:2)
    observation.release(code:0, at:200)
    observation.receipt(pressed:false, at:200, pid:2)
    #expect(observation.outcome(after:300_000_000) == .waiting)
    var feedback = CheckFeedback()
    let notice = VerificationNotice(attempt: 1, front: "editor", peer: "external", keys: ["⇧","⌘","A"])
    feedback.finish(1)
    #expect(feedback.result == nil)
    feedback.presented(notice)
    feedback.finish(0)
    #expect(feedback.result == nil)
    #expect(observation.outcome(after:2_000_000_001) == .inconclusive)
    feedback.finish(1)
    #expect(feedback.advance(front: "external", elapsed: 1) == notice)
    #expect(CheckFeedback.hint(notice).contains("权限提示"))
    #expect(feedback.advance(front: "editor", elapsed: 4) == notice)
    #expect(feedback.advance(front: "editor", elapsed: 1) == nil)
}

@Test func previousCheckCannotResurfaceInAnotherApplication() {
    let key = VerificationNotice(attempt: 1, front: "editor", peer: nil, keys: ["⌃","空格"])
    var feedback = CheckFeedback()
    feedback.presented(key)
    feedback.finish(1)
    #expect(!CheckFeedback.hint(key).contains("权限"))
    #expect(feedback.advance(front: "unrelated", elapsed: 0) == nil)
    #expect(feedback.advance(front: "editor", elapsed: 0) == nil)
}

@Test @MainActor func menuNoticeFitsThePermissionHintWithoutClipping() {
    _ = NSApplication.shared
    let windows = Windows(Dashboard(nil))
    let key = VerificationNotice(attempt: 1, front: "test.editor", peer: "test.peer", keys: ["⇧","⌘","A"])
    let progress = windows.noticeContent("正在核对快捷键响应", key, hint: nil, availableWidth: 1440)
    let result = windows.noticeContent(CheckFeedback.title, key, hint: CheckFeedback.hint(key), availableWidth: 1440)
    #expect(progress.fittingSize.width == 410)
    #expect(progress.fittingSize.height >= 79)
    #expect(result.fittingSize.height > progress.fittingSize.height)
    #expect(result.fittingSize.height < 200)
}

@Test @MainActor func menuHistoryRetainsOnlyTheLatestTransientCheck() {
    let model = Dashboard(nil)
    let windows = Windows(model)
    let notice = VerificationNotice(attempt: 7, front: "test.editor", peer: "test.peer.helper", keys: ["⌘","A"])
    #expect(notice.includes("test.peer"))
    #expect(!notice.includes("test.peer2"))
    windows.feedback.presented(notice)
    windows.feedback.finish(7)
    model.lastCheck = (notice, Date())
    windows.clearCheck()
    #expect(model.lastCheck == nil)
    #expect(windows.feedback.result == nil)
    #expect(model.book.rules.isEmpty && model.book.history.isEmpty)
}

@Test @MainActor func backgroundFillTracksTheObservationDeadline() {
    let start: UInt64 = 50
    #expect(VerificationFill.fraction(since: start, now: start - 1) == 0)
    #expect(VerificationFill.fraction(since: start, now: start + ObservationWindow.lifetime / 2) == 0.5)
    #expect(VerificationFill.fraction(since: start, now: start + ObservationWindow.lifetime + 1) == 1)
}

@Test @MainActor func historyGrowsDownwardFromTheKeyboardButton() {
    let model = Dashboard(nil)
    let area = CGRect(x: 0, y: 0, width: 1512, height: 946)
    let button = CGRect(x: 1098, y: 946, width: 28, height: 24)
    func frame() -> CGRect {
        NoticeLayout.frame(visible: area, button: button,
            size: CGSize(width: HR.Window.historyWidth, height: HistoryPopover.totalHeight(model)))
    }
    let before = frame()
    model.lastCheck = (VerificationNotice(front: "editor", peer: "external", keys: ["⌃","A"]), Date())
    let after = frame()
    #expect(before.midX == button.midX && after.midX == before.midX)
    #expect(before.maxY == area.maxY && after.maxY == before.maxY)
    #expect(after.minY < before.minY)
    #expect(HR.Space.history >= NoticeLayout.topInset)
}

@Test func recipientFeedbackDoesNotRequireAnActionTitleOrPriorProgress() {
    var feedback = CheckFeedback()
    let detail = VerificationNotice(attempt: 2, front: "editor", peer: "peer", keys: ["⌘", "A"], result: .notified)
    feedback.showRecipient(detail)
    #expect(feedback.advance(front: "peer", elapsed: 1)?.peer == "peer")
    #expect(detail.heading.contains("接收应用"))
    #expect(CheckFeedback.hint(detail).contains("未接管"))
    #expect(feedback.advance(front: "other", elapsed: 1) == nil)
    #expect(feedback.advance(front: "editor", elapsed: 1) == nil)
}

@Test func menuAnchorSurvivesStatusTitleAndHeightChanges() {
    let screen = CGRect(x:0,y:0,width:1440,height:900)
    let icon = CGRect(x:900,y:900,width:28,height:24)
    let expanded = CGRect(x:820,y:900,width:108,height:24)
    var anchor = MenuAnchor()
    func frame(_ button: CGRect?, _ height: CGFloat) -> CGRect {
        NoticeLayout.frame(visible:screen,button:anchor.resolve(display:screen,button:button),
                           size:CGSize(width:400,height:height))
    }
    let initial = frame(icon,86)
    #expect(frame(expanded,132).midX == initial.midX)
    #expect(frame(nil,460).midX == initial.midX)
    #expect(frame(expanded,460).maxY == initial.maxY)
    #expect(anchor.resolve(display:screen.offsetBy(dx:-1440,dy:0),button:expanded) == expanded)
    anchor = MenuAnchor()
    #expect(frame(expanded,86).midX == expanded.midX)
}

@Test @MainActor func chooserKeepsItsSizeAcrossModifierAndHintChanges() {
    let focus = PickerFocus()
    for state in [false,true] {
        focus.remembering = state
        focus.row = state ? .external : .foreground
        for hints in [false,true] {
            let card = RouteCard(localTitle:"Find Action…",localName:String(repeating:"应用名",count:20),
                                 peerName:"Lark",localIcon:nil,peerIcon:nil,external:"",
                                 keys:["⇧","⌘","A"],hints:hints,demo:false,focus:focus,choose:{ _ in })
            #expect(NSHostingView(rootView:card).fittingSize == RoutePanel.cardSize)
        }
    }
    #expect(HR.Radius.panel == HR.Radius.notice)
    #expect(HR.Control.button == 34)
}

@Test func managerFollowsSourceDisplayAndPreservesManualPosition() {
    let minimum = CGSize(width: 820, height: 570)
    let original = CGRect(x: 37, y: 70, width: 1008, height: 715)
    let primary = CGRect(x: 0, y: 0, width: 1512, height: 949)
    let portrait = CGRect(x: -3953, y: -344, width: 945, height: 1650)
    let above = CGRect(x: 0, y: 982, width: 1440, height: 850)
    #expect(PanelLayout.managerFrame(original, onSameScreen: true, visible: primary, minimum: minimum) == original)
    for area in [primary, portrait, above] {
        let placed = PanelLayout.managerFrame(original, onSameScreen: false, visible: area, minimum: minimum)
        #expect(area.contains(placed))
        #expect(abs(area.midX - placed.midX) <= 0.5)
        #expect(abs(area.midY - placed.midY) <= 0.5)
        #expect(placed.width == min(area.width, original.width))
        #expect(placed.height == original.height)
    }
    let small = CGRect(x: 0, y: -540, width: 960, height: 510)
    let clipped = PanelLayout.managerFrame(original, onSameScreen: false, visible: small, minimum: minimum)
    #expect(clipped.height == minimum.height && clipped.maxY == small.maxY)
}

@Test @MainActor func statusMenuTargetsEachConnectedDisplay() throws {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1008, height: 715),
                          styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
    window.contentMinSize = CGSize(width: 820, height: 570)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let target = NSObject()
    for (index, screen) in NSScreen.screens.enumerated() {
        let click = CGPoint(x: screen.frame.midX, y: screen.frame.maxY)
        let source = try #require(Monitor.menuScreen(at: click))
        #expect(source == screen)
        let menu = Monitor.serviceMenu(paused: false, target: target, screen: source)
        let display = try #require(menu.item(withTitle: "打开面板")?.representedObject as? NSScreen)
        PanelLayout.placeManager(window, on: display, creating: index == 0)
        #expect(window.screen == screen)
        if screen.visibleFrame.width >= window.frame.width && screen.visibleFrame.height >= window.frame.height {
            #expect(screen.visibleFrame.contains(window.frame))
        }
        if let bounds = screen.displayBounds {
            #expect(NSScreen.forWindow(bounds) == screen)
        }
    }
}

@Test @MainActor func serviceControlsKeepHistoryAndExitAccessible() {
    #expect(Monitor.statusAction(right:false,flags:[]) == .history)
    #expect(Monitor.statusAction(right:false,flags:.option) == .toggle)
    #expect(Monitor.statusAction(right:false,flags:.control) == .menu)
    #expect(Monitor.statusAction(right:true,flags:.option) == .menu)
    let target = NSObject()
    for paused in [false,true] {
        let menu = Monitor.serviceMenu(paused:paused,target:target)
        let actions = menu.items.filter { !$0.isSeparatorItem }
        #expect(actions.map(\.title) == [paused ? "恢复服务" : "暂停服务","打开面板","退出热键路由"])
        #expect(actions.allSatisfy { $0.target === target && $0.action != nil })
    }
}

@Test @MainActor func menuBarServiceStateTakesPriorityOverChoice() {
    #expect(Monitor.statusWidth == 32)
    for paused in [true, false] {
        for blocked in [true, false] {
            for authorized in [true, false] {
                let choice = MenuChoice(.once(.external), automatic: false, now: 10)
                let mark = MenuMark(paused: paused, blocked: blocked, authorized: authorized, choice: choice, now: 10)
                let expected: MenuMark = paused ? .paused : blocked || !authorized ? .attention : .external
                #expect(mark == expected)
                let image = mark.image()
                #expect(image.size == NSSize(width:20,height:18))
                #expect(image.tiffRepresentation != nil)
            }
        }
    }
}

@Test func menuChoiceOnlyFlashesConfirmedManualSelections() {
    func mark(_ choice: MenuChoice?, _ now: Double) -> MenuMark {
        MenuMark(paused: false, blocked: false, authorized: true, choice: choice, now: now)
    }
    #expect(mark(nil, 10) == .routing)
    #expect(mark(MenuChoice(.cancel, automatic: false, now: 10), 10) == .routing)
    for target in Destination.allCases {
        let expected: MenuMark = target == .foreground ? .foreground : .external
        for intent in [SelectionIntent.once(target), .remember(target)] {
            let choice = MenuChoice(intent, automatic: false, now: 10)
            #expect(mark(choice, 10) == expected)
            #expect(mark(choice, 10.99) == expected)
            #expect(mark(choice, 11) == .routing)
            #expect(mark(MenuChoice(intent, automatic: true, now: 10), 10) == .routing)
        }
    }
}

@Test @MainActor func menuMarkKeepsOpticalBoundsAndFillsOnlyTheChosenKeycap() throws {
    for mark in MenuMark.allCases {
        let image = mark.image()
        #expect(image.isTemplate == (mark != .foreground && mark != .external))
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            let appearance = try #require(NSAppearance(named: name))
            for scale in [1, 2] {
                let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 20 * scale,
                    pixelsHigh: 18 * scale, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                    isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
                let context = try #require(NSGraphicsContext(bitmapImageRep: bitmap))
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = context
                context.cgContext.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
                appearance.performAsCurrentDrawingAppearance {
                    image.draw(in: CGRect(origin: .zero, size: image.size))
                }
                NSGraphicsContext.restoreGraphicsState()

                // Check the actual ink, independently of the status button and image canvas.
                // Half-point edges can cover an extra pixel on each side at 1×.
                var ink = CGRect.null
                for y in 0..<bitmap.pixelsHigh {
                    for x in 0..<bitmap.pixelsWide {
                        if let pixel = bitmap.colorAt(x: x, y: y), pixel.alphaComponent > 0.4 {
                            ink = ink.union(CGRect(x: x, y: y, width: 1, height: 1))
                        }
                    }
                }
                #expect(ink.midY == CGFloat(9 * scale))
                #expect(ink.height == (scale == 2 ? 26 : 14))
                #expect(ink.maxX == CGFloat(18 * scale))
                #expect(ink.minX == CGFloat((mark == .attention ? 3 : 2) * scale))

                // Bitmap samples start at the top, matching picker order.
                for (y, branch) in [(5, MenuMark.foreground), (13, .external)] {
                    let center = try #require(bitmap.colorAt(x: 15 * scale, y: y * scale))
                    let edge = try #require(bitmap.colorAt(x: 17 * scale, y: y * scale))
                    #expect(edge.alphaComponent > 0.8)
                    if mark == branch {
                        #expect(center.alphaComponent > 0.9)
                        #expect(center.blueComponent > center.redComponent)
                        #expect((center.greenComponent > center.redComponent) == (branch == .foreground))
                    } else {
                        #expect(center.alphaComponent < 0.1)
                    }
                }
            }
        }
    }
}

@Test @MainActor func panelCommandsRequireActiveAppAndCommandOnly() {
    let commands: [(String, Monitor.PanelCommand)] = [("q", .quit), ("w", .close), (",", .settings)]
    for (key, action) in commands {
        #expect(Monitor.panelCommand(active: true, key: key, flags: .command) == action)
        #expect(Monitor.panelCommand(active: false, key: key, flags: .command) == nil)
        #expect(Monitor.panelCommand(active: true, key: key.uppercased(), flags: [.command, .capsLock]) == action)
        for flags: NSEvent.ModifierFlags in [[], .control, [.command, .shift], [.command, .option], [.command, .control]] {
            #expect(Monitor.panelCommand(active: true, key: key, flags: flags) == nil)
        }
    }
    #expect(Monitor.panelCommand(active: true, key: "x", flags: .command) == nil)
}

@Test @MainActor func extendedChordsRetainEveryModifierAndFitThePicker() throws {
    _ = NSApplication.shared
    let layout = Layout(id: "test", labels: [:])
    let flags: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate, .maskControl, .maskSecondaryFn]
    let key = try #require(layout.shortcut(49, flags: flags))
    let full = layout.caps(key)
    #expect(full == ["Fn", "⌃", "⌥", "⇧", "⌘", "空格"])
    for count in 4...6 {
        let keys = Array(full.suffix(count))
        let caps = Keycaps(keys)
        #expect(caps.spoken.components(separatedBy: " 加 ").count == count)
        let width = NSHostingView(rootView: caps).fittingSize.width
        #expect(HomeView.chordColumn([keys]) >= width)
        let metrics = KeyMetrics(scale: 1.14)
        let wide = NSHostingView(rootView: caps.environment(\.keyMetrics, metrics)).fittingSize.width
        #expect(wide > width)
        #expect(HomeView.chordColumn([keys], metrics: metrics) >= wide)
        #expect(width < HR.Window.chooserWidth - 2 * HR.Space.panel - 210)
        let raised = NSHostingView(rootView: Keycaps(keys, interactive: true))
        #expect(raised.fittingSize.width < HR.Window.historyWidth - 2 * HR.Space.history - 120)
    }
}

@Test @MainActor func functionStripPreservesPhysicalKeyOrderAndExtendedEvents() {
    let standard = FunctionView.visibleKeys(filter: nil, eventCode: nil)
    #expect(standard == Array(0..<12))
    #expect(FunctionView.visibleKeys(filter: 7, eventCode: nil) == [7])
    #expect(Keys.functionCodes[7] == 100)
    #expect(FunctionView.visibleKeys(filter: nil, eventCode: Keys.functionCodes[11]) == standard)
    #expect(FunctionView.visibleKeys(filter: nil, eventCode: Keys.functionCodes[12]) == Array(Keys.functionCodes.indices))
    #expect(FunctionView.visibleKeys(filter: 99, eventCode: nil) == standard)
}

@Test @MainActor func dockIconFollowsMainWindowLifecycle() {
    _ = NSApplication.shared
    #expect(Windows.activationPolicy(mainWindowOpen: true) == .regular)
    #expect(Windows.activationPolicy(mainWindowOpen: false) == .accessory)

    let model = Dashboard(nil)
    let windows = Windows(model)
    var policies: [NSApplication.ActivationPolicy] = []
    windows.applyActivationPolicy = { policy in
        let changed = policies.last != policy
        policies.append(policy)
        return changed
    }

    windows.show()
    #expect(model.visible)
    #expect(policies == [.regular])

    windows.manager?.close()
    #expect(!model.visible)
    #expect(policies == [.regular, .accessory])

    windows.show()
    #expect(model.visible)
    #expect(policies == [.regular, .accessory, .regular])

    windows.manager?.close()
    #expect(policies == [.regular, .accessory, .regular, .accessory])
}

@Test @MainActor func mainMenuAndDockMenuExposeStandardWindowAndServiceActions() throws {
    let target = NSObject()
    let bar = Monitor.mainMenu(target: target)
    let submenus = bar.items.compactMap(\.submenu)
    #expect(submenus.map(\.title) == ["热键路由", "编辑", "窗口"])
    #expect(submenus[0].items.contains { $0.title == "设置…" && $0.keyEquivalent == "," && $0.target === target })
    #expect(submenus[0].items.contains { $0.title == "退出热键路由" && $0.keyEquivalent == "q" && $0.target === target })
    #expect(submenus[1].items.contains { $0.keyEquivalent == "c" })
    #expect(submenus[1].items.contains { $0.keyEquivalent == "v" })
    #expect(submenus[2].items.contains { $0.title == "关闭窗口" && $0.keyEquivalent == "w" })
    #expect(submenus[2].items.contains { $0.title == "最小化" && $0.keyEquivalent == "m" })

    for paused in [false, true] {
        let dock = Monitor.dockMenu(paused: paused, target: target)
        #expect(dock.items.map(\.title) == [paused ? "恢复服务" : "暂停服务", "设置…"])
        #expect(dock.items.allSatisfy { $0.target === target && $0.action != nil })
    }
}

@Test @MainActor func managerRechecksPlacementAfterOrdering() async throws {
    _ = NSApplication.shared
    let windows = Windows(Dashboard(nil))
    windows.applyActivationPolicy = { _ in true }
    let target = try #require(NSScreen.screens.last)
    windows.show(on: target)
    let window = try #require(windows.manager)
    defer { window.close() }
    let expected = window.frame
    // Simulate AppKit restoring a previous position during activation.
    window.setFrameOrigin(CGPoint(x: target.visibleFrame.minX - 100, y: expected.minY))
    await withCheckedContinuation { continuation in
        DispatchQueue.main.async { continuation.resume() }
    }
    #expect(window.screen == target)
    #expect(window.frame == expected)
}
