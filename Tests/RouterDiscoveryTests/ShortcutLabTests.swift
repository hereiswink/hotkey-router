import Testing
import Foundation
@testable import RouterMonitor

@Test @MainActor func emptyLayoutBlocksLabEvenWithLiveListening() {
    let model = Dashboard(nil)
    model.ax = true
    model.listen = true
    model.active = true
    model.listenerAvailable = true
    model.layout = Layout(id: "", labels: [:])
    #expect(!model.labAvailable)
    #expect(!model.verification.routing)
    #expect(model.verification.message.contains("键盘布局"))
    model.startLab(at: 0) { nil }
    #expect(model.lab.until == nil)
    model.listenerAvailable = false
    #expect(model.verification.status == "仅读菜单")
    model.listen = false
    #expect(model.verification.status == "需要授权")
}

@Test @MainActor func layoutLossEndsPendingLabBeforeTimeout() {
    let model = Dashboard(nil)
    let valid = Layout(id: "test", labels: [:])
    model.layout = valid
    model.listenerAvailable = true
    model.startLab(at: 0) { valid }
    #expect(model.lab.until == 30)
    model.updateLayout(nil)
    #expect(model.lab.until == nil)
    model.lab.capture(at: 2, summary: "late", attempt: 1)
    model.lab.expire(at: 30)
    #expect(model.lab.result.contains("键盘布局"))
    #expect(!model.lab.result.contains("30 秒"))
    #expect(!model.labAvailable)
    model.updateLayout(valid)
    #expect(model.labAvailable && model.lab.until == nil)
    model.startLab(at: 40) { valid }
    #expect(model.lab.until == 70 && model.lab.result.isEmpty)
    model.lab.capture(at: 41, summary: "recovered", attempt: 2)
    model.updateLayout(nil)
    #expect(model.lab.result == "recovered")
}

@Test @MainActor func labRejectsStaleLayoutAtStartAndRetriesWithoutRearming() {
    let model = Dashboard(nil)
    model.listenerAvailable = true
    model.layout = Layout(id: "old", labels: [:])
    model.startLab(at: 5) { nil }
    #expect(!model.labAvailable && model.lab.until == nil)
    #expect(model.layout.id.isEmpty)
    model.updateLayout(Layout(id: "", labels: [0: "A"]))
    #expect(!model.labAvailable)
    let valid = Layout(id: "new", labels: [:])
    model.updateLayout(valid)
    #expect(model.labAvailable && model.lab.until == nil)
    model.startLab(at: 10) { valid }
    model.updateLayout(Layout(id: "other", labels: [:]))
    #expect(model.lab.until == 40)
    model.lab.expire(at: 40)
    #expect(model.lab.result.contains("30 秒"))
}

@Test func labAcceptsOnePressAndOnlyItsOwnReceipt() {
    var lab = ShortcutLab()
    lab.start(at: 0)
    lab.capture(at: 1, summary: "first", attempt: 10)
    lab.capture(at: 2, summary: "second", attempt: 11)
    lab.paired(11, app: "wrong")
    #expect(lab.result == "first" && !lab.receipt.contains("wrong"))
    lab.paired(10, app: "correct")
    #expect(lab.receipt.contains("correct"))
    lab.start(at: 3)
    lab.paired(10, app: "old")
    #expect(lab.receipt.isEmpty && lab.result.isEmpty)
}

@Test func labTimeoutAndCancelRejectLateKeys() {
    var lab = ShortcutLab()
    lab.start(at: 10)
    lab.capture(at: 40, summary: "late", attempt: 1)
    #expect(lab.until == nil && lab.result.contains("30 秒"))
    lab = ShortcutLab()
    lab.capture(at: 41, summary: "late", attempt: nil)
    #expect(lab.result.isEmpty)
}

@Test func queueDelayRejectsUnrelatedClocksAndInvalidTimestamps() {
    #expect(InputHealth.delay(stamp: 0, arrival: 5) == nil)
    #expect(InputHealth.delay(stamp: 10, arrival: 9) == nil)
    #expect(InputHealth.delay(stamp: 1, arrival: UInt64.max) == nil)
    #expect(InputHealth.delay(stamp: 100, arrival: 5_000_100) == 0.005)
}

@Test func inputQueueBenchmarkKeepsModesSeparate() {
    let service = RouteDiagnostics.Service(
        accessibility: true, inputMonitoring: true, secureInput: false, listenerActive: true,
        automaticRouting: true, paused: false, sessionAvailable: true, otherRouter: false, blocked: false)
    var trace = RouteDiagnostics()
    trace.reset(at: 0, service: service, enabled: true)
    let phases: [RouteDiagnostics.Phase] = [.inputQueueRouting, .inputQueueReadOnly, .inputQueueScan]
    for (offset, phase) in phases.enumerated() {
        for index in 1...10000 {
            let delay = InputHealth.delay(stamp: 1, arrival: UInt64((index + offset) * 1000 + 1))!
            trace.measure(phase, seconds: delay, at: 1)
        }
    }
    let report = trace.report(at: 2, current: service)
    for (offset, phase) in phases.enumerated() {
        let summary = report.timings[phase.rawValue]
        #expect(summary?.count == 128 && summary?.p95Microseconds == 9994 + offset)
        #expect(summary?.maxMicroseconds == 10000 + offset)
    }
}

@Test func lateModifierReleaseNeverCancelsAnOpenPicker() {
    #expect(!InputHealth.releaseExpired(elapsed: 9.99, unlocked: false))
    #expect(InputHealth.releaseExpired(elapsed: 10, unlocked: false))
    #expect(!InputHealth.releaseExpired(elapsed: 100, unlocked: true))
}

@Test func repeatedInterruptionsDegradeOnlyWithinRollingMinute() {
    var failures = ListenerFailures()
    let results = [0.0, 20, 60, 61, 62].map { failures.requiresReadOnly(at: $0) }
    #expect(results == [false, false, false, true, false])
}
