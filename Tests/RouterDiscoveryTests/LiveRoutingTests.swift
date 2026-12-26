import Foundation
import Testing
import RouterCore
import RouterStorage
@testable import RouterMonitor

@Test(arguments: [true, false])
func bothPhysicalAndSystemEdgesRequired(releaseFirst: Bool) {
    var press = RegisteredPress(down: 7, destination: 22)
    #expect(press.receive(6, target: 22, at: 7) == .hold)
    if releaseFirst { press.release(at: 10) }
    #expect(!press.complete)
    #expect(press.receive(9, target: 22, at: 10) == .hold)
    if !releaseFirst { press.release(at: 10) }
    #expect(press.complete)
    #expect(press.receive(9, target: 22, at: 10) == .abort)
    #expect(!press.complete)
}

@Test func unrelatedTargetOrTimestampPasses() {
    var press = RegisteredPress(down: 7, destination: 22)
    #expect(press.receive(6, target: 23, at: 7) == .pass)
    #expect(!press.complete)
    var other = RegisteredPress(down: 9, destination: 22)
    #expect(other.receive(6, target: 22, at: 8) == .pass)
    #expect(!other.complete)
}

@Test func wrongReleaseCannotAuthorizeDispatch() {
    var press = RegisteredPress(down: 7, destination: 22)
    #expect(press.receive(6, target: 22, at: 7) == .hold)
    #expect(press.receive(9, target: 22, at: 10) == .hold)
    press.release(at: 11)
    #expect(!press.complete)
}

@Test func earlySelectionAndRepeatsCannotCommit() {
    var input = ChoiceInput()
    #expect(input.feed(18, down: true, clean: false, autoRepeat: false) == nil)
    #expect(input.feed(18, down: false, clean: true, autoRepeat: false) == nil)
    #expect(input.feed(19, down: true, clean: true, autoRepeat: false) == nil)
    #expect(input.feed(19, down: true, clean: true, autoRepeat: true) == nil)
    #expect(input.feed(19, down: false, clean: true, autoRepeat: false) == .once(.external))
    #expect(input.feed(18, down: true, clean: true, autoRepeat: false) == nil)
    #expect(input.feed(18, down: false, clean: true, autoRepeat: false) == nil)
}

private actor Recorder {
    var calls: [Destination] = []
    func send(_ request: DispatchRequest) -> DispatchReceipt {
        calls.append(request.destination)
        return request.destination == .foreground ? .accepted : .unknown
    }
}

@Test func confirmedDiscoveryToDiskToSelector() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = FileRuleStore(directory: folder)
    let router = try Router(store: store)
    let scope = CommandScope(app: .init(bundle: "app.editor", publisher: "A"), scopeID: "edit")
    let shortcut = Shortcut(code: 0, area: .main, modifiers: [.shift,.command], layoutID: "qa")
    let other = ApplicationID(bundle: "app.overlay", publisher: "B")
    let rule = Binding(key: .init(scope: scope, shortcut: shortcut), localCommandID: "find",
                       external: .application(owner: other, commandID: "capture"))
    #expect(try await LocalRoute.learn(rule, using: router))
    #expect(try await LocalRoute.learn(rule, using: router))
    #expect(try store.load().rules == [Rule(binding: rule)])
    let reopened = try Router(store: store)
    let context = try #require(await reopened.activate(scope))
    let route = LocalRoute(binding: rule, context: context)
    let spy = Recorder()
    for code: UInt16 in [53,19,18] {
        var input = ChoiceInput()
        guard case .ask(let ticket) = await reopened.begin(route.evidence) else {
            Issue.record("Expected selector")
            return
        }
        #expect(input.feed(code, down: true, clean: true, autoRepeat: false) == nil)
        let released = input.feed(code, down: false, clean: true, autoRepeat: false)
        let intent = try #require(released)
        let result = await reopened.submit(ticket, .selection(intent), rechecked: route.evidence) {
            await spy.send($0)
        }
        #expect(result == (code == 53 ? .cancelled : code == 19 ? .unknown : .accepted))
        let duplicate = await reopened.submit(ticket, .selection(intent), rechecked: route.evidence) {
            await spy.send($0)
        }
        #expect(duplicate == .ignored)
    }
    #expect(await spy.calls == [.external, .foreground])
    #expect(try store.load().history.map(\.destination) == [.foreground])
}

@Test @MainActor
func rejectedPeerChoiceRefreshesAndNextPressCanRoute() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = FileRuleStore(directory: folder)
    let router = try Router(store: store)
    let live = LiveRouting(reader: MenuReader(), verify: false, router: router)
    var steps: [RouteDiagnostics.Step] = []
    var refreshes = 0
    live.trace = { step, _ in steps.append(step) }
    live.refreshContext = { [weak live] in
        refreshes += 1
        live?.invalidate()
    }
    let scope = CommandScope(app: .init(bundle: "test.editor", publisher: "A"), scopeID: "edit")
    let key = Shortcut(code: 0, area: .main, modifiers: [.shift,.command], layoutID: "qa")
    let peer = ApplicationID(bundle: "test.peer", publisher: "B")
    let rule = Binding(key: .init(scope: scope, shortcut: key), localCommandID: "find",
                       external: .application(owner: peer, commandID: "registered.pair"))
    #expect(try await LocalRoute.learn(rule, using: router))
    let spy = Recorder()
    for intent in [SelectionIntent.once(.external), .once(.foreground), .remember(.external)] {
        let context = try #require(await router.activate(scope))
        let route = LocalRoute(binding: rule, context: context)
        guard case .ask(let ticket) = await router.begin(route.evidence) else {
            Issue.record("Expected a fresh choice")
            return
        }
        let outcome = await router.submit(ticket, .selection(intent), rechecked: route.evidence) { request in
            if request.destination == .external { return .rejected }
            return await spy.send(request)
        }
        live.report(DeliveryFeedback(outcome, intent: intent), for: rule)
        #expect(!live.isBlocked)
    }
    #expect(steps == [.refreshing, .accepted, .refreshing, .preferenceSaved])
    #expect(refreshes == 2)
    #expect(await spy.calls == [.foreground])
    let context = try #require(await router.activate(scope))
    let route = LocalRoute(binding: rule, context: context)
    guard case .automatic(let ticket, .external) = await router.begin(route.evidence) else {
        Issue.record("Expected the saved external preference")
        return
    }
    let outcome = await router.submit(ticket, .automatic, rechecked: route.evidence) { await spy.send($0) }
    live.report(DeliveryFeedback(outcome, intent: .once(.external)), for: rule)
    #expect(steps.last == .unknown)
    #expect(!live.isBlocked && refreshes == 2)
    #expect(await spy.calls == [.foreground, .external])
    #expect(try store.load().history.map(\.destination) == [.foreground])
}

@Test func fastChordBurstKeepsFirstReceiptAndDrainsRelease() {
    let chord = Shortcut(code:17,area:.main,modifiers:[.command],layoutID:"qa")
    var first = RegisteredPress(down:10,destination:22)
    var pending = PendingChord()
    #expect(first.receive(6,target:22,at:10) == .hold)
    first.release(at:20)
    #expect(pending.merge(chord,into:chord,firstReleased:first.up != nil,sameContext:true) == true)
    #expect(first.receive(9,target:22,at:20) == .hold)
    #expect(first.complete)
    #expect(pending.finish(18,down:false,repeating:false) == false)
    #expect(pending.finish(17,down:true,repeating:true) == true)
    #expect(pending.finish(17,down:false,repeating:false) == true)
    #expect(pending.code == nil)
    for _ in 0..<10 {
        #expect(pending.merge(chord,into:chord,firstReleased:true,sameContext:true) == true)
        #expect(pending.finish(17,down:false,repeating:false) == true)
    }
    #expect(pending.finish(17,down:false,repeating:false) == false)
    #expect(first.complete)
}

@Test func burstDoesNotCaptureOtherShortcutsOrStaleKeys() {
    let chord = Shortcut(code:17,area:.main,modifiers:[.command],layoutID:"qa")
    let shifted = Shortcut(code:17,area:.main,modifiers:[.command,.shift],layoutID:"qa")
    var pending = PendingChord()
    #expect(pending.merge(shifted,into:chord,firstReleased:true,sameContext:true) == false)
    #expect(pending.merge(nil,into:chord,firstReleased:true,sameContext:true) == false)
    #expect(pending.merge(chord,into:chord,firstReleased:false,sameContext:true) == false)
    #expect(pending.merge(chord,into:chord,firstReleased:true,sameContext:false) == false)
    #expect(pending.merge(chord,into:chord,firstReleased:true,sameContext:true) == true)
    #expect(pending.finish(17,down:true,repeating:false) == false)
    #expect(pending.code == nil)
}
