import Foundation
import Testing
import RouterCore
import RouterStorage

let full: Set<Evidence.Capability> = [.authorized, .uniqueLocal, .suppressOriginal, .isolatedExternal]
let sharedKey = Shortcut(code: 4, area: .main, modifiers: [.command, .shift], layoutID: "layout-a")
let peer = ApplicationID(bundle: "test.overlay", publisher: "studio")
let capture = ExternalAction.application(owner: peer, commandID: "capture")

func binding(app: String = "test.editor", signer: String = "example", scope: String = "edit",
             shortcut: Shortcut = sharedKey, local: String = "find",
             external: ExternalAction = capture) -> Binding {
    let appID = ApplicationID(bundle: app, publisher: signer)
    let key = RuleKey(scope: CommandScope(app: appID, scopeID: scope), shortcut: shortcut)
    return Binding(key: key, localCommandID: local, external: external)
}

func proof(_ context: Context, _ pair: Binding, _ caps: Set<Evidence.Capability> = full,
           attribution: Evidence.Attribution = .confirmed) -> Evidence {
    Evidence(context: context, binding: pair, attribution: attribution, capabilities: caps)
}

func enter(_ router: Router, _ pair: Binding) async throws -> Evidence {
    let context = try #require(await router.activate(pair.key.scope))
    return proof(context, pair)
}

@discardableResult
func enroll(_ router: Router, _ pair: Binding = binding()) async throws -> Evidence {
    let current = try await enter(router, pair)
    let observation = try #require(await router.observe(pair.key, in: current.context))
    let learned = try await router.learn(observation, evidence: current)
    #expect(learned == .saved)
    return current
}

func ask(_ router: Router, _ proof: Evidence) async throws -> Ticket {
    guard case .ask(let ticket) = await router.begin(proof) else {
        throw TestError.expectedQuestion
    }
    return ticket
}

enum TestError: Error { case expectedQuestion, writeFailed }

/// No user directory, system hooks or application interactions.
func withStore(_ run: (FileRuleStore) async throws -> Void) async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("RouterTests-" + UUID().uuidString, isDirectory: true)
    let store = FileRuleStore(directory: directory)
    defer { try? FileManager.default.removeItem(at: directory) }
    try await run(store)
}

actor Spy {
    private(set) var sent: [Destination] = []
    func send(_ request: DispatchRequest, reply: DispatchReceipt = .accepted) -> DispatchReceipt {
        sent.append(request.destination)
        return reply
    }
}
