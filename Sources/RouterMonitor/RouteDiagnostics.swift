import Foundation
import RouterCore

// No key codes, titles, bundle identifiers or event objects enter this buffer.
struct RouteDiagnostics {
    enum Step: String, Codable {
        case externalOnly = "仅观察外部应用 · 没有可确认的前台命令"
        case candidate = "首次观察 · 前台命令唯一，原键放行"
        case readOnly = "仅观察 · 自动路由未启用"
        case recipientOnly = "仅匹配到接收方 · 缺少可确认的前台命令，静默放行"
        case downSignal = "观察到注册通知 · 按下，待匹配"
        case upSignal = "观察到注册通知 · 松开，待匹配"
        case ordinaryWindow = "接收应用新增面板 · 已核对按放通知与签名"
        case activatedReceiver = "接收应用窗口切到前台 · 已核对按放通知与签名"
        case review = "等待用户确认接收应用的响应"
        case confirmed = "用户确认已看到应用响应"
        case ready = "规则已就绪 · 下次按键可接管"
        case overlay = "发现新覆盖层 · 待核对归属"
        case verified = "已核对覆盖层与通知目标的身份"
        case paired = "按放通知与接收应用匹配 · 未确认具体动作"
        case noOverlay = "观察超时 · 收到注册通知，未见新增覆盖层"
        case noSignal = "观察超时 · 未收到注册通知或确认系统响应"
        case noReceiver = "观察超时 · 覆盖层缺少可核对的接收方"
        case timeout = "观察超时 · 证据不完整"
        case lostWindow = "中止观察 · 窗口或应用已变化"
        case noSnapshot = "中止观察 · 无法取得窗口快照"
        case rejectedOwner = "未接管 · 无法核对覆盖层归属"
        case mismatch = "未接管 · 按放、通知或上下文不匹配"
        case mouseInput = "中止自动观察 · 鼠标按下"
        case scrollInput = "中止自动观察 · 滚动"
        case continuedAfterPair = "按放已匹配 · 忽略非物理事件，继续核对接收方窗口"
        case reviewVisible = "已显示接收方确认提示"
        case reviewOpened = "已打开待确认的路由历史"
        case generatedInput = "中止自动观察 · 非物理来源事件"
        case repeatInput = "中止自动观察 · 按键重复"
        case mediaInput = "中止自动观察 · 媒体键"
        case nextKey = "中止自动观察 · 后续按键"
        case interrupted = "中止观察 · 其他输入打断"
        case stopped = "中止观察 · 监听不可用或服务暂停"
        case external = "已确认外部响应"
        case system = "已确认输入源切换"
        case cannotLearn = "仅检测 · 目标或接管条件不满足"
        case existing = "已有匹配规则或已停用，未新建"
        case learned = "路由规则已保存"
        case saveFailed = "未接管 · 规则保存失败"
        case checking = "显示核对进度"
        case unconfirmed = "显示未接管提示"
        case localRequest = "请求执行前台菜单"
        case peerRequest = "请求执行外部动作"
        case peerActivated = "投递后接收应用切到前台 · 动作未确认"
        case peerUnconfirmed = "投递后未观察到接收应用切到前台"
        case peerInterrupted = "投递后观察被其他输入或切换打断"
        case sourceRequest = "请求切换输入源"
        case serviceChanged = "权限或服务状态变化"
        case switching = "放行 · 前台应用刚切换"
        case reading = "放行 · 菜单还未读到"
        case partial = "放行 · 菜单不完整"
        case window = "放行 · 未确认当前窗口"
        case stale = "放行 · 窗口快照缺失或过期"
        case command = "放行 · 菜单命令缺失或不唯一"
        case preparing = "放行 · 正在准备规则"
        case unavailable = "放行 · 未找到可接管的规则或目标"
        case blocked = "放行 · 接管已停止"
        case started = "命中规则 · 等待按放和目标核对"
        case heldDown = "已暂存目标按下通知"
        case heldUp = "已暂存目标松开通知"
        case released = "已收到实体松键"
        case matched = "按放与目标已核对，修饰键已松开"
        case onceForeground = "本次选择前台"
        case onceExternal = "本次选择外部"
        case rememberForeground = "选择前台并记住"
        case rememberExternal = "选择外部并记住"
        case automaticForeground = "按偏好选择前台"
        case automaticExternal = "按偏好选择外部"
        case refreshReady = "重新核对完成 · 原规则已就绪"
        case targetChanged = "复核失败 · 前台应用已变化"
        case instanceChanged = "复核失败 · 应用进程或签名变化"
        case inputChanged = "复核失败 · 输入源已变化"
        case permissionChanged = "复核失败 · 辅助功能或输入监控权限不可用"
        case protectedInput = "复核失败 · 安全输入已开启"
        case competingRouter = "复核失败 · 其他路由正在运行"
        case overlayChanged = "复核失败 · 覆盖层变化或不可读"
        case menuUnavailable = "复核失败 · 无法读取菜单"
        case menuIncomplete = "复核失败 · 菜单扫描不完整"
        case menuMissing = "复核失败 · 未找到启用的同键菜单"
        case menuAmbiguous = "复核失败 · 同键菜单不唯一"
        case menuChanged = "复核失败 · 菜单命令身份变化"
        case menuUnpressable = "复核失败 · 菜单不支持执行"
        case menuVerified = "菜单命令唯一且可执行"
        case contextVerified = "已核对权限、身份、输入源和窗口"
        case duplicateReceipt = "中断 · 同一按放收到重复通知"
        case copyFailed = "中断 · 无法暂存目标通知"
        case mergedPress = "合并同一快捷键连按 · 保留当前路由"
        case held = "已暂存目标通知"
        case incomplete = "中断 · 按放或目标通知不完整"
        case context = "中断 · 上下文已变或被其他输入打断"
        case preflight = "中断 · 选择前复核失败"
        case preDispatch = "中断 · 选择后窗口或上下文复核失败"
        case panel = "选择器已显示"
        case automatic = "使用已保存的偏好"
        case cancelled = "已取消"
        case accepted = "目标已接受"
        case unknown = "已发送 · 无回执，请核对目标"
        case refreshing = "本次未派发 · 重新核对窗口和菜单"
        case ticketRejected = "派发复核失败 · 选择已失效或取消"
        case contextRejected = "派发复核失败 · 目标身份、权限或上下文变化"
        case windowsChanged = "派发复核失败 · 前台可见窗口变化或不可读"
        case checkingPeer = "外部派发前 · 复核前台窗口和菜单"
        case sourceRejected = "派发复核失败 · 输入源或系统绑定变化"
        case menuRejected = "前台复核失败 · 菜单缺失、不完整、不唯一或不可执行"
        case windowRejected = "前台复核失败 · 焦点窗口变化或不可读"
        case focusRejected = "前台复核失败 · 前台状态、安全输入或任务取消"
        case failed = "未派发 · 接管已停止"
        case preferenceSaved = "已保存用户选择，未添加成功记录"
        case preferenceFailed = "偏好保存失败，未重试"
        case unsaved = "目标已接受 · 未更新记录或偏好"
        case recovered = "检测到缺失的松键 · 已放行新按键"
        case disconnected = "监听中断 · 正在重新检查"

        static func choice(_ intent: SelectionIntent, automatic: Bool) -> Step {
            switch intent {
            case .once(.foreground): automatic ? .automaticForeground : .onceForeground
            case .once(.external): automatic ? .automaticExternal : .onceExternal
            case .remember(.foreground): .rememberForeground
            case .remember(.external): .rememberExternal
            case .cancel: .cancelled
            }
        }

        static func gate(sameApp: Bool, available: Bool, partial: Bool, window: Bool,
                         fresh: Bool, unique: Bool, blocked: Bool, preparing: Bool) -> Step {
            if blocked { return .blocked }
            if !sameApp { return .switching }
            if !available { return .reading }
            if partial { return .partial }
            if !window { return .window }
            if !fresh { return .stale }
            if !unique { return .command }
            return preparing ? .preparing : .unavailable
        }
    }

    struct Service: Codable, Equatable {
        let accessibility, inputMonitoring, secureInput, listenerActive: Bool
        let automaticRouting, paused, sessionAvailable, otherRouter, blocked: Bool
    }

    struct Event: Codable, Equatable {
        let elapsedMs: Int
        let stage: Step
        let service: Service?
        let attemptID: Int?
    }

    // Session-local sequencing only. The epoch prevents a late callback after
    // clearing diagnostics from joining a new press with the same number.
    struct Token {
        fileprivate let epoch: UUID
        fileprivate let id: Int
    }

    struct Route: Codable, Equatable {
        let attemptID: Int
        var choice, failure, result, preference, peerObservation: Step?
        var setupMs, choiceToResultMs: Int?
        var readyAgain = false
    }

    private struct Attempt {
        let started: Double
        var matched, chosen: Double?
        var route: Route

        mutating func observe(_ step: Step, at now: Double) {
            switch step {
            case .matched: matched = now
            case .panel, .automatic:
                route.setupMs = matched.map { Int(((now - $0) * 1000).rounded()) }
            case .onceForeground, .onceExternal, .rememberForeground, .rememberExternal,
                 .automaticForeground, .automaticExternal:
                route.choice = step
                chosen = now
            case .preferenceSaved, .preferenceFailed: route.preference = step
            case .peerActivated, .peerUnconfirmed, .peerInterrupted: route.peerObservation = step
            case .refreshReady: route.readyAgain = true
            case .ticketRejected, .contextRejected, .windowsChanged, .sourceRejected,
                 .menuRejected, .windowRejected, .focusRejected, .targetChanged, .instanceChanged,
                 .inputChanged, .permissionChanged, .protectedInput, .competingRouter, .overlayChanged,
                 .menuUnavailable, .menuIncomplete, .menuMissing, .menuAmbiguous, .menuChanged,
                 .menuUnpressable, .duplicateReceipt, .copyFailed, .preflight, .preDispatch:
                if route.failure == nil { route.failure = step }
            case .accepted, .unknown, .refreshing, .failed, .unsaved, .cancelled, .context, .incomplete:
                if step == .incomplete { route.failure = step }
                route.result = step
                route.choiceToResultMs = chosen.map { Int(((now - $0) * 1000).rounded()) }
            default: break
            }
        }
    }

    enum Phase: String, CaseIterable {
        case inputQueueReadOnly, inputQueueRouting, inputQueueScan
        case inputCallback, readyLookup, menuScan, windowSample, selectorSetup, automaticSetup
        case contextCheck, peerMenuCheck, localMenuAction, choiceToResult
    }

    struct Timing: Codable, Equatable {
        let count: Int
        let p95Microseconds, maxMicroseconds: Int
    }

    // A bounded ring per stage. No timestamps, app IDs or individual samples
    // are exported. Sorting happens only on explicit export.
    struct Measurements {
        private var values: [(time: Double, micros: Int)] = []
        private var cursor = 0

        mutating func append(_ micros: Int, at time: Double) {
            if values.count < RouteDiagnostics.timingCapacity {
                values.append((time,micros))
            } else {
                values[cursor] = (time,micros)
                cursor = (cursor + 1) % RouteDiagnostics.timingCapacity
            }
        }

        mutating func trim(before cutoff: Double) {
            guard values.contains(where: { $0.time <= cutoff }) else { return }
            values.removeAll { $0.time <= cutoff }
            values.sort { $0.time < $1.time }
            cursor = 0
        }

        func summary(at time: Double) -> Timing? {
            let sorted = values.filter { time - $0.time < Double(RouteDiagnostics.retentionMinutes * 60) }
                .map(\.micros).sorted()
            guard let max = sorted.last else { return nil }
            return Timing(count:sorted.count, p95Microseconds:sorted[(95 * sorted.count - 1) / 100],
                          maxMicroseconds:max)
        }
    }

    private var timings = [Phase:Measurements]()
    mutating func measure(_ phase: Phase, seconds: Double, at time: Double) {
        guard enabled, time >= began, seconds >= 0, seconds < 3600 else { return }
        timings[phase,default:Measurements()].append(Int((seconds * 1_000_000).rounded()),at:time)
    }

    struct Report: Codable, Equatable {
        let schemaVersion: Int
        let recordingEnabled: Bool
        let appVersion, build, macOS, chip, architecture: String
        let durationMs, omittedEvents: Int
        let initialService, currentService: Service
        let events: [Event]
        let timings: [String:Timing]
        let routes: [Route]

        func json() throws -> Data {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            return try encoder.encode(self)
        }

        private static var chipName: String {
            var size = 0
            guard sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0) == 0,
                  (1...256).contains(size) else { return "unknown" }
            var bytes = [UInt8](repeating: 0, count: size)
            guard sysctlbyname("machdep.cpu.brand_string", &bytes, &size, nil, 0) == 0 else { return "unknown" }
            let name = String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
            return name.hasPrefix("Apple ") || name.hasPrefix("Intel") ? name : "unknown"
        }

        fileprivate static func capture(enabled: Bool, duration: Int, omitted: Int, initial: Service, current: Service,
                                        events: [Event], timings: [String:Timing], routes: [Route]) -> Report {
            let info = Bundle.main.infoDictionary
            let os = ProcessInfo.processInfo.operatingSystemVersion
            #if arch(arm64)
            let arch = "arm64"
            #else
            let arch = "x86_64"
            #endif
            return Report(schemaVersion: 4, recordingEnabled: enabled,
                appVersion: info?["CFBundleShortVersionString"] as? String ?? "development",
                build: info?["CFBundleVersion"] as? String ?? "development",
                macOS: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
                chip: chipName, architecture: arch, durationMs: duration, omittedEvents: omitted,
                initialService: initial, currentService: current, events: events, timings: timings, routes: routes)
        }
    }

    // Never log plain typing, unbound Option characters or the identity of a key.
    static func isCandidate(_ key: Shortcut, known: Bool) -> Bool {
        known || key.area == .function || !key.modifiers.isDisjoint(with: [.command, .control]) ||
            (key.modifiers.contains(.option) && key.code == 49)
    }

    static func timeout(hasNotification: Bool, hasOverlay: Bool) -> Step {
        if hasOverlay { return hasNotification ? .timeout : .noReceiver }
        return hasNotification ? .noOverlay : .noSignal
    }

    static let capacity = 2048
    static let routeCapacity = 64
    static let timingCapacity = 128
    static let retentionMinutes = 20
    static let preference = "recordRecentRouteDiagnostics"

    static func enabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: preference) as? Bool ?? true
    }

    // Keep timestamps internal. The exported clock starts at the retained window.
    private struct Sample {
        let time: TimeInterval
        let stage: Step
        let service: Service?
        let attemptID: Int?
    }
    private var began: TimeInterval = 0
    private var initial: Service?
    private var latest: Service?
    private var samples = [Sample?](repeating: nil, count: capacity)
    private var head = 0
    private(set) var count = 0
    private var omitted = 0
    private let epoch = UUID()
    private var sequence = 0
    private var attempts: [Attempt] = []
    var enabled: Bool { initial != nil }
    var recentStages: [String] {
        (0..<min(8, count)).compactMap { offset in
            samples[(head + count - 1 - offset) % Self.capacity]?.stage.rawValue
        }
    }

    func feedbackFailure(at now: TimeInterval) -> (Int, String)? {
        guard enabled else { return nil }
        let recent = attempts.suffix(3)
        guard recent.count == 3, let last = recent.last,
              recent.allSatisfy({ $0.started >= now - 120 && $0.route.result != .cancelled &&
                  $0.route.result != .accepted && $0.route.failure != nil })
        else { return nil }
        return (last.route.attemptID, last.route.failure?.fingerprint ?? "other")
    }

    mutating func newAttempt() -> Token? {
        guard enabled else { return nil }
        sequence += 1
        return Token(epoch: epoch, id: sequence)
    }

    mutating func reset(at now: TimeInterval, service: Service, enabled: Bool) {
        self = RouteDiagnostics()
        guard enabled else { return }
        began = now
        initial = service
        latest = service
    }

    private mutating func removeOldest() {
        if let service = samples[head]?.service { initial = service }
        samples[head] = nil
        head = (head + 1) % Self.capacity
        count -= 1
        omitted += 1
    }

    private mutating func trim(at now: TimeInterval) {
        let cutoff = now - Double(Self.retentionMinutes * 60)
        while let first = samples[head], first.time <= cutoff { removeOldest() }
        while let first = attempts.first, first.started <= cutoff { attempts.removeFirst() }
        began = max(began, cutoff)
    }

    mutating func update(_ service: Service, at now: TimeInterval) {
        guard enabled else { return }
        trim(at: now)
        for key in Phase.allCases { timings[key]?.trim(before:now - Double(Self.retentionMinutes * 60)) }
        guard latest != service else { return }
        latest = service
        record(.serviceChanged, at: now)
    }

    mutating func record(_ step: Step, at now: TimeInterval, attempt: Token? = nil) {
        guard enabled, now >= began, attempt == nil || attempt?.epoch == epoch else { return }
        trim(at: now)
        if step == .ready, count > 0, samples[(head + count - 1) % Self.capacity]?.stage == .ready { return }
        if let id = attempt?.id {
            if step == .started {
                if attempts.count == Self.routeCapacity { attempts.removeFirst() }
                attempts.append(Attempt(started: now, route: Route(attemptID: id)))
            } else if let index = attempts.lastIndex(where: { $0.route.attemptID == id }) {
                attempts[index].observe(step, at: now)
            }
        }
        if count == Self.capacity {
            began = max(began, samples[head]?.time ?? began)
            removeOldest()
        }
        samples[(head + count) % Self.capacity] = Sample(time: now, stage: step,
            service: step == .serviceChanged ? latest : nil, attemptID: attempt?.id)
        count += 1
    }

    mutating func report(at now: TimeInterval, current: Service) -> Report {
        update(current, at: now)
        let events = (0..<count).compactMap { samples[(head + $0) % Self.capacity] }.map {
            Event(elapsedMs: Int(($0.time - began) * 1000), stage: $0.stage, service: $0.service, attemptID: $0.attemptID)
        }
        return Report.capture(enabled: enabled, duration: enabled ? Int(max(0, now - began) * 1000) : 0,
                              omitted: omitted, initial: initial ?? current, current: current, events: events,
                              timings: Dictionary(uniqueKeysWithValues: timings.compactMap { phase, samples in
                                  samples.summary(at:now).map { (phase.rawValue, $0) }
                              }), routes: attempts.map(\.route))
    }
}
