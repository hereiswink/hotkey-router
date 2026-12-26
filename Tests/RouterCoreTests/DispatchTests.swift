import RouterCore
import Testing

@Test func concurrentSubmissionsDispatchAtMostOnce() async throws {
    try await withStore { store in
        let router = try Router(store: store)
        let current = try await enroll(router)
        let ticket = try await ask(router, current)
        let spy = Spy()
        #expect(await router.begin(current) == .pass(.busy))
        let results = await withTaskGroup(of: Completion.self, returning: [Completion].self) { group in
            for i in 0..<64 {
                group.addTask {
                    let direction: Destination = i.isMultiple(of: 2) ? .foreground : .external
                    return await router.submit(ticket, .selection(.remember(direction)),
                                               rechecked: current) { await spy.send($0) }
                }
            }
            var messages = [Completion]()
            for await message in group { messages.append(message) }
            return messages
        }
        #expect(results.filter { $0 == .accepted }.count == 1)
        #expect(results.filter { $0 == .ignored }.count == 63)
        let sent = await spy.sent
        let book = try store.load()
        #expect(sent.count == 1)
        #expect(book.history.map(\.destination) == sent)
        let winner = try #require(sent.first)
        #expect(book.rules.first?.policy == .always(winner))
    }
}

@Test func invalidationDuringDeliveryNeverRecreatesForgottenRule() async throws {
    try await withStore { store in
        let router = try Router(store: store)
        let current = try await enroll(router)
        let ticket = try await ask(router, current)
        let (started, signal) = AsyncStream<Void>.makeStream()
        let (resume, release) = AsyncStream<Void>.makeStream()
        let delivery = Task {
            defer { signal.finish() }
            return await router.submit(ticket, .selection(.remember(.external)), rechecked: current) { _ in
                signal.finish()
                for await _ in resume {}
                return .accepted
            }
        }
        for await _ in started {}
        defer { release.finish() }
        #expect(await router.begin(current) == .pass(.busy))
        try await router.edit(current.binding, .forget)
        release.finish()
        #expect(await delivery.value == .acceptedAfterInvalidation)
        #expect(try store.load() == RuleBook())
    }
}

@Test func cancellationStaleWindowAndCapabilityLossAreFinal() async throws {
    try await withStore { store in
        let router = try Router(store: store)
        let current = try await enroll(router)
        let spy = Spy()
        let cancel = try await ask(router, current)
        let cancelled = await router.submit(cancel, .selection(.cancel), rechecked: current) {
            await spy.send($0)
        }
        #expect(cancelled == .cancelled)
        let lostCapability = try await ask(router, current)
        let unsafe = proof(current.context, current.binding, full.subtracting([.isolatedExternal]))
        let stopped = await router.submit(lostCapability, .selection(.once(.foreground)),
                                          rechecked: unsafe) { await spy.send($0) }
        #expect(stopped == .cancelled)
        let previous = try await ask(router, current)
        let fresh = try await enter(router, current.binding)
        let next = try await ask(router, fresh)
        let stale = await router.submit(previous, .selection(.remember(.external)),
                                        rechecked: fresh) { await spy.send($0) }
        #expect(stale == .ignored)
        await router.cancel(next)
        let replay = await router.submit(next, .selection(.once(.external)), rechecked: fresh) {
            await spy.send($0)
        }
        #expect(replay == .ignored)
        #expect(await spy.sent.isEmpty)
        #expect(try store.load().history.isEmpty)
    }
}

@Test(arguments: [DispatchReceipt.rejected, .unknown, .accepted])
func explicitChoicePersistsRegardlessOfReceipt(reply: DispatchReceipt) async throws {
    try await withStore { store in
        let router = try Router(store: store)
        let current = try await enroll(router, binding(external: .system(commandID: "source")))
        let ticket = try await ask(router, current)
        let spy = Spy()
        let outcome = await router.submit(ticket, .selection(.remember(.external)),
                                          rechecked: current) { await spy.send($0, reply: reply) }
        let second = await router.submit(ticket, .selection(.once(.foreground)), rechecked: current) {
            await spy.send($0)
        }
        #expect(second == .ignored)
        #expect(await spy.sent == [.external])
        let book = try store.load()
        switch reply {
        case .accepted:
            #expect(outcome == .accepted)
            #expect(book.rules.first?.policy == .always(.external))
            #expect(book.history.count == 1)
        case .unknown, .rejected:
            #expect(outcome == (reply == .unknown ? .rememberedWithoutReceipt : .rememberedUnavailable))
            #expect(book.rules.first?.policy == .always(.external))
            #expect(book.history.isEmpty)
        }
        let restarted = try Router(store: store)
        let evidence = try await enter(restarted, current.binding)
        #expect(await restarted.snapshot.decide(evidence) == .automatic(.external))
    }
}

@Test(arguments: [DispatchReceipt.rejected, .unknown])
func oneTimeUnavailableNeverSaves(reply: DispatchReceipt) async throws {
    try await withStore { store in
        let router = try Router(store: store)
        let current = try await enroll(router)
        let ticket = try await ask(router, current)
        let outcome = await router.submit(ticket, .selection(.once(.external)), rechecked: current) { _ in reply }
        #expect(outcome == (reply == .unknown ? .unknown : .rejected))
        #expect(try store.load().rules.first?.policy == .ask)
        #expect(try store.load().history.isEmpty)
    }
}

@Test func automaticSelectionCannotBeRedirected() async throws {
    try await withStore { store in
        let router = try Router(store: store)
        let current = try await enroll(router)
        try await router.edit(current.binding, .policy(.always(.foreground)))
        guard case .automatic(let ticket, .foreground) = await router.begin(current) else {
            Issue.record("Expected automatic route")
            return
        }
        let spy = Spy()
        let result = await router.submit(ticket, .selection(.once(.external)), rechecked: current) {
            await spy.send($0)
        }
        #expect(result == .cancelled)
        #expect(await spy.sent.isEmpty)
    }
}

@Test func cancelledTaskNeverStartsDelivery() async throws {
    try await withStore { store in
        let router = try Router(store: store)
        let current = try await enroll(router)
        let ticket = try await ask(router, current)
        let spy = Spy()
        let stopped = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await router.submit(ticket, .selection(.once(.external)), rechecked: current) {
                await spy.send($0)
            }
        }.value
        #expect(stopped == .cancelled)
        #expect(await spy.sent.isEmpty)
        #expect(await router.snapshot.decide(current) == .ask)
    }
}

@Test(arguments: [DispatchReceipt.rejected, .unknown])
func lateReceiptDoesNotOverrideNewPolicy(reply: DispatchReceipt) async throws {
    try await withStore { store in
        let router = try Router(store: store)
        let current = try await enroll(router)
        let ticket = try await ask(router, current)
        let result = await router.submit(ticket, .selection(.remember(.external)), rechecked: current) { _ in
            do { try await router.edit(current.binding, .policy(.always(.foreground))) }
            catch { Issue.record("Concurrent edit failed") }
            return reply
        }
        #expect(result == (reply == .unknown ? .unknown : .rejected))
        #expect(try store.load().rules.first?.policy == .always(.foreground))
        #expect(try store.load().history.isEmpty)
    }
}
