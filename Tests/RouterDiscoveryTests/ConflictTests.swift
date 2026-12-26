import Foundation
import Testing
import RouterCore
import RouterDiscovery
import RouterStorage
@testable import RouterMonitor

@Test @MainActor func menuVariantsShareOneEditableConflict() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = FileRuleStore(directory: folder)
    let router = try Router(store: store)
    let editor = ApplicationID(bundle: "com.jetbrains.intellij", publisher: "A")
    let peer = ApplicationID(bundle: "com.test.Lark", publisher: "B")
    let key = Shortcut(code: 0, area: .main, modifiers: [.shift, .command], layoutID: "qa")
    let menu = Command(key, title: "Find Action…")
    let hidden = Command(key, title: "", opaqueID: "stable")
    let target = ExternalAction.application(owner: peer, commandID: "registered.pair")
    let a = RouteIdentity.binding(editor, menu, target)
    let b = RouteIdentity.binding(editor, hidden, target)
    for variant in [b, a] {
        #expect(try await LocalRoute.learn(variant, using: router))
    }
    let model = Dashboard(router)
    model.book = await router.book
    model.catalogs[editor.bundle] = MenuResult(commands: [menu], available: true, generation: 1)
    #expect(model.routable.map(\.binding) == [a])
    #expect(model.action(a) == menu.title)
    #expect(RouteIdentity.candidates(model.book.rules, app: editor, commands: [hidden], system: []).first?.0 == b)
    #expect(RouteIdentity.candidates(model.book.rules, app: editor, commands: [menu], system: []).first?.0 == a)
    let other = ApplicationID(bundle: peer.bundle, publisher: "Different")
    let third = RouteIdentity.binding(editor, menu, .application(owner: other, commandID: "registered.pair"))
    #expect(third.conflictID != a.conflictID)
    let alternate = Shortcut(code: 0, area: .main, modifiers: [.shift, .command], layoutID: "other")
    let localized = Command(alternate, title: "查找操作")
    let alternateBinding = RouteIdentity.binding(editor, localized, target)
    #expect(alternateBinding.conflictID == a.conflictID)
    #expect(RouteIdentity.candidates(model.book.rules, app: editor, commands: [localized], system: []).isEmpty)
    let different = Shortcut(code: 0, area: .main, modifiers: [.command], layoutID: "qa")
    #expect(RouteIdentity.binding(editor, Command(different, title: menu.title), target).conflictID != a.conflictID)
    let context = try #require(await router.activate(b.key.scope))
    let evidence = LocalRoute(binding: b, context: context).evidence
    guard case .ask(let ticket) = await router.begin(evidence) else {
        Issue.record("Missing selector")
        return
    }
    let outcome = await router.submit(ticket, .selection(.remember(.external)), rechecked: evidence) { _ in .unknown }
    #expect(outcome == .rememberedWithoutReceipt)
    model.book = try store.load()
    #expect(model.routable.count == 1)
    #expect(model.book.rules.map(\.policy) == [.always(.external), .always(.external)])
    #expect(model.book.history.isEmpty)
    // The home radio group must edit both menu variants without dispatching.
    let picker = HomeRoutePreference(model: model, rule: try #require(model.routable.first))
    #expect(picker.selection.wrappedValue == 2)
    for (index, expected) in [(1, Policy.always(.foreground)), (0, .ask)] {
        var saved = false
        model.edited = { saved = true }
        picker.selection.wrappedValue = index
        for _ in 0..<200 where !saved { try await Task.sleep(for: .milliseconds(5)) }
        #expect(saved)
        let current = HomeRoutePreference(model: model, rule: try #require(model.routable.first))
        #expect(current.selection.wrappedValue == index)
        #expect(model.book.rules.allSatisfy { $0.policy == expected })
        #expect(model.book.history.isEmpty)
    }
    #expect(try store.load().rules.map(\.policy) == [.ask, .ask])
    try await router.edit(a, .enabled(false))
    #expect(try store.load().rules.allSatisfy { !$0.enabled })
    let newVariant = RouteIdentity.binding(editor, Command(key, title: "查找操作"), target)
    #expect(try await !LocalRoute.learn(newVariant, using: router))
    try await router.edit(b, .forget)
    #expect(try store.load().rules.isEmpty)
}

@Test func migratedAndCurrentCommandMatchOnceOnly() {
    let editor = ApplicationID(bundle: "com.jetbrains.intellij", publisher: "A")
    let key = Shortcut(code: 0, area: .main, modifiers: [.command, .shift], layoutID: "qa")
    let menu = Command(key, title: "Find Action…")
    let external = ExternalAction.application(owner: .init(bundle: "test.Lark", publisher: "B"),
                                               commandID: "registered.capture")
    let exact = RouteIdentity.binding(editor, menu, external)
    let legacy = Binding(key: .init(scope: .init(app: editor, scopeID: "legacy"), shortcut: key),
                         localCommandID: "menu.findAction", external: external)
    let candidates = RouteIdentity.candidates([Rule(binding: legacy), Rule(binding: exact)],
                                               app: editor, commands: [menu], system: [])
    #expect(candidates.map(\.0) == [exact])
}
