import Foundation

struct ShortcutLab {
    private(set) var until: Double?
    private(set) var result = ""
    private(set) var receipt = ""
    private var observation: UInt64?
    private var pairedReceipt = false

    mutating func start(at now: Double) {
        self = Self()
        until = now + 30
    }

    mutating func expire(at now: Double) {
        guard let until, now >= until else { return }
        self.until = nil
        result = "30 秒内未检测到可识别的组合键。请检查权限并切回目标应用重试。"
    }

    mutating func capture(at now: Double, summary: String, attempt: UInt64?) {
        expire(at: now)
        guard until != nil else { return }
        until = nil
        result = summary
        observation = attempt
        if attempt != nil { receipt = "尚未核实全局接收方" }
    }

    mutating func paired(_ attempt: UInt64, app: String) {
        guard observation == attempt, !pairedReceipt else { return }
        pairedReceipt = true
        receipt = "全局通知指向 " + app + "，执行结果未确认"
    }

    mutating func verified(_ attempt: UInt64, responder: String) {
        guard observation == attempt else { return }
        observation = nil
        receipt = "已核实本次冲突 · " + responder + " 响应了前台命令的快捷键"
    }
}

enum InputHealth {
    static func delay(stamp: UInt64, arrival: UInt64) -> Double? {
        guard stamp > 0, arrival >= stamp, arrival - stamp < 60_000_000_000 else { return nil }
        return Double(arrival - stamp) / 1e9
    }

    static func releaseExpired(elapsed: Double, unlocked: Bool) -> Bool {
        !unlocked && elapsed >= 10
    }
}

struct ListenerFailures {
    private(set) var degraded = false
    private var recent = [Double]()
    mutating func requiresReadOnly(at now: Double) -> Bool {
        recent.removeAll { now - $0 >= 60 }
        recent.append(now)
        if recent.count < 3 { return false }
        recent.removeAll()
        degraded = true
        return true
    }
}
