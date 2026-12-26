import Testing
import RouterCore
import RouterDiscovery

private let a = Shortcut(code: 0, area: .main, modifiers: [.command,.shift], layoutID: "A")
private let stamp: UInt64 = 10_000_000_000
private let up = stamp + 80_000_000
private let check = up + 300_000_000

private func press(_ bindings: [SystemBinding] = []) throws -> ObservationWindow {
    try #require(ObservationWindow(shortcut: a, commands: [Command(a, title: "Test")],
        system: bindings, front: 15, at: stamp, source: "first"))
}

@Test func shiftOnlyTextAndMissingLayoutAreNeverEligible() {
    #expect(Keys.make(0, [], "A") == nil)
    #expect(Keys.make(0, [.shift], "A") == nil)
    #expect(Keys.make(0, [.control], "") == nil)
    #expect(Keys.make(0, [.command,.shift], "A") == a)
    #expect(Keys.make(128, [.control], "A") == nil)
    #expect(Keys.make(82, [.command], "A")?.area == .keypad)
    #expect(Keys.make(100, [], "A")?.area == .function)
}

@Test func axAndFunctionModifiersAreDistinct() {
    #expect(Keys.menuModifiers(1) == [.shift, .command])
    #expect(Keys.menuModifiers(12) == [.control])
    #expect(Keys.menuModifiers(16) == nil)
    #expect(Keys.make(126, [.control], "A") != Keys.make(126, [.fn,.control], "A"))
}

@Test func missingAndAmbiguousCommandsNeverStart() {
    let command = Command(a, title: "Local")
    for candidates in [[], [command,command]] {
        #expect(ObservationWindow(shortcut: a, commands: candidates, system: [],
                                  front: 15, at: stamp, source: nil) == nil)
    }
}

@Test func pairedReceiptAndVerifiedNewWindow() throws {
    var trial = try press()
    trial.receipt(pressed: true, at: stamp, pid: 42)
    trial.release(code: 0, at: up)
    trial.receipt(pressed: false, at: up, pid: 42)
    #expect(trial.outcome(at: check) == .waiting)
    trial.overlay(receiver: 42)
    #expect(trial.outcome(at: up) == .waiting)
    #expect(trial.outcome(at: check) == .external(42))
    #expect(trial.outcome(at: stamp + 2_000_000_001) == .inconclusive)
}

@Test func existingAppOrOverlayAloneIsNotProof() throws {
    var trial = try press()
    trial.release(code: 0, at: up)
    trial.overlay(receiver: 42)
    #expect(trial.outcome(at: check) == .waiting)
}

@Test(arguments: [0,1,2,3,4,5,6,7])
func rejectAmbiguousEvidence(kind: Int) throws {
    var trial = try press()
    trial.receipt(pressed: true, at: kind == 0 ? stamp + 1 : stamp, pid: kind == 1 ? 15 : 42)
    trial.release(code: kind == 2 ? 1 : 0, at: up)
    trial.receipt(pressed: false, at: kind == 3 ? up + 1 : up, pid: kind == 4 ? 40 : 42)
    trial.overlay(receiver: kind == 5 ? 40 : 42)
    if kind == 6 { trial.receipt(pressed: false, at: up, pid: 42) }
    if kind == 7 { trial.overlay(receiver: 40) }
    #expect(trial.outcome(at: check) == .inconclusive)
}

@Test func systemRequiresExactBindingAndSourceChange() throws {
    let binding = SystemBinding(id: 60, shortcut: a)
    var trial = try press([binding])
    trial.release(code: 0, at: up)
    #expect(trial.outcome(at: check) == .waiting)
    trial.source("second")
    #expect(trial.outcome(at: check) == .inputSource(60))
    trial.source("first")
    #expect(trial.outcome(at: check) == .inconclusive)
    for entries in [[], [binding,binding], [SystemBinding(id: 32, shortcut: a)]] {
        var unknown = try press(entries)
        unknown.release(code: 0, at: up)
        unknown.source("second")
        #expect(unknown.outcome(at: check) == .inconclusive)
    }
}

@Test func systemAndThirdPartyCompetingCannotConfirm() throws {
    var trial = try press([SystemBinding(id: 61, shortcut: a)])
    trial.release(code: 0, at: up)
    trial.receipt(pressed: true, at: stamp, pid: 42)
    trial.receipt(pressed: false, at: up, pid: 42)
    trial.overlay(receiver: 42)
    #expect(trial.outcome(at: check) == .inconclusive)
}

@Test func observeElapsedTimeSeparatelyFromPhysicalEdgeTime() throws {
    var trial = try press()
    #expect(!trial.tracksSource)
    trial.receipt(pressed: true, at: stamp, pid: 42)
    trial.release(code: 0, at: up)
    trial.receipt(pressed: false, at: up, pid: 42)
    trial.overlay(receiver: 42)
    #expect(trial.outcome(after: 15_000_000) == .waiting)
    #expect(trial.outcome(after: 500_000_000) == .external(42))
    #expect(trial.outcome(after: 2_000_000_001) == .inconclusive)
    #expect(try press([SystemBinding(id: 60, shortcut: a)]).tracksSource)
}
