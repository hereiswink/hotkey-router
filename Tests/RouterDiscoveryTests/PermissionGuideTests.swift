import AppKit
import SwiftUI
import Testing
@testable import RouterMonitor

@Test func permissionGuideAdvancesOnlyWhenTheSystemReportsAccess() {
    var steps = PermissionSteps(accessibility: false, inputMonitoring: false)
    #expect(steps.next == .accessibility && steps.completed == 0)
    steps.preferred = .inputMonitoring
    #expect(steps.next == .inputMonitoring && steps.completed == 0)
    steps.inputMonitoring = true
    #expect(steps.next == .accessibility && steps.completed == 1)
    steps.accessibility = true
    #expect(steps.next == nil && steps.completed == 2)
    steps.inputMonitoring = false
    #expect(steps.next == .inputMonitoring && steps.completed == 1)
}

@Test func guideFollowsSettingsAcrossDisplaysAndAvoidsSwitches() {
    let screen = CGRect(x: -1440, y: 180, width: 1440, height: 900)
    let display = CGRect(x: -1440, y: -180, width: 1440, height: 900)
    let area = screen.insetBy(dx: 10, dy: 34)
    func place(_ settings: CGRect) -> CGRect {
        GuidePlacement.frame(beside: settings, display: display, screen: screen,
                             visible: area, size: CGSize(width: 326, height: 380))
    }
    let settings = CGRect(x: -1400, y: -60, width: 720, height: 610)
    let right = place(settings)
    #expect(right.minX > settings.maxX && area.contains(right))
    #expect(right.maxY == screen.maxY - 120 - 36)
    let shifted = settings.offsetBy(dx: 580, dy: 60)
    let left = place(shifted)
    #expect(left.maxX < shifted.minX && area.contains(left))
    #expect(left.maxY == right.maxY - 60)
    let narrow = place(display)
    #expect(area.contains(narrow) && narrow.minX == area.minX)
}

@Test @MainActor func guideFitsEachStageIncludingManualFallback() {
    _ = NSApplication.shared
    for ax in [true, false] {
        for listen in [true, false] {
            for dragHelp in [false, true] {
                let state = PermissionSteps(accessibility: ax, inputMonitoring: listen)
                let view = PermissionGuideView(steps: state, opened: state.next, failed: !ax,
                                               recentlyGranted: ax && !listen ? .accessibility : nil,
                                               showDragHelp: dragHelp,
                                               open: { _ in }, close: {})
                let size = NSHostingView(rootView: view).fittingSize
                #expect(size.width == 326 && size.height > 100 && size.height < 520)
            }
        }
    }
}

@Test func guideVisibilityAllowsFinderOnlyWhileRevealingApp() {
    #expect(GuidePlacement.allowsVisibility(for: "com.apple.systempreferences", revealingInFinder: false))
    #expect(!GuidePlacement.allowsVisibility(for: "com.apple.finder", revealingInFinder: false))
    #expect(GuidePlacement.allowsVisibility(for: "com.apple.finder", revealingInFinder: true))
    #expect(!GuidePlacement.allowsVisibility(for: "com.apple.Safari", revealingInFinder: true))
}

@Test func labRequiresTheVerifiedOutcomeOfTheSamePress() {
    var lab = ShortcutLab()
    lab.start(at: 0)
    lab.capture(at: 1, summary: "配置同键", attempt: 6)
    #expect(!lab.receipt.contains("冲突"))
    lab.paired(6, app: "Receiver")
    lab.verified(7, responder: "Other")
    #expect(!lab.receipt.contains("冲突") && lab.receipt.contains("未确认"))
    lab.verified(6, responder: "Receiver")
    #expect(lab.receipt.contains("已核实本次冲突") && lab.receipt.contains("Receiver"))
    lab.start(at: 4)
    lab.capture(at: 5, summary: "配置同键", attempt: nil)
    lab.verified(6, responder: "Receiver")
    #expect(lab.receipt.isEmpty)
}

@Test @MainActor func verificationRequiresLiveListeningEvenWithBothPermissions() {
    let model = Dashboard(nil)
    model.layout = Layout(id: "test", labels: [:])
    model.ax = true
    model.status = "仅读菜单"
    #expect(model.verification.status == "需要授权")
    model.listen = true
    for automatic in [false, true] {
        model.active = automatic
        model.listenerAvailable = false
        #expect(model.verification.status == "仅读菜单")
        #expect(model.verification.message.contains("无法检测实际按键"))
        #expect(!model.verification.routing)
        model.listenerAvailable = true
        #expect(model.verification.status == (automatic ? "自动路由已开启" : "只读观察中"))
        #expect(model.verification.routing == automatic)
    }
    model.status = "接管已停止"
    #expect(!model.verification.routing)
    model.listenerAvailable = false
    model.status = "已保护"
    #expect(model.verification.status == "已保护")
    model.paused = true
    #expect(model.verification.status == "已暂停")
}
