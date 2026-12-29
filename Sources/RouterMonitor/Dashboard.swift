import AppKit
import Carbon
import ServiceManagement
import IOKit
import class RouterCore.Router
import struct RouterCore.Binding
import struct RouterCore.RuleBook
import struct RouterCore.Rule
import struct RouterCore.HistorySettings
import struct RouterCore.Shortcut
import enum RouterCore.RuleEdit
import enum RouterCore.ConflictID
import RouterDiscovery
import Observation

struct Installed: Identifiable, Sendable {
    let id: String
    let name: String
    let url: URL

    // Preserve the catalog's localized order within each group.
    static func runningFirst(_ apps: [Installed], running: Set<String>) -> [Installed] {
        apps.filter { running.contains($0.id) } + apps.filter { !running.contains($0.id) }
    }

    static func catalog(_ running: [URL]) -> [Installed] {
        let fm = FileManager.default
        var apps: [String:Installed] = [:]
        func add(_ url: URL) {
            guard let b = Bundle(url: url), let id = b.bundleIdentifier, apps[id] == nil,
                  b.object(forInfoDictionaryKey: "LSBackgroundOnly") as? Bool != true else { return }
            apps[id] = Installed(id: id, name: (fm.displayName(atPath: url.path) as NSString).deletingPathExtension, url: url)
        }
        running.forEach(add)
        for path in ["/Applications","/System/Applications","/System/Library/CoreServices/Applications",
                     NSHomeDirectory() + "/Applications"] {
            guard let walker = fm.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: nil,
                                             options: [.skipsHiddenFiles,.skipsPackageDescendants]) else { continue }
            for case let url as URL in walker where url.pathExtension == "app" { add(url) }
        }
        return apps.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

enum Screen: String, CaseIterable {
    case home = "首页", apps = "应用快捷键", function = "功能键", history = "路由记录", settings = "设置"
    var icon: String {
        switch self {
        case .home: "house"
        case .apps: "square.grid.2x2"
        case .function: "keyboard"
        case .history: "clock.arrow.circlepath"
        case .settings: "gearshape"
        }
    }
}

struct CandidateRow: Identifiable {
    let app: String
    let command: Command
    let other: String
    var id: String { app + "|" + command.title + "|" + String(command.shortcut.hashValue) }
}

@MainActor @Observable
final class Dashboard {
    let engine: Router?
    var screen: Screen = .home {
        didSet { if screen != .function { events.removeAll() } }
    }
    let permissions = PermissionGuide()
    var verified: (description: String, time: Date)?
    var lab = ShortcutLab()
    var listenerAvailable = false
    var labAvailable: Bool { listenerAvailable && !layout.id.isEmpty }

    func startLab(at now: Double, readLayout: () -> Layout? = { Keyboard.layout() }) {
        guard labAvailable else { return }
        // The input source may have changed while the dashboard was in front.
        let previous = layout.id
        updateLayout(readLayout())
        guard labAvailable else { return }
        if previous == layout.id { refreshLaunchers() }
        lab.start(at: now)
    }
    var visible = false {
        didSet { if !visible { invalidateLaunchers() } }
    }
    let updates = SoftwareUpdate()
    var book = RuleBook()
    var apps = [Installed]()
    var catalogs: [String:MenuResult] = [:]
    struct ReadInfo {
        enum Source: String {
            case checkup = "体检", foreground = "前台更新", detail = "详情读取"
        }
        let time: Date
        let source: Source
        let change: String?
        init(_ source: Source, at time: Date, previous: MenuResult?, current: MenuResult) {
            self.time = time
            self.source = source
            guard let old = previous, old.available, current.available,
                  old.commands.count != current.commands.count || old.disabled.count != current.disabled.count
            else { change = nil; return }
            change = "可用 \(old.commands.count) → \(current.commands.count)　不可用 \(old.disabled.count) → \(current.disabled.count)"
        }
        var label: String {
            source.rawValue + " · " + time.formatted(date: Calendar.current.isDateInToday(time) ? .omitted : .numeric, time: .standard)
        }
    }
    var reads: [String:ReadInfo] = [:]
    func updateCatalog(_ id: String, result: MenuResult, source: ReadInfo.Source, at time: Date = Date()) {
        if let previous = reads[id], previous.time > time { return }
        reads[id] = ReadInfo(source, at: time, previous: catalogs[id], current: result)
        catalogs[id] = result
    }
    var layout = Keyboard.layout() ?? Layout(id: "", labels: [:]) {
        didSet {
            guard oldValue.id != layout.id else { return }
            if layout.id.isEmpty { lab.layoutUnavailable() }
            cancelScan()
            customKeys.removeAll()
            catalogs.removeAll()
            reads.removeAll()
            refreshLaunchers()
        }
    }

    // Publish failed reads, but never treat a focus-change cache reset as a failed read.
    func updateLayout(_ current: Layout?) {
        let next = current ?? Layout(id: "", labels: [:])
        guard layout.id != next.id else { return }
        layout = next
        systems = next.id.isEmpty ? [] : next.systemBindings()
    }
    var systems = [SystemBinding]()
    var running = Set<String>() {
        didSet {
            let changed = oldValue.symmetricDifference(running)
            if Launcher.allCases.contains(where: { changed.contains($0.rawValue) }) { refreshLaunchers() }
        }
    }
    private(set) var launcherMatches = [LauncherMatch]()
    @ObservationIgnored private var launcherScan: Task<Void, Never>?
    var customKeys = [String:Set<Shortcut>]()
    var current = ""
    var recentBinding: Binding?
    // A single volatile status, independent of the saved history.
    var lastCheck: (detail: VerificationNotice, time: Date)?
    struct Review {
        let attempt: UInt64
        let expires: TimeInterval
        let confirm: @MainActor () -> Bool
    }
    var review: Review?
    var canReview: Bool {
        guard let review, let check = lastCheck else { return false }
        return review.attempt == check.detail.attempt && check.detail.result == .review
    }

    func expireReview(at time: TimeInterval) {
        guard let review, time >= review.expires else { return }
        if canReview { lastCheck?.detail.result = .notified }
        self.review = nil
    }

    func confirmResponse(_ attempt: UInt64, at time: TimeInterval) {
        expireReview(at: time)
        guard canReview, let review, review.attempt == attempt else { return }
        self.review = nil
        let started = review.confirm()
        lastCheck?.detail.result = started ? .saving : .unavailable
    }
    var lastDelivery: (binding: Binding, text: String, time: Date)?
    var detail: String?
    var filter = ""
    var logSearch = ""
    var search = ""
    var onlyConflicts = false
    var loading = Set<String>()
    var progress: Double?
    var checked: Date?
    var partialCount: Int { catalogs.filter { running.contains($0.key) && $0.value.partial }.count }
    var missingCount: Int { catalogs.filter { running.contains($0.key) && !$0.value.available }.count }
    var error = ""
    var ax = false
    var listen = false
    var active = false
    var paused = false
    var other = false
    var status = ""
    var verification: (status: String, message: String, routing: Bool) {
        if other { return ("其他实例正在接管", "请先退出其他接管快捷键的实例。", false) }
        if paused { return ("已暂停", "恢复服务后再检测快捷键。", false) }
        if status == "已保护" { return (status, "当前处于受保护状态，快捷键监听已暂停。", false) }
        if !ax || !listen { return ("需要授权", "点按「权限引导」，按步骤开启所需权限。", false) }
        if !listenerAvailable {
            return ("仅读菜单", "键盘监听尚未恢复，目前只能读取菜单，无法检测实际按键。", false)
        }
        if layout.id.isEmpty {
            return ("布局不可用", "暂时无法读取键盘布局，正在重试。也可以尝试切换输入法。", false)
        }
        if status == "接管已停止" { return (status, "请在侧栏关闭再开启自动路由。", false) }
        if !active { return ("只读观察中", "当前只核对实际按键和响应，不会改变快捷键行为。", false) }
        return ("自动路由已开启", "照常使用快捷键，确认冲突后会自动接入路由。", true)
    }
    var tracing = false
    var feedbackPrompt = FeedbackPrompt()
    var traceCount = 0
    var recentStages: [String] = []
    var report: DiagnosticDocument?
    var diagnosticReport: () -> RouteDiagnostics.Report? = { nil }
    var configureTrace: (Bool) -> Void = { _ in }

    func exportDiagnostics(notice: FeedbackPrompt.Kind? = nil) {
        guard report == nil else { return }
        guard let snapshot = diagnosticReport(), let document = try? DiagnosticDocument(snapshot, notice: notice) else {
            error = "无法生成诊断报告，请重试。"
            return
        }
        report = document
    }
    var login = SMAppService.mainApp.status
    var hints = UserDefaults.standard.object(forKey: "betaHints") as? Bool ?? true {
        didSet { UserDefaults.standard.set(hints, forKey:"betaHints") }
    }
    var toggle: () -> Void = {}
    var pause: () -> Void = {}
    var edited: () -> Void = {}
    var preview: (Binding) -> Void = { _ in }
    struct FunctionSample: Identifiable {
        let id = UUID()
        let app: String
        let label: String
        let key: Shortcut?
    }
    var events = [FunctionSample]()
    var topRow = FunctionLayer.hardware()
    @ObservationIgnored private var scan: Task<Void,Never>?
    @ObservationIgnored private var iconCache = [String:NSImage]()
    @ObservationIgnored private let inspector = MenuReader()

    init(_ router: Router?) {
        engine = router
        systems = layout.systemBindings()
        if router == nil { error = "规则文件无法读取。已保留原文件，自动路由未启用。" }
    }

    func reload() {
        guard let engine else { return }
        Task { book = await engine.book }
    }
    func edit(_ binding: Binding, _ change: RuleEdit) {
        write { try await $0.edit(binding, change) }
    }
    func history(enabled: Bool? = nil, limit: HistorySettings.Limit? = nil, confirm: Bool = false) {
        var options = book.settings
        if let enabled { options.enabled = enabled }
        if let limit { options.limit = limit }
        let saved = options
        write { try await $0.configureHistory(saved, confirmRemoval: confirm) }
    }
    func write(_ operation: @escaping (Router) async throws -> Void) {
        guard let engine else { return }
        Task {
            do { try await operation(engine); book = await engine.book; edited() }
            catch { self.error = "保存失败，请检查规则文件是否被其他进程修改。" }
        }
    }
    func setLogin(_ on: Bool) {
        Task {
            do {
                if on { try SMAppService.mainApp.register() }
                else { try await SMAppService.mainApp.unregister() }
            } catch { self.error = "无法更新登录项，请在系统设置中检查。" }
            login = SMAppService.mainApp.status
            if login == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        }
    }

    private func invalidateLaunchers() {
        launcherScan?.cancel()
        launcherScan = nil
        launcherMatches = []
    }

    // Use all running bundle IDs, including menu bar apps omitted from the AX scan.
    @discardableResult
    func refreshLaunchers(
        read: @escaping @Sendable (Launcher) -> Data? = { $0.settings() }
    ) -> Task<Void, Never>? {
        // The lab can capture a key before the background preference read finishes.
        invalidateLaunchers()
        guard visible, !layout.id.isEmpty, Launcher.active(in: running).count >= 2 else { return nil }
        let snapshot = layout
        let active = running
        launcherScan = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let matches = await Task.detached(priority: .utility) {
                LauncherMatch.scan(running: active, layout: snapshot, read: read)
            }.value
            guard !Task.isCancelled else { return }
            self?.launcherMatches = matches
        }
        return launcherScan
    }

    func refreshApps() {
        refreshLaunchers()
        let urls = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != getpid()
        }.compactMap(\.bundleURL)
        Task {
            let list = await Task.detached(priority: .utility) { Installed.catalog(urls) }.value
            apps = list
        }
    }

    func inspect(_ id: String, launch: Bool = false) {
        guard ax, !loading.contains(id) else { return }
        loading.insert(id)
        Task {
            defer { loading.remove(id) }
            var app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first
            if app == nil, launch, let entry = apps.first(where: { $0.id == id }) {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = false
                do { app = try await NSWorkspace.shared.openApplication(at: entry.url, configuration: config) }
                catch { self.error = "未能启动所选应用"; return }
            }
            guard let app, !app.isTerminated else { return }
            let snapshot = layout
            for attempt in 0..<(launch ? 8 : 1) {
                if attempt > 0 { try? await Task.sleep(for: .milliseconds(700)) }
                let started = Date()
                let result = await inspector.scan(app.processIdentifier, layout: snapshot)
                guard !app.isTerminated, snapshot.id == layout.id else { return }
                if result.available || attempt == 7 || !launch { updateCatalog(id, result: result, source: .detail, at: started); break }
            }
        }
    }

    func checkup() {
        guard scan == nil, ax else { return }
        refreshApps()
        systems = layout.systemBindings()
        let work = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != getpid() && $0.bundleIdentifier != nil
        }
        let before = layout
        progress = 0
        scan = Task {
            defer { progress = nil; scan = nil }
            let scanner = MenuReader()
            var found = [String:(MenuResult, Date)]()
            let bundles = Set(work.compactMap(\.bundleIdentifier))
            let preferences = await Task.detached(priority:.utility) {
                var result = [String:Set<Shortcut>]()
                for id in bundles {
                    let keys = ShortcutForecast.read(id,layout:before)
                    if !keys.isEmpty { result[id] = keys }
                }
                return result
            }.value
            for (i, app) in work.enumerated() {
                guard !Task.isCancelled, ax, before.id == layout.id else { return }
                if let id = app.bundleIdentifier, !app.isTerminated {
                    var result = await scanner.scan(app.processIdentifier, layout: before)
                    if result.partial && !Task.isCancelled && !app.isTerminated {
                        let retry = await scanner.scan(app.processIdentifier, layout: before)
                        if retry.available && (!retry.partial || retry.commands.count > result.commands.count) {
                            result = retry
                        }
                    }
                    found[id] = (result, Date())
                }
                progress = Double(i + 1) / Double(work.count)
            }
            guard !Task.isCancelled, ax, before.id == layout.id else { return }
            for (id, entry) in found {
                updateCatalog(id, result: entry.0, source: .checkup, at: entry.1)
            }
            customKeys = preferences
            checked = Date()
        }
    }

    func cancelScan() { scan?.cancel() }
    func name(_ id: String?) -> String {
        guard let id else { return "macOS" }
        if let app = apps.first(where: { $0.id == id }) { return app.name }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:id) {
            return (FileManager.default.displayName(atPath:url.path) as NSString).deletingPathExtension
        }
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.localizedName ??
            String(id.split(separator: ".").last ?? "应用")
    }
    func image(_ id: String?) -> NSImage {
        guard let id else { return NSImage(systemSymbolName: "globe", accessibilityDescription: "macOS")! }
        if let image = iconCache[id] { return image }
        guard let url = apps.first(where: { $0.id == id })?.url ??
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return NSWorkspace.shared.icon(forFile: "/Applications") }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        iconCache[id] = icon
        return icon
    }
    func action(_ binding: Binding) -> String {
        if binding.external.observationOnly { return "仅保留记录" }
        if binding.localCommandID == "menu.findAction" { return "查找操作" }
        return catalogs[binding.key.scope.app.bundle]?.commands.first {
            RouteIdentity.matches(binding, $0)
        }?.title ?? ""
    }
    func external(_ b: Binding) -> String { name(b.external.ownerBundle) }
    func caps(_ key: Shortcut) -> [String] { layout.caps(key) }
    func rule(_ id: String, _ command: Command) -> Rule? {
        book.rules.first { $0.binding.key.scope.app.bundle == id && RouteIdentity.matches($0.binding, command) }
    }
    // Show a single preference per pair. Prefer the current menu's label;
    // never use this display choice as evidence for dispatch.
    var routable: [Rule] {
        var result: [Rule] = []
        var positions: [ConflictID: Int] = [:]
        func score(_ rule: Rule) -> Int {
            (rule.enabled ? 4 : 0) + (action(rule.binding).isEmpty ? 0 : 2) +
                (rule.binding.key.shortcut.layoutID == layout.id ? 1 : 0)
        }
        for rule in book.rules where !rule.binding.external.observationOnly {
            let id = rule.binding.conflictID
            if let index = positions[id] {
                if score(rule) > score(result[index]) { result[index] = rule }
            } else {
                positions[id] = result.count
                result.append(rule)
            }
        }
        return result
    }
    func hasMixedPreferences(_ rule: Rule) -> Bool {
        let id = rule.binding.conflictID
        return book.rules.contains {
            $0.binding.conflictID == id && $0.policy != rule.policy
        }
    }
    var retained: [Rule] { book.rules.filter { $0.binding.external.observationOnly } }
    var focusedShortcut: (label: String, rule: Rule?) {
        let possible = routable.filter { $0.binding.key.scope.app.bundle == current }
        if let rule = possible.first(where: { $0.binding.conflictID == recentBinding?.conflictID }) {
            return ("最近路由", rule)
        }
        let last = book.history.first { $0.binding.key.scope.app.bundle == current }
        if let rule = possible.first(where: { $0.binding.conflictID == last?.binding.conflictID }) {
            return ("最近使用", rule)
        }
        return possible.count == 1 ? ("已有规则",possible.first) : ("当前热键",nil)
    }
    func knownReceiver(_ key: Shortcut, excluding app: String) -> String? {
        let owners = Set(book.rules.filter { $0.enabled && !$0.binding.external.observationOnly }.compactMap { $0.binding.key.shortcut == key ? $0.binding.external.ownerBundle : nil }).intersection(running).subtracting([app])
        return owners.isEmpty ? nil : owners.sorted().map { name($0) }.joined(separator: " / ")
    }
    var forecast: ShortcutForecast {
        ShortcutForecast(running:running,catalogs:catalogs)
    }

    func prediction(_ command: Command, in id: String, using forecast: ShortcutForecast) -> String? {
        var matches = [String]()
        if let known = knownReceiver(command.shortcut, excluding: id) { matches.append(known) }
        // Shared system actions are not independent commands of every running app.
        // An independent global receiver can still compete for the same key.
        let standard = catalogs[id]?.isSystemMenu(command) ?? command.isStandardMacAction
        if !standard {
            let hits = systems.filter { $0.shortcut == command.shortcut }
            if !hits.isEmpty {
                matches.append(hits.map(\.label).joined(separator: " / "))
            } else if forecast.appleKeys.contains(command.shortcut) {
                matches.append("macOS 菜单")
            }
        }
        return matches.isEmpty ? nil : matches.joined(separator:" · ")
    }

    struct ShortcutRow {
        enum Status: String { case available = "可用", unavailable = "不可用", sameKey = "同键" }
        let command: Command
        let status: Status
        let detail: String?
    }

    func shortcutRows(_ id: String, data: MenuResult?) -> [ShortcutRow] {
        guard let data, data.available else { return [] }
        let index = forecast
        func row(_ command: Command, enabled: Bool) -> ShortcutRow? {
            let saved = rule(id, command)
            let match = prediction(command, in: id, using: index)
            let global = match != nil
            guard !onlyConflicts || global else { return nil }
            guard search.isEmpty || command.title.localizedCaseInsensitiveContains(search) ||
                layout.display(command.shortcut).localizedCaseInsensitiveContains(search) else { return nil }
            let note = saved.map { $0.enabled ? "已有规则" : "已停用" } ??
                (data.isSystemMenu(command) ? "macOS 通用菜单" :
                    (customKeys[id]?.contains(command.shortcut) == true ? "自定义菜单" : nil))
            let labels = [note, match].compactMap { $0 }
            return ShortcutRow(command: command, status: !enabled ? .unavailable : global ? .sameKey : .available,
                               detail: labels.isEmpty ? nil : labels.joined(separator: " · "))
        }
        return data.commands.compactMap { row($0, enabled: true) } +
            data.disabled.compactMap { row($0, enabled: false) }
    }

    var candidates: [CandidateRow] {
        let index = forecast
        var rows = [CandidateRow]()
        var seen = Set<String>()
        for (id, result) in catalogs where running.contains(id) && result.available {
            for command in result.commands {
                guard rule(id,command) == nil, let other = prediction(command,in:id,using:index) else { continue }
                let row = CandidateRow(app: id, command: command, other: other)
                if seen.insert(row.id).inserted { rows.append(row) }
            }
        }
        return rows.sorted { ($0.app, $0.command.title) < ($1.app, $1.command.title) }
    }
    func selectApp(_ id: String) {
        screen = .apps
        detail = id
        search = ""
        onlyConflicts = false
        inspect(id)
    }
}

extension SystemBinding {
    var label: String {
        switch id {
        case 60,61: "切换输入源"
        case 32: "调度中心"
        case 33: "应用程序窗口"
        case 36: "显示桌面"
        case 64: "聚焦搜索"
        case 28,29,30,31: "系统截图"
        default: "系统快捷键 #\(id)"
        }
    }
}
