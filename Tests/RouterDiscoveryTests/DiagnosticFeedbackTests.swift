import Foundation
import Testing
@testable import RouterMonitor

private let ready = RouteDiagnostics.Service(accessibility: true, inputMonitoring: true, secureInput: false,
    listenerActive: true, automaticRouting: true, paused: false, sessionAvailable: true, otherRouter: false, blocked: false)

@Test func feedbackUsesOnlyAllowedFieldsAndDeduplicates() throws {
    var trace = RouteDiagnostics()
    trace.reset(at: 0, service: ready, enabled: true)
    trace.record(.disconnected, at: 0)
    for i in 1...2 {
        let id = trace.newAttempt()
        for step in [RouteDiagnostics.Step.started, .duplicateReceipt, .duplicateReceipt] {
            trace.record(step, at: Double(i), attempt: id)
        }
    }
    let report = trace.report(at: 4, current: ready)
    var object = try #require(JSONSerialization.jsonObject(with: report.json()) as? [String: Any])
    for field in ["architecture", "chip", "appVersion", "build"] { object[field] = "SECRET/用户" }
    object["macOS"] = "14.3.8"
    let data = try JSONSerialization.data(withJSONObject: object)
    let summary = DiagnosticFeedback(try JSONDecoder().decode(RouteDiagnostics.Report.self, from: data))
    #expect(summary.markdown == "- schema=1\n- macOS=14.3\n- fingerprint=hr1.pair.duplicate_receipt\n- count=2")
    let plain = try #require(summary.draft(includeSummary: false))
    #expect(!plain.includesSummary)
    let basic = try #require(URLComponents(url: plain.url, resolvingAgainstBaseURL: false)?.queryItems)
    #expect(basic.map(\.name) == ["template", "title"])
    #expect(basic.last?.value == "[Bug] 热键路由反馈")
    let draft = try #require(summary.draft(includeSummary: true))
    let url = draft.url
    #expect(draft.includesSummary)
    let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
    #expect(items.map(\.name) == ["template", "title", "summary"])
    #expect(items.last?.value == summary.markdown)
    #expect(items[1].value == "[Bug] hr1.pair.duplicate_receipt")
    let fallback = try #require(summary.draft(includeSummary: true, byteLimit: url.absoluteString.utf8.count - 1))
    #expect(!fallback.includesSummary && fallback.url == plain.url)
    #expect(summary.draft(includeSummary: true, byteLimit: 1) == nil)
    #expect(url.host == "github.com" && url.scheme == "https")
    #expect(url.path == "/hereiswink/hotkey-router/issues/new")
    #expect(url.query?.contains("template=bug_report.yml") == true)
    #expect(url.query?.contains("SECRET") == false && url.query?.contains("body") == false)
}

@Test func feedbackUncertainEventsAreNotFailures() {
    var trace = RouteDiagnostics()
    trace.reset(at: 0, service: ready, enabled: true)
    for step in [RouteDiagnostics.Step.cancelled, .unknown, .peerUnconfirmed] { trace.record(step, at: 1) }
    #expect(DiagnosticFeedback(trace.report(at: 2, current: ready)).fingerprint == nil)
    for _ in 0..<2 { trace.record(.disconnected, at: 3) }
    #expect(DiagnosticFeedback(trace.report(at: 4, current: ready)).count == 2)
    trace.reset(at: 5, service: ready, enabled: false)
    #expect(DiagnosticFeedback(trace.report(at: 6, current: ready)).count == 0)
}

@Test func feedbackRollingAttempts() {
    var trace = RouteDiagnostics()
    trace.reset(at: 0, service: ready, enabled: true)
    for i in 1...3 {
        let id = trace.newAttempt()
        trace.record(.started, at: Double(i), attempt: id)
        trace.record(.incomplete, at: Double(i), attempt: id)
    }
    #expect(trace.feedbackFailure(at: 3)?.0 == 3)
    #expect(trace.feedbackFailure(at: 122) == nil)
    let id = trace.newAttempt()
    trace.record(.started, at: 4, attempt: id)
    trace.record(.cancelled, at: 4, attempt: id)
    #expect(trace.feedbackFailure(at: 5) == nil)
}

@Test func feedbackPermissionRequiresPriorTrustAndRespectsDismissal() throws {
    let domain = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: domain))
    defer { defaults.removePersistentDomain(forName: domain) }
    let lost = RouteDiagnostics.Service(accessibility: false, inputMonitoring: true, secureInput: false,
        listenerActive: false, automaticRouting: false, paused: false, sessionAvailable: true, otherRouter: false, blocked: false)
    var prompt = FeedbackPrompt()
    let now = Date()
    var trace = RouteDiagnostics()
    trace.reset(at: 0, service: ready, enabled: false)
    func sample(_ service: RouteDiagnostics.Service) {
        prompt.update(service: service, listenerDegraded: false, failure: trace.feedbackFailure(at: 1), at: now, defaults: defaults)
    }
    sample(lost)
    #expect(prompt.notice == nil)
    sample(ready)
    prompt.resetRouteHistory()
    sample(lost)
    #expect(trace.report(at: 2, current: lost).events.isEmpty)
    #expect(prompt.notice?.kind == .permission)
    sample(ready)
    #expect(prompt.notice == nil)
    sample(lost)
    prompt.dismiss(at: now, defaults: defaults)
    prompt = FeedbackPrompt()
    sample(ready)
    sample(lost)
    #expect(prompt.notice == nil)
}

@Test func feedbackStableVocabulary() {
    let pairs: [(RouteDiagnostics.Step, String)] = [
        (.disconnected, "hr1.listener.disconnected"), (.permissionChanged, "hr1.preflight.permission_changed"),
        (.duplicateReceipt, "hr1.pair.duplicate_receipt"), (.incomplete, "hr1.pair.incomplete"),
        (.saveFailed, "hr1.storage.rule_save_failed"), (.preferenceFailed, "hr1.storage.preference_failed"),
        (.unsaved, "hr1.storage.accepted_unsaved")
    ]
    var trace = RouteDiagnostics()
    trace.reset(at: 0, service: ready, enabled: true)
    for (step, code) in pairs {
        trace.record(step, at: 1)
        let feedback = DiagnosticFeedback(trace.report(at: 1, current: ready))
        #expect(feedback.fingerprint == code)
        #expect(feedback.count == 1)
    }
}

@Test func feedbackListenerDegradesWithRecordingDisabled() throws {
    let domain = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: domain))
    defer { defaults.removePersistentDomain(forName: domain) }
    let blocked = RouteDiagnostics.Service(accessibility: true, inputMonitoring: true, secureInput: false,
        listenerActive: false, automaticRouting: false, paused: false, sessionAvailable: true, otherRouter: false, blocked: false)
    var prompt = FeedbackPrompt()
    let now = Date()
    var trace = RouteDiagnostics()
    trace.reset(at: 0, service: ready, enabled: false)
    var failures = ListenerFailures()
    for time in [1.0, 2, 3] {
        trace.record(.disconnected, at: time)
        let degraded = failures.requiresReadOnly(at: time)
        prompt.update(service: degraded ? blocked : ready, listenerDegraded: failures.degraded,
                      failure: trace.feedbackFailure(at: time), at: now, defaults: defaults)
        #expect(prompt.notice?.kind == (time == 3 ? .listener : nil))
    }
    #expect(trace.report(at: 4, current: blocked).events.isEmpty)
    failures = ListenerFailures()
    prompt.update(service: ready, listenerDegraded: failures.degraded, failure: nil, at: now, defaults: defaults)
    #expect(prompt.notice == nil)
    prompt.update(service: blocked, listenerDegraded: true, failure: nil, at: now, defaults: defaults)
    #expect(prompt.notice == nil)
}

@Test func feedbackUsesAlertInsteadOfUnrelatedHistory() throws {
    var trace = RouteDiagnostics()
    trace.reset(at: 0, service: ready, enabled: true)
    trace.record(.duplicateReceipt, at: 1)
    let report = trace.report(at: 2, current: ready)
    let alert = try DiagnosticDocument(report, notice: .permission)
    #expect(alert.feedback.fingerprint == "hr1.preflight.permission_changed")
    #expect(!alert.feedback.markdown.contains("duplicate_receipt"))
    #expect(!alert.feedback.markdown.contains("count="))
    let original = try report.json()
    #expect(alert.data == original)
    trace.reset(at: 3, service: ready, enabled: false)
    let disabled = trace.report(at: 4, current: ready)
    let feedback = DiagnosticFeedback(disabled, notice: .listener)
    #expect(feedback.fingerprint == "hr1.listener.disconnected")
    #expect(!feedback.markdown.contains("count="))
    #expect(DiagnosticFeedback(disabled).fingerprint == nil)
}
