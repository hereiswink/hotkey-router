import SwiftUI
import RouterCore
import RouterDesign
import ServiceManagement
import UniformTypeIdentifiers

struct RecordLine: View {
    let model: Dashboard
    let record: RouteRecord
    var body: some View {
        let b = record.binding
        let local = record.destination == .foreground
        let target = local ? b.key.scope.app.bundle : b.external.ownerBundle
        let action = local ? model.action(b) : b.external.label
        let keys = model.caps(b.key.shortcut)
        let name = Text(model.name(target)).font(.system(size:HR.FontSize.navigation,weight:.semibold))
            .lineLimit(1).help(model.name(target))
        let detail = Text(action).lineLimit(1).help(action)
        let stamp = HStack(spacing: HR.Space.inline) {
            Text(record.automatic ? "自动" : "手动")
            Text(record.date,style:.time).monospacedDigit()
        }.fixedSize().meta()
        HStack(spacing: HR.Space.group) {
            AppBadge(model:model,id:target,size:HR.Icon.history)
            if keys.count >= 5 {
                VStack(alignment:.leading, spacing:5) {
                    HStack { name; Spacer(minLength:0); stamp }
                    HStack {
                        if !action.isEmpty { detail.meta() }
                        Spacer(minLength:0)
                        Keycaps(keys)
                    }
                }
            } else {
                VStack(alignment:.leading,spacing:5) {
                    name
                    HStack(spacing:HR.Space.inline) {
                        if !action.isEmpty { detail; Text("·") }
                        stamp
                    }.meta()
                }
                Spacer(minLength:0)
                Keycaps(keys)
            }
        }.frame(height:HR.Control.listRow)
    }
}

private struct DispatchEntry: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.panel) private var panel
    let model: Dashboard
    let record: RouteRecord
    var body: some View {
        let binding = record.binding
        let source = binding.key.scope.app.bundle
        let local = record.destination == .foreground
        let target = local ? source : binding.external.ownerBundle
        let action = local ? model.action(binding) : binding.external.label
        HStack(spacing:12) {
            Text(record.date.formatted(date:.omitted,time:.shortened))
                .monospacedDigit().meta().frame(width:72,alignment:.leading)
            VStack(alignment:.leading,spacing:5) {
                Text(model.name(source)).lineLimit(1).help(model.name(source))
                Keycaps(model.caps(binding.key.shortcut))
            }.frame(maxWidth:.infinity,alignment:.leading)
            Image(systemName:"arrow.right").foregroundStyle(.tertiary)
            AppBadge(model:model,id:target,size:HR.Icon.history)
            VStack(alignment:.leading,spacing:4) {
                Text(model.name(target)).font(.system(size:HR.FontSize.navigation,weight:.semibold)).lineLimit(1).help(model.name(target))
                if !action.isEmpty { Text(action).meta().lineLimit(1).help(action) }
            }.frame(maxWidth:.infinity,alignment:.leading)
            let tone = record.automatic ? (scheme == .dark ? HR.Color.readyDark : HR.Color.readyLight) : Color.secondary
            Text(record.automatic ? "自动" : "手动")
                .font(.system(size: HR.FontSize.caption, weight: .medium)).foregroundStyle(tone)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(tone.opacity(0.09), in: .rect(cornerRadius: HR.Radius.key))
        }.padding(.vertical,panel.height(12))
    }
}

struct HistoryView: View {
    @Environment(\.panel) private var panel
    @Bindable var model: Dashboard
    @State private var floating = false
    @State private var time = 0
    @State private var kind = 0
    var body: some View {
        let rows = model.book.history.filter { record in
            let b = record.binding
            let search = [model.action(b),model.external(b),model.name(b.key.scope.app.bundle),
                          model.layout.display(b.key.shortcut),b.external.label].joined(separator:" ")
            return (model.logSearch.isEmpty || search.localizedCaseInsensitiveContains(model.logSearch))
                && (kind == 0 || (kind == 2) == record.automatic)
                && (time == 0 || (time == 1 ? Calendar.current.isDateInToday(record.date) : record.date >= Date.now.addingTimeInterval(-604800)))
        }
        let groups = Dictionary(grouping:rows) { Calendar.current.startOfDay(for:$0.date) }
        VStack(alignment:.leading,spacing:16) {
            HStack { Text("路由记录").pageTitle();Spacer();Text("\(rows.count) 条 · 仅记录收到接受回执的操作").meta();Button("历史浮窗") { floating.toggle() }.secondaryButton()
                    .popover(isPresented: $floating, arrowEdge: .bottom) {
                        HistoryPopover(model: model, openPanel: { floating = false }, preview: { binding in
                            floating = false
                            model.preview(binding)
                        }, close: { floating = false })
                        .environment(\.panel, PanelMetrics()).environment(\.keyMetrics, KeyMetrics())
                    } }
            let search = PanelSearch(prompt: "搜索应用、动作或按键", text: $model.logSearch)
            let filters = HStack(spacing: HR.Space.small) {
                PanelSegments(title: "日期", choices: [(0, "全部"), (1, "今天"), (2, "近 7 天")], selection: $time)
                    .frame(width: max(190, panel.width(190)))
                PanelSegments(title: "方式", choices: [(0, "全部"), (1, "手动"), (2, "自动")], selection: $kind)
                    .frame(width: panel.width(160))
                Button("重置") { model.logSearch = ""; time = 0; kind = 0 }.quietButton().fixedSize()
            }
            if panel.compact {
                search
                filters
            } else {
                HStack(spacing: HR.Space.small) { search; filters }
            }
            ScrollView {
                LazyVStack(alignment:.leading,spacing:HR.Space.section) {
                    ForEach(groups.keys.sorted(by:>),id:\.self) { date in
                        Text(Calendar.current.isDateInToday(date) ? "今天":date.formatted(date:.abbreviated,time:.omitted)).sectionTitle()
                        VStack(spacing:0) {
                            ForEach(Array((groups[date] ?? []).enumerated()),id:\.offset) { i,record in
                                if i > 0 { Divider() }
                                DispatchEntry(model:model,record:record)
                            }
                        }.padding(.horizontal,16).surface(0)
                    }
                    if rows.isEmpty {
                        Group {
                            if !model.book.history.isEmpty {
                                ContentUnavailableView("没有匹配的记录", systemImage: "magnifyingglass",
                                                       description: Text("试试其他关键词，或点按「重置」清除筛选。"))
                            } else {
                                ContentUnavailableView(model.book.settings.enabled ? "暂无路由记录" : "记录已暂停",
                                                       systemImage: "clock.arrow.circlepath",
                                                       description: Text(model.book.settings.enabled ? "收到应用回执后，记录会显示在这里。" : "可在设置中恢复保存。"))
                            }
                        }.frame(maxWidth: .infinity, minHeight: 200)
                    }
                }
            }
        }.padding(panel.page)
    }
}

struct HistoryPopover: View {
    @Environment(\.colorScheme) private var scheme
    private var ink: Color { RouterTheme.emphasis(scheme) }
    let model: Dashboard
    let openPanel: () -> Void
    let preview: (RouterCore.Binding) -> Void
    let close: () -> Void
    var body: some View {
        let focus = model.focusedShortcut
        let rule = focus.rule
        VStack(alignment:.leading,spacing:0) {
            if let notice = model.feedbackPrompt.notice {
                HStack {
                    Text(notice.kind.rawValue).font(.callout)
                    Spacer()
                    Button("查看并反馈") {
                        openPanel()
                        model.exportDiagnostics(notice: notice.kind)
                        if model.report != nil { model.feedbackPrompt.dismiss(at: Date(), defaults: .standard) }
                    }
                    Button("忽略") { model.feedbackPrompt.dismiss(at: Date(), defaults: .standard) }
                }.frame(height: 44)
            }
            HStack(spacing: HR.Space.small) {
                Image(systemName:"clock.arrow.circlepath").font(.system(size:16,weight:.medium))
                    .foregroundStyle(ink).frame(width:28,height:28)
                    .background(Color.primary.opacity(0.05),in:RoundedRectangle(cornerRadius:HR.Radius.button))
                Text("路由历史").font(.system(size:HR.FontSize.section,weight:.semibold))
                if !model.book.history.isEmpty {
                    Text("\(model.book.history.count) 条").monospacedDigit().meta()
                }
                Spacer()
                Button {
                    close()
                    model.pause()
                } label: {
                    Label(model.paused ? "恢复" : "暂停", systemImage:model.paused ? "play.fill" : "pause.fill")
                        .font(.system(size:12,weight:.medium)).fixedSize()
                        .foregroundStyle(ink).padding(.horizontal,9).frame(height:26)
                        .background(Color.primary.opacity(0.05),in:.rect(cornerRadius:HR.Radius.segment))
                }.rowButton()
                    .accessibilityLabel(model.paused ? "恢复服务" : "暂停服务")
                    .help("暂停或恢复服务（⌥ 点按菜单栏图标）")
                Button(action:close) {
                    Image(systemName:"xmark").font(.system(size:12,weight:.medium))
                        .foregroundStyle(.secondary).frame(width:26,height:26)
                        .background(.primary.opacity(0.06),in:Circle())
                }.rowButton().accessibilityLabel("关闭路由历史").help("关闭 (Esc)")
            }.padding(.bottom,HR.Space.section)
            if let check = model.lastCheck {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(check.detail.heading).fontWeight(.semibold).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(check.time, style: .time).monospacedDigit().meta()
                    }
                    HStack {
                        Text(model.name(check.detail.front) + " ↔ " + model.name(check.detail.peer))
                            .lineLimit(1).truncationMode(.middle).meta()
                        Spacer(minLength:0)
                        Keycaps(check.detail.keys)
                    }
                    Text(model.canReview ? "仅在看到接收应用响应后确认。本次不执行任何操作。" : CheckFeedback.hint(check.detail))
                        .font(.caption).fixedSize(horizontal: false, vertical: true)
                }.padding(14).frame(maxWidth:.infinity, minHeight:104,alignment:.leading)
                    .background(accent.opacity(0.06),in:RoundedRectangle(cornerRadius:HR.Radius.track))
                    .accessibilityElement(children: .combine)
                if model.canReview {
                    Button("确认 " + model.name(check.detail.peer) + " 已响应，下次询问") {
                        model.confirmResponse(check.detail.attempt, at: ProcessInfo.processInfo.systemUptime)
                    }.routerButton(RouterAction(prominent:true, expanded:true)).padding(.top,10)
                }
            } else if let delivery = model.lastDelivery {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(delivery.time, style: .time)
                        Text(model.name(delivery.binding.key.scope.app.bundle)).lineLimit(1)
                        Spacer()
                        Keycaps(model.caps(delivery.binding.key.shortcut))
                    }.meta()
                    Text(delivery.text).font(.caption).fixedSize(horizontal: false, vertical: true)
                }.padding(14).frame(maxWidth:.infinity,minHeight:84,alignment:.leading)
                    .background(accent.opacity(0.06),in:RoundedRectangle(cornerRadius:HR.Radius.track))
                    .accessibilityElement(children: .combine)
            }
            if model.book.history.isEmpty {
                if model.lastCheck == nil && model.lastDelivery == nil {
                    VStack(spacing:6) {
                        Text(model.book.settings.enabled ? "暂无路由记录" : "记录已暂停").fontWeight(.medium)
                        Text(model.book.settings.enabled ? "收到应用回执后，记录会显示在这里。" : "可在设置中恢复保存。").meta()
                    }.frame(maxWidth:.infinity).frame(height:88)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing:0) {
                        ForEach(Array(model.book.history.enumerated()),id:\.offset) { _,record in
                            RecordLine(model:model,record:record)
                        }
                    }
                }
            }
            Spacer(minLength:0)
            Divider().padding(.bottom,HR.Space.section)
            HStack(spacing:8) {
                if !model.current.isEmpty { AppBadge(model:model,id:model.current,size:30) }
                VStack(alignment:.leading,spacing:2) {
                    Text("最近前台").meta()
                    Text(model.current.isEmpty ? "未读取":model.name(model.current)).lineLimit(1).fontWeight(.semibold)
                }
                Spacer(minLength:0)
                if let rule {
                    Button { preview(rule.binding) } label: {
                        HStack(spacing:6) {
                            Text("预览").font(.system(size:HR.FontSize.caption,weight:.medium)).foregroundStyle(ink).fixedSize()
                            Keycaps(model.caps(rule.binding.key.shortcut),interactive:true)
                        }
                    }.rowButton().help(focus.label + " · 预览选择器，不派发")
                } else { Text("未定位热键").meta() }
            }.frame(height:38)
            if let rule { HistoryStrategy(model:model,rule:rule).padding(.top,HR.Space.section) }
            HStack(spacing:10) {
                Button {
                    openPanel()
                    model.exportDiagnostics()
                } label: {
                    Label("诊断与反馈", systemImage:"square.and.arrow.up")
                }.routerButton(RouterAction(expanded:true))
                Button(action: openPanel) {
                    Label("打开面板",systemImage:"macwindow")
                }.routerButton(RouterAction(prominent:!model.canReview, expanded:true))
            }.padding(.top,HR.Space.section)
        }.padding(HR.Space.history)
            .frame(width:HR.Window.historyWidth,height:Self.totalHeight(model))
            .tint(accent)
    }

    static func totalHeight(_ model: Dashboard) -> CGFloat {
        let count = model.book.history.count
        let feedback: CGFloat = model.lastCheck != nil ? 104 : model.lastDelivery == nil ? 0 : 84
        let base = feedback > 0 && count == 0 ? chrome : height(count)
        return base + feedback + (model.feedbackPrompt.notice == nil ? 0 : 44) + (model.canReview ? 44 : 0) + (model.focusedShortcut.rule == nil ? 0 : 48)
    }

    private static let chrome: CGFloat = 204
    static func height(_ count:Int) -> CGFloat {
        guard count > 0 else { return HR.Window.emptyHeight }
        return min(HR.Window.historyHeight, chrome + CGFloat(count) * HR.Control.listRow)
    }
}

// A transport receives only the reviewed bytes, never live events or application state.
struct DiagnosticDocument: FileDocument, Identifiable, Transferable {
    static var readableContentTypes: [UTType] { [.json] }
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { document in document.data }
            .suggestedFileName { $0.filename + ".json" }
    }
    let id = UUID()
    let data: Data
    var text: String { String(decoding: data, as: UTF8.self) }
    var filename: String { "HotkeyRouter-Diagnostics-" + String(id.uuidString.prefix(8)) }

    let summary: String
    let feedback: DiagnosticFeedback
    init(_ report: RouteDiagnostics.Report, notice: FeedbackPrompt.Kind? = nil) throws {
        feedback = DiagnosticFeedback(report, notice: notice)
        data = try report.json()
        if !report.recordingEnabled {
            summary = "后台记录已关闭。仅导出当前设备、权限和服务状态。"
        } else if report.events.isEmpty {
            summary = "暂无近期事件。包含设备、权限、服务状态及可用的耗时统计。"
        } else {
            var message = "最近 \(report.events.count) 条事件，\(report.routes.count) 次接管。"
            if report.omittedEvents > 0 { message += "已淘汰 \(report.omittedEvents) 条事件。" }
            if let last = report.routes.last(where: { $0.failure != nil }), let reason = last.failure {
                message += "最近一次异常（#\(last.attemptID)）\(reason.rawValue)。"
                if last.readyAgain { message += "原规则已重新就绪。" }
            }
            summary = message
        }
    }
    init(configuration: ReadConfiguration) throws {
        throw CocoaError(.featureUnsupported)
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        wrapper()
    }
    func wrapper() -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct DiagnosticPreview: View {
    @Environment(\.colorScheme) private var scheme
    let document: DiagnosticDocument
    let close: () -> Void
    @State private var exporting = false
    @State private var failed = false
    @State private var saved: URL?
    @State private var copied: Bool?
    @State private var full = false
    @State private var includeSummary = false
    @State private var openingStatus: String?

    var body: some View {
        VStack(alignment: .leading, spacing: HR.Space.section) {
            HStack {
                Label("诊断报告预览", systemImage: "doc.text").pageTitle()
                Spacer()
                if let code = document.feedback.fingerprint {
                    Text(code).font(.caption.monospaced()).textSelection(.enabled)
                }
            }
            Text(document.summary).meta().fixedSize(horizontal: false, vertical: true)
            Picker("内容", selection: $full) {
                Text("GitHub 摘要").tag(false)
                Text("完整 JSON").tag(true)
            }.pickerStyle(.segmented).onChange(of: full) {
                copied = nil
                openingStatus = nil
                includeSummary = false
            }
            if full {
                Text("完整报告仅供私下排查，请勿粘贴到公开 Issue。").meta()
            } else {
                Toggle("在 GitHub 表单中预填下方摘要", isOn: $includeSummary)
                    .onChange(of: includeSummary) { openingStatus = nil }
                Text(includeSummary
                    ? "打开时摘要会发给 GitHub，并可能保留在浏览器历史中。提交后公开可见。"
                    : "打开空白反馈表单，不发送诊断数据。请补充复现步骤、预期和实际表现。")
                    .meta().fixedSize(horizontal: false, vertical: true)
            }
            DiagnosticText(content: full ? document.text : document.feedback.markdown).id(full)
                .clipShape(.rect(cornerRadius: HR.Radius.track))
            if !full, let openingStatus {
                Text(openingStatus).meta().fixedSize(horizontal: false, vertical: true)
            }
            if failed { Text("保存失败，请尝试其他位置。").foregroundStyle(.red) }
            if let saved {
                HStack {
                    Label("报告已保存", systemImage: "checkmark.circle.fill").foregroundStyle(scheme == .dark ? HR.Color.readyDark : HR.Color.readyLight)
                    Spacer()
                    Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([saved]) }.secondaryButton()
                }
            }
            HStack {
                    Button(copied == true ? "已复制" : copied == false ? "复制失败，重试" : full ? "复制报告" : "复制摘要") {
                        let board = NSPasteboard.general
                        board.clearContents()
                        copied = board.setString(full ? document.text : document.feedback.markdown, forType: .string)
                    }.secondaryButton()
                    if full {
                        ShareLink(item: document, preview: SharePreview("热键路由诊断报告", image: Image(systemName: "doc.text"))) {
                            Label("分享 JSON…", systemImage: "square.and.arrow.up")
                        }.secondaryButton()
                    }
                    Spacer()
                    Button("关闭", action: close).secondaryButton().keyboardShortcut(.cancelAction)
                    if full {
                        Button("保存 JSON…") { failed = false; exporting = true }.primaryButton()
                    } else {
                        Button(includeSummary ? "预填 GitHub 反馈" : "打开 GitHub 反馈") {
                            guard let draft = document.feedback.draft(includeSummary: includeSummary),
                                  NSWorkspace.shared.open(draft.url) else {
                                openingStatus = "打开失败。请访问 github.com/hereiswink/hotkey-router/issues 手动反馈。"
                                return
                            }
                            openingStatus = includeSummary && !draft.includesSummary
                                ? "链接过长，已打开空白表单。请手动复制摘要。"
                                : draft.includesSummary
                                    ? "已打开浏览器，尚未提交。若摘要为空，请复制摘要后粘贴。"
                                    : "已打开浏览器，尚未提交。请在 GitHub 确认并提交。"
                        }.primaryButton().accessibilityHint("在浏览器中打开反馈表单，提交前可以修改")
                    }
            }
        }.padding(HR.Space.page).frame(width: 640, height: 520)
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: document.filename) { result in
            switch result {
            case .success(let url): saved = url
            case .failure(let error): failed = (error as? CocoaError)?.code != .userCancelled
            }
        }
    }
}

// The preview is immutable. Let TextKit lay out the visible lines on demand.
private struct DiagnosticText: NSViewRepresentable {
    let content: String

    func makeNSView(context: NSViewRepresentableContext<Self>) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        if let text = scroll.documentView as? NSTextView {
            text.isEditable = false
            text.isSelectable = true
            text.isRichText = false
            text.usesFindBar = true
            text.textContainerInset = NSSize(width: 10, height: 10)
            text.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
            text.layoutManager?.allowsNonContiguousLayout = true
            text.string = content
        }
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: NSViewRepresentableContext<Self>) {}
}

struct SettingsView: View {
    @Environment(\.panel) private var panel
    @Bindable var model: Dashboard
    @State private var pendingLimit: HistorySettings.Limit?
    @State private var ask = false
    @Environment(\.colorScheme) private var scheme

    private var version: String {
        let info = Bundle.main.infoDictionary
        return "热键路由 \(info?["CFBundleShortVersionString"] as? String ?? "开发版") · 构建 \(info?["CFBundleVersion"] as? String ?? "—")"
    }

    private var serviceTitle: String {
        if model.other { return "其他实例正在接管" }
        if model.paused { return "服务已暂停" }
        if !model.ax || !model.listen { return "需要授权" }
        return model.status.isEmpty ? "正在检查服务" : model.status
    }

    private var serviceHint: String {
        if model.other { return "请先退出其他接管快捷键的实例。" }
        if model.paused { return "恢复服务后继续检查权限和路由状态。" }
        if !model.ax { return "开启辅助功能即可体检。返回后会自动检查权限。" }
        if !model.listen { return "当前可以体检。开启输入监控后才能识别快捷键冲突。" }
        if model.status == "接管已停止" { return "请在侧栏关闭再开启自动路由。" }
        if model.status == "已保护" { return "当前处于受保护状态，快捷键接管已暂停。" }
        if model.status == "仅读菜单" { return "正在等待键盘监听恢复。" }
        if model.status == "布局不可用" { return model.verification.message }
        return model.active ? "暂停服务会暂时停止接管，不会删除已保存的规则。" : "要使用冲突选择器，请打开侧栏的「自动路由」。"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HR.Space.section) {
                HStack {
                    Text("设置").pageTitle()
                    Spacer()
                    Text(version).meta().monospacedDigit()
                }
                VStack(spacing: 0) {
                    HStack(spacing: 12) {
                        Image(systemName: model.paused ? "pause.circle.fill" : "waveform.path.ecg")
                            .font(.system(size: panel.width(18), weight: .medium))
                            .foregroundStyle(RouterTheme.emphasis(scheme))
                            .frame(width: panel.width(36), height: panel.width(36))
                            .background(accent.opacity(0.1), in: .rect(cornerRadius: 10))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(serviceTitle).font(.system(size: 15, weight: .semibold))
                            Text(serviceHint).meta().fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Button(model.paused ? "恢复服务" : "暂停服务") { model.pause() }.secondaryButton().fixedSize()
                    }.padding(HR.Space.section).background(Color.primary.opacity(0.025))
                    Divider()
                    permission(.accessibility, granted: model.ax)
                    Divider().padding(.leading, 16)
                    permission(.inputMonitoring, granted: model.listen)
                }.clipShape(.rect(cornerRadius: HR.Radius.card)).surface(0)

                group("软件更新", icon:"arrow.triangle.2.circlepath") {
                    VStack(alignment:.leading,spacing:12) {
                        Toggle("自动检查更新", isOn: Binding(
                            get: { model.updates.automaticChecks }, set: { model.updates.setChecks($0) }
                        )).disabled(model.updates.failure != nil)
                        Toggle("自动下载并在退出时安装", isOn: Binding(
                            get: { model.updates.automaticChecks && model.updates.automaticDownloads },
                            set: { model.updates.setDownloads($0) }
                        )).disabled(!model.updates.automaticChecks)
                        Text(model.updates.failure ?? "更新来自 GitHub 公开发布页，无需登录。安装前会验证更新签名。")
                            .meta().fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 10) {
                            Button("检查更新…") { model.updates.check() }.primaryButton()
                                .disabled(!model.updates.canCheck)
                            Spacer()
                            Link("打开发布页", destination: SoftwareUpdate.releases).quietButton()
                        }
                    }.padding(16)
                }

                group("诊断报告", icon: "stethoscope") {
                    row(model.tracing ? "已保留 \(model.traceCount) 条诊断记录" : "后台记录已关闭",
                        hint: model.tracing
                        ? "最近 \(RouteDiagnostics.retentionMinutes) 分钟，最多 \(RouteDiagnostics.capacity) 条事件和 \(RouteDiagnostics.routeCapacity) 次接管摘要。仅存本机内存，退出清除。不记录键值，不自动上传。"
                        : "仍可导出当前权限与服务状态。") {
                        Button { model.exportDiagnostics() } label: {
                            Label("诊断与反馈", systemImage: "square.and.arrow.up")
                        }.secondaryButton()
                    }
                    Divider().padding(.leading, 16)
                    HStack {
                        Toggle("后台记录诊断信息", isOn: Binding(get: { model.tracing }, set: { model.configureTrace($0) }))
                        Text("关闭时清空").meta()
                        Spacer()
                        Button("清空诊断记录", role: .destructive) { model.configureTrace(true) }.secondaryButton()
                            .disabled(!model.tracing || model.traceCount == 0)
                    }.padding(.horizontal, 16).frame(minHeight: panel.height(48))
                    if !model.recentStages.isEmpty {
                        Divider().padding(.leading, 16)
                        DisclosureGroup("近期诊断记录") {
                            Text(model.recentStages.joined(separator: "\n"))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .font(.caption).textSelection(.enabled).padding(.top, 6)
                        }.padding(.horizontal, 16).padding(.vertical, 10)
                    }
                }

                group("通用", icon: "slider.horizontal.3") {
                    switchRow("登录时启动", isOn: Binding(get: { model.login == .enabled }, set: { model.setLogin($0) }))
                    Divider().padding(.leading, 16)
                    switchRow("显示选择器操作提示", isOn: $model.hints)
                }

                group("路由记录", icon: "clock.arrow.circlepath") {
                    switchRow("保存路由记录", isOn: Binding(get: { model.book.settings.enabled }, set: { model.history(enabled: $0) }))
                    Divider().padding(.leading, 16)
                    row("保留条数") {
                        PanelSegments(title: "保留条数", choices: [(25, "25 条"), (50, "50 条"), (100, "100 条")],
                                      selection: Binding(get: { model.book.settings.limit.rawValue }, set: { n in
                            guard let limit = HistorySettings.Limit(rawValue: n) else { return }
                            if model.book.history.count > n { pendingLimit = limit; ask = true }
                            else { model.history(limit: limit) }
                        })).frame(width: max(204, panel.width(204)))
                    }
                    Divider().padding(.leading, 16)
                    row("已保存 \(model.book.history.count) 条记录") {
                        Button("清空记录", role: .destructive) { pendingLimit = nil; ask = true }.secondaryButton()
                            .disabled(model.book.history.isEmpty)
                    }
                }

                HStack {
                    Text("关闭窗口后，程序坞图标会隐藏，热键路由仍在菜单栏运行。").meta()
                    Spacer()
                    Button("退出热键路由") { NSApp.terminate(nil) }.secondaryButton()
                }
            }
            .frame(maxWidth: 860).padding(panel.page).frame(maxWidth: .infinity)
        }
        .alert(pendingLimit == nil ? "清空路由记录？":"删除超出上限的记录？",isPresented:$ask) {
            Button("取消",role:.cancel) {}
            Button("确认删除",role:.destructive) {
                if let limit = pendingLimit { model.history(limit:limit,confirm:true) }
                else { model.write { try await $0.clearHistory() } }
            }
        } message: { Text("已保存的规则和路由偏好会保留。") }
    }
    private func group<Content: View>(_ title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: HR.Space.small) {
            HStack(spacing: HR.Space.small) {
                Image(systemName: icon).font(.system(size: panel.icon)).foregroundStyle(.secondary).frame(width: panel.width(18))
                Text(title).sectionTitle().accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 0, content: content).surface(0)
        }
    }

    private func row<Control: View>(_ title: String, hint: String? = nil, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).monospacedDigit()
                if let hint { Text(hint).meta().fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 0)
            control().fixedSize()
        }
        .padding(.horizontal, 16).padding(.vertical, 8).frame(minHeight: panel.height(48))
    }

    private func switchRow(_ title: String, isOn: SwiftUI.Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16).frame(minHeight: panel.height(48))
    }

    private func permission(_ pane: PrivacyPane, granted: Bool) -> some View {
        row(pane.title, hint: pane == .accessibility ? "读取应用菜单中的快捷键，按选择执行菜单命令。" :
            "识别按键组合，不保存输入正文。") {
            if granted {
                Label("已授权", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(scheme == .dark ? HR.Color.readyDark : HR.Color.readyLight)
            } else {
                Button("开启引导") { model.permissions.show(pane) }.secondaryButton()
                    .accessibilityLabel("开启\(pane.title)授权引导")
            }
        }
    }
}

enum PrivacyPane: String {
    case accessibility = "Privacy_Accessibility"
    case inputMonitoring = "Privacy_ListenEvent"

    var title: String { self == .accessibility ? "辅助功能" : "输入监控" }
    var destination: URL? {
        var parts = URLComponents()
        parts.scheme = "x-apple.systempreferences"
        parts.path = "com.apple.preference.security"
        parts.query = rawValue
        return parts.url
    }
}
