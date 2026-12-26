import Testing
import Foundation
@testable import RouterMonitor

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
