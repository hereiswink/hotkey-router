import Foundation
import Testing
import RouterCore
import RouterDiscovery
@testable import RouterMonitor

private let editor = ApplicationID(bundle: "test.writer", publisher: "A")
private let overlay = ApplicationID(bundle: "test.screen", publisher: "B")
private let globalAction = ExternalAction.application(owner: overlay, commandID: "registered.overlay")
private let edit = Command(Shortcut(code: 38, area: .main, modifiers:[.control,.option], layoutID:"de"), title:"Neue Aktion")
private let complete = Command(Shortcut(code: 49, area: .main, modifiers:[.control], layoutID:"de"), title:"Ergänzen")

@Test func matchesManyRoutesInOneWindowWithoutAppNames() {
    let external = RouteIdentity.binding(editor, edit, globalAction)
    let input = RouteIdentity.binding(editor, complete, .system(commandID:"source.60"))
    let rules = [Rule(binding:external),Rule(binding:input)]
    let source = SystemBinding(id:60,shortcut:complete.shortcut)
    let commands = [complete,edit]
    let rows = RouteIdentity.candidates(rules,app:editor,commands:commands,system:[source])
    #expect(rows.map(\.0) == [external,input])
    #expect(RouteIdentity.candidates(rules,app:overlay,commands:commands,system:[source]).isEmpty)
    #expect(RouteIdentity.candidates(rules,app:editor,commands:commands+[edit],system:[]).isEmpty)
    #expect(RouteIdentity.candidates(rules,app:editor,commands:commands,system:[source,source]).count == 1)
    #expect(!RouteIdentity.matches(external,Command(edit.shortcut,title:"Other command")))
    #expect(!external.localCommandID.contains("Neue"))
    let changed = SystemBinding(id:61,shortcut:complete.shortcut)
    #expect(RouteIdentity.candidates(rules,app:editor,commands:[complete],system:[changed]).isEmpty)
}

@Test func legacyTitleRequiresOriginalScopeAndKey() {
    let app = ApplicationID(bundle:"com.jetbrains.intellij",publisher:"A")
    let binding = Binding(key:.init(scope:.init(app:app,scopeID:"menu.findAction"), shortcut:edit.shortcut),
                          localCommandID:"menu.findAction",external:globalAction)
    #expect(RouteIdentity.matches(binding,Command(edit.shortcut,title:"Find Action…")))
    #expect(!RouteIdentity.matches(binding,Command(complete.shortcut,title:"Find Action…")))
}

@Test func selectionOnlyRemembersOnFreshCommandPress() {
    var keys = ChoiceInput()
    #expect(keys.feed(19,down:true,clean:false,autoRepeat:false,command:true) == nil)
    #expect(keys.feed(19,down:false,clean:true,autoRepeat:false) == .remember(.external))
    #expect(keys.feed(18,down:false,clean:true,autoRepeat:false) == nil)
}
@Test func keyboardMapIgnoresUnknownOrIncompletePairs() {
    #expect(FunctionLayer.parse("").isEmpty)
    let raw = "0x0007003a,0x00ff0005,0x00070041,0x000c00cd,0x00070045"
    #expect(FunctionLayer.parse(raw) == [0:"降低亮度",7:"播放 / 暂停"])
}

@Test func importedMenuRequiresMatchingIdentityAndUnambiguousCommand() {
    let action = Command(edit.shortcut, title:"Attach")
    let other = Command(edit.shortcut, title:"添加附件")
    let id = "aliases:" + [action,other].map(RouteIdentity.commandID).joined(separator:",")
    let b = Binding(key:.init(scope:.init(app:editor,scopeID:id), shortcut:edit.shortcut),
                    localCommandID:id,external:globalAction)
    let rules = [Rule(binding:b)]
    #expect(RouteIdentity.matches(b,Command(edit.shortcut,title:"Attach…")))
    #expect(RouteIdentity.matches(b,other))
    #expect(!RouteIdentity.matches(b,edit))
    #expect(RouteIdentity.candidates(rules,app:editor,commands:[action,other],system:[]).isEmpty)
    #expect(RouteIdentity.candidates(rules,app:editor,commands:[action],system:[]).count == 1)
    let retained = Binding(key:b.key,localCommandID:id,external:.application(owner:overlay,commandID:"observe.system"))
    #expect(retained.external.observationOnly)
    #expect(RouteIdentity.candidates([Rule(binding:retained)],app:editor,commands:[action],system:[]).isEmpty)
}

@Test func signedPairRequiresUniqueCommandAndNoSystemOwner() {
    let pair = ExternalAction.application(owner:overlay, commandID:"registered.pair")
    let rule = Rule(binding: RouteIdentity.binding(editor, edit, pair))
    #expect(RouteIdentity.candidates([rule],app:editor,commands:[edit],system:[]).count == 1)
    #expect(RouteIdentity.candidates([rule],app:editor,commands:[edit,edit],system:[]).isEmpty)
    let system = [SystemBinding(id:60,shortcut:edit.shortcut)]
    #expect(RouteIdentity.candidates([rule],app:editor,commands:[edit],system:system).isEmpty)
}

@Test func onlyConfirmedSavedChoicesClaimMemory() {
    let remember = SelectionIntent.remember(.foreground)
    #expect(DeliveryFeedback(.accepted, intent: remember) == .remembered)
    #expect(DeliveryFeedback(.accepted, intent: .once(.external)) == .accepted)
    #expect(DeliveryFeedback(.unknown, intent: remember) == .unknown)
    #expect(DeliveryFeedback(.acceptedAfterInvalidation, intent: remember) == .invalidated)
    #expect(DeliveryFeedback(.acceptedButNotSaved, intent: remember) == .unsaved)
    for outcome in [Completion.rejected, .ignored, .cancelled] {
        #expect(DeliveryFeedback(outcome, intent: remember) == .refreshing)
        #expect(DeliveryFeedback(outcome, intent: .once(.foreground)).needsRefresh)
        #expect(DeliveryFeedback(outcome, intent: .once(.external)) == .refreshing)
        #expect(DeliveryFeedback(outcome, intent: .remember(.external)) == .refreshing)
    }
}

@Test func exampleExplainsReceiptAndUndo() {
    #expect(ExampleChooser.explain(.remember(.foreground)).contains("每次询问"))
    #expect(ExampleChooser.explain(.remember(.external)).contains("已记住"))
    #expect(ExampleChooser.explain(.remember(.external)).contains("未收到回执"))
    for outcome in [Completion.rememberedWithoutReceipt, .rememberedUnavailable] {
        #expect(DeliveryFeedback(outcome, intent: .remember(.external)).text.contains("已记住"))
    }
    for outcome in [Completion.unknownNotSaved, .rejectedNotSaved] {
        #expect(DeliveryFeedback(outcome, intent: .remember(.external)).text.contains("保存失败"))
    }
    for target in Destination.allCases {
        #expect(ExampleChooser.explain(.once(target)).contains("下次仍会询问"))
    }
}

@Test func runningAppsLeadWithoutChangingNameOrder() {
    let apps = ["A", "B", "C", "D"].map { Installed(id: $0, name: $0, url: URL(fileURLWithPath: "/tmp")) }
    #expect(Installed.runningFirst(apps, running: ["D", "B"]).map(\.id) == ["B", "D", "A", "C"])
    #expect(Installed.runningFirst(apps, running: []).map(\.id) == ["A", "B", "C", "D"])
}

@Test func titleIsOptionalButAnUnambiguousCommandIsStillRequired() {
    let unnamed = Command(edit.shortcut, title: "", opaqueID: "private-local-identifier")
    let unidentifiable = Command(edit.shortcut, title: "")
    let rule = Rule(binding: RouteIdentity.binding(editor, unnamed, globalAction))
    #expect(globalAction.label.isEmpty)
    #expect(!rule.binding.localCommandID.contains("private-local-identifier"))
    #expect(RouteIdentity.candidates([rule],app: editor,commands:[unnamed],system:[]).count == 1)
    #expect(RouteIdentity.candidates([rule],app: editor,commands:[unnamed,edit],system:[]).isEmpty)
    #expect(!RouteIdentity.matches(rule.binding, unidentifiable))
    #expect(!RouteIdentity.matches(rule.binding, Command(edit.shortcut, title: "private-local-identifier")))
    #expect(!RouteIdentity.matches(rule.binding, Command(edit.shortcut, title: "", opaqueID: "changed")))
}

@Test func receiverOnlyIsFeedbackWithoutConfirmation() throws {
    var window = try #require(ObservationWindow(observing:edit.shortcut,system:[],front:1,at:10,source:nil))
    window.receipt(pressed:true, at:10, pid:2)
    window.release(code:edit.shortcut.code,at:20)
    #expect(window.notificationTarget == nil)
    var mismatch = window
    mismatch.receipt(pressed:false,at:20,pid:3)
    #expect(mismatch.notificationTarget == nil)
    window.receipt(pressed:false,at:20,pid:2)
    #expect(window.notificationTarget == 2)
    #expect(window.outcome(after: 500_000_000) == .waiting)
    #expect(window.outcome(after: ObservationWindow.lifetime + 1) == .inconclusive)
}

@Test(arguments: Destination.allCases)
func menuRejectionRefreshesWithoutLosingPreferenceResult(_ destination: Destination) {
    let intent = SelectionIntent.remember(destination)
    #expect(DeliveryFeedback(.rememberedUnavailable, intent: intent) == .refreshSaved)
    #expect(DeliveryFeedback(.rejectedNotSaved, intent: intent) == .refreshUnsaved)
    for outcome in [Completion.accepted, .unknown, .rememberedWithoutReceipt, .unknownNotSaved,
                    .acceptedButNotSaved, .acceptedAfterInvalidation] {
        #expect(!DeliveryFeedback(outcome, intent: intent).needsRefresh)
    }
}
