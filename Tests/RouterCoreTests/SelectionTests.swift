import Testing
import RouterCore

@Test func highlightingHasNoSideEffects() {
    var session = SelectionSession()
    #expect(session.highlighted == .foreground)
    #expect(session.accept(.highlight(.external)) == nil)
    #expect(session.outcome == nil)
    #expect(session.accept(.confirm) == .once(.external))
}

@Test(arguments: Destination.allCases, [true, false])
func directChoiceIgnoresHighlight(target: Destination, remember: Bool) {
    var session = SelectionSession()
    session.accept(.highlight(target == .external ? .foreground : .external))
    let result = session.accept(.choose(target, remember: remember))
    #expect(result == (remember ? .remember(target) : .once(target)))
    #expect(session.accept(.confirm) == nil)
    #expect(session.accept(.cancel) == nil)
    #expect(session.outcome == result)
}

@Test func cancellationIsFinal() {
    var session = SelectionSession()
    #expect(session.accept(.cancel) == .cancel)
    #expect(session.accept(.choose(.external, remember: true)) == nil)
    #expect(session.accept(.confirm) == nil)
    #expect(session.outcome == .cancel)
}

@Test func sameNumberInAnotherSessionIsIndependent() {
    var original = SelectionSession()
    var next = SelectionSession()
    #expect(original.accept(.choose(.foreground, remember: true)) == .remember(.foreground))
    #expect(next.accept(.confirm) == .once(.foreground))
}

@Test func keyboardThenClickCommitsOnlyOnce() {
    var session = SelectionSession()
    let events: [SelectionSession.Input] = [
        .confirm, .choose(.external, remember: true), .highlight(.external), .confirm
    ]
    #expect(events.compactMap { session.accept($0) } == [.once(.foreground)])
    #expect(session.highlighted == .foreground)
}
