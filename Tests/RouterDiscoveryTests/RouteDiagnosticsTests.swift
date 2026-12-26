import CoreTransferable
import UniformTypeIdentifiers
import Foundation
import RouterCore
import Testing
@testable import RouterMonitor

@Test func normalLaunchRecordsWithoutOptInAndRespectsSavedChoice() throws {
    let domain = "test.route.diagnostics." + UUID().uuidString
    let prefs = try #require(UserDefaults(suiteName: domain))
    defer { prefs.removePersistentDomain(forName: domain) }
    #expect(RouteDiagnostics.enabled(in: prefs))
    var trace = RouteDiagnostics()
    trace.reset(at: 0, service: readyService, enabled: RouteDiagnostics.enabled(in: prefs))
    trace.record(.candidate, at: 1)
    #expect(trace.count == 1)
    prefs.set(false, forKey: RouteDiagnostics.preference)
    #expect(!RouteDiagnostics.enabled(in: prefs))
    trace.reset(at: 2, service: readyService, enabled: RouteDiagnostics.enabled(in: prefs))
    trace.record(.started, at: 3)
    let report = trace.report(at: 4, current: inactive)
    #expect(!report.recordingEnabled && report.events.isEmpty && report.durationMs == 0)
    #expect(report.initialService == inactive && report.currentService == inactive)
    #expect(try DiagnosticDocument(report).summary.contains("已关闭"))
    prefs.set(true, forKey: RouteDiagnostics.preference)
    #expect(RouteDiagnostics.enabled(in: prefs))
}

@Test func rollingWindowContinuesAfterTwentyMinutesAndRebasesService() {
    var trace = RouteDiagnostics()
    trace.reset(at: 10, service: readyService, enabled: true)
    trace.record(.candidate, at: 11)
    trace.update(inactive, at: 13)
    trace.record(.noSignal, at: 14)
    trace.record(.panel, at: 1212)
    let report = trace.report(at: 1213, current: inactive)
    #expect(report.recordingEnabled && report.durationMs == 1_200_000)
    #expect(report.omittedEvents == 2 && report.initialService == inactive)
    #expect(report.events.map(\.stage) == [.noSignal, .panel])
    #expect(report.events.map(\.elapsedMs) == [1000, 1_199_000])
    trace.update(inactive, at: 4000)
    #expect(trace.count == 0 && trace.recentStages.isEmpty)
    trace.record(.accepted, at: 4001)
    #expect(trace.report(at: 4002, current: inactive).events.map(\.stage) == [.accepted])
}

@Test func clearingKeepsRecordingButRemovesAllOldEvents() {
    var trace = RouteDiagnostics()
    trace.reset(at: 0, service: readyService, enabled: true)
    trace.record(.candidate, at: 1)
    trace.update(inactive, at: 2)
    trace.reset(at: 3, service: inactive, enabled: true)
    let report = trace.report(at: 4, current: inactive)
    #expect(report.events.isEmpty && report.omittedEvents == 0 && report.initialService == inactive)
    trace.record(.review, at: 5)
    #expect(trace.report(at: 6, current: inactive).events.map(\.stage) == [.review])
}

@Test func passThroughReasonsPrioritizeInvalidContext() {
    typealias Step = RouteDiagnostics.Step
    func gate(_ flags: [Bool]) -> Step {
        Step.gate(sameApp: flags[0], available: flags[1], partial: !flags[2],
                  window: flags[3], fresh: flags[4], unique: flags[5],
                  blocked: false, preparing: !flags[6])
    }
    let reasons: [Step] = [.switching, .reading, .partial, .window, .stale, .command, .preparing, .unavailable]
    for (i, reason) in reasons.enumerated() {
        #expect(gate((0..<7).map { $0 < i }) == reason)
    }
    #expect(Step.gate(sameApp: true, available: true, partial: false, window: true, fresh: true,
                      unique: true, blocked: true, preparing: false) == .blocked)
}

@Test func lostKeyUpDoesNotConsumeNextPress() {
    var keys = HeldKeys()
    for _ in 0..<200 {
        keys.system = 49
        keys.choices = [18, 19, 53, 125, 126, 36]
        for code: UInt16 in [49, 18, 19, 53, 125, 126, 36] {
            let results = [
                keys.recover(code, down: true, repeating: true),
                keys.recover(code, down: false, repeating: false),
                keys.recover(0, down: true, repeating: false),
                keys.recover(code, down: true, repeating: false),
                keys.recover(code, down: true, repeating: false)
            ]
            #expect(results == [false, false, false, true, false])
        }
        #expect(keys.system == nil && keys.choices.isEmpty)
    }
}

@Test func hiddenPickerNeverTakesChoiceKeys() {
    for code: UInt16 in [18, 19, 53] {
        #expect(!ChoiceInput.canCapture(code, visible: false, unlocked: true, clean: true, command: false))
        #expect(!ChoiceInput.canCapture(code, visible: true, unlocked: false, clean: true, command: false))
        #expect(!ChoiceInput.canCapture(code, visible: true, unlocked: true, clean: false, command: false))
        #expect(ChoiceInput.canCapture(code, visible: true, unlocked: true, clean: true, command: false))
        #expect(ChoiceInput.canCapture(code, visible: true, unlocked: true, clean: false, command: true) == (code != 53))
    }
}

private let readyService = RouteDiagnostics.Service(
    accessibility: true, inputMonitoring: true, secureInput: false, listenerActive: true,
    automaticRouting: true, paused: false, sessionAvailable: true, otherRouter: false, blocked: false)
private let inactive = RouteDiagnostics.Service(
    accessibility: false, inputMonitoring: false, secureInput: true, listenerActive: false,
    automaticRouting: false, paused: false, sessionAvailable: false, otherRouter: false, blocked: false)

@Test func diagnosticReportWithoutEventsStillExplainsPermissions() throws {
    var trace = RouteDiagnostics()
    trace.reset(at: 10, service: inactive, enabled: true)
    let report = trace.report(at: 11, current: inactive)
    #expect(report.events.isEmpty && report.initialService == inactive && report.recordingEnabled)
    #expect(report.durationMs == 1000 && report.schemaVersion == 4)
    #expect(!report.chip.isEmpty && !report.macOS.isEmpty)
    #expect(try DiagnosticDocument(report).summary.contains("暂无近期事件"))
}

@Test @MainActor func exportDoesNotRequireOpeningSettingsAndFreezesUntilDismissed() throws {
    let model = Dashboard(nil)
    var trace = RouteDiagnostics()
    trace.reset(at: 0, service: readyService, enabled: true)
    trace.record(.paired, at: 1)
    model.diagnosticReport = { trace.report(at: 4, current: readyService) }
    model.exportDiagnostics()
    let doc = try #require(model.report)
    #expect(model.screen == .home && doc.summary.contains("1 条"))
    trace.record(.panel, at: 5)
    model.exportDiagnostics()
    #expect(model.report?.id == doc.id)
    model.report = nil
    model.diagnosticReport = { trace.report(at: 6, current: readyService) }
    model.exportDiagnostics()
    #expect(model.report?.id != doc.id && model.report?.summary.contains("2 条") == true)
}

@Test func exportIsFrozenRedactedAndReadableFromDisk() throws {
    var trace = RouteDiagnostics()
    trace.reset(at: 10, service: readyService, enabled: true)
    trace.record(.candidate, at: 10)
    trace.record(.downSignal, at: 10.125)
    trace.record(.upSignal, at: 10.25)
    trace.record(.ordinaryWindow, at: 10.5)
    trace.record(.noOverlay, at: 12)
    trace.update(inactive, at: 13)
    trace.update(inactive, at: 13.25)
    let report = trace.report(at: 14, current: inactive)
    let snapshot = try DiagnosticDocument(report)
    trace.record(.started, at: 15)
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
    defer { try? FileManager.default.removeItem(at: file) }
    try snapshot.wrapper().write(to: file, options: .atomic, originalContentsURL: nil)
    let bytes = try Data(contentsOf: file)
    #expect(bytes == Data(snapshot.text.utf8))
    let decoded = try JSONDecoder().decode(RouteDiagnostics.Report.self, from: bytes)
    #expect(decoded == report)
    #expect(decoded.events.map(\.elapsedMs) == [0,125,250,500,2000,3000])
    #expect(decoded.events.last?.service == inactive)
    #expect(decoded.initialService == readyService && decoded.currentService == inactive)
    let json = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
    #expect(Set(json.keys) == ["appVersion","build","schemaVersion","recordingEnabled","macOS","chip","architecture",
                               "initialService","currentService","events","durationMs","omittedEvents","timings","routes"])
    let events = try #require(json["events"] as? [[String: Any]])
    #expect(events.allSatisfy { Set($0.keys).isSubset(of: ["elapsedMs","stage","service"]) })
    #expect(!snapshot.text.contains("/Users/"))
}

@Test func onlyTheMostRecentStagesAreExported() {
    var trace = RouteDiagnostics()
    trace.reset(at: 1, service: readyService, enabled: true)
    trace.update(inactive, at: 2)
    let capacity = RouteDiagnostics.capacity
    for i in 0..<(capacity + 42) { trace.record(.candidate, at: 3 + Double(i) / 8) }
    let report = trace.report(at: 300, current: inactive)
    #expect(report.events.count == capacity && report.omittedEvents == 43)
    #expect(trace.recentStages.count == 8)
    #expect(report.initialService == inactive)
    #expect(report.events.first?.elapsedMs == 125)
    #expect(report.events.last?.elapsedMs == capacity * 125)
    #expect(report.durationMs == 291_875)
}

@Test func timeoutSeparatesMissingReceiverAndMissingWindow() {
    #expect(RouteDiagnostics.timeout(hasNotification: true, hasOverlay: false) == .noOverlay)
    #expect(RouteDiagnostics.timeout(hasNotification: false, hasOverlay: true) == .noReceiver)
    #expect(RouteDiagnostics.timeout(hasNotification: true, hasOverlay: true) == .timeout)
    #expect(RouteDiagnostics.timeout(hasNotification: false, hasOverlay: false) == .noSignal)
}

@Test func discoveryTraceIgnoresUnboundTextAndOptionCharacters() {
    func eligible(_ code: UInt16, _ mods: Set<Shortcut.Modifier>, known: Bool = false) -> Bool {
        RouteDiagnostics.isCandidate(Shortcut(code: code, area: .main, modifiers: mods, layoutID: "test"), known: known)
    }
    #expect(!eligible(0, []))
    #expect(!eligible(14, [.option]))
    #expect(eligible(14, [.option], known: true))
    #expect(eligible(49, [.option]))
    #expect(eligible(35, [.control,.shift]))
}

@Test func readyRefreshesDoNotDisplaceInterruptionDetails() {
    var trace = RouteDiagnostics()
    trace.reset(at:0,service:readyService,enabled:true)
    for i in 1...150 { trace.record(.ready, at:Double(i)) }
    trace.record(.upSignal,at:151)
    trace.record(.generatedInput,at:151.001)
    trace.record(.paired,at:151.001)
    trace.record(.review,at:151.1)
    trace.record(.ready,at:152)
    let report = trace.report(at:153,current:readyService)
    #expect(report.omittedEvents == 0)
    #expect(report.events.map(\.stage) == [.ready,.upSignal,.generatedInput,.paired,.review,.ready])
}

@Test func reportTimingsAreAggregateOnlyAndFollowRecordingPreference() throws {
    var trace = RouteDiagnostics()
    trace.reset(at:0,service:readyService,enabled:true)
    trace.measure(.readyLookup,seconds:0.000012,at:1)
    let data = try trace.report(at:2,current:readyService).json()
    let report = try JSONDecoder().decode(RouteDiagnostics.Report.self,from:data)
    #expect(report.timings["readyLookup"]?.p95Microseconds == 12)
    #expect(report.events.isEmpty)
    trace.reset(at:3,service:readyService,enabled:false)
    trace.measure(.readyLookup,seconds:0.001,at:4)
    #expect(trace.report(at:5,current:readyService).timings.isEmpty)
}

@Test func routeSummarySurvivesEventFloodAndTracksTheSameRecovery() throws {
    var trace = RouteDiagnostics()
    trace.reset(at: 0, service: readyService, enabled: true)
    let first = trace.newAttempt()
    trace.record(.started, at: 1, attempt: first)
    trace.record(.matched, at: 1.125, attempt: first)
    trace.record(.panel, at: 1.175, attempt: first)
    trace.record(.onceExternal, at: 3, attempt: first)
    trace.record(.menuAmbiguous, at: 3.23, attempt: first)
    trace.record(.preDispatch, at: 3.24, attempt: first)
    trace.record(.refreshing, at: 3.25, attempt: first)
    let second = trace.newAttempt()
    trace.record(.started, at: 4, attempt: second)
    trace.record(.automaticExternal, at: 4.25, attempt: second)
    trace.record(.unknown, at: 4.5, attempt: second)
    trace.record(.peerActivated, at: 4.8, attempt: second)
    trace.record(.refreshReady, at: 5, attempt: first)
    let initial = trace.report(at: 6, current: readyService)
    #expect(initial.events.map(\.attemptID) == [1,1,1,1,1,1,1,2,2,2,2,1])
    for i in 0..<(RouteDiagnostics.capacity + 100) { trace.record(.candidate, at: 7 + Double(i) / 100) }
    let report = trace.report(at: 60, current: readyService)
    #expect(report.routes == initial.routes && report.routes.count == 2)
    #expect(report.events.count == RouteDiagnostics.capacity && report.omittedEvents == 112)
    let failed = try #require(report.routes.first)
    #expect(failed.choice == .onceExternal && failed.result == .refreshing)
    #expect(failed.failure == .menuAmbiguous && failed.readyAgain)
    #expect(failed.setupMs == 50 && failed.choiceToResultMs == 250)
    let other = try #require(report.routes.last)
    #expect(other.choice == .automaticExternal && other.result == .unknown)
    #expect(other.peerObservation == .peerActivated && !other.readyAgain)
    let doc = try DiagnosticDocument(report)
    #expect(doc.summary.contains("同键菜单不唯一") && doc.summary.contains("已重新就绪"))
    #expect(try JSONDecoder().decode(RouteDiagnostics.Report.self, from: doc.data) == report)
    #expect(trace.report(at: 1300, current: readyService).routes.isEmpty)
}

@Test func clearingAndDisablingRejectLateReportsFromOldSelections() throws {
    var trace = RouteDiagnostics()
    trace.reset(at: 0, service: readyService, enabled: true)
    let old = trace.newAttempt()
    trace.record(.started, at: 1, attempt: old)
    trace.reset(at: 2, service: readyService, enabled: true)
    let current = trace.newAttempt()
    trace.record(.started, at: 3, attempt: current)
    trace.record(.unknown, at: 3.1, attempt: old)
    trace.record(.cancelled, at: 3.2, attempt: current)
    let report = trace.report(at: 4, current: readyService)
    #expect(report.events.map(\.stage) == [.started, .cancelled])
    #expect(report.routes.map(\.result) == [.cancelled])
    trace.reset(at: 5, service: readyService, enabled: false)
    #expect(trace.newAttempt() == nil)
    trace.record(.started, at: 6, attempt: current)
    let disabled = trace.report(at: 7, current: readyService)
    #expect(disabled.routes.isEmpty && disabled.events.isEmpty)
}

@Test func summariesHaveSeparateCapacityAndNoAppOrKeyFields() throws {
    var trace = RouteDiagnostics()
    trace.reset(at: 0, service: readyService, enabled: true)
    for i in 1...100 {
        let token = trace.newAttempt()
        trace.record(.started, at: Double(i), attempt: token)
        trace.record(.rememberExternal, at: Double(i), attempt: token)
        trace.record(.unknown, at: Double(i), attempt: token)
        trace.record(.preferenceSaved, at: Double(i), attempt: token)
    }
    let report = trace.report(at: 101, current: readyService)
    #expect(report.routes.count == RouteDiagnostics.routeCapacity)
    #expect(report.routes.first?.attemptID == 37 && report.routes.last?.attemptID == 100)
    let json = try #require(JSONSerialization.jsonObject(with: report.json()) as? [String: Any])
    let rows = try #require(json["routes"] as? [[String: Any]])
    #expect(rows.allSatisfy { Set($0.keys) == ["attemptID","choice","result","preference","choiceToResultMs","readyAgain"] })
    let events = try #require(json["events"] as? [[String: Any]])
    #expect(events.allSatisfy { Set($0.keys) == ["attemptID","elapsedMs","stage"] })
}

@Test func automaticAndManualChoicesStayDistinct() {
    typealias Step = RouteDiagnostics.Step
    #expect(Step.choice(.once(.foreground), automatic: true) == .automaticForeground)
    #expect(Step.choice(.once(.external), automatic: true) == .automaticExternal)
    #expect(Step.choice(.once(.foreground), automatic: false) == .onceForeground)
    #expect(Step.choice(.once(.external), automatic: false) == .onceExternal)
    #expect(Step.choice(.remember(.foreground), automatic: false) == .rememberForeground)
    #expect(Step.choice(.remember(.external), automatic: false) == .rememberExternal)
}

@Test func sharingUsesExactlyThePreviewedJSON() async throws {
    if #available(macOS 15.2, *) {
        var trace = RouteDiagnostics()
        trace.reset(at: 0, service: readyService, enabled: true)
        trace.record(.candidate, at: 1)
        let doc = try DiagnosticDocument(trace.report(at: 2, current: readyService))
        trace.record(.accepted, at: 3)
        let data = try await doc.exported(as: .json)
        #expect(data == Data(doc.text.utf8))
        #expect(doc.suggestedFilename == doc.filename + ".json")
        #expect(try JSONDecoder().decode(RouteDiagnostics.Report.self, from: data).events.map(\.stage) == [.candidate])
    }
}
