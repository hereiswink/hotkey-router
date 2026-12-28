import Foundation

struct FeedbackPrompt {
    enum Kind: String {
        case listener = "监听多次中断，已退回只读"
        case permission = "系统权限已失效"
        case failures = "快捷键连续复核失败"
    }
    struct Notice: Equatable {
        let kind: Kind
        let key: String
    }
    private var trusted = false
    private var ignored = Set<String>()
    private var cooldown = [String: Date]()
    private var handledAttempt: Int?
    private(set) var notice: Notice?

    mutating func dismiss(at date: Date, defaults: UserDefaults) {
        guard let notice else { return }
        ignored.insert(notice.key)
        defaults.set(date, forKey: notice.key)
        self.notice = nil
    }

    mutating func resetRouteHistory() {
        handledAttempt = nil
        if notice?.kind == .failures { notice = nil }
    }

    mutating func update(service: RouteDiagnostics.Service, listenerDegraded: Bool, failure: (Int, String)?,
                         at date: Date, defaults: UserDefaults) {
        let authorized = service.accessibility && service.inputMonitoring
        if authorized { trusted = true }
        guard !service.paused, service.sessionAvailable else {
            notice = nil
            handledAttempt = failure?.0
            return
        }
        let candidate: Notice?
        if trusted && !authorized {
            candidate = Notice(kind: .permission, key: "feedback.hr1.preflight.permission_changed")
        } else if listenerDegraded {
            candidate = Notice(kind: .listener, key: "feedback.hr1.listener.disconnected")
        } else if let (id, code) = failure, id != handledAttempt {
            candidate = Notice(kind: .failures, key: "feedback.route." + code)
            handledAttempt = id
        } else {
            candidate = nil
        }
        if let old = notice, old.kind != .failures, old != candidate {
            if old.kind == .listener { cooldown[old.key] = date }
            notice = nil
        }
        guard let candidate, !ignored.contains(candidate.key),
              cooldown[candidate.key].map({ date.timeIntervalSince($0) >= 1800 }) ?? true,
              (defaults.object(forKey: candidate.key) as? Date).map({ date.timeIntervalSince($0) >= 86400 }) ?? true
        else { return }
        notice = candidate
    }
}
