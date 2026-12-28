import AppKit
import RouterCore
import RouterStorage
import Testing
@testable import RouterMonitor

@Test func recoveryEdges() {
    for fault in ["lostUp", "earlyUp", "duplicateDown", "duplicateUp", "restart", "unregistered"] {
        var press = RegisteredPress(down: 1, destination: fault == "unregistered" ? 0 : 42)
        if fault == "earlyUp" { _ = press.receive(9, target: 42, at: 2) }
        _ = press.receive(6, target: 42, at: 1)
        if fault == "duplicateDown" { _ = press.receive(6, target: 42, at: 1) }
        if fault != "lostUp" { press.release(at: 2) }
        _ = press.receive(9, target: fault == "restart" ? 43 : 42, at: 2)
        if fault == "duplicateUp" { _ = press.receive(9, target: 42, at: 2) }
        #expect(!press.complete, "Unexpected authorization: \(fault)")
    }
    var picker = ChoiceInput()
    _ = picker.feed(18, down: true, clean: false, autoRepeat: false)
    let early = picker.feed(18, down: false, clean: true, autoRepeat: false)
    #expect(early == nil && picker.held == nil)
    _ = picker.feed(19, down: true, clean: true, autoRepeat: false)
    let late = picker.feed(19, down: false, clean: false, autoRepeat: false)
    #expect(late == nil && picker.held == nil)
    #expect(InputHealth.releaseExpired(elapsed: 11, unlocked: false))
}

@Test @MainActor func recoveryBacklog() async {
    let wake = RoutingWake()
    var runs = 0
    var pending = PendingChord()
    var intents = [SelectionIntent]()
    for i in 0..<10_000 {
        wake.schedule { runs += 1 }
        let code: UInt16 = i.isMultiple(of: 2) ? 18 : 19
        let key = Shortcut(code: code, area: .main, modifiers: [.command], layoutID: "qa")
        guard pending.merge(key, into: key, firstReleased: true, sameContext: true),
              pending.finish(code, down: false, repeating: false), pending.code == nil else {
            Issue.record("Pending chord at \(i)")
            return
        }
        var choice = ChoiceInput()
        for (down, repeated) in [(false,false),(true,false),(true,false),(true,true),(false,false),(false,false)] {
            if let intent = choice.feed(code, down: down, clean: true, autoRepeat: repeated) {
                intents.append(intent)
            }
        }
        guard choice.held == nil, intents.count == i + 1,
              intents.last == .once(code == 18 ? .foreground : .external) else {
            Issue.record("Lost or duplicate selection at \(i)")
            return
        }
    }
    #expect(runs == 0)
    for _ in 0..<100 where runs == 0 { await Task.yield() }
    #expect(runs == 1)
}

private actor Actions {
    var count = 0
    func accept() -> DispatchReceipt { count += 1; return .accepted }
}

// Inject the consequences of OS changes at the router boundary. Never open a tap.
@Test func recoveryRevalidation() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = FileRuleStore(directory: folder)
    let router = try Router(store: store)
    let scope = CommandScope(app: .init(bundle: "qa.front", publisher: "A"), scopeID: "window1")
    let key = Shortcut(code: 0, area: .main, modifiers: [.shift,.command], layoutID: "qa")
    let peer = ApplicationID(bundle: "qa.peer", publisher: "B")
    let rule = Binding(key: .init(scope: scope, shortcut: key), localCommandID: "find",
                       external: .application(owner: peer, commandID: "registered.pair"))
    let learned = try await LocalRoute.learn(rule, using: router)
    #expect(learned)
    let spy = Actions()
    let faults = ["focus", "frontExit", "receiverExit", "receiverRestart", "windowClosed", "windowChanged",
                  "registrationLost", "permission", "secureInput", "locked", "sessionSwitch", "cancel", "timeout"]
    for (index, fault) in faults.enumerated() {
        let context = try #require(await router.activate(scope))
        let original = LocalRoute(binding: rule, context: context).evidence
        guard case .ask(let ticket) = await router.begin(original) else {
            Issue.record("Unavailable after previous fault: \(fault)")
            return
        }
        var capabilities = original.capabilities
        switch fault {
        case "focus": _ = await router.activate(.init(app: peer, scopeID: "other"))
        case "windowChanged": _ = await router.activate(.init(app: scope.app, scopeID: "window2"))
        case "receiverRestart": await router.invalidateContext(); _ = await router.activate(scope)
        case "receiverExit", "registrationLost": capabilities.remove(.isolatedExternal)
        case "permission": capabilities.remove(.authorized)
        case "secureInput": capabilities.remove(.suppressOriginal)
        case "cancel", "timeout": await router.cancel(ticket)
        case "locked", "sessionSwitch": await router.setPaused(true); await router.setPaused(false)
        default: await router.invalidateContext()
        }
        let changed = Evidence(context: context, binding: rule, attribution: .confirmed, capabilities: capabilities)
        for evidence in [changed, original] {
            _ = await router.submit(ticket, .selection(.once(.external)), rechecked: evidence) { _ in await spy.accept() }
        }
        #expect(await spy.count == index, "Stale dispatch: \(fault)")
        let next = try #require(await router.activate(scope))
        let fresh = LocalRoute(binding: rule, context: next).evidence
        guard case .ask(let retry) = await router.begin(fresh) else {
            Issue.record("Pending ticket after \(fault)")
            return
        }
        for _ in 0..<2 {
            _ = await router.submit(retry, .selection(.once(.external)), rechecked: fresh) { _ in await spy.accept() }
        }
        #expect(await spy.count == index + 1)
    }
    #expect(try store.load().history.count == faults.count)
}

@Test @MainActor func recoveryListener() throws {
    let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 18, keyDown: true))
    var failures = ListenerFailures()
    var states = [Bool]()
    for (index, type) in [CGEventType.tapDisabledByTimeout, .tapDisabledByUserInput,
                          .tapDisabledByTimeout, .tapDisabledByTimeout].enumerated() {
        // Drop the isolated monitor synchronously, before its deferred tick can start a tap.
        weak var retired: Monitor?
        do {
            let monitor = Monitor()
            retired = monitor
            let consumed = monitor.intercept(type, event)
            let blocked = monitor.handleInput(.keyDown, event)
            #expect(!consumed && !blocked)
        }
        #expect(retired == nil)
        states.append(failures.requiresReadOnly(at: Double(index)))
    }
    #expect(states == [false, false, true, false])
    var picker = ChoiceInput()
    _ = picker.feed(18, down: true, clean: true, autoRepeat: false)
    for _ in 0..<10_000 {
        if picker.feed(18, down: true, clean: true, autoRepeat: true) != nil {
            Issue.record("Autorepeat committed")
            return
        }
    }
    let release = picker.feed(18, down: false, clean: true, autoRepeat: false)
    #expect(release == .once(.foreground) && picker.held == nil)
}
