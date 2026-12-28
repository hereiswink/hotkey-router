import AppKit
import Carbon
import RouterCore
import RouterDiscovery
import RouterStorage

@MainActor
private struct Target {
    let local: NSRunningApplication
    let receiver: NSRunningApplication?
    let command: Command
    let rule: Binding
    let localSeal: SignedProcess
    let peerSeal: SignedProcess?

    static func identity(_ app: NSRunningApplication) -> (ApplicationID, SignedProcess)? {
        guard !app.isTerminated, let bundle = app.bundleIdentifier,
              let seal = SignedProcess(app.processIdentifier),
              seal.executable == app.executableURL?.resolvingSymlinksInPath() else { return nil }
        return (ApplicationID(bundle: bundle, publisher: seal.team), seal)
    }

    init?(_ app: NSRunningApplication, _ peer: NSRunningApplication?, _ command: Command,
          existing: Binding? = nil, source: Int? = nil, paired: Bool = false,
          identify: @MainActor (NSRunningApplication) -> (ApplicationID, SignedProcess)? = Target.identity) {
        guard command.identifiable, let (owner, seal) = identify(app) else { return nil }
        let external: ExternalAction
        if let peer {
            guard let (other, signature) = identify(peer), owner != other else { return nil }
            let id: String
            if case .application(_, let savedID) = existing?.external { id = savedID }
            else { id = paired ? "registered.pair" : "registered.overlay" }
            external = .application(owner: other, commandID: id)
            peerSeal = signature
        } else {
            guard let source, [60,61].contains(source), InputSources.available() else { return nil }
            external = .system(commandID: "source.\(source)")
            peerSeal = nil
        }
        let binding = existing ?? RouteIdentity.binding(owner, command, external)
        guard binding.key.scope.app == owner, binding.external == external,
              RouteIdentity.matches(binding, command), binding.isValid else { return nil }
        local = app
        receiver = peer
        self.command = command
        rule = binding
        localSeal = seal
    }

    var rejection: RouteDiagnostics.Step? {
        guard !local.isTerminated, SignedProcess(local.processIdentifier) == localSeal else { return .instanceChanged }
        guard let receiver else { return InputSources.available() ? nil : .sourceRejected }
        guard !receiver.isTerminated, SignedProcess(receiver.processIdentifier) == peerSeal else { return .instanceChanged }
        return nil
    }
}

@MainActor
private struct ReadyRoute {
    let target: Target
    let window: UInt64
    let layout: Layout
    var route: LocalRoute?
    let source: String?
}

@MainActor
private final class Selection {
    let attempt: RouteDiagnostics.Token?
    var ready: ReadyRoute
    let baseline: Set<Overlay>
    let started = ProcessInfo.processInfo.systemUptime
    var press: RegisteredPress
    var messages: [CGEvent] = []
    var ticket: Ticket?
    var keys = ChoiceInput()
    let focus = PickerFocus()
    var panel: NSPanel?
    var presenting = false
    var unlocked = false
    var committed = false
    var visibleSince: Double?
    var windows: Set<Int>?

    init(_ route: ReadyRoute, baseline: Set<Overlay>, stamp: UInt64, attempt: RouteDiagnostics.Token?) {
        self.attempt = attempt
        ready = route
        self.baseline = baseline
        press = RegisteredPress(down: stamp, destination: route.target.receiver?.processIdentifier ?? 0)
    }
}

@MainActor
final class LiveRouting {
    private let router: Router
    private let reader: MenuReader
    private let verify: Bool
    private var ready: [Shortcut: ReadyRoute] = [:]
    private var held = HeldKeys()
    private var pendingChord = PendingChord()
    var changed: ((String, Binding) -> Void)?
    var refreshContext: (() -> Void)?
    var delivered: ((Binding, DeliveryFeedback) -> Void)?
    var newAttempt: (() -> RouteDiagnostics.Token?)?
    var trace: ((RouteDiagnostics.Step, RouteDiagnostics.Token?) -> Void)?
    var posted: ((NSRunningApplication, RouteDiagnostics.Token) -> Void)?
    private var refreshing: (binding: Binding, token: RouteDiagnostics.Token)?
    var measured: ((RouteDiagnostics.Phase, Double) -> Void)?
    var isBlocked: Bool { blocked }
    var isPreparing: Bool { preparing }
    var showHints = true
    private let check = DiscoveryCheck(arguments: CommandLine.arguments)
    private var selection: Selection?
    private(set) var menuChoice: MenuChoice?
    private var preparing = false
    private var learning = false
    private var epoch = 0
    private var blocked = false
    private var checked: Destination?
    private var measuring = false
    private var nextPreparation = 0.0
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private(set) var stats: [String:Int] = [:]
    private(set) var note = "等待发现"
    var armed: Bool { !ready.isEmpty && !blocked && !measuring }
    var busy: Bool { selection != nil }
    var tracksEdges: Bool { busy || pendingChord.code != nil || held.system != nil || !held.choices.isEmpty }
    var labTarget: String? {
        guard let selection else { return nil }
        return selection.ready.target.receiver.map { $0.localizedName ?? "外部应用" } ?? "系统操作"
    }
    var readyCount: Int { ready.count }
    func isReady(_ binding: Binding) -> Bool {
        armed && ready[binding.key.shortcut]?.target.rule == binding
    }
    var headline: String {
        if blocked { return "接管已停止" }
        if selection?.panel != nil { return "选择操作" }
        if measuring { return "正在核对" }
        if verify && checked == .foreground { return "验证完成" }
        if armed { return "路由就绪 · \(ready.count)" }
        return note
    }

    static var otherRouter: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "local.hotkeyrouter.independent").isEmpty ||
        !NSRunningApplication.runningApplications(withBundleIdentifier: "local.winkd.HotkeyRouter.Daily").isEmpty ||
        !NSRunningApplication.runningApplications(withBundleIdentifier: "local.prism.independent.p0field").isEmpty
    }

    init(reader: MenuReader, verify: Bool, router: Router) {
        self.reader = reader
        self.verify = verify
        self.router = router
    }

    private func count(_ key: String) { stats[key,default:0] += 1 }

    func invalidate() {
        ready.removeAll()
        note = "等待发现"
        epoch += 1
        nextPreparation = 0
        if let active = selection, !active.committed { cancel("contextLost") }
    }

    func stop() {
        menuChoice = nil
        refreshing = nil
        invalidate()
        pendingChord = PendingChord()
        held.choices.removeAll()
        held.system = nil
        if selection != nil { cancel("stopped") }
    }

    private func cancel(_ reason: String, unsafe: Bool = false) {
        guard let active = selection else { return }
        active.panel?.orderOut(nil)
        active.messages.removeAll()
        selection = nil
        if let ticket = active.ticket { Task { await router.cancel(ticket) } }
        count(reason)
        switch reason {
        case "cancelled": trace?(.cancelled, active.attempt)
        case "duplicateReceipt": trace?(.duplicateReceipt, active.attempt)
        case "copyFailed": trace?(.copyFailed, active.attempt)
        case "incomplete", "triggerChanged": trace?(.incomplete, active.attempt)
        case "preflightFailed": trace?(.preflight, active.attempt)
        case "preDispatchFailed": trace?(.preDispatch, active.attempt)
        default: trace?(.context, active.attempt)
        }
        if reason == "preflightFailed" || reason == "preDispatchFailed" {
            report(.refreshing, for: active.ready.target.rule, attempt: active.attempt)
        } else if unsafe {
            blocked = true
            ready.removeAll()
            report(.stopped, for: active.ready.target.rule, attempt: active.attempt)
        } else if !active.committed && reason != "cancelled" {
            // A global registration may still have handled the original key.
            report(.interrupted, for: active.ready.target.rule, attempt: active.attempt)
        }
    }

    func learn(front: NSRunningApplication, peer: NSRunningApplication?, command: Command,
               source: Int? = nil, paired: Bool = false, token: RouteDiagnostics.Token?, failed: (@MainActor () -> Void)? = nil) {
        guard let target = Target(front, peer, command, source: source, paired: paired) else {
            trace?(.cannotLearn, token)
            failed?()
            return
        }
        learn(target, userConfirmed: false, token: token, failed: failed)
    }

    // Exact paired registration but no verifiable UI. Pin the two instances at
    // observation time. Retain no event and perform no action on confirmation.
    func review(front: NSRunningApplication, peer: NSRunningApplication, command: Command,
                attempt: UInt64, token: RouteDiagnostics.Token?, rules: [Rule], failed: @escaping @MainActor () -> Void) -> Dashboard.Review? {
        guard !blocked, !busy, !learning, !Self.otherRouter,
              let target = Target(front, peer, command, paired: true),
              !rules.contains(where: { $0.binding.key == target.rule.key }) else { return nil }
        return Dashboard.Review(attempt: attempt, expires: now + 60) { [weak self] in
            guard let self, !self.busy, !self.learning, !self.blocked, !Self.otherRouter,
                  target.rejection == nil, AXIsProcessTrusted(), CGPreflightListenEventAccess(),
                  !IsSecureEventInputEnabled() else { return false }
            self.trace?(.confirmed, token)
            self.learn(target, userConfirmed: true, token: token, failed: failed)
            return true
        }
    }

    private func learn(_ target: Target, userConfirmed: Bool, token: RouteDiagnostics.Token?, failed: (@MainActor () -> Void)? = nil) {
        guard !blocked, !busy, !learning, !Self.otherRouter else { trace?(.cannotLearn, token); failed?(); return }
        let command = target.command
        learning = true
        Task {
            var reportFailure = true
            defer {
                learning = false
                if reportFailure { failed?() }
            }
            do {
                let old = await router.book.rules
                if userConfirmed && old.contains(where: { $0.binding.key == target.rule.key }) {
                    note = "已有规则"
                    trace?(.existing, token)
                    return
                }
                if old.contains(where: { RouteIdentity.matches($0.binding, command) &&
                    $0.binding.key.scope.app == target.rule.key.scope.app &&
                    (!$0.enabled || $0.binding.external.ownerBundle == target.rule.external.ownerBundle) }) {
                    // A pass-through of a known/disabled rule is not a failed save.
                    reportFailure = userConfirmed
                    trace?(.existing, token)
                    return
                }
                note = "保存中"
                guard target.rejection == nil, try await LocalRoute.learn(target.rule, using: router) else {
                    note = "仅检测"; trace?(.cannotLearn, token)
                    return
                }
                reportFailure = false
                count("learned")
                note = "已保存"; trace?(.learned, token)
                changed?(userConfirmed ? "已按你的确认保存询问规则" : "已核实本次冲突，再按一次即可选择", target.rule)
                nextPreparation = 0
            } catch {
                count("saveFailed")
                note = "保存失败"; trace?(.saveFailed, token)
            }
        }
    }

    /// Called outside the event callback. Restore only against a fresh, live command.
    func prepare(front: NSRunningApplication, layout: Layout, menu: MenuResult,
                 source: String?, system: [SystemBinding]) {
        guard !busy, !blocked, !learning, !measuring, !preparing else { return }
        guard now >= nextPreparation else { return }
        guard let bundle = front.bundleIdentifier, menu.available, !menu.partial,
              menu.generation != 0, !Self.otherRouter else { ready.removeAll(); return }
        // Menu, process, policy and window changes invalidate immediately.
        // Keep a bounded refresh for missed workspace notifications.
        nextPreparation = now + 8
        let current = epoch
        preparing = true
        Task {
            defer { preparing = false }
            let book = await router.book
            guard current == epoch, !learning, !busy, front.isActive else { return }
            var prepared: [Shortcut: ReadyRoute] = [:]
            defer {
                ready = prepared
                if prepared.isEmpty && book.rules.contains(where: {
                    $0.enabled && $0.binding.key.scope.app.bundle == bundle
                }) { nextPreparation = now + 1.5 }
            }
            guard book.rules.contains(where: { $0.binding.key.scope.app.bundle == bundle }),
                  let owner = Target.identity(front) else { return }
            // This cache lives for one synchronous preparation pass only.
            // Every actual dispatch verifies both live processes afresh.
            var identities = [front: owner]
            @MainActor func identify(_ app: NSRunningApplication) -> (ApplicationID, SignedProcess)? {
                if let cached = identities[app] { return cached }
                let result = Target.identity(app)
                identities[app] = result
                return result
            }
            for (binding, command) in RouteIdentity.candidates(book.rules, app: owner.0,
                                                                commands: menu.commands, system: system) {
                var peer: NSRunningApplication?
                var systemID: Int?
                if let bundleID = binding.external.ownerBundle {
                    let peers = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                    guard peers.count == 1 else { continue }
                    peer = peers.first
                } else {
                    systemID = system.first { $0.shortcut == command.shortcut }?.id
                }
                guard let target = Target(front, peer, command, existing: binding, source: systemID,
                                          identify: { identify($0) }) else { continue }
                prepared[command.shortcut] = ReadyRoute(target: target, window: menu.generation,
                                                        layout: layout, source: source)
            }
            if prepared.contains(where: { ready[$0.key]?.target.rule != $0.value.target.rule }) {
                count("armedCount")
                trace?(.ready, nil)
            }
            if let pending = refreshing, prepared[pending.binding.key.shortcut]?.target.rule == pending.binding {
                refreshing = nil
                trace?(.refreshReady, pending.token)
            }
        }
    }

    private func commandOnly() -> Bool {
        let flags = CGEventSource.flagsState(.combinedSessionState)
        return flags.intersection([.maskCommand,.maskShift,.maskAlternate,.maskControl,.maskSecondaryFn]) == .maskCommand
    }

    private func clean() -> Bool {
        let flags = CGEventSource.flagsState(.combinedSessionState)
        return flags.intersection([.maskCommand,.maskShift,.maskAlternate,.maskControl,.maskSecondaryFn]).isEmpty
    }

    func intercept(_ type: CGEventType, _ event: CGEvent, baseline: Set<Overlay>?) -> Bool {
        if type.rawValue == 14 {
            guard let active = selection, active.ready.target.receiver != nil, !active.committed,
                  let subtype = NSEvent(cgEvent: event)?.subtype.rawValue else { return false }
            let pid = Int32(truncatingIfNeeded: event.getIntegerValueField(.eventTargetUnixProcessID))
            switch active.press.receive(Int(subtype), target: pid, at: event.timestamp) {
            case .pass: return false
            case .abort: cancel("duplicateReceipt", unsafe: true); return true
            case .hold:
                guard let copy = event.copy() else { cancel("copyFailed", unsafe: true); return true }
                active.messages.append(copy)
                trace?(subtype == 6 ? .heldDown : .heldUp, active.attempt)
                count(subtype == 6 ? "heldDown" : "heldUp")
                return true
            }
        }
        guard type == .keyDown || type == .keyUp,
              event.getIntegerValueField(.eventSourceUnixProcessID) == 0 else { return false }
        let code = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        let down = type == .keyDown
        let repeated = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        if pendingChord.finish(code, down: down, repeating: repeated) { return true }
        if held.recover(code, down: down, repeating: repeated) {
            if let active = selection, !active.committed { cancel("missingRelease") }
            trace?(.recovered, nil)
            return false
        }
        if held.system == code {
            if !down {
                held.system = nil
                if let active = selection {
                    active.press.release(at: event.timestamp)
                    trace?(.released, active.attempt)
                }
            }
            return true
        }
        if held.choices.contains(code) {
            if !down {
                held.choices.remove(code)
                if let active = selection, let intent = active.keys.feed(code, down: false, clean: clean(), autoRepeat: false, command: commandOnly()) {
                    Task { self.choose(intent, active) }
                }
            }
            return true
        }
        if let active = selection {
            if code == active.ready.target.command.shortcut.code && !down && active.press.up == nil {
                active.press.release(at: event.timestamp)
                trace?(.released, active.attempt)
                return false
            }
            if !down { return false }
            let route = active.ready
            let original = route.target.command.shortcut
            if code == original.code {
                if repeated { return true }
                if pendingChord.merge(route.layout.shortcut(code, flags:event.flags), into:original,
                                      firstReleased:active.press.up != nil,
                                      sameContext:route.target.local.isActive && !active.press.invalid &&
                                          route.target.receiver?.isTerminated != true && !blocked) {
                    trace?(.mergedPress, active.attempt)
                    return true
                }
            }
            if !active.committed, active.panel?.isVisible == true, clean(), [125,126,36].contains(code) {
                held.choices.insert(code)
                if !repeated {
                    Task {
                        if code == 36 { self.choose(.once(active.focus.row), active) }
                        else { active.focus.row = code == 126 ? .foreground : .external }
                    }
                }
                return true
            }
            if !active.committed && ChoiceInput.canCapture(code, visible: active.panel?.isVisible == true,
                                                             unlocked: active.unlocked, clean: clean(),
                                                             command: commandOnly()) {
                held.choices.insert(code)
                _ = active.keys.feed(code, down: true, clean: clean() && active.panel?.isVisible == true,
                                     autoRepeat: repeated, command: commandOnly() && active.panel?.isVisible == true && active.unlocked)
                return true
            }
            if !active.committed { Task { if self.selection === active { self.cancel("interrupted") } } }
            return false
        }
        guard down, !repeated, armed else { return false }
        let lookupStart = now
        defer { measured?(.readyLookup, now - lookupStart) }
        guard let layout = ready.values.first?.layout,
              let key = layout.shortcut(code, flags: event.flags), let r = ready[key], let baseline,
              r.target.local.isActive, r.target.receiver?.isTerminated != true,
              r.layout.id == layout.id, key == r.target.command.shortcut else { return false }
        menuChoice = nil
        let active = Selection(r, baseline: baseline, stamp: event.timestamp, attempt: newAttempt?())
        selection = active
        count("triggers")
        trace?(.started, active.attempt)
        if r.target.receiver == nil {
            held.system = code
            return true
        }
        // Let the OS resolve the current global registration. Only its exact paired
        // system messages may be withheld at the annotated event tap.
        return false
    }

    func tick() {
        guard let active = selection, !active.committed else { return }
        guard active.ready.target.local.isActive, active.ready.target.receiver?.isTerminated != true,
              !active.press.invalid else {
            if active.press.complete && active.messages.count == 2 {
                trace?(.targetChanged, active.attempt)
                cancel("preflightFailed")
            } else { cancel("triggerChanged", unsafe: active.press.receivedDown) }
            return
        }
        let isSystem = active.ready.target.receiver == nil
        guard isSystem ? active.press.up != nil : (active.press.complete && active.messages.count == 2) else {
            if now - active.started > 2 {
                // A stale registration with no matching system message has not
                // been suppressed. It must not disable other valid shortcuts.
                cancel("incomplete", unsafe: isSystem || active.press.receivedDown)
            }
            return
        }

        // Never present a delayed picker after a stuck modifier clears.
        if InputHealth.releaseExpired(elapsed: now - active.started, unlocked: active.unlocked) {
            cancel("missingRelease")
            return
        }
        if clean() { active.unlocked = true }
        if !active.presenting && active.unlocked {
            trace?(.matched, active.attempt)
            active.presenting = true
            Task { await present(active) }
        }
        guard let panel = active.panel, panel.isVisible, !panel.isKeyWindow else { return }
        if active.focus.remembering != commandOnly() { active.focus.remembering = commandOnly() }
        guard let since = active.visibleSince, clean() else { return }
        if verify, checked != .foreground, now - since > 1.1, active.keys.held == nil,
           check?.matches(command: active.ready.target.command, layout: active.ready.layout,
                          front: active.ready.target.local.bundleIdentifier,
                          receiver: active.ready.target.receiver?.bundleIdentifier) == true {
            let code: UInt16 = checked == nil ? 19 : 18
            _ = active.keys.feed(code, down: true, clean: true, autoRepeat: false)
            if let intent = active.keys.feed(code, down: false, clean: true, autoRepeat: false) {
                count("internalChoices")
                choose(intent, active)
            }
        }
    }

    private func checkedWindows(_ active: Selection) async -> WindowSnapshot.Route? {
        guard selection === active, !blocked else { return nil }
        let start = now
        defer { measured?(.contextCheck, now - start) }
        let target = active.ready.target
        let pid = target.local.processIdentifier
        let screens = screenBounds()
        let sample = await Task.detached(priority: .userInitiated) {
            WindowSnapshot.route(pid, screens: screens)
        }.value
        // Recheck after every suspension. No cached result authorizes a later dispatch.
        guard selection === active, !blocked else { return nil }
        func reject(_ reason: RouteDiagnostics.Step) -> WindowSnapshot.Route? {
            trace?(reason, active.attempt)
            return nil
        }
        guard target.local.isActive else { return reject(.targetChanged) }
        guard Keyboard.sourceID() == active.ready.source else { return reject(.inputChanged) }
        guard !IsSecureEventInputEnabled() else { return reject(.protectedInput) }
        guard AXIsProcessTrusted(), CGPreflightListenEventAccess() else { return reject(.permissionChanged) }
        guard !Self.otherRouter else { return reject(.competingRouter) }
        guard let sample, screens == screenBounds(), sample.layers == active.baseline else { return reject(.overlayChanged) }
        guard !sample.local.isEmpty, active.windows == nil || active.windows == sample.local else {
            return reject(.windowsChanged)
        }
        if let reason = target.rejection { return reject(reason) }
        return sample
    }

    private func focusedWindowMatches(_ active: Selection) async -> Bool {
        let route = active.ready
        let generation = await reader.window(route.target.local.processIdentifier)
        guard selection === active else { return false }
        guard generation == route.window else { trace?(.windowRejected, active.attempt); return false }
        return true
    }

    private func present(_ active: Selection) async {
        let setupStart = now
        let route = active.ready
        let target = route.target
        guard let initial = await checkedWindows(active) else {
            if selection === active { cancel("preflightFailed") }
            return
        }
        active.windows = initial.local
        guard await focusedWindowMatches(active), await checkedWindows(active) != nil,
              let context = await router.activate(target.rule.key.scope) else {
            if selection === active { cancel("preflightFailed") }
            return
        }
        let link = LocalRoute(binding: target.rule, context: context)
        active.ready.route = link
        let automatic: Destination?
        let ticket: Ticket
        switch await router.begin(link.evidence) {
        case .ask(let value): ticket = value; automatic = nil
        case .automatic(let value, let destination): ticket = value; automatic = destination
        case .pass:
            if selection === active { cancel("noLongerEligible") }
            return
        }
        guard let verified = await checkedWindows(active) else {
            await router.cancel(ticket)
            if selection === active { cancel("preflightFailed") }
            return
        }
        trace?(.contextVerified, active.attempt)
        active.ticket = ticket
        if let automatic {
            measured?(.automaticSetup, now - setupStart)
            trace?(.automatic, active.attempt)
            choose(.once(automatic), active, automatic: true)
            return
        }
        active.panel = RoutePanel.show(front: target.local, peer: target.receiver, title: target.command.title,
            external: target.rule.external.label, keys: route.layout.caps(target.command.shortcut),
            hints: showHints, focus: active.focus, screen: NSScreen.forWindow(verified.frontWindow)) { [weak self, weak active] intent in
            if let active { self?.choose(intent, active) }
        }
        active.visibleSince = now
        count("panels")
        measured?(.selectorSetup, now - setupStart)
        trace?(.panel, active.attempt)
    }

    private func choose(_ intent: SelectionIntent, _ active: Selection, automatic: Bool = false) {
        guard selection === active, !active.committed else { return }
        if intent == .cancel { cancel("cancelled"); return }
        guard let ticket = active.ticket, automatic || active.panel?.isVisible == true,
              let link = active.ready.route else { return }
        let destination: Destination
        switch intent {
        case .once(let d), .remember(let d): destination = d
        case .cancel: return
        }
        let choiceStart = now
        trace?(.choice(intent, automatic: automatic), active.attempt)
        active.committed = true
        menuChoice = MenuChoice(intent, automatic: automatic, now: now)
        active.panel?.orderOut(nil)
        active.panel = nil
        Task {
            let route = active.ready
            guard await checkedWindows(active) != nil, await focusedWindowMatches(active),
                  await checkedWindows(active) != nil else {
                measured?(.choiceToResult, now - choiceStart)
                if selection === active { cancel("preDispatchFailed") }
                else if selection == nil { delivered?(route.target.rule, .interrupted) }
                return
            }
            trace?(.contextVerified, active.attempt)
            let outcome = await router.submit(ticket, automatic ? .automatic : .selection(intent), rechecked: link.evidence) {
                [weak self] request in
                guard let self else { return .rejected }
                return await self.deliver(request, active: active)
            }
            active.messages.removeAll()
            measured?(.choiceToResult, now - choiceStart)
            if selection === active { selection = nil }
            let feedback = DeliveryFeedback(outcome, intent: intent)
            if outcome == .cancelled || outcome == .ignored { trace?(.ticketRejected, active.attempt) }
            report(feedback, for: route.target.rule, attempt: active.attempt)
            if verify && !blocked && !feedback.needsRefresh && route.target.receiver != nil {
                await measure(destination, active)
            }
        }
    }

    func report(_ feedback: DeliveryFeedback, for binding: Binding, attempt: RouteDiagnostics.Token? = nil) {
        switch feedback {
        case .refreshing, .refreshSaved, .refreshUnsaved:
            // Nothing was sent. Discard stale evidence for either destination.
            guard !blocked, selection == nil else { return }
            refreshing = attempt.map { (binding, $0) }
            refreshContext?()
            trace?(.refreshing, attempt)
            if feedback == .refreshSaved { trace?(.preferenceSaved, attempt) }
            if feedback == .refreshUnsaved { trace?(.preferenceFailed, attempt) }
        case .accepted: trace?(.accepted, attempt)
        case .remembered: trace?(.accepted, attempt); trace?(.preferenceSaved, attempt)
        case .unsaved: count("recordFailed"); trace?(.unsaved, attempt)
        case .invalidated: trace?(.unsaved, attempt)
        case .unknown: trace?(.unknown, attempt)
        case .rememberedUnknown: trace?(.unknown, attempt); trace?(.preferenceSaved, attempt)
        case .unknownNotSaved: trace?(.unknown, attempt); trace?(.preferenceFailed, attempt)
        case .interrupted: break
        case .stopped: trace?(.failed, attempt)
        }
        delivered?(binding, feedback)
    }

    private func deliver(_ request: DispatchRequest, active: Selection) async -> DispatchReceipt {
        guard await checkedWindows(active) != nil else { return .rejected }
        let route = active.ready
        guard request.binding == route.target.rule, request.context == route.route?.evidence.context else {
            trace?(.ticketRejected, active.attempt)
            return .rejected
        }
        // The local press validates its own menu. Validate the other path here,
        // after a valid picker choice, so unavailability can still save intent.
        if request.destination != .foreground {
            trace?(.checkingPeer, active.attempt)
            let start = now
            let reason = await reader.validationFailure(route.target.local.processIdentifier,
                layout: route.layout, windowID: route.window, command: route.target.command)
            measured?(.peerMenuCheck, now - start)
            if let reason { trace?(reason, active.attempt); return .rejected }
            trace?(.menuVerified, active.attempt)
            guard await checkedWindows(active) != nil else { return .rejected }
        }
        if request.destination == .foreground {
            active.messages.removeAll()
            trace?(.localRequest, active.attempt)
            count("localRequests")
            let start = now
            let (ack, reason) = await reader.press(route.target.local.processIdentifier, layout: route.layout,
                                         windowID: route.window, command: route.target.command)
            measured?(.localMenuAction, now - start)
            if let reason { trace?(reason, active.attempt) }
            else { trace?(.menuVerified, active.attempt) }
            if ack == .accepted { count("localAccepted") }
            return ack
        }
        guard let receiver = route.target.receiver else {
            let current = route.layout.systemBindings().filter { $0.shortcut == request.binding.key.shortcut }
            guard current.count == 1, current[0].switchesSource,
                  request.binding.external == .system(commandID: "source.\(current[0].id)") else {
                trace?(.sourceRejected, active.attempt)
                return .rejected
            }
            trace?(.sourceRequest, active.attempt)
            let receipt = InputSources.select(from: route.source)
            if receipt == .rejected { trace?(.sourceRejected, active.attempt) }
            return receipt
        }
        guard active.press.complete, active.messages.count == 2 else {
            cancel("incomplete", unsafe: true)
            return .rejected
        }
        trace?(.peerRequest, active.attempt)
        count("peerRequests")
        for message in active.messages { message.postToPid(receiver.processIdentifier) }
        if let token = active.attempt { posted?(receiver, token) }
        active.messages.removeAll()
        // No acknowledgement exists on this path. Never retry or promote a history entry.
        return .unknown
    }

    private func measure(_ destination: Destination, _ active: Selection) async {
        measuring = true
        defer { measuring = false }
        let target = active.ready.target
        var local = 0, external = 0
        guard let receiver = target.receiver, let original = active.windows else { blocked = true; return }
        for _ in 0..<17 {
            guard let sample = WindowSnapshot.route(target.local.processIdentifier, screens: screenBounds()),
                  !sample.local.isEmpty,
                  !IsSecureEventInputEnabled(), !target.local.isTerminated, !receiver.isTerminated else {
                blocked = true
                return
            }
            local = max(local, sample.local.subtracting(original).count)
            let added = sample.layers.subtracting(active.baseline)
            if !added.isEmpty {
                guard added.allSatisfy({ verifiedOwner($0, receiver: receiver) != nil }) else {
                    count("foreignOverlay")
                    blocked = true
                    return
                }
                external = max(external, added.count)
            }
            try? await Task.sleep(for: .milliseconds(90))
        }
        let key = destination == .external ? "peer" : "local"
        stats[key + "Windows"] = local
        stats[key + "Overlays"] = external
        if destination == .external ? (external > 0 && local == 0) :
            (external == 0 && local == 1 && stats["localAccepted"] == 1) {
            checked = destination
            count(key + "Verified")
        } else { blocked = true; count("observationFailed") }
    }
}

enum DeliveryFeedback: Equatable {
    case interrupted, stopped, unknown, accepted, remembered, unsaved, invalidated
    case rememberedUnknown, unknownNotSaved

    case refreshing, refreshSaved, refreshUnsaved

    var needsRefresh: Bool {
        self == .refreshing || self == .refreshSaved || self == .refreshUnsaved
    }

    init(_ outcome: Completion, intent: SelectionIntent) {
        switch outcome {
        case .ignored, .cancelled, .rejected: self = .refreshing
        case .unknown: self = .unknown
        case .rememberedWithoutReceipt: self = .rememberedUnknown
        case .rememberedUnavailable: self = .refreshSaved
        case .unknownNotSaved: self = .unknownNotSaved
        case .rejectedNotSaved: self = .refreshUnsaved
        case .acceptedButNotSaved: self = .unsaved
        case .acceptedAfterInvalidation: self = .invalidated
        case .accepted:
            if case .remember = intent { self = .remembered } else { self = .accepted }
        }
    }

    var text: String {
        switch self {
        case .refreshing: "本次未派发，正在重新核对当前窗口和菜单。"
        case .refreshSaved: "已记住选择。本次未派发，正在重新核对窗口。"
        case .refreshUnsaved: "本次未派发，偏好保存失败。正在重新核对窗口。"
        case .interrupted: "路由已中断，请先检查原快捷键的结果"
        case .stopped: "未派发，请在侧栏关闭再开启自动路由"
        case .unknown: "请求已发送，目标未回执。未重试。"
        case .rememberedUnknown: "已记住选择。本次请求已发送，目标未回执。"
        case .unknownNotSaved: "已发送，目标未回执。偏好保存失败。"
        case .accepted: "操作已接受"
        case .remembered: "已为此应用记住，首页选「每次询问」可撤销"
        case .unsaved: "操作已接受，保存失败，未更新偏好"
        case .invalidated: "操作已接受，环境已变，未更新偏好"
        }
    }
}
