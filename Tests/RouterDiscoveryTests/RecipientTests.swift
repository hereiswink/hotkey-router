import Foundation
import Testing
import RouterCore
import RouterDiscovery
import RouterStorage
@testable import RouterMonitor

private let editorPID: Int32 = 41
private let receiverPID: Int32 = 72
private let editorWindow = Overlay(number: 20, pid: editorPID)
private let mainWindow = Overlay(number: 21, pid: receiverPID)
private let dialog = Overlay(number: 22, pid: receiverPID)
private let before: Set<Overlay> = [editorWindow, mainWindow]
private let down: UInt64 = 7_000_000_000
private let up = down + 55_000_000

private func sample(_ key: Shortcut, system: [SystemBinding] = []) throws -> ObservationWindow {
    var trial = try #require(ObservationWindow(observing: key, system: system, front: editorPID, at: down, source: nil))
    trial.receipt(pressed: true, at: down, pid: receiverPID)
    trial.release(code: key.code, at: up)
    trial.receipt(pressed: false, at: up, pid: receiverPID)
    return trial
}

private func response(_ trial: ObservationWindow, _ visible: Set<Overlay>, active: Int32 = editorPID,
                      focused: Set<Int32> = [], signed: Bool = true) -> ReceiverInterface? {
    ReceiverInterface.match(before: before, visible: visible, receiver: receiverPID,
                            active: active, focused: focused, evidence: trial) {
        signed && $0.pid == receiverPID
    }
}

@Test(arguments: [0, 49, 35])
func signedResponseWithoutFullscreenOverlayReachesAskOnNextPress(code: UInt16) async throws {
    let mods: Set<Shortcut.Modifier> = code == 0 ? [.command, .shift] : code == 49 ? [.option] : [.control, .option]
    let key = try #require(Keys.make(code, mods, "qa"))
    let trial = try sample(key)
    #expect(trial.front == editorPID && trial.notificationTarget == receiverPID)
    let kind = code == 49 ? response(trial, before, active: receiverPID, focused: [receiverPID])
                          : response(trial, before.union([dialog]))
    #expect(kind == (code == 49 ? .activated : .panel))
    let target = kind == nil ? nil : trial.notificationTarget
    #expect(trial.outcome(after: 120_000_000, visibleReceiver: target) == .waiting)
    #expect(trial.outcome(after: 300_000_000, visibleReceiver: target) == .external(receiverPID))
    #expect(trial.outcome(after: 300_000_000, visibleReceiver: nil) == .waiting)

    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = FileRuleStore(directory: dir)
    let router = try Router(store: store)
    let app = ApplicationID(bundle: "test.editor", publisher: "A")
    let peer = ApplicationID(bundle: "test.peer", publisher: "B")
    let command = Command(key, title: "", opaqueID: "stable-action")
    let binding = RouteIdentity.binding(app, command, .application(owner: peer, commandID: "registered.pair"))
    #expect(try await LocalRoute.learn(binding, using: router))
    let book = try store.load()
    #expect(book.history.isEmpty && book.rules.count == 1)
    let prepared = RouteIdentity.candidates(book.rules, app: app, commands: [command], system: [])
    #expect(prepared.map(\.0) == [binding])
    #expect(RouteIdentity.candidates(book.rules, app: app, commands: [], system: []).isEmpty)

    var next = RegisteredPress(down: down + 4_000_000_000, destination: receiverPID)
    #expect(next.receive(6, target: receiverPID, at: down + 4_000_000_000) == .hold)
    next.release(at: up + 4_000_000_000)
    #expect(!next.complete)
    #expect(next.receive(9, target: receiverPID, at: up + 4_000_000_000) == .hold)
    #expect(next.complete)
    let context = try #require(await router.activate(binding.key.scope))
    let link = LocalRoute(binding: binding, context: context)
    guard case .ask(let ticket) = await router.begin(link.evidence) else {
        Issue.record("Expected selector before delivery")
        return
    }
    await router.cancel(ticket)
    #expect(try store.load().history.isEmpty)
}

@Test func neitherAPairNorAnUnrelatedWindowProvesAResponse() throws {
    let key = try #require(Keys.make(7, [.command], "qa"))
    let trial = try sample(key)
    let visible = before.union([dialog])
    #expect(response(trial, before) == nil)
    #expect(response(trial, visible, signed: false) == nil)
    #expect(response(trial, visible, focused: [99]) == nil)
    #expect(response(trial, visible, active: 99) == nil)
    #expect(response(trial, [editorWindow], active: receiverPID, focused: [receiverPID]) == nil)
    #expect(response(trial, visible.union([Overlay(number: 23, pid: 99)])) == nil)
    #expect(response(try sample(key, system: [SystemBinding(id: 60, shortcut: key)]), visible) == nil)
    #expect(trial.outcome(after: 400_000_000, visibleReceiver: 99) == .inconclusive)
    #expect(trial.outcome(after: ObservationWindow.lifetime + 1, visibleReceiver: receiverPID) == .inconclusive)
    var broken = try #require(ObservationWindow(observing: key, system: [], front: editorPID, at: down, source: nil))
    #expect(response(broken, visible) == nil)
    broken.receipt(pressed: false, at: up, pid: receiverPID)
    broken.receipt(pressed: true, at: down, pid: receiverPID)
    broken.release(code: key.code, at: up)
    #expect(broken.notificationTarget == nil)
    #expect(response(broken, visible) == nil)
}

@Test @MainActor func manualConfirmationIsBoundToOneAttemptAndExpires() {
    let model = Dashboard(nil)
    let windows = Windows(model)
    let detail = VerificationNotice(attempt: 1, front: "A", peer: "B", keys: ["⌘","A"], result: .review)
    model.lastCheck = (detail, Date())
    let height = HistoryPopover.totalHeight(model)
    var calls = 0
    let review = Dashboard.Review(attempt: 1, expires: 60) { calls += 1; return true }
    model.review = review
    #expect(model.canReview)
    #expect(HistoryPopover.totalHeight(model) > height)
    model.confirmResponse(2, at: 1)
    #expect(calls == 0)
    model.confirmResponse(1, at: 60)
    #expect(calls == 0 && !model.canReview)
    model.lastCheck = (detail, Date())
    model.review = review
    model.confirmResponse(1, at: 5)
    model.confirmResponse(1, at: 6)
    #expect(calls == 1 && !model.canReview)
    #expect(model.lastCheck?.detail.result == .saving)
    model.lastCheck = (detail, Date())
    model.review = review
    windows.clearCheck()
    model.confirmResponse(1, at: 7)
    #expect(calls == 1 && model.review == nil)
    #expect(model.book.history.isEmpty)
}

@Test(arguments: [49, 35, 100])
func quietRecipientUntilLocalConflictAppears(code: UInt16) throws {
    let mods: Set<Shortcut.Modifier> = code == 49 ? [.option] : code == 100 ? [] : [.control, .option]
    let key = try #require(Keys.make(code, mods, "qa"))
    let action = Command(key, title: "", opaqueID: "menu.action")
    let editor = ApplicationID(bundle: "test.editor", publisher: "A")
    let peer = ApplicationID(bundle: "test.search", publisher: "B")
    let rule = Rule(binding: RouteIdentity.binding(editor, action,
                    .application(owner: peer, commandID: "registered.pair")))
    for _ in 0..<3 {
        let state = try sample(key)
        #expect(state.notificationTarget == receiverPID)
        #expect(!DiscoveryPrompt.needed(command: nil, front: editor.bundle, peer: peer.bundle,
                                        evidence: state, rules: []))
        #expect(!DiscoveryPrompt.needed(command: Command(key, title: ""), front: editor.bundle,
                                        peer: peer.bundle, evidence: state, rules: []))
    }
    let state = try sample(key)
    func prompt(_ command: Command, _ front: String, _ target: String, _ rules: [Rule]) -> Bool {
        DiscoveryPrompt.needed(command: command, front: front, peer: target, evidence: state, rules: rules)
    }
    #expect(prompt(action, editor.bundle, peer.bundle, []))
    #expect(!prompt(action, editor.bundle, peer.bundle, [rule]))
    #expect(prompt(action, "test.other", peer.bundle, [rule]))
    #expect(prompt(action, editor.bundle, "test.other", [rule]))
    #expect(prompt(Command(key, title: "Other command"), editor.bundle, peer.bundle, [rule]))
}

@Test func incompleteOrMixedReceiptsDoNotPrompt() throws {
    let key = try #require(Keys.make(49, [.option], "qa"))
    let command = Command(key, title: "Search")
    var state = try #require(ObservationWindow(observing: key, system: [], front: editorPID, at: down, source: nil))
    state.receipt(pressed: true, at: down, pid: receiverPID)
    #expect(state.hasPendingResponse)
    #expect(!DiscoveryPrompt.needed(command: command, front: "A", peer: "B", evidence: state, rules: []))
    state.release(code: key.code, at: up)
    state.receipt(pressed: false, at: up, pid: receiverPID + 1)
    #expect(!DiscoveryPrompt.needed(command: command, front: "A", peer: "B", evidence: state, rules: []))
}

@Test func functionKeyDuringCheckCannotInheritPriorSignals() throws {
    let key = try #require(Keys.make(49, [.option], "qa"))
    let state = try sample(key)
    #expect(state.hasPendingResponse)
    let fKey = try #require(Keys.make(100, [], "qa"))
    var next = try #require(ObservationWindow(observing: fKey, system: [], front: editorPID, at: up + 1, source: nil))
    #expect(next.hasPendingResponse)
    next.release(code: fKey.code, at: up + 100)
    #expect(!next.hasPendingResponse)
    next.receipt(pressed: false, at: up, pid: receiverPID)
    #expect(next.notificationTarget == nil)
    #expect(next.outcome(after: 300_000_000, visibleReceiver: receiverPID) == .inconclusive)
}

@Test func releasedShortcutCanRefreshNextBaselineWithoutMovingOriginal() throws {
    let key = try #require(Keys.make(49, [.option], "qa"))
    var observation = try #require(ObservationWindow(observing: key, system: [], front: editorPID,
                                                    at: down, source: nil))
    let original = WindowBaseline(layers: [], visible: before, sampledAt: 0)
    let next = WindowBaseline(layers: [], visible: before.union([dialog]), sampledAt: 1)
    #expect(!original.isFresh(at: 0.9))
    #expect(next.isFresh(at: 1.5))
    #expect(!next.canReplace(original, during: observation, sawOverlay: false, focused: []))
    observation.release(code: key.code, at: up)
    #expect(next.canReplace(original, during: observation, sawOverlay: false, focused: []))
    #expect(!next.canReplace(original, during: observation, sawOverlay: true, focused: []))
    #expect(!next.canReplace(original, during: observation, sawOverlay: false, focused: [receiverPID]))
    observation.receipt(pressed: true, at: down, pid: receiverPID)
    #expect(!next.canReplace(original, during: observation, sawOverlay: false, focused: []))
    observation.receipt(pressed: false, at: up, pid: receiverPID)
    #expect(response(observation, next.visible) == .panel)
    #expect(original.visible == before)
    #expect(!next.canReplace(original, during: observation, sawOverlay: false, focused: []))
}

@Test func mediaKeysInterruptButDoNotBecomeRegistrationReceipts() {
    for code in [0, 1, 2, 7, 16] {
        let data = code << 16 | 0x0a00
        #expect(FunctionLayer.mediaDown(subtype: 8, data: data))
        #expect(!FunctionLayer.mediaDown(subtype: 8, data: code << 16 | 0x0b00))
        #expect(!FunctionLayer.mediaDown(subtype: 6, data: data))
        #expect(!FunctionLayer.mediaDown(subtype: 9, data: data))
    }
}

@Test func interruptedProgressDoesNotProduceAResultOrClearAnotherCheck() {
    let first = VerificationNotice(attempt: 1, front: "A", peer: "B", keys: ["⌥", "空格"])
    let next = VerificationNotice(attempt: 2, front: "A", peer: "C", keys: ["F8"])
    var feedback = CheckFeedback()
    feedback.presented(first)
    feedback.cancel(first.attempt)
    feedback.finish(first.attempt)
    #expect(feedback.shown == nil && feedback.result == nil)
    feedback.presented(next)
    feedback.cancel(first.attempt)
    #expect(feedback.shown == next)
    feedback.finish(next.attempt)
    #expect(feedback.result == next)
}

@Test(arguments: [0, 1, 31])
func interruptedPairBeforeWindowSamplingCanOnlyOfferReview(delayMs: Int) throws {
    let key = try #require(Keys.make(7, [.command, .shift], "qa"))
    let state = try sample(key)
    let elapsed = up - down + UInt64(delayMs) * 1_000_000
    #expect(state.outcome(after: elapsed, visibleReceiver: receiverPID) == .waiting)
    #expect(InterruptedPair.eligible(state, peer: receiverPID, focused: [receiverPID],
                                     sawOverlay: false, elapsed: elapsed))
    #expect(InterruptedPair.eligible(state, peer: receiverPID, focused: [],
                                     sawOverlay: false, elapsed: elapsed))
    #expect(state.outcome(after: elapsed) == .waiting)
}

@Test func interruptedPairRejectsAmbiguousOrStaleResponses() throws {
    let key = try #require(Keys.make(7, [.command, .shift], "qa"))
    func eligible(_ state: ObservationWindow, peer: Int32? = receiverPID,
                  focused: Set<Int32> = [], overlay: Bool = false, elapsed: UInt64 = up - down) -> Bool {
        InterruptedPair.eligible(state, peer: peer, focused: focused, sawOverlay: overlay, elapsed: elapsed)
    }
    let valid = try sample(key)
    #expect(!eligible(valid, peer: nil))
    #expect(!eligible(valid, peer: 99))
    #expect(!eligible(valid, focused: [receiverPID,99]))
    #expect(!eligible(valid, overlay: true))
    #expect(!eligible(valid, elapsed: ObservationWindow.lifetime + 1))
    #expect(!eligible(try sample(key, system: [SystemBinding(id: 60, shortcut: key)])))
    var incomplete = try #require(ObservationWindow(observing:key, system:[], front:editorPID, at:down, source:nil))
    incomplete.receipt(pressed:true, at:down, pid:receiverPID)
    incomplete.receipt(pressed:false, at:up, pid:receiverPID)
    #expect(!eligible(incomplete))
    incomplete.release(code:key.code, at:up + 1)
    #expect(!eligible(incomplete))
}

@Test(arguments: [23,20,15])
func generatedKeysAfterPairDoNotEraseSignedWindowResponse(gapMs: Int) throws {
    let key = try #require(Keys.make(7,[.command,.shift],"qa"))
    let state = try sample(key)
    let elapsed = up - down + UInt64(gapMs) * 1_000_000
    #expect(InterruptedPair.continueWindowCheck(state,peer:receiverPID,focused:[],elapsed:elapsed))
    #expect(state.outcome(after:elapsed,visibleReceiver:receiverPID) == .waiting)
    let stable = up - down + 180_000_000
    // A generated event alone never authorizes a rule.
    #expect(response(state,before) == nil)
    #expect(state.outcome(after:stable,visibleReceiver:nil) == .waiting)
    #expect(response(state,before,active:receiverPID,focused:[receiverPID]) == .activated)
    #expect(response(state,before.union([dialog])) == .panel)
    #expect(state.outcome(after:stable,visibleReceiver:receiverPID) == .external(receiverPID))
    #expect(response(state,before.union([dialog]),signed:false) == nil)
    #expect(!InterruptedPair.continueWindowCheck(state,peer:receiverPID,focused:[99],elapsed:elapsed))
    #expect(!InterruptedPair.continueWindowCheck(state,peer:99,focused:[],elapsed:elapsed))
    var partial = try #require(ObservationWindow(observing:key,system:[],front:editorPID,at:down,source:nil))
    partial.receipt(pressed:true,at:down,pid:receiverPID)
    #expect(!InterruptedPair.continueWindowCheck(partial,peer:receiverPID,focused:[],elapsed:elapsed))
}
