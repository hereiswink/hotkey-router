import RouterCore
import Testing

@Test func rulesAreScopedAndRequireFreshEvidenceAfterRestart() async throws {
    try await withStore { store in
        let a = binding()
        let b = binding(app: "test.browser", local: "tabs")
        let first = try Router(store: store)
        let before = try await enroll(first, a)
        let spy = Spy()
        let ticket = try await ask(first, before)
        let result = await first.submit(ticket, .selection(.remember(.foreground)),
                                        rechecked: before) { await spy.send($0) }
        #expect(result == .accepted)
        try await enroll(first, b)
        let restarted = try Router(store: store)
        #expect(await restarted.begin(before) == .pass(.staleContext))
        let bProof = try await enter(restarted, b)
        #expect(await restarted.snapshot.decide(bProof) == .ask)
        try await restarted.edit(b, .policy(.always(.external)))
        #expect(await restarted.snapshot.decide(bProof) == .automatic(.external))
        try await restarted.edit(b, .policy(.ask))

        let aProof = try await enter(restarted, a)
        guard case .automatic(let repeatTicket, .foreground) = await restarted.begin(aProof) else {
            Issue.record("Lost foreground preference")
            return
        }
        let delivered = await restarted.submit(repeatTicket, .automatic, rechecked: aProof) {
            await spy.send($0)
        }
        #expect(delivered == .accepted)
        #expect(await spy.sent == [.foreground, .foreground])
        let saved = try store.load()
        #expect(saved.rules.count == 2)
        #expect(saved.history.map(\.automatic) == [true, false])
        #expect(saved.rules.first { $0.binding == b }?.policy == .ask)
    }
}

@Test func completeKeyIdentityAndScope() async throws {
    try await withStore { store in
        let router = try Router(store: store)
        let current = try await enroll(router)
        let snapshot = await router.snapshot
        let same = Shortcut(code: 4, area: .main, modifiers: [.shift, .command], layoutID: "layout-a")
        #expect(snapshot.decide(proof(current.context, binding(shortcut: same))) == .ask)
        let otherKeys: [Shortcut] = [
            .init(code: 4, area: .keypad, modifiers: same.modifiers, layoutID: "layout-a"),
            .init(code: 4, area: .main, modifiers: [.fn, .command, .shift], layoutID: "layout-a"),
            .init(code: 4, area: .main, modifiers: same.modifiers, layoutID: "layout-b"),
            .init(code: 5, area: .main, modifiers: same.modifiers, layoutID: "layout-a")
        ]
        for key in otherKeys {
            #expect(snapshot.decide(proof(current.context, binding(shortcut: key))) == .pass(.unknown))
        }
        for other in [binding(scope: "compose"), binding(signer: "other"), binding(app: "test.copy")] {
            let next = try await enter(router, other)
            #expect(await router.begin(next) == .pass(.unknown))
        }
    }
}

@Test func missingProofOrCapabilityNeverInterceptsOrLearns() async throws {
    try await withStore { store in
        let router = try Router(store: store)
        let current = try await enroll(router)
        let pair = binding()
        for missing in full {
            let insufficient = proof(current.context, pair, full.subtracting([missing]))
            #expect(await router.begin(insufficient) == .pass(.detectionOnly))
            let observation = try #require(await router.observe(pair.key, in: current.context))
            #expect(try await router.learn(observation, evidence: insufficient) == .ignored)
        }
        for state in [Evidence.Attribution.ambiguous, .candidate] {
            let unknown = proof(current.context, pair, attribution: state)
            #expect(await router.begin(unknown) == .pass(.unconfirmed))
        }
        let unsafe = [
            binding(local: ""), binding(signer: " "), binding(scope: ""),
            binding(external: .application(owner: pair.key.scope.app, commandID: "same")),
            binding(shortcut: .init(code: 4, area: .main, modifiers: [.shift], layoutID: "a"))
        ]
        for value in unsafe { #expect(!value.isValid) }
    }
}

@Test(arguments: [binding(local: "rename"), binding(external: .system(commandID: "nextSource")),
                  binding(external: .application(owner: peer, commandID: "different"))])
func reconfirmationDropsOldPreference(replacement: Binding) async throws {
    try await withStore { store in
        let router = try Router(store: store)
        let original = try await enroll(router)
        try await router.edit(original.binding, .policy(.always(.external)))
        let updated = proof(original.context, replacement)
        #expect(await router.begin(updated) == .pass(.actionsChanged))
        let check = try #require(await router.observe(replacement.key, in: original.context))
        #expect(try await router.learn(check, evidence: updated) == .saved)
        #expect(await router.snapshot.decide(updated) == .ask)
        #expect(try store.load().rules == [Rule(binding: replacement)])
        await #expect(throws: EditFailure.staleBinding) {
            try await router.edit(original.binding, .forget)
        }
    }
}

@Test func pauseDisableForgetAndLateObservations() async throws {
    try await withStore { store in
        let router = try Router(store: store)
        let original = try await enroll(router)
        let pair = original.binding
        try await router.edit(pair, .policy(.always(.external)))
        let duplicate = try #require(await router.observe(pair.key, in: original.context))
        #expect(try await router.learn(duplicate, evidence: original) == .unchanged)
        await router.setPaused(true)
        #expect(await router.begin(original) == .pass(.paused))
        await router.setPaused(false)
        #expect(await router.begin(original) == .pass(.staleContext))
        let fresh = try await enter(router, pair)
        try await router.edit(pair, .enabled(false))
        #expect(await router.begin(fresh) == .pass(.disabled))
        #expect(await router.observe(pair.key, in: fresh.context) == nil)
        try await router.edit(pair, .enabled(true))
        #expect(await router.snapshot.decide(fresh) == .automatic(.external))
        let delayed = try #require(await router.observe(pair.key, in: fresh.context))
        try await router.edit(pair, .forget)
        #expect(try await router.learn(delayed, evidence: fresh) == .ignored)
        #expect(await router.begin(fresh) == .pass(.unknown))
        #expect(try store.load().rules.isEmpty)
        try await enroll(router, pair)
        #expect(try store.load().rules.first?.policy == .ask)
    }
}

@Test func onlyLatestObservationCanLearnInTheActiveWindow() async throws {
    try await withStore { store in
        let router = try Router(store: store)
        let current = try await enter(router, binding())
        let key = current.binding.key
        let old = try #require(await router.observe(key, in: current.context))
        let newer = try #require(await router.observe(key, in: current.context))
        #expect(try await router.learn(old, evidence: current) == .ignored)
        let changed = try await enter(router, current.binding)
        #expect(try await router.learn(newer, evidence: current) == .ignored)
        #expect(await router.begin(changed) == .pass(.unknown))
        let latest = try #require(await router.observe(key, in: changed.context))
        #expect(try await router.learn(latest, evidence: changed) == .saved)
        #expect(try await router.learn(latest, evidence: changed) == .ignored)
    }
}
