import Foundation
import RouterCore
import RouterStorage
import Testing

private struct FailingStore: RuleStore {
    let previous: RuleBook
    func load() throws -> RuleBook { previous }
    func save(_ next: RuleBook, replacing previous: RuleBook) throws { throw TestError.writeFailed }
}

@Test func failedNewRuleIsNeverPublished() async throws {
    let router = try Router(store: FailingStore(previous: RuleBook()))
    let current = try await enter(router, binding())
    let check = try #require(await router.observe(current.binding.key, in: current.context))
    await #expect(throws: TestError.writeFailed) {
        try await router.learn(check, evidence: current)
    }
    #expect(await router.begin(current) == .pass(.unknown))
    #expect(await router.book == RuleBook())
}

@Test func failureAfterAcceptanceDoesNotReplayOrPublishPreference() async throws {
    try await withStore { store in
        try await enroll(Router(store: store))
        let saved = try store.load()
        let router = try Router(store: FailingStore(previous: saved))
        let current = try await enter(router, binding())
        let ticket = try await ask(router, current)
        let spy = Spy()
        let result = await router.submit(ticket, .selection(.remember(.foreground)),
                                         rechecked: current) { await spy.send($0) }
        #expect(result == .acceptedButNotSaved)
        let replay = await router.submit(ticket, .selection(.once(.foreground)), rechecked: current) {
            await spy.send($0)
        }
        #expect(replay == .ignored)
        #expect(await spy.sent.count == 1)
        #expect(await router.book == saved)
        #expect(await router.snapshot.decide(current) == .ask)
    }
}

@Test func staleWriterCannotOverwriteNewerRules() async throws {
    try await withStore { store in
        let first = try Router(store: store)
        let second = try Router(store: store)
        try await enroll(first)
        let current = try await enter(second, binding(app: "test.other"))
        let check = try #require(await second.observe(current.binding.key, in: current.context))
        await #expect(throws: StorageFailure.changedOnDisk) {
            try await second.learn(check, evidence: current)
        }
        #expect(await second.begin(current) == .pass(.storageInvalid))
        #expect(await second.activate(current.context.scope) == nil)
        #expect(try store.load().rules == [Rule(binding: binding())])
    }
}

@Test func corruptOrFutureVersionsPreserveOriginalBytes() async throws {
    try await withStore { store in
        let router = try Router(store: store)
        let proof = try await enroll(router)
        let original = try Data(contentsOf: store.file)
        let object = try JSONSerialization.jsonObject(with: original)
        var envelope = try #require(object as? [String: Any])
        var book = try #require(envelope["book"] as? [String: Any])
        let rules = try #require(book["rules"] as? [[String: Any]])
        book["rules"] = rules + rules
        envelope["book"] = book
        let duplicate = try JSONSerialization.data(withJSONObject: envelope)
        for (bad, failure) in [
            (Data("{".utf8), StorageFailure.corrupted),
            (duplicate, .corrupted),
            (Data(#"{"version":99}"#.utf8), .unsupportedVersion(99))
        ] {
            try bad.write(to: store.file)
            #expect(throws: failure) { _ = try Router(store: store) }
            #expect(throws: failure) { try store.save(RuleBook(), replacing: RuleBook()) }
            #expect(try Data(contentsOf: store.file) == bad)
        }
        await #expect(throws: StorageFailure.unsupportedVersion(99)) {
            try await router.edit(proof.binding, .forget)
        }
        #expect(await router.begin(proof) == .pass(.storageInvalid))
    }
}

@Test func historyIsLimitedIndependentAndUsesOnlyStableData() async throws {
    try await withStore { store in
        let router = try Router(store: store)
        let current = try await enroll(router)
        for i in 0..<26 {
            let target: Destination = i == 0 ? .external : .foreground
            let ticket = try await ask(router, current)
            let result = await router.submit(ticket, .selection(.once(target)),
                                             rechecked: current) { _ in .accepted }
            #expect(result == .accepted)
        }
        let smaller = HistorySettings(limit: .small)
        await #expect(throws: EditFailure.confirmationRequired) {
            try await router.configureHistory(smaller)
        }
        #expect(try store.load().history.count == 26)
        try await router.configureHistory(smaller, confirmRemoval: true)
        let limited = try store.load()
        #expect(limited.history.count == 25)
        #expect(limited.history.allSatisfy { $0.destination == .foreground })
        try await router.configureHistory(HistorySettings(enabled: false, limit: .small))
        let ticket = try await ask(router, current)
        let result = await router.submit(ticket, .selection(.remember(.external)),
                                         rechecked: current) { _ in .accepted }
        #expect(result == .accepted)
        #expect(try store.load().history == limited.history)
        let text = try String(contentsOf: store.file, encoding: .utf8)
        for field in ["generation", "window", "pid", "capabilities", "ticket", "evidence"] {
            #expect(!text.contains("\"\(field)\""))
        }
        let restarted = try Router(store: store)
        #expect(await restarted.book.settings.enabled == false)
        try await restarted.clearHistory()
        #expect(try store.load().history.isEmpty)
        #expect(try store.load().rules.first?.policy == .always(.external))
    }
}

@Test func realFilesystemErrorLeavesPreviousBookUntouched() async throws {
    try await withStore { store in
        let router = try Router(store: store)
        let current = try await enroll(router)
        let original = try Data(contentsOf: store.file)
        let manager = FileManager.default
        let directory = store.file.deletingLastPathComponent()
        // A directory in place of the lock forces open to fail even on a writable volume.
        let lock = directory.appendingPathComponent(".routes.lock")
        try manager.moveItem(at: lock, to: directory.appendingPathComponent("old-lock"))
        try manager.createDirectory(at: lock, withIntermediateDirectories: false)
        await #expect(throws: POSIXError.self) {
            try await router.edit(current.binding, .policy(.always(.external)))
        }
        #expect(try Data(contentsOf: store.file) == original)
        #expect(await router.snapshot.decide(current) == .ask)
    }
}

@Test(arguments: [DispatchReceipt.rejected, .unknown])
func failedPreferenceWriteWithoutAcceptance(reply: DispatchReceipt) async throws {
    try await withStore { store in
        try await enroll(Router(store: store))
        let saved = try store.load()
        let router = try Router(store: FailingStore(previous: saved))
        let current = try await enter(router, binding())
        let ticket = try await ask(router, current)
        let outcome = await router.submit(ticket, .selection(.remember(.foreground)), rechecked: current) { _ in reply }
        #expect(outcome == (reply == .unknown ? .unknownNotSaved : .rejectedNotSaved))
        #expect(await router.book == saved)
    }
}
