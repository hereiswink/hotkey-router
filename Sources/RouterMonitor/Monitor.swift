import AppKit
import ServiceManagement
import Carbon
import RouterDiscovery
import RouterCore
import RouterStorage

// Presentation only. A menu miss is not a permanent exemption, and a
// bundle name alone must never authorize delivery or learning.
enum DiscoveryPrompt {
    static func needed(command: Command?, front: String?, peer: String?,
                       evidence: ObservationWindow, rules: [Rule]) -> Bool {
        guard let command, command.identifiable, command.shortcut == evidence.shortcut,
              evidence.notificationTarget != nil || evidence.tracksSource else { return false }
        return !rules.contains { rule in
            let b = rule.binding
            guard !b.external.observationOnly, b.key.scope.app.bundle == front,
                  RouteIdentity.matches(b, command) else { return false }
            if evidence.tracksSource { return b.external.ownerBundle == nil }
            return peer != nil && b.external.ownerBundle == peer
        }
    }
}

// A completed pair may be reviewed by the user after interruption. It
// never authorizes automatic learning or sampling a later input's windows.
enum InterruptedPair {
    // Generated keys are not evidence. Once both exact physical edges have
    // matched the same receiver, ignore these keys and sample only the UI.
    static func continueWindowCheck(_ evidence: ObservationWindow, peer: pid_t?,
                                    focused: Set<pid_t>, elapsed: UInt64) -> Bool {
        guard let peer, evidence.notificationTarget == peer,
              elapsed <= ObservationWindow.lifetime else { return false }
        return focused.isSubset(of: [peer])
    }

    static func eligible(_ evidence: ObservationWindow, peer: pid_t?, focused: Set<pid_t>,
                         sawOverlay: Bool, elapsed: UInt64) -> Bool {
        !sawOverlay && continueWindowCheck(evidence,peer:peer,focused:focused,elapsed:elapsed)
    }
}

// Frozen by value at key-down. Later samples can prepare the next press
// without moving the reference point for an in-flight observation.
struct WindowBaseline {
    let layers: Set<Overlay>
    let visible: Set<Overlay>
    let sampledAt: Double

    static func capture(screens: [CGRect], at started: Double) async -> Self? {
        await Task.detached(priority: .userInitiated) {
            var visible = Set<Overlay>()
            guard let layers = sampleWindows(screens: screens, inspect: { visible = $0 }) else { return nil }
            return Self(layers: layers, visible: visible, sampledAt: started)
        }.value
    }

    func isFresh(at now: Double) -> Bool {
        now >= sampledAt && now - sampledAt < 0.9
    }

    func canReplace(_ previous: WindowBaseline, during evidence: ObservationWindow,
                    sawOverlay: Bool, focused: Set<pid_t>) -> Bool {
        sampledAt >= previous.sampledAt && !evidence.hasPendingResponse &&
            !sawOverlay && focused.isEmpty && layers == previous.layers
    }
}

@MainActor
private final class Trial {
    let token: RouteDiagnostics.Token?
    let origin: NSRunningApplication
    let baseline: WindowBaseline?
    let command: Command?
    let layout: Layout
    let window: UInt64
    var evidence: ObservationWindow
    var peer: NSRunningApplication?
    var focused: Set<pid_t> = []
    let began = DispatchTime.now().uptimeNanoseconds
    var seen: Set<Overlay> = []
    var identities: [pid_t: SignedProcess] = [:]
    var sawOverlay = false
    var sawNotification = false
    var matched = false
    var sampling = false
    var ignoredGeneratedInput = false
    var review: Dashboard.Review?
    var reviewed = false

    init(_ origin: NSRunningApplication, _ baseline: WindowBaseline?, _ command: Command?,
         _ layout: Layout, _ window: UInt64, _ evidence: ObservationWindow, token: RouteDiagnostics.Token?) {
        self.token = token
        self.origin = origin
        self.baseline = baseline
        self.command = command
        self.layout = layout
        self.window = window
        self.evidence = evidence
    }
}

@MainActor
final class Monitor: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    let engine = try? Router(store: FileRuleStore.applicationSupport())
    lazy var dashboard = Dashboard(engine)
    lazy var windows = Windows(dashboard)
    private var nextUI = 0.0
    private let reader = MenuReader()
    private let signals = Signals()
    private let wake = RoutingWake()
    private var fallback: Timer?
    private var shortcutMonitor: Any?

    private func scheduleFallback() {
        // Edges and focus changes wake us directly. Poll more often only
        // while a response or chooser is outstanding.
        let interval = trial != nil || live?.busy == true ? 0.1 : 0.25
        guard fallback?.timeInterval != interval else { return }
        fallback?.invalidate()
        let timer = Timer(timeInterval:interval, repeats:true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        fallback = timer
        RunLoop.main.add(timer,forMode:.common)
    }
    private let windowEvents = WindowEvents()
    private var watchedPID: pid_t?
    private var watchGeneration = 0
    private var refreshAfterSelection = false

    private func watch(_ pid: pid_t?) {
        guard pid != watchedPID else { return }
        watchedPID = pid
        watchGeneration += 1
        Task { [windowEvents, watchGeneration] in
            await windowEvents.watch(pid, generation: watchGeneration)
        }
    }

    @objc private func windowChanged(_ notification: Notification) {
        guard let pid = notification.object as? NSNumber, pid.int32Value == watchedPID,
              front?.processIdentifier == watchedPID else { return }
        // A new receiver window can itself be evidence. Keep the frozen trial.
        if live?.busy == true { refreshAfterSelection = true; return }
        if let trial, trial.origin == workspace.frontmostApplication,
           trial.evidence.provisionalTarget == nil { discard("windowChanged") }
        reset()
        wake.schedule { [weak self] in self?.tick() }
    }

    @objc private func peersChanged(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              let id = app.bundleIdentifier, dashboard.book.rules.contains(where: {
                  $0.binding.external.ownerBundle == id
              }) else { return }
        if live?.busy == true { refreshAfterSelection = true; return }
        live?.invalidate()
        nextCheck = 0
        wake.schedule { [weak self] in self?.tick() }
    }

    private var live: LiveRouting?
    private var routingError = false
    private var verifying = false
    private let workspace = NSWorkspace.shared
    private var item: NSStatusItem!
    private var front: NSRunningApplication?
    private var layout: Layout?
    private var sourceID: String?
    private var system: [SystemBinding] = []
    private var menu = MenuResult()
    private var unique: [Shortcut: Command] = [:]
    private var generation = 0
    private var reading: Task<Void, Never>?
    private var baseline: WindowBaseline?
    private var nextRead = 0.0
    private var nextCheck = 0.0
    private var nextTrust = 0.0
    private var settle: Task<Void,Never>?
    private var sessions = DiscoverySessions<Trial>()
    private var trial: Trial? {
        get { sessions.observing }
        set { settle?.cancel(); settle = nil; sessions.observing = newValue }
    }
    private var paused = false
    private var failures = ListenerFailures()
    private var listenerInterrupted = false
    private var asleep = false
    private var ax = false
    private var listen = false
    private var sessionOK = false
    private var candidateRows: [String] = []
    private var lastStatus = ""
    private var switches = 0, scans = 0, samples = 0, releaseSignals = 0, external = 0, sources = 0
    private var counts: [String:Int] = [:]
    private func mark(_ reason: String) {
        if check != nil && now < diagnosticUntil { counts[reason, default: 0] += 1 }
    }

    private func needsPrompt(_ t: Trial) -> Bool {
        live != nil && DiscoveryPrompt.needed(command: t.command, front: t.origin.bundleIdentifier,
            peer: t.peer?.bundleIdentifier, evidence: t.evidence, rules: dashboard.book.rules)
    }

    private func prepareReview(_ t: Trial) {
        guard !t.reviewed, let command = t.command, let live, let peer = t.peer,
              t.evidence.notificationTarget == peer.processIdentifier,
              t.focused.isSubset(of: [peer.processIdentifier]) else { return }
        t.reviewed = true
        let attempt = t.began
        t.review = live.review(front: t.origin, peer: peer, command: command,
            attempt: attempt, token: t.token, rules: dashboard.book.rules) { [weak self] in
                if self?.dashboard.lastCheck?.detail.attempt == attempt {
                    self?.dashboard.lastCheck?.detail.result = .unavailable
                }
            }
    }

    private func interrupt(_ stage: RouteDiagnostics.Step) {
        guard let t = trial else { return }
        trial = nil
        windows.feedback.cancel(t.began)
        trace.record(stage, at: traceTime, attempt: t.token)
        guard live != nil, t.command != nil, t.baseline != nil,
              InterruptedPair.eligible(t.evidence, peer: t.peer?.processIdentifier,
                  focused: t.focused, sawOverlay: t.sawOverlay,
                  elapsed: DispatchTime.now().uptimeNanoseconds - t.began) else { return }
        if !t.matched { trace.record(.paired, at: traceTime, attempt: t.token) }
        sessions.freeze(t)
        wake.schedule { [weak self] in self?.tick() }
    }

    // Perform process and signature checks on the timer, outside the event tap.
    private func finishPendingReview() {
        guard !sessions.sealed.isEmpty, trial == nil else { return }
        let active = workspace.frontmostApplication
        let stamp = DispatchTime.now().uptimeNanoseconds
        let candidate = sessions.takeLatest { t in
            guard let peer = t.peer, !peer.isTerminated, !t.origin.isTerminated,
                  active == t.origin || active == peer else { return false }
            return stamp - t.began <= ObservationWindow.lifetime &&
                t.focused.isSubset(of: [peer.processIdentifier])
        }
        guard let t = candidate, let id = t.peer?.bundleIdentifier,
              signals.active, ax, listen, needsPrompt(t) else { return }
        prepareReview(t)
        guard let review = t.review else { trace.record(.cannotLearn, at: traceTime, attempt: t.token); return }
        let detail = VerificationNotice(attempt: t.began, front: t.origin.bundleIdentifier,
            peer: id, keys: t.layout.caps(t.evidence.shortcut), result: .review)
        dashboard.review = review
        dashboard.lastCheck = (detail, Date())
        windows.feedback.showRecipient(detail)
        trace.record(.review, at: traceTime, attempt: t.token)
    }

    private func discard(_ reason: String) {
        if reason == "listenerInvalid" || reason == "ruleEdit" || reason == "otherPress" {
            sessions.clearSealed()
        }
        if let trial {
            mark(reason)
            let stage: RouteDiagnostics.Step
            switch reason {
            case "expired": stage = RouteDiagnostics.timeout(hasNotification: trial.sawNotification,
                                                              hasOverlay: trial.sawOverlay)
            case "windowChanged": stage = .lostWindow
            case "noSnapshot": stage = .noSnapshot
            case "ownerRejected": stage = .rejectedOwner
            case "unmatchedSignals", "sourceContext", "externalContext": stage = .mismatch
            case "listenerInvalid": stage = .stopped
            default: stage = .interrupted
            }
            trace.record(stage, at: traceTime, attempt: trial.token)
            if reason != "expired" || !needsPrompt(trial) {
                windows.feedback.cancel(trial.began)
            } else if let peer = trial.peer, !peer.isTerminated,
               let id = peer.bundleIdentifier, trial.evidence.notificationTarget == peer.processIdentifier,
               !trial.sawOverlay, trial.focused.isSubset(of: [peer.processIdentifier]) {
                let attempt = trial.began
                dashboard.review = trial.review
                let result: VerificationNotice.Result
                if trial.review != nil {
                    result = .review
                    trace.record(.review, at: traceTime, attempt: trial.token)
                } else {
                    result = .notified
                }
                windows.feedback.showRecipient(VerificationNotice(attempt: attempt,
                    front: trial.origin.bundleIdentifier, peer: id, keys: trial.layout.caps(trial.evidence.shortcut),
                    result: result))
            } else {
                windows.feedback.finish(trial.began)
            }
        }
        trial = nil
    }
    private var trace = RouteDiagnostics()
    private func traceService() -> RouteDiagnostics.Service {
        .init(accessibility: AXIsProcessTrusted(), inputMonitoring: CGPreflightListenEventAccess(),
              secureInput: IsSecureEventInputEnabled(), listenerActive: signals.active,
              automaticRouting: live != nil, paused: paused, sessionAvailable: sessionOK,
              otherRouter: dashboard.other, blocked: routingError || live?.isBlocked == true)
    }

    private var baselineJob: Task<Void,Never>?
    private func invalidateBaseline() {
        baselineJob?.cancel()
        baselineJob = nil
        baseline = nil
    }

    private func sampleBaseline() {
        guard baselineJob == nil, let app = front else { return }
        let epoch = generation
        let screens = screenBounds()
        let started = now
        baselineJob = Task { [weak self] in
            let sample = await WindowBaseline.capture(screens: screens, at: started)
            guard let self, !Task.isCancelled else { return }
            self.baselineJob = nil
            self.trace.measure(.windowSample, seconds:self.now - started, at:self.traceTime)
            guard epoch == self.generation, self.front == app, !app.isTerminated,
                  app == self.workspace.frontmostApplication, self.sessionOK,
                  started >= (self.baseline?.sampledAt ?? 0), screens == screenBounds() else { return }
            self.baseline = sample?.isFresh(at: self.now) == true ? sample : nil
        }
    }

    // ContinuousClock advances through sleep. Do not mix it with event timestamps.
    private let traceOrigin = ContinuousClock.now
    private var traceTime: TimeInterval {
        let elapsed = traceOrigin.duration(to: .now).components
        return Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
    }

    // Diagnostic only. Activation is not an acknowledgement and never affects
    // the rule, history, or whether an action is sent.
    private var postedPeer: (app: NSRunningApplication, token: RouteDiagnostics.Token, until: Double)?

    private func finishPeerObservation(_ step: RouteDiagnostics.Step) {
        guard let pending = postedPeer else { return }
        postedPeer = nil
        let time = traceTime
        trace.record(time <= pending.until ? step : .peerUnconfirmed, at: time, attempt: pending.token)
    }

    private func resetTrace(enabled: Bool) {
        postedPeer = nil
        trace.reset(at: traceTime, service: traceService(), enabled: enabled)
        dashboard.feedbackPrompt.resetRouteHistory()
        dashboard.tracing = enabled
        dashboard.traceCount = 0
        dashboard.recentStages = []
        dashboard.report = nil
    }

    private var diagnosticUntil = 0.0
    private let check = DiscoveryCheck(arguments: CommandLine.arguments)
    private var checkedMenu: [String: Int] = [:]
    private var checksMatched = 0
    private var checkedReceipts = 0, checkedOverlays = 0, signaturesVerified = 0
    private var lastDiagnostic: [String:Int] = [:]
    private var observedReadyCounts = Set<Int>()
    private var icon: MenuMark?
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        if let index = args.firstIndex(of:"--updated-from"), index + 1 < args.count,
           let pid = pid_t(args[index+1]), pid != getpid(),
           let previous = NSRunningApplication(processIdentifier:pid),
           previous.bundleIdentifier == Bundle.main.bundleIdentifier {
            // Return to Launch Services before waiting for the old app to exit.
            Task {
                for _ in 0..<200 {
                    if previous.isTerminated { break }
                    try? await Task.sleep(for:.milliseconds(50))
                }
                startMonitor()
            }
            return
        }
        startMonitor()
    }

    private func startMonitor() {
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .contains(where: { $0.processIdentifier != getpid() && !$0.isTerminated }) {
            NSApp.terminate(nil)
            return
        }
        dashboard.updates.start()
        let menuBar = Self.mainMenu(target: self)
        NSApp.mainMenu = menuBar
        NSApp.windowsMenu = menuBar.items.last?.submenu
        // AppKit delivers local events only to this process. Nonactivating
        // panels (including the route chooser) must never handle these commands.
        shortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window = self.windows.manager,
                  event.window === window, NSApp.keyWindow === window,
                  NSApp.modalWindow == nil, window.attachedSheet == nil,
                  let command = Self.panelCommand(active: NSApp.isActive,
                                                  key: event.charactersIgnoringModifiers,
                                                  flags: event.modifierFlags) else { return event }
            if event.isARepeat { return nil }
            switch command {
            case .quit: self.quitRouter()
            case .close: window.performClose(nil)
            case .settings: self.dashboard.screen = .settings
            }
            return nil
        }
        item = NSStatusBar.system.statusItem(withLength: Self.statusWidth)
        item.button?.imagePosition = .imageOnly
        windows.statusButton = item.button
        item.button?.target = self
        item.button?.action = #selector(statusClicked)
        item.button?.sendAction(on: [.leftMouseUp,.rightMouseUp])
        dashboard.diagnosticReport = { [weak self] in
            guard let self else { return nil }
            let current = self.traceService()
            let time = self.traceTime
            return self.trace.report(at: time, current: current)
        }
        dashboard.configureTrace = { [weak self] enabled in
            UserDefaults.standard.set(enabled, forKey: RouteDiagnostics.preference)
            self?.resetTrace(enabled: enabled)
        }
        dashboard.toggle = { [weak self] in self?.routingToggle() }
        dashboard.pause = { [weak self] in self?.toggle() }
        dashboard.edited = { [weak self] in
            self?.live?.invalidate()
            self?.discard("ruleEdit")
            self?.windows.clearCheck()
            self?.nextCheck = 0
            self?.wake.schedule { [weak self] in self?.tick() }
        }
        dashboard.preview = { [weak self] binding in self?.windows.preview(binding) }
        dashboard.reload()
        if CommandLine.arguments.contains("--enable-login"),
           SMAppService.mainApp.status != .enabled {
            dashboard.setLogin(true)
        }
        dashboard.refreshApps()
        dashboard.current = workspace.frontmostApplication?.bundleIdentifier ?? ""
        if CommandLine.arguments.contains("--diagnostics") { diagnosticUntil = now + 1200 }
        if CommandLine.arguments.contains("--request-access") && !IsSecureEventInputEnabled() {
            if !AXIsProcessTrusted() { requestAX() }
            if !CGPreflightListenEventAccess() { requestInput() }
        }
        if CommandLine.arguments.contains("--route") || UserDefaults.standard.bool(forKey:"autoRoute") {
            verifying = CommandLine.arguments.contains("--verify-route") && diagnosticUntil > 0
            enableRouting()
        }
        NotificationCenter.default.addObserver(self, selector:#selector(windowChanged(_:)),
            name:WindowEvents.changed, object:nil)
        let center = workspace.notificationCenter
        for event in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(self, selector:#selector(peersChanged(_:)), name:event, object:nil)
        }
        center.addObserver(self, selector: #selector(focusChanged),
                           name: NSWorkspace.didActivateApplicationNotification, object: nil)
        for event in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                      NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(self, selector: #selector(sleeping), name: event, object: nil)
        }
        for event in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                      NSWorkspace.sessionDidBecomeActiveNotification] {
            center.addObserver(self, selector: #selector(waking), name: event, object: nil)
        }
        tick()
        resetTrace(enabled: RouteDiagnostics.enabled())
        if !CommandLine.arguments.contains("--background") && !verifying {
            windows.show()
        }
    }

    @objc private func statusClicked() {
        guard let button = item.button else { return }
        let event = NSApp.currentEvent
        let click = NSEvent.mouseLocation
        let screen = Self.menuScreen(at: click) ?? button.window?.screen ?? NSScreen.main
        switch Self.statusAction(right:event?.type == .rightMouseUp, flags:event?.modifierFlags ?? []) {
        case .menu:
            windows.closeHistory()
            let menu = Self.serviceMenu(paused:paused, target:self, screen:screen)
            if button.window?.screen == screen {
                menu.popUp(positioning:nil, at:NSPoint(x:0,y:button.isFlipped ? button.bounds.maxY : 0), in:button)
            } else {
                menu.popUp(positioning:nil, at:click, in:nil)
            }
        case .toggle:
            windows.closeHistory()
            toggle()
        case .history:
            if dashboard.canReview && !windows.historyVisible { trace.record(.reviewOpened, at:traceTime) }
            if let screen { windows.history(on: screen, click: click) }
        }
    }

    // Keep the menu bar anchor independent of scan progress and rule counts.
    static let statusWidth: CGFloat = 32

    enum PanelCommand { case quit, close, settings }

    static func panelCommand(active: Bool, key: String?, flags: NSEvent.ModifierFlags) -> PanelCommand? {
        guard active, flags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == .command
        else { return nil }
        switch key?.lowercased() {
        case "q": return .quit
        case "w": return .close
        case ",": return .settings
        default: return nil
        }
    }

    enum StatusAction { case menu, toggle, history }

    static func statusAction(right:Bool, flags:NSEvent.ModifierFlags) -> StatusAction {
        if right || flags.contains(.control) { return .menu }
        return flags.contains(.option) ? .toggle : .history
    }

    static func menuScreen(at click: CGPoint) -> NSScreen? {
        // Include the very top pixel of the menu bar, even with stacked displays.
        NSScreen.screens.first { NSMouseInRect(click, $0.frame, false) }
    }

    static func serviceMenu(paused:Bool, target:AnyObject, screen: NSScreen? = nil) -> NSMenu {
        let menu = NSMenu()
        func add(_ title:String, _ symbol:String, _ action:Selector) {
            let entry = menu.addItem(withTitle:title,action:action,keyEquivalent:"")
            entry.target = target
            entry.image = NSImage(systemSymbolName:symbol,accessibilityDescription:nil)
        }
        add(paused ? "恢复服务" : "暂停服务", paused ? "play.circle" : "pause.circle", #selector(toggle))
        menu.items.first?.toolTip = "按住 ⌥ 点菜单栏图标也可暂停或恢复"
        add("打开面板", "macwindow", #selector(openPanel))
        menu.items.last?.representedObject = screen
        menu.addItem(.separator())
        add("退出热键路由", "power", #selector(quitRouter))
        return menu
    }

    static func mainMenu(target: AnyObject) -> NSMenu {
        let bar = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "热键路由")
        let settings = appMenu.addItem(withTitle: "设置…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = target
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏热键路由", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "隐藏其他", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "显示全部", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let quit = appMenu.addItem(withTitle: "退出热键路由", action: #selector(quitRouter), keyEquivalent: "q")
        quit.target = target
        appItem.submenu = appMenu
        bar.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        bar.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "前置全部窗口", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        windowItem.submenu = windowMenu
        bar.addItem(windowItem)

        return bar
    }

    static func dockMenu(paused: Bool, target: AnyObject) -> NSMenu {
        let menu = NSMenu()
        let service = menu.addItem(withTitle: paused ? "恢复服务" : "暂停服务",
                                   action: #selector(toggle), keyEquivalent: "")
        service.target = target
        service.image = NSImage(systemSymbolName: paused ? "play.circle" : "pause.circle",
                                accessibilityDescription: nil)
        let settings = menu.addItem(withTitle: "设置…", action: #selector(openSettings), keyEquivalent: "")
        settings.target = target
        settings.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        return menu
    }

    @objc private func openPanel(_ sender: NSMenuItem) {
        windows.show(on: sender.representedObject as? NSScreen)
    }
    @objc private func openSettings() {
        dashboard.screen = .settings
        if !dashboard.visible || windows.manager?.isMiniaturized == true || !NSApp.isActive {
            windows.show()
        }
    }
    @objc private func quitRouter() { NSApp.terminate(nil) }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(openSettings) {
            return NSApp.modalWindow == nil && windows.manager?.attachedSheet == nil
        }
        return true
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        Self.dockMenu(paused: paused, target: self)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        windows.show()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let shortcutMonitor { NSEvent.removeMonitor(shortcutMonitor) }
        fallback?.invalidate()
        stop()
    }

    private func enableRouting() {
        guard !LiveRouting.otherRouter else { routingError = true; return }
        do {
            guard let engine else { throw StorageFailure.corrupted }
            live = LiveRouting(reader: reader, verify: verifying, router: engine)
            live?.measured = { [weak self] phase, seconds in
                guard let self, self.trace.enabled else { return }
                self.trace.measure(phase,seconds:seconds,at:self.traceTime)
            }
            live?.newAttempt = { [weak self] in self?.trace.newAttempt() }
            live?.posted = { [weak self] app, token in
                guard let self, self.trace.enabled else { return }
                self.postedPeer = (app, token, self.traceTime + 1.5)
            }
            live?.trace = { [weak self] step, token in
                guard let self else { return }
                self.trace.record(step, at: self.traceTime, attempt: token)
            }
            live?.changed = { [weak self] message, binding in
                guard let self else { return }
                self.dashboard.reload()
                self.dashboard.recentBinding = binding
                self.dashboard.lastDelivery = (binding, "询问规则已保存，请回到原窗口等路由就绪。", Date())
                self.windows.clearCheck()
                // Keep the verification anchor until the next update replaces the notice.
                self.windows.pending = (message,binding,10)
                self.nextCheck = 0
                self.wake.schedule { [weak self] in self?.tick() }
            }
            live?.refreshContext = { [weak self] in
                guard let self else { return }
                self.reset()
                self.wake.schedule { [weak self] in self?.tick() }
            }
            live?.delivered = { [weak self] binding, feedback in
                guard let self else { return }
                self.dashboard.reload()
                self.dashboard.recentBinding = binding
                self.dashboard.lastDelivery = (binding, feedback.text, Date())
                self.windows.clearCheck()
                self.windows.dismissNotice()
                self.windows.pending = feedback == .accepted ? nil : (feedback.text, binding, 10)
            }
            routingError = false
        } catch { routingError = true }
    }

    @objc private func routingToggle() {
        stop()
        failures = ListenerFailures()
        verifying = false
        if live == nil { enableRouting() } else { live = nil }
        UserDefaults.standard.set(live != nil,forKey:"autoRoute")
        dashboard.active = live != nil
        if routingError { dashboard.error = "自动路由无法启用，请检查日用版和规则文件。" }
        nextTrust = 0
        tick()
    }

    @objc private func sleeping() { asleep = true; windows.closeHistory(); stop() }
    @objc private func waking() { asleep = false; nextTrust = 0 }
    @objc private func toggle() {
        paused.toggle()
        nextUI = 0
        if paused {
            dashboard.cancelScan()
            stop()
        }
        nextTrust = 0
        tick()
    }

    @objc private func focusChanged() {
        guard !paused, !asleep, sessionOK else { return }
        if let pending = postedPeer {
            let matches = !pending.app.isTerminated && workspace.frontmostApplication == pending.app
            finishPeerObservation(matches ? .peerActivated : .peerInterrupted)
        }
        if let pid = workspace.frontmostApplication?.processIdentifier {
            if let trial, pid != trial.origin.processIdentifier { trial.focused.insert(pid) }
            for prior in sessions.sealed where pid != prior.origin.processIdentifier {
                prior.focused.insert(pid)
            }
        }
        if front != workspace.frontmostApplication { reset() }
        wake.schedule { [weak self] in self?.tick() }
    }

    private func reset() {
        live?.invalidate()
        generation += 1
        reading?.cancel()
        reading = nil
        menu = MenuResult()
        checkedMenu = [:]
        unique.removeAll()
        invalidateBaseline()
        front = nil
        layout = nil
        system = []
        candidateRows = []
        nextCheck = 0
        nextRead = 0
    }

    private func stop() {
        dashboard.lab = ShortcutLab()
        dashboard.verified = nil
        finishPeerObservation(.peerInterrupted)
        watch(nil)
        live?.stop()
        windows.pending = nil
        windows.clearCheck()
        windows.dismissNotice()
        signals.stop()
        discard("listenerInvalid")
        sessionOK = false
        reset()
    }

    private func tick() {
        defer { scheduleFallback(); refreshStatus() }
        if let pending = postedPeer, traceTime > pending.until { finishPeerObservation(.peerUnconfirmed) }
        if listenerInterrupted {
            listenerInterrupted = false
            stop()
            if live != nil, failures.requiresReadOnly(at: now) {
                live = nil
                dashboard.active = false
                dashboard.error = "一分钟内监听中断三次，本次运行已切换为只读。可手动重新开启自动路由。"
            }
            nextTrust = 0
        }
        guard !asleep else { return }
        if paused {
            if dashboard.visible && now >= nextTrust {
                nextTrust = now + 1
                ax = AXIsProcessTrusted()
                listen = CGPreflightListenEventAccess()
                if !ax { dashboard.cancelScan() }
            }
            return
        }
        if IsSecureEventInputEnabled() || workspace.frontmostApplication?.bundleIdentifier == "com.apple.loginwindow" {
            if sessionOK || signals.active { stop() }
            return
        }
        if now >= nextTrust {
            nextTrust = now + 1
            let session = CGSessionCopyCurrentDictionary() as? [String:Any]
            let available = session?["CGSSessionScreenIsLocked"] as? Bool != true &&
                session?["kCGSSessionOnConsoleKey"] as? Bool == true
            let trusted = AXIsProcessTrusted()
            let allowed = CGPreflightListenEventAccess()
            if (!available && sessionOK) || trusted != ax || allowed != listen {
                stop()
                if !trusted { dashboard.cancelScan() }
                ax = trusted
                listen = allowed
            }
            sessionOK = available
            let other = LiveRouting.otherRouter
            if dashboard.other != other { dashboard.other = other }
            if live != nil && other {
                stop()
                live = nil
                routingError = true
                return
            }
            if sessionOK && ax && listen && !signals.active {
                live?.stop()
                discard("listenerInvalid")
                signals.start(self, routing: live != nil)
            }
        }
        guard sessionOK else { return }
        live?.tick()
        if live?.busy == true {
            // The picker keeps its own frozen baseline. Keep a separate, fresh
            // sample for the next physical press after a long choice or Esc.
            if !refreshAfterSelection, front == workspace.frontmostApplication,
               now - (baseline?.sampledAt ?? 0) >= 0.45 {
                sampleBaseline()
            }
            settle?.cancel()
            settle = nil
            sessions.invalidate()
            return
        }
        if refreshAfterSelection { refreshAfterSelection = false; reset() }
        finishPendingReview()
        if let trial { follow(trial) }
        // A diagnostic-only press must not block menu refresh or preparation.
        guard self.trial?.command == nil else { return }
        let current = workspace.frontmostApplication
        if current != front || front?.isTerminated == true {
            reset()
            front = current
            switches += 1
        }
        guard let front, front.processIdentifier != getpid() else {
            watch(nil)
            // A disabled lab must recover without asking the user to leave this window.
            if dashboard.visible, dashboard.layout.id.isEmpty, now >= nextCheck {
                nextCheck = now + 0.45
                dashboard.updateLayout(Keyboard.layout())
            }
            return
        }
        if ax { watch(front.processIdentifier) }
        if let bundle = front.bundleIdentifier, dashboard.current != bundle { dashboard.current = bundle }
        guard now >= nextCheck else { return }
        nextCheck = now + 0.45
        let source = Keyboard.sourceID()
        if source != sourceID {
            sourceID = source
            reset()
            self.front = front
        }
        if layout == nil {
            layout = Keyboard.layout()
            dashboard.updateLayout(layout)
        }
        guard let layout else { return }
        if now >= nextRead {
            system = layout.systemBindings()
            if dashboard.systems != system { live?.invalidate(); dashboard.systems = system }
        }
        guard ax else { if now >= nextRead { nextRead = now + 5 }; return }
        if signals.active && (!unique.isEmpty || live != nil || dashboard.tracing) {
            sampleBaseline()
        }
        if signals.active {
            live?.prepare(front: front, layout: layout, menu: menu, source: sourceID, system: system)
        }
        guard reading == nil else { return }
        let epoch = generation
        let pid = front.processIdentifier
        reading = Task { [weak self, reader] in
            guard let self else { return }
            defer { if epoch == self.generation { self.reading = nil } }
            guard !Task.isCancelled else { return }
            let window = await reader.window(pid) ?? 0
            guard epoch == self.generation, !Task.isCancelled else { return }
            if window != self.menu.generation {
                self.live?.invalidate()
                self.menu = MenuResult()
                self.checkedMenu = [:]
                self.unique.removeAll()
                self.candidateRows = []
                self.invalidateBaseline()
                if self.trial?.origin == front { self.discard("windowChanged") }
                self.nextRead = 0
            }
            guard self.now >= self.nextRead else { return }
            let scanStart = self.now
            let result = await reader.scan(pid, layout: layout)
            guard epoch == self.generation, !Task.isCancelled, front == self.workspace.frontmostApplication,
                  !front.isTerminated, self.sessionOK, self.ax else { return }
            self.trace.measure(.menuScan,seconds:self.now - scanStart,at:self.traceTime)
            self.scans += 1
            if self.menu.commands != result.commands || self.menu.partial != result.partial ||
                self.menu.generation != result.generation || self.menu.available != result.available {
                self.live?.invalidate()
            }
            self.menu = result
            if let id = front.bundleIdentifier { self.dashboard.updateCatalog(id, result: result, source: .foreground) }
            if self.now < self.diagnosticUntil, let check = self.check {
                self.checkedMenu = check.evaluate(commands: result.commands, layout: layout,
                                                  front: front.bundleIdentifier)
            }
            let groups = Dictionary(grouping: result.commands, by: \.shortcut)
            self.unique = groups.compactMapValues { $0.count == 1 ? $0.first : nil }
            self.candidateRows = result.commands.compactMap { command in
                guard !result.isSystemMenu(command) else { return nil }
                let matches = self.system.filter { $0.shortcut == command.shortcut }
                guard !matches.isEmpty else { return nil }
                let title = matches.count == 1 && matches[0].switchesSource ? "切换输入源" : "系统快捷键"
                return command.title + "  ↔  " + title + "    " + layout.display(command.shortcut)
            }
            self.nextRead = self.now + (result.available ? 8 : 3)
            if self.signals.active && (!self.unique.isEmpty || self.live != nil || self.dashboard.tracing) {
                self.sampleBaseline()
                // Prepare immediately after a fresh scan instead of waiting for the next poll.
                if self.trial?.command == nil, self.sourceID == Keyboard.sourceID() {
                    self.live?.prepare(front: front, layout: layout, menu: result,
                                       source: self.sourceID, system: self.system)
                }
            }
        }
    }

    func handleInput(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .keyDown, trace.enabled, event.getIntegerValueField(.eventSourceUnixProcessID) == 0,
           let delay = InputHealth.delay(stamp: event.timestamp, arrival: DispatchTime.now().uptimeNanoseconds) {
            trace.measure(dashboard.progress != nil ? .inputQueueScan :
                (live == nil ? .inputQueueReadOnly : .inputQueueRouting), seconds: delay, at: traceTime)
        }
        if listenerInterrupted { return false }
        if postedPeer != nil, type == .keyDown || type == .leftMouseDown || type == .rightMouseDown ||
            type == .otherMouseDown || type == .scrollWheel {
            finishPeerObservation(.peerInterrupted)
        }
        if type == .flagsChanged {
            if live?.busy == true { wake.schedule { [weak self] in self?.tick() } }
            return false
        }
        let start = trace.enabled ? now : nil
        defer {
            if let start { trace.measure(.inputCallback,seconds:now - start,at:traceTime) }
        }
        if trial == nil, live?.tracksEdges != true, !(dashboard.visible && dashboard.screen == .function) {
            if type == .keyUp || type == .scrollWheel || type == .leftMouseDown ||
                type == .rightMouseDown || type == .otherMouseDown || type.rawValue == 14 { return false }
            if type == .keyDown {
                let code = UInt16(truncatingIfNeeded:event.getIntegerValueField(.keyboardEventKeycode))
                if !InputGate.needsRouting(code:code,flags:event.flags) { return false }
            }
        }
        let testing = dashboard.lab.until != nil && type == .keyDown && live?.busy != true
        let previous = testing ? trial?.began : nil
        let consumed = intercept(type, event)
        if !consumed { receive(type, event) }
        if testing, sessionOK, ax, listen, signals.active, !paused, !asleep, !IsSecureEventInputEnabled(),
           event.getIntegerValueField(.eventSourceUnixProcessID) == 0,
           event.getIntegerValueField(.keyboardEventAutorepeat) == 0,
           let app = workspace.frontmostApplication, app.processIdentifier != getpid() {
            let current = layout ?? dashboard.layout
            let code = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
            if let key = current.shortcut(code, flags: event.flags),
               RouteDiagnostics.isCandidate(key, known: front == app && unique[key] != nil) {
                let status: String
                if let target = live?.labTarget { status = "已进入路由核验 · 目标 " + target }
                else if front != app || layout == nil { status = "刚切换应用，等待菜单刷新" }
                else if system.contains(where: { $0.shortcut == key }) { status = "系统已绑定" }
                else if !menu.available || menu.partial { status = "前台菜单不可用或读取不完整" }
                else if menu.generation == 0 || baseline?.isFresh(at: now) != true { status = "窗口尚未核实" }
                else if let command = unique[key], command.identifiable {
                    status = "前台命令 · " + (command.title.isEmpty ? "已识别" : command.title)
                } else { status = "未找到唯一可识别的前台命令" }
                let match = dashboard.launcherMatches.first { $0.shortcut == key }
                let hint = match.map { "  ·  " + $0.names + " 的唤起设置同键" } ?? ""
                dashboard.lab.capture(at: now, summary: current.display(key) + hint + "  ·  " +
                    (app.localizedName ?? "前台应用") + "  ·  " + status,
                    attempt: trial?.began != previous ? trial?.began : nil)
            }
        }
        if live?.busy == true || trial?.evidence.notificationTarget != nil {
            wake.schedule { [weak self] in self?.tick() }
        }
        return consumed
    }

    func intercept(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            trace.record(.disconnected, at: traceTime)
            // Defer teardown until the tap callback returns.
            listenerInterrupted = true
            wake.schedule { [weak self] in self?.tick() }
            nextTrust = 0
            return false
        }
        if dashboard.visible, dashboard.screen == .function, sessionOK, !paused, !asleep,
           !IsSecureEventInputEnabled(), let value = FunctionLayer.event(type,event,layout:dashboard.layout) {
            let app = workspace.frontmostApplication?.bundleIdentifier ?? ""
            let key = type == .keyDown ? dashboard.layout.shortcut(UInt16(truncatingIfNeeded:event.getIntegerValueField(.keyboardEventKeycode)),flags:event.flags) : nil
            let sample = Dashboard.FunctionSample(app:app,label:value,key:key)
            Task { [weak self] in
                guard let self, self.dashboard.screen == .function, self.dashboard.visible else { return }
                self.dashboard.events = Array(([sample] + self.dashboard.events).prefix(3))
            }
        }
        guard let live, sessionOK, !paused, !asleep, ax, listen, signals.active,
              !IsSecureEventInputEnabled() else { return false }
        let eligible = type == .keyDown && !live.busy && live.armed &&
            baseline?.isFresh(at: now) == true && front == workspace.frontmostApplication &&
            !menu.partial && menu.available && menu.generation != 0
        let intercepted = live.intercept(type, event, baseline: eligible ? baseline?.layers : nil)
        // Yield the menu reader to the pending choice. A cancelled background
        // scan cannot publish partial results and is due again after selection.
        if eligible && live.busy { reading?.cancel() }
        // A prepared route can consume its down edge before receive() runs.
        if live.busy && trial != nil { discard("otherPress") }
        return intercepted
    }

    func receive(_ type: CGEventType, _ event: CGEvent) {
        if live?.busy == true { discard("otherPress"); return }
        guard sessionOK, !paused, !asleep, ax, listen, signals.active, !IsSecureEventInputEnabled() else {
            discard("listenerInvalid")
            return
        }
        if type.rawValue == 14 {
            guard let trial, let message = NSEvent(cgEvent: event) else { return }
            let subtype = Int(message.subtype.rawValue)
            if FunctionLayer.mediaDown(subtype: subtype, data: message.data1) {
                interrupt(.mediaInput)
                invalidateBaseline()
                nextCheck = 0
                return
            }
            guard subtype == 6 || subtype == 9 else { return }
            let pid = pid_t(truncatingIfNeeded: event.getIntegerValueField(.eventTargetUnixProcessID))
            trial.sawNotification = true
            trace.record(subtype == 6 ? .downSignal : .upSignal, at: traceTime, attempt: trial.token)
            trial.evidence.receipt(pressed: subtype == 6, at: event.timestamp, pid: pid)
            if subtype == 6 {
                guard trial.evidence.provisionalTarget == pid, pid != getpid() else {
                    discard("unmatchedSignals")
                    return
                }
                trial.peer = NSRunningApplication(processIdentifier: pid)
                checkedReceipts += 1
            } else { releaseSignals += 1 }
            return
        }
        guard type == .keyDown || type == .keyUp else {
            if type == .scrollWheel { interrupt(.scrollInput) }
            else if type == .leftMouseDown || type == .rightMouseDown || type == .otherMouseDown {
                interrupt(.mouseInput)
            } else { discard("listenerInvalid") }
            return
        }
        guard event.getIntegerValueField(.eventSourceUnixProcessID) == 0 else {
            if let t = trial, t.command != nil, t.baseline != nil, let peer = t.peer,
               !peer.isTerminated, !t.origin.isTerminated,
               InterruptedPair.continueWindowCheck(t.evidence, peer:peer.processIdentifier,
                   focused:t.focused, elapsed:DispatchTime.now().uptimeNanoseconds - t.began) {
                if !t.ignoredGeneratedInput {
                    t.ignoredGeneratedInput = true
                    trace.record(.continuedAfterPair, at:traceTime, attempt: t.token)
                }
                return
            }
            interrupt(.generatedInput)
            return
        }
        guard event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else {
            interrupt(.repeatInput)
            return
        }
        if type == .keyUp {
            guard let trial else { return }
            let code = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
            mark("upEdges")
            trial.evidence.release(code: code, at: event.timestamp)
            if trial.command != nil && settle == nil {
                // Wake at the discovery stability boundary, independent of
                // the fallback timer. A stale wake must never sample a new key.
                settle = Task { [weak self, weak trial] in
                    try? await Task.sleep(for:.milliseconds(180))
                    guard !Task.isCancelled, let self, let trial, self.trial === trial else { return }
                    self.tick()
                }
            }
            return
        }
        if let previous = trial {
            let overlap = previous.evidence.hasPendingResponse || previous.sawOverlay
            interrupt(.nextKey)
            if overlap {
                // Pass the new input through without assigning either action's
                // delayed window/registration to a second discovery attempt.
                nextCheck = 0
                invalidateBaseline()
                return
            }
        }
        // Capture A at the physical press. The later foreground may already be B.
        guard let active = workspace.frontmostApplication, active.processIdentifier != getpid(),
              !active.isTerminated else { return }
        let sampledLayout = layout ?? dashboard.layout
        guard let key = sampledLayout.shortcut(UInt16(truncatingIfNeeded:
            event.getIntegerValueField(.keyboardEventKeycode)), flags: event.flags) else { return }
        let sameApp = front == active && layout != nil
        let fresh = sameApp && baseline?.isFresh(at: now) == true
        let token = trace.newAttempt()
        if trace.enabled {
            let configured = live != nil && dashboard.book.rules.contains {
                $0.enabled && $0.binding.key.scope.app.bundle == active.bundleIdentifier && $0.binding.key.shortcut == key
            }
            let known = configured || unique[key] != nil || system.contains { $0.shortcut == key }
            if RouteDiagnostics.isCandidate(key, known: known) {
                let gate = RouteDiagnostics.Step.gate(sameApp: sameApp,
                    available: menu.available && layout != nil, partial: menu.partial, window: menu.generation != 0,
                    fresh: fresh, unique: unique[key] != nil,
                    blocked: configured && live?.isBlocked == true, preparing: configured && live?.isPreparing == true)
                if configured || gate != .unavailable { trace.record(gate, at: traceTime, attempt: token) }
            }
        }
        let local = fresh && menu.available && !menu.partial && menu.generation != 0 ? unique[key] : nil
        let command = local?.identifiable == true ? local : nil
        // A stale menu/window sample may not authorize a route. It must not hide
        // a new pair addressed to another application either.
        guard command != nil || ((trace.enabled || dashboard.lab.until != nil) &&
            RouteDiagnostics.isCandidate(key, known: sameApp && unique[key] != nil) &&
            !system.contains(where: { $0.shortcut == key })),
            let evidence = ObservationWindow(observing: key, system: system,
                front: active.processIdentifier, at: event.timestamp, source: sourceID) else { return }
        samples += 1
        trial = Trial(active, fresh ? baseline : nil, command, sampledLayout, menu.generation, evidence, token: token)
        Task { [weak self] in self?.scheduleFallback() }
        if trace.enabled {
            trace.record(command == nil ? .externalOnly : .candidate, at: traceTime, attempt: token)
            if live == nil { trace.record(.readOnly, at: traceTime, attempt: token) }
        }
    }

    private func follow(_ t: Trial) {
        let nowStamp = DispatchTime.now().uptimeNanoseconds
        guard !t.origin.isTerminated else { discard("windowChanged"); return }
        // Keep an unpaired, diagnostic-only press for at most one polling interval.
        let limit: UInt64 = t.command == nil && !t.sawNotification
            ? 450_000_000 : ObservationWindow.lifetime
        guard nowStamp >= t.began, nowStamp - t.began <= limit else {
            discard("expired"); return
        }
        if !t.matched, let target = t.evidence.notificationTarget, target == t.peer?.processIdentifier {
            t.matched = true
            if let peer = t.peer { dashboard.lab.paired(t.began, app: peer.localizedName ?? "外部应用") }
            trace.record(.paired, at: traceTime, attempt: t.token)
        }
        // With no usable local menu command, retain only paired diagnostics.
        // No overlay sampling, progress, review, failure alert or route.
        guard let command = t.command else {
            if t.matched {
                trace.record(.recipientOnly, at: traceTime, attempt: t.token)
                trial = nil
                nextRead = 0
            }
            return
        }
        guard let baseline = t.baseline else {
            if t.matched { discard("noSnapshot") }
            return
        }
        guard !t.sampling else { return }
        t.sampling = true
        let screens = screenBounds()
        let sampledAt = now
        let paired = t.evidence.notificationTarget
        Task { [weak self, weak t] in
            let sample = await WindowBaseline.capture(screens: screens, at: sampledAt)
            guard let self, let t, self.trial === t else { return }
            t.sampling = false
            guard self.sessionOK, !t.origin.isTerminated, screens == screenBounds(),
                  !IsSecureEventInputEnabled() else { self.discard("windowChanged"); return }
            guard DispatchTime.now().uptimeNanoseconds - t.began <= ObservationWindow.lifetime
            else { self.discard("expired"); return }
            // Never credit a frame taken before a newly arrived pair.
            guard paired == t.evidence.notificationTarget else { self.follow(t); return }
            guard let sample, sample.isFresh(at: self.now) else { self.discard("noSnapshot"); return }
            self.evaluate(t, command: command, baseline: baseline, sample: sample, nowStamp: nowStamp)
            if self.trial == nil { self.wake.schedule { [weak self] in self?.tick() } }
        }
    }

    private func evaluate(_ t: Trial, command: Command, baseline: WindowBaseline,
                          sample: WindowBaseline, nowStamp: UInt64) {
        let added = sample.layers.subtracting(baseline.layers)
        if !added.isEmpty && !t.sawOverlay {
            t.sawOverlay = true
            trace.record(.overlay, at: traceTime, attempt: t.token)
        }
        let current = workspace.frontmostApplication
        if let current, current != t.origin { t.focused.insert(current.processIdentifier) }
        // A released menu shortcut with no response can stay under observation
        // for two seconds. Publish the new sample without changing that trial.
        if live?.armed == true, current == t.origin, front == t.origin, menu.generation == t.window,
           sample.sampledAt >= (self.baseline?.sampledAt ?? 0),
           sample.canReplace(baseline, during: t.evidence, sawOverlay: t.sawOverlay, focused: t.focused) {
            self.baseline = sample
        }
        // Switching to a screenshot helper can itself change the input source.
        // Only a matching enabled system binding is evidence of a source shortcut.
        if t.evidence.tracksSource { t.evidence.source(Keyboard.sourceID()) }
        if !added.isEmpty {
            guard let peer = t.peer else { mark("noPeer"); return }
            let fresh = added.subtracting(t.seen)
            if !fresh.isEmpty {
                checkedOverlays += fresh.count
                guard Overlay.belongsToReceiver(fresh, verify: { layer in
                    guard let identity = verifiedOwner(layer, receiver: peer) else { return false }
                    if let previous = t.identities[layer.pid], previous != identity { return false }
                    t.identities[layer.pid] = identity
                    return true
                }) else { discard("ownerRejected"); return }
                signaturesVerified += fresh.count
                if t.seen.isEmpty { trace.record(.verified, at: traceTime, attempt: t.token) }
                t.seen.formUnion(fresh)
                t.evidence.overlay(receiver: peer.processIdentifier)
            }
        }
        var response: ReceiverInterface?
        if !t.sawOverlay, let peer = t.peer, !peer.isTerminated {
            response = ReceiverInterface.match(before: baseline.visible, visible: sample.visible,
                receiver: peer.processIdentifier, active: current?.processIdentifier,
                focused: t.focused, evidence: t.evidence) { verifiedOwner($0, receiver: peer) != nil }
        }
        let outcome = t.evidence.outcome(after: nowStamp - t.began,
            visibleReceiver: response == nil ? nil : t.peer?.processIdentifier)
        var name: String
        switch outcome {
        case .waiting:
            if response == nil, !t.sawOverlay { prepareReview(t) }
            return
        case .inconclusive: discard("unmatchedSignals"); return
        case .inputSource(let id):
            guard current == t.origin, t.focused.isEmpty, added.isEmpty, t.seen.isEmpty,
                  menu.generation == t.window else { discard("sourceContext"); return }
            name = "macOS 输入源"
            trace.record(.system, at: traceTime, attempt: t.token)
            sources += 1
            self.windows.clearCheck()
            live?.learn(front: t.origin, peer: nil, command: command, source: id, token: t.token)
        case .external(let pid):
            guard let peer = t.peer, !peer.isTerminated, peer.processIdentifier == pid,
                  (response != nil || !added.isEmpty), added == t.seen,
                  added.allSatisfy({ layer in
                      guard let pinned = t.identities[layer.pid] else { return false }
                      return verifiedOwner(layer, receiver: peer) == pinned
                  }),
                  t.focused.isSubset(of: Set(t.identities.keys).union([pid])),
                  let app = peer.bundleIdentifier, let originID = t.origin.bundleIdentifier,
                  app != originID else { discard("externalContext"); return }
            name = peer.localizedName ?? dashboard.name(app)
            if let response {
                trace.record(response == .panel ? .ordinaryWindow : .activatedReceiver, at: traceTime, attempt: t.token)
            }
            trace.record(.external, at: traceTime, attempt: t.token)
            external += 1
            let unavailable = VerificationNotice(attempt: t.began, front: t.origin.bundleIdentifier,
                peer: app, keys: t.layout.caps(t.evidence.shortcut), result: .unavailable)
            self.windows.clearCheck()
            if let live {
                live.learn(front: t.origin, peer: peer, command: command, paired: response != nil, token: t.token) { [weak self, weak live] in
                    guard let self, let live, self.live === live, self.sessionOK,
                          self.trial == nil || self.trial?.began == unavailable.attempt else { return }
                    self.windows.feedback.showRecipient(unavailable)
                }
            }
            if now < diagnosticUntil, let check,
               check.matches(command: command, layout: t.layout, front: t.origin.bundleIdentifier,
                             receiver: peer.bundleIdentifier) {
                checksMatched += 1
            }
        }
        let description = "\(t.origin.localizedName ?? "应用")  ↔  \(name)   \(t.layout.display(t.evidence.shortcut))"
        // Only the two verified outcomes above reach this point, never a preference or receipt alone.
        dashboard.lab.verified(t.began, responder: name)
        if live == nil { dashboard.verified = (description, Date()) }
        settle?.cancel(); settle = nil
        sessions.invalidate()
        nextRead = 0
    }

    private func refreshStatus() {
        let checking = trial.flatMap { t -> VerificationNotice? in
            guard needsPrompt(t), DispatchTime.now().uptimeNanoseconds > t.began + 240_000_000 else { return nil }
            return VerificationNotice(attempt: t.began, front: t.origin.bundleIdentifier,
                                      peer: t.peer?.bundleIdentifier, keys: t.layout.caps(t.evidence.shortcut))
        }
        let available = sessionOK && ax && listen && signals.active && !paused && !asleep
        if dashboard.listenerAvailable != available { dashboard.listenerAvailable = available }
        if let until = dashboard.lab.until, now >= until { dashboard.lab.expire(at: now) }
        dashboard.expireReview(at: now)
        let status: String
        if paused { status = "已暂停" }
        else if asleep || !sessionOK { status = "已保护" }
        else if !ax { status = "等待辅助功能" }
        else if !listen || !signals.active { status = "仅读菜单" }
        else if dashboard.layout.id.isEmpty { status = "布局不可用" }
        else if checking != nil { status = "正在核对" }
        else if dashboard.canReview && live?.busy == false { status = "待确认" }
        else if let live { status = live.headline == "等待发现" ? "自动路由已开启" : live.headline }
        else if !menu.available { status = reading == nil ? "菜单不可用" : "正在读取" }
        else if menu.partial || menu.generation == 0 { status = "部分读取" }
        else { status = "只读观察中" }
        if now >= nextUI {
            let service = traceService()
            dashboard.feedbackPrompt.update(service: service, listenerDegraded: failures.degraded,
                failure: trace.feedbackFailure(at: traceTime), at: Date(), defaults: .standard)
            if dashboard.tracing {
                trace.update(service, at: traceTime)
                if dashboard.traceCount != trace.count { dashboard.traceCount = trace.count }
                let recent = dashboard.visible && dashboard.screen == .settings ? trace.recentStages : []
                if dashboard.recentStages != recent { dashboard.recentStages = recent }
            }
            let registration = SMAppService.mainApp.status
            if dashboard.login != registration { dashboard.login = registration }
            nextUI = now + 1
            let running = Set(workspace.runningApplications.compactMap(\.bundleIdentifier))
            if dashboard.running != running { dashboard.running = running }
            if dashboard.ax != ax { dashboard.ax = ax }
            if dashboard.listen != listen { dashboard.listen = listen }
            dashboard.permissions.update(ax: ax, listen: listen)
            if dashboard.active != (live != nil) { dashboard.active = live != nil }
            if dashboard.paused != paused { dashboard.paused = paused }
            if dashboard.status != status { dashboard.status = status }
            live?.showHints = dashboard.hints
        }
        // Expire the choice on the existing status tick, without a separate timer.
        let mark = MenuMark(paused: paused, blocked: live?.isBlocked == true || dashboard.feedbackPrompt.notice != nil, authorized: ax && listen,
                            choice: live?.menuChoice, now: now)
        if icon != mark {
            icon = mark
            item.button?.image = mark.image()
        }
        let previousNotice = windows.notice
        if windows.feedback.result != nil || checking != nil {
            windows.pending = nil
        }
        let pendingReady = windows.pending.map { live?.isReady($0.binding) == true } ?? false
        windows.update(checkingKey:checking,armed:pendingReady,busy:live?.busy == true)
        if trace.enabled, windows.notice != nil, previousNotice !== windows.notice {
            if windows.feedback.result?.result == .review { trace.record(.reviewVisible, at:traceTime) }
            else if windows.feedback.result != nil { trace.record(.unconfirmed, at: traceTime) }
            else if checking != nil && windows.pending == nil { trace.record(.checking, at: traceTime, attempt: trial?.token) }
        }
        if status != lastStatus {
            item.button?.setAccessibilityLabel("热键路由，" + status)
            item.button?.toolTip = "热键路由 · " + status + "\n左击查看历史 · ⌥ 点按暂停或恢复 · 右击打开菜单或退出"
            lastStatus = status
        }
        guard now < diagnosticUntil else { return }
        var values = ["ax": ax ? 1 : 0, "listen": listen ? 1 : 0, "active": signals.active ? 1 : 0,
                      "session": sessionOK ? 1 : 0, "switches": switches, "scans": scans,
                      "commands": menu.commands.count, "unique": unique.count, "system": system.count,
                      "partial": menu.partial ? 1 : 0, "window": menu.generation == 0 ? 0 : 1,
                      "sameKey": candidateRows.count, "samples": samples, "releaseSignals": releaseSignals,
                      "external": external, "inputSource": sources]
        values["installed"] = dashboard.apps.count
        values["menusRead"] = dashboard.catalogs.values.filter { $0.available }.count
        values["topRow"] = dashboard.topRow.count
        values["systemBindings"] = dashboard.systems.count
        values["partialMenus"] = dashboard.partialCount
        values["readFailed"] = dashboard.missingCount
        values["historyVisible"] = windows.historyVisible ? 1 : 0
        values["storedRules"] = dashboard.book.rules.count
        values["loginState"] = SMAppService.mainApp.status.rawValue
        values["loginEnabled"] = dashboard.login == .enabled ? 1 : 0
        values["autoPreference"] = UserDefaults.standard.bool(forKey:"autoRoute") ? 1 : 0
        values["retained"] = dashboard.retained.count
        values["sourcePair"] = InputSources.available() ? 1 : 0
        values["readyRoutes"] = live?.readyCount ?? 0
        if let live, live.armed, let front {
            observedReadyCounts.insert(Int(front.processIdentifier))
        }
        values["readyApps"] = observedReadyCounts.count
        values["matchedMenus"] = dashboard.routable.filter { r in
            guard let menu = dashboard.catalogs[r.binding.key.scope.app.bundle], menu.available, !menu.partial else { return false }
            let hits = menu.commands.filter { $0.shortcut == r.binding.key.shortcut }
            return hits.count == 1 && RouteIdentity.matches(r.binding, hits[0])
        }.count
        values["visible"] = dashboard.visible ? 1 : 0
        if check != nil {
            values.merge(counts) { _, new in new }
            values.merge(checkedMenu) { _, new in new }
            values["verifiedSample"] = checksMatched
            values["downSignals"] = checkedReceipts
            values["newOverlays"] = checkedOverlays
            values["ownerChecks"] = signaturesVerified
            values["ready"] = signals.active && !menu.partial && menu.generation > 0 &&
                baseline?.isFresh(at: now) == true && !unique.isEmpty ? 1 : 0
        }
        if let live {
            values.merge(live.stats) { _, new in new }
            values["routeActive"] = 1
            values["armed"] = live.armed ? 1 : 0
        }
        if values != lastDiagnostic, let data = try? JSONSerialization.data(withJSONObject: values) {
            lastDiagnostic = values
            let url = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("monitor-check.json")
            try? data.write(to: url, options: .atomic)
        }
    }

    @objc private func requestAX() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }
    @objc private func requestInput() { _ = CGRequestListenEventAccess() }
}

@main
enum Entry {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = Monitor()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
