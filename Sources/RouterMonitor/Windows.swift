import AppKit
import SwiftUI
import RouterCore
import RouterDesign
import RouterDiscovery

struct VerificationNotice: Equatable {
    var attempt: UInt64 = 0
    let front: String?
    let peer: String?
    let keys: [String]
    enum Result { case unresolved, notified, review, saving, unavailable }
    var result: Result = .unresolved
    var heading: String {
        switch result {
        case .unresolved: CheckFeedback.title
        case .notified: "已识别接收应用，动作未确认"
        case .review: "请确认接收应用是否响应"
        case .saving: "正在保存询问规则"
        case .unavailable: "本次未新增询问规则"
        }
    }

    func includes(_ bundle: String?) -> Bool {
        guard let bundle else { return false }
        if bundle == front || bundle == peer { return true }
        // Helper processes can pass focus back to their host. This match
        // controls only the notice, never routing or identity validation.
        guard let peer else { return false }
        return bundle.hasPrefix(peer + ".") || peer.hasPrefix(bundle + ".")
    }
}

// An unresolved check needs prior progress UI. A verified recipient can be shown immediately.
// This is transient UI state. It never supplies evidence to the router.
struct CheckFeedback {
    private(set) var shown: VerificationNotice?
    private(set) var result: VerificationNotice?
    private var remaining: TimeInterval = 0

    mutating func presented(_ detail: VerificationNotice) {
        shown = detail
        result = nil
    }

    mutating func cancel(_ attempt: UInt64) {
        if shown?.attempt == attempt { shown = nil }
        if result?.attempt == attempt { result = nil }
    }

    mutating func finish(_ attempt: UInt64) {
        guard let shown, shown.attempt == attempt else { return }
        self.shown = nil
        result = shown
        remaining = 6
    }

    mutating func showRecipient(_ detail: VerificationNotice) {
        shown = nil
        result = detail
        remaining = 6
    }

    mutating func advance(front: String?, elapsed: TimeInterval) -> VerificationNotice? {
        guard let detail = result else { return nil }
        guard detail.includes(front) else {
            result = nil
            return nil
        }
        remaining -= elapsed
        if remaining <= 0 { result = nil }
        return result
    }

    static let title = "未确认响应，本次未接管"
    static func hint(_ detail: VerificationNotice) -> String {
        if detail.result == .review { return "如已看到接收应用响应，请在一分钟内点击菜单栏分叉图标确认。" }
        if detail.result == .saving { return "保存后请返回原窗口。" }
        if detail.result == .unavailable { return "请在首页检查已有规则是否停用，并在设置中核对权限。" }
        if detail.result == .notified { return "本次未接管。如有权限提示，请处理后回到原窗口重试。" }
        return detail.peer == nil ? "请检查输入源是否切换，再回到原窗口重试。" :
            "如果弹出权限提示，请先处理，再回到原窗口重试。"
    }
}

// Capture the menu item once per presentation. AppKit resizes it when
// status text changes, including between verification and its result.
struct MenuAnchor {
    private var display: CGRect?
    private var button: CGRect?

    mutating func resolve(display frame: CGRect, button current: @autoclosure () -> CGRect?) -> CGRect? {
        if display != frame {
            display = frame
            button = current()
        }
        return button
    }
}

enum PanelLayout {
    static func centered(_ size: CGSize, in area: CGRect) -> CGRect {
        CGRect(x: (area.midX - size.width / 2).rounded(),
               y: min((area.midY - size.height / 2).rounded(), area.maxY - size.height),
               width: size.width, height: size.height)
    }

    @MainActor static func placeManager(_ window: NSWindow, on target: NSScreen, creating: Bool) {
        guard !window.styleMask.contains(.fullScreen) else { return }
        let minimum = window.frameRect(forContentRect: CGRect(origin: .zero, size: window.contentMinSize)).size
        let frame = managerFrame(window.frame, onSameScreen: !creating && window.screen == target,
                                 visible: target.visibleFrame, minimum: minimum)
        if frame != window.frame { window.setFrame(frame, display: window.isVisible) }
    }

    static func managerFrame(_ frame: CGRect, onSameScreen: Bool, visible: CGRect, minimum: CGSize) -> CGRect {
        if onSameScreen && visible.contains(frame) { return frame }
        let size = CGSize(width: max(minimum.width, min(frame.width, visible.width)),
                          height: max(minimum.height, min(frame.height, visible.height)))
        return centered(size, in: visible)
    }
}

enum NoticeLayout {
    static let topInset: CGFloat = HR.Window.noticeTop
    static func frame(visible: CGRect, button: CGRect?, size: CGSize) -> CGRect {
        let anchor = button?.midX ?? visible.midX
        let width = min(size.width, visible.width)
        let x = min(max(visible.minX, (anchor - width / 2).rounded()), visible.maxX - width)
        return CGRect(x: x, y: visible.maxY - size.height, width: width, height: size.height)
    }
}

// The fill measures elapsed verification time, not the likelihood of a match.
struct VerificationFill: View {
    let began: UInt64
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    static func fraction(since began: UInt64, now: UInt64) -> CGFloat {
        guard now > began else { return 0 }
        return min(1, CGFloat(now - began) / CGFloat(ObservationWindow.lifetime))
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 0.5 : 1.0 / 30)) { _ in
            let amount = Self.fraction(since: began, now: DispatchTime.now().uptimeNanoseconds)
            Rectangle()
                .fill(RouterTheme.emphasis(scheme).opacity(scheme == .dark ? 0.22 : 0.14))
                .scaleEffect(x: amount, y: 1, anchor: .leading)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct MenuSurface: ViewModifier {
    var checkingSince: UInt64? = nil
    var continuing = false
    var centered = false
    private let outline = RoundedRectangle(cornerRadius: HR.Radius.notice, style: .continuous)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var appeared = false

    func body(content: Content) -> some View {
        let open = continuing || appeared || reduceMotion
        content
            .background {
                if let checkingSince { VerificationFill(began: checkingSince) }
            }
            .background(scheme == .dark ? HR.Color.paperDark : HR.Color.paper)
            .clipShape(outline)
            .overlay { outline.strokeBorder(.primary.opacity(0.08), lineWidth: 1).allowsHitTesting(false) }
            .scaleEffect(open ? 1 : 0.98, anchor: centered ? .center : .top)
            .offset(y: open || centered ? 0 : -6)
            .opacity(open ? 1 : 0)
            .onAppear {
                withAnimation(reduceMotion ? nil : .easeOut(duration: Double(HR.Time.menuEnter) / 1000)) { appeared = true }
            }
    }
}

private final class HistoryPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    var dismiss: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { dismiss?() }
}

@MainActor
final class Windows: NSObject, NSWindowDelegate {
    let model: Dashboard
    var manager: NSWindow?
    private var historyAnchor = MenuAnchor()
    private var noticeAnchor = MenuAnchor()
    private var historyPanel: HistoryPanel?
    private var outsideClick: Any?
    private var localClick: Any?
    var historyVisible: Bool { historyPanel?.isVisible == true }
    var sample: NSPanel?
    var notice: NSPanel?
    var pending: (text:String, binding:RouterCore.Binding, left:Double)?
    private var lastTick = ProcessInfo.processInfo.systemUptime
    private var started = false
    weak var statusButton: NSStatusBarButton?
    var feedback = CheckFeedback()
    private var displayed: VerificationNotice?
    private var displayedText = ""
    static func activationPolicy(mainWindowOpen: Bool) -> NSApplication.ActivationPolicy {
        mainWindowOpen ? .regular : .accessory
    }
    var applyActivationPolicy: @MainActor (NSApplication.ActivationPolicy) -> Bool = { policy in
        guard NSApp.activationPolicy() != policy else { return false }
        return NSApp.setActivationPolicy(policy)
    }
    init(_ model: Dashboard) { self.model = model }

    private var presentation = 0

    func show(on target: NSScreen? = nil) {
        closeHistory()
        presentation += 1
        let request = presentation
        let creating = manager == nil
        if creating {
            let initial = NSSize(width: HR.Window.initialWidth, height: HR.Window.initialHeight)
            let minimum = NSSize(width: HR.Window.minWidth, height: HR.Window.minHeight)
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: initial),
                                  styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],
                                  backing:.buffered,defer:false)
            window.title = "热键路由"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.contentView = NSHostingView(rootView: DashboardView(model:model).ignoresSafeArea())
            window.contentMinSize = minimum
            window.setContentSize(initial)
            if target == nil { window.center() }
            manager = window
        }
        model.visible = true
        let becameRegular = applyActivationPolicy(Self.activationPolicy(mainWindowOpen: true))
        model.reload()
        model.refreshApps()
        if NSApp.isHidden { NSApp.unhide(nil) }
        NSApp.activate(ignoringOtherApps:true)
        if manager?.isMiniaturized == true { manager?.deminiaturize(nil) }
        if let window = manager, let target {
            PanelLayout.placeManager(window, on: target, creating: creating)
        }
        manager?.makeKeyAndOrderFront(nil)
        if becameRegular || target != nil {
            // Dock registration and ordering can change the frame after initial placement.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.presentation == request, self.model.visible,
                      let window = self.manager, window.isVisible, !window.isMiniaturized else { return }
                if becameRegular && !NSApp.isActive {
                    NSApp.activate(ignoringOtherApps: true)
                    window.makeKeyAndOrderFront(nil)
                }
                if let target, let screen = NSScreen.screens.first(where: { $0 == target }) {
                    PanelLayout.placeManager(window, on: screen, creating: false)
                }
            }
        }
        if !started && model.ax {
            started = true
            model.checkup()
        }
    }
    func windowWillClose(_ notification: Notification) {
        guard notification.object as? NSWindow === manager else { return }
        model.permissions.dismiss()
        model.visible = false
        model.report = nil
        model.events.removeAll()
        model.cancelScan()
        sample?.orderOut(nil)
        _ = applyActivationPolicy(Self.activationPolicy(mainWindowOpen: false))
    }
    private func buttonFrame(on screen: NSScreen) -> CGRect? {
        guard let button = statusButton, let window = button.window,
              window.screen == screen else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    func closeHistory() {
        if let outsideClick { NSEvent.removeMonitor(outsideClick) }
        if let localClick { NSEvent.removeMonitor(localClick) }
        outsideClick = nil
        localClick = nil
        historyPanel?.delegate = nil
        historyPanel?.orderOut(nil)
        historyPanel = nil
        historyAnchor = MenuAnchor()
    }

    func windowDidResignKey(_ notification: Notification) {
        guard let panel = historyPanel, notification.object as? NSWindow === panel else { return }
        // A second click on the menu item is handled by statusClicked on mouse-up.
        if let screen = panel.screen, NSEvent.pressedMouseButtons != 0,
           buttonFrame(on: screen)?.contains(NSEvent.mouseLocation) == true { return }
        closeHistory()
    }

    private func historyContent(for panel: NSPanel, source: NSScreen) -> NSView {
        // Read the source before show/preview dismisses the nonactivating panel.
        let popover = HistoryPopover(model: model, openPanel: { [weak self, weak panel] in
            let click = NSApp.currentEvent.flatMap { event -> NSScreen? in
                guard event.type == .leftMouseUp, event.window === panel, let panel else { return nil }
                return Monitor.menuScreen(at: panel.convertPoint(toScreen: event.locationInWindow))
            }
            self?.show(on: click ?? NSScreen.screens.first(where: { $0 == source }) ?? panel?.screen)
        }, preview: { [weak self, weak panel] binding in
            self?.preview(binding, on: panel?.screen)
        }, close: { [weak self] in self?.closeHistory() })
        let content = NSHostingView(rootView: popover.modifier(MenuSurface()))
        content.sizingOptions = []
        return content
    }

    private func layoutHistory(_ panel: NSPanel, on screen: NSScreen, click: CGPoint? = nil) {
        let size = NSSize(width: HR.Window.historyWidth, height: HistoryPopover.totalHeight(model))
        // A mirrored status item can report the window of another display.
        let button = historyAnchor.resolve(display: screen.frame,
            button: buttonFrame(on: screen) ?? click.map { CGRect(origin: $0, size: .zero) })
        let frame = NoticeLayout.frame(visible: screen.visibleFrame, button: button, size: size)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    func history(on screen: NSScreen, click: CGPoint) {
        if historyVisible {
            let sameScreen = historyPanel?.screen == screen
            closeHistory()
            if sameScreen { return }
        }
        dismissNotice()
        model.reload()
        let panel = HistoryPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.animationBehavior = .none
        panel.hasShadow = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.transient, .moveToActiveSpace, .fullScreenAuxiliary]
        panel.delegate = self
        historyPanel = panel
        layoutHistory(panel, on: screen, click: click)
        panel.contentView = historyContent(for: panel, source: screen)
        panel.dismiss = { [weak self] in self?.closeHistory() }
        panel.makeKeyAndOrderFront(nil)
        // Nonactivating panels may not get key status. Dismiss outside clicks
        // for the lifetime of this panel without consuming or monitoring keys.
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        outsideClick = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in
            self?.closeHistory()
        }
        localClick = NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
            if let self, event.window !== self.historyPanel, event.window !== self.statusButton?.window {
                self.closeHistory()
            }
            return event
        }
    }

    func preview(_ binding: RouterCore.Binding, on screen: NSScreen? = nil) {
        closeHistory()
        sample?.orderOut(nil)
        sample = RoutePanel.show(front:NSRunningApplication.current,peer:nil,
            title:model.action(binding),external:binding.external.label,keys:model.caps(binding.key.shortcut),
            hints:model.hints, preview:model, binding:binding, screen:screen ?? manager?.screen) { [weak self] _ in
                self?.sample?.orderOut(nil)
                self?.sample = nil
            }
    }

    func clearCheck() {
        feedback = CheckFeedback()
        model.lastCheck = nil
        model.review = nil
    }

    func dismissNotice() {
        noticeAnchor = MenuAnchor()
        notice?.orderOut(nil)
        notice = nil
        displayed = nil
    }
    func update(checkingKey:VerificationNotice?, armed:Bool, busy:Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = min(0.25, now-lastTick)
        lastTick = now
        if let panel = historyPanel, let screen = panel.screen, panel.isVisible {
            layoutHistory(panel, on: screen)
        }
        if busy {
            pending = nil
            feedback = CheckFeedback()
            dismissNotice()
            return
        }
        guard pending != nil || checkingKey != nil || feedback.result != nil else {
            if notice != nil { dismissNotice() }
            return
        }
        let front = NSWorkspace.shared.frontmostApplication
        let bundle = front?.bundleIdentifier
        if let result = feedback.result, result.result == .review, model.review?.attempt != result.attempt {
            feedback = CheckFeedback()
        }
        if let result = feedback.result, model.lastCheck?.detail != result {
            if model.review?.attempt != result.attempt { model.review = nil }
            model.lastCheck = (result, Date())
        }
        // Never replay an old check over a different foreground application.
        if let detail = feedback.result, !detail.includes(bundle) { feedback = CheckFeedback() }
        guard !historyVisible, let front, front.processIdentifier != getpid(),
              let rows = WindowSnapshot.rows() else { dismissNotice(); return }
        let bounds = NSScreen.screens.count > 1 ? WindowSnapshot.frontWindow(front.processIdentifier, rows: rows) : nil
        guard let screen = NSScreen.forWindow(bounds), let display = screen.displayBounds,
              !covered(display, rows: rows) else { dismissNotice(); return }
        if let item = pending {
            if bundle != item.binding.key.scope.app.bundle {
                if bundle != item.binding.external.ownerBundle,
                   let id = bundle, !id.hasPrefix((item.binding.external.ownerBundle ?? "-") + ".") {
                    pending = nil
                }
                dismissNotice()
                return
            }
            guard armed || !item.text.contains("再按一次") else { dismissNotice(); return }
            showNotice(item.text, VerificationNotice(front:item.binding.key.scope.app.bundle,
                       peer:item.binding.external.ownerBundle, keys:model.caps(item.binding.key.shortcut)),screen)
            pending?.left -= elapsed
            if item.left <= elapsed { pending = nil; dismissNotice() }
        } else if let key = checkingKey, key.includes(bundle) {
            showNotice("正在核对快捷键响应", key, screen, checking: true)
            feedback.presented(key)
        } else if let detail = feedback.advance(front: bundle, elapsed: elapsed) {
            showNotice(detail.heading, detail, screen, hint: CheckFeedback.hint(detail))
        } else {
            dismissNotice()
        }
    }
    private func covered(_ screen: CGRect, rows: [[String: Any]]) -> Bool {
        for row in rows {
            guard let owner = row[kCGWindowOwnerPID as String] as? Int32, owner != getpid(),
                  let layer = row[kCGWindowLayer as String] as? Int, layer > 0,
                  let data = row[kCGWindowBounds as String] as? NSDictionary,let rect = CGRect(dictionaryRepresentation:data) else { continue }
            let hit = screen.intersection(rect)
            if !hit.isNull && hit.width * hit.height > screen.width * screen.height * 0.8 { return true }
        }
        return false
    }
    private func showNotice(_ text: String, _ detail: VerificationNotice, _ screen: NSScreen,
                            hint: String? = nil, checking: Bool = false) {
        let buttonRect = noticeAnchor.resolve(display: screen.frame, button: buttonFrame(on: screen))
        if let notice, displayed == detail, displayedText == text {
            let rect = NoticeLayout.frame(visible: screen.visibleFrame, button: buttonRect, size: notice.frame.size)
            if rect.origin != notice.frame.origin { notice.setFrameOrigin(rect.origin) }
            return
        }
        let continuing = notice != nil
        notice?.orderOut(nil)
        let content = noticeContent(text, detail, hint: hint, availableWidth: screen.visibleFrame.width, checking: checking, continuing: continuing)
        let rect = NoticeLayout.frame(visible: screen.visibleFrame, button: buttonRect, size: content.fittingSize)
        let panel = NSPanel(contentRect:rect,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.level = .floating
        panel.animationBehavior = .none
        panel.hasShadow = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.contentView = content
        panel.orderFrontRegardless()
        notice = panel
        displayed = detail
        displayedText = text
    }

    func noticeContent(_ text: String, _ detail: VerificationNotice, hint: String?, availableWidth: CGFloat, checking: Bool = false, continuing: Bool = false) -> NSView {
        NSHostingView(rootView:
            HStack(alignment: .top, spacing: HR.Space.group) {
                AppBadge(model:model,id:detail.result == .unresolved ? detail.front : detail.peer,size:HR.Icon.notice)
                VStack(alignment:.leading,spacing:HR.Space.small) {
                    HStack(spacing: HR.Space.inline) {
                        if checking || detail.result == .saving {
                            Image(systemName:"waveform").foregroundStyle(.secondary)
                        } else if hint != nil {
                            Image(systemName:"info.circle").foregroundStyle(.secondary)
                        }
                        Text(text).font(.system(size:HR.FontSize.action,weight:.semibold)).fixedSize(horizontal:false,vertical:true)
                    }
                    HStack(spacing:6) {
                        Text(detail.result == .unresolved ? model.name(detail.front) + " ↔ " + model.name(detail.peer) : model.name(detail.front) + " → " + model.name(detail.peer))
                            .lineLimit(1).truncationMode(.middle).meta()
                        Spacer(minLength:0)
                        Keycaps(detail.keys).fixedSize()
                    }
                    if let hint {
                        Text(hint).font(.system(size:HR.FontSize.caption)).foregroundStyle(.secondary)
                            .fixedSize(horizontal:false,vertical:true)
                    }
                }
            }
            .padding(.horizontal,HR.Space.history).padding(.top,NoticeLayout.topInset).padding(.bottom,16)
            .frame(width:min(HR.Window.noticeWidth,availableWidth),alignment:.leading)
            .frame(minHeight:HR.Window.noticeHeight)
            .modifier(MenuSurface(checkingSince: checking ? detail.attempt : nil, continuing: continuing)))
    }
}
