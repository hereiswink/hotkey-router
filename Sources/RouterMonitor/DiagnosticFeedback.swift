import Foundation

extension RouteDiagnostics.Step {
    var fingerprint: String? {
        switch self {
        case .disconnected: "hr1.listener.disconnected"
        case .permissionChanged: "hr1.preflight.permission_changed"
        case .duplicateReceipt: "hr1.pair.duplicate_receipt"
        case .incomplete: "hr1.pair.incomplete"
        case .saveFailed: "hr1.storage.rule_save_failed"
        case .preferenceFailed: "hr1.storage.preference_failed"
        case .unsaved: "hr1.storage.accepted_unsaved"
        default: nil
        }
    }
}

struct DiagnosticFeedback {
    let fingerprint: String?
    let count: Int
    let markdown: String

    init(_ report: RouteDiagnostics.Report, notice: FeedbackPrompt.Kind? = nil) {
        // A live alert can exist even when the event buffer is disabled.
        let key: String?
        switch notice {
        case .permission: key = RouteDiagnostics.Step.permissionChanged.fingerprint
        case .listener: key = RouteDiagnostics.Step.disconnected.fingerprint
        case .failures: key = report.routes.last?.failure?.fingerprint ?? "hr1.route.repeated_failure"
        case nil:
            key = report.recordingEnabled ? report.events.reversed().lazy.compactMap { $0.stage.fingerprint }.first : nil
        }
        fingerprint = key
        var ids = Set<Int>()
        count = report.events.filter { event in
            guard report.recordingEnabled, let key, event.stage.fingerprint == key else { return false }
            return event.attemptID.map { ids.insert($0).inserted } ?? true
        }.count
        var lines = ["schema=1"]
        if report.appVersion.wholeMatch(of: /[0-9]{1,6}(\.[0-9]{1,6}){1,2}/) != nil {
            lines.append("appVersion=" + report.appVersion)
        }
        if report.build.wholeMatch(of: /[0-9]{1,8}/) != nil { lines.append("build=" + report.build) }
        if report.macOS.wholeMatch(of: /[0-9]{1,3}\.[0-9]{1,3}(\.[0-9]{1,3})?/) != nil {
            lines.append("macOS=" + report.macOS.split(separator: ".").prefix(2).joined(separator: "."))
        }
        if ["arm64", "x86_64"].contains(report.architecture) { lines.append("architecture=" + report.architecture) }
        if let key { lines.append("fingerprint=" + key) }
        if count > 0 { lines.append("count=\(count)") }
        markdown = lines.map { "- " + $0 }.joined(separator: "\n")
    }

    struct Draft {
        let url: URL
        let includesSummary: Bool
    }

    // Only the allowlisted preview can cross the browser boundary.
    func draft(includeSummary: Bool, byteLimit: Int = 1800) -> Draft? {
        var components = URLComponents(string: "https://github.com/hereiswink/hotkey-router/issues/new")
        var fields = [
            URLQueryItem(name: "template", value: "bug_report.yml"),
            URLQueryItem(name: "title", value: "[Bug] 热键路由反馈")
        ]
        components?.queryItems = fields
        guard let plain = components?.url, plain.absoluteString.utf8.count <= byteLimit else { return nil }
        if includeSummary {
            if let fingerprint {
                fields[1] = URLQueryItem(name: "title", value: "[Bug] " + fingerprint)
            }
            fields.append(URLQueryItem(name: "summary", value: markdown))
            components?.queryItems = fields
            if let url = components?.url, url.absoluteString.utf8.count <= byteLimit {
                return Draft(url: url, includesSummary: true)
            }
        }
        return Draft(url: plain, includesSummary: false)
    }
}
