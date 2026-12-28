import SwiftUI
import RouterCore
import RouterDesign
import RouterDiscovery

let accent = RouterTheme.accent
extension View {
    func surface(_ inset: CGFloat = 16) -> some View {
        padding(inset).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: HR.Radius.card))
            .overlay(RoundedRectangle(cornerRadius: HR.Radius.card).stroke(.primary.opacity(0.065)))
    }
    func meta() -> some View { font(.system(size: HR.FontSize.caption)).monospacedDigit().foregroundStyle(.secondary) }
    func sectionTitle() -> some View { modifier(PanelHeading(size: HR.FontSize.section)) }
    func pageTitle() -> some View { modifier(PanelHeading(size: HR.FontSize.page)) }
}

struct AppBadge: View {
    let model: Dashboard
    let id: String?
    @Environment(\.panel) private var panel
    var size: CGFloat = 34
    var body: some View {
        Image(nsImage: model.image(id)).resizable().scaledToFit()
            .frame(width: panel.width(size), height: panel.width(size)).accessibilityHidden(true)
    }
}

struct HistoryStrategy: View {
    let model: Dashboard
    let rule: Rule

    var body: some View {
        let b = rule.binding
        let localName = model.name(b.key.scope.app.bundle)
        let labels = ["每次询问", localName, model.external(b)]
        let values: [Policy] = [.ask, .always(.foreground), .always(.external)]
        let mixed = model.hasMixedPreferences(rule)
        HStack(spacing: 5) {
            if mixed {
                Text("策略不同").meta().fixedSize().padding(.trailing, 4)
            }
            ForEach(values.indices, id: \.self) { i in
                let selected = !mixed && rule.policy == values[i]
                let title = i == 0 ? labels[i] : "始终用 " + labels[i]
                let shape = RoundedRectangle(cornerRadius: HR.Radius.segment, style: .continuous)
                Button { model.edit(b, .policy(values[i])) } label: {
                    HStack(spacing: 3) {
                        if selected { Image(systemName: "checkmark.circle.fill") }
                        Text(labels[i]).lineLimit(1)
                            .minimumScaleFactor(0.88).truncationMode(.middle)
                    }
                    .font(.system(size: 12, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Color.white : .primary)
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity).frame(height: 32)
                    .background(selected ? accent : Color.primary.opacity(0.025), in: shape)
                    .overlay(shape.strokeBorder(selected ? .clear : Color.primary.opacity(0.08)))
                    .contentShape(shape)
                }
                .rowButton()
                .help(i == 0 ? "清除偏好，下次再询问" : "下次在「\(localName)」中\(title)")
                .accessibilityLabel(title).accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.disabled(!rule.enabled)
    }
}

/// The picker changes the saved preference only. A mixed group starts unselected.
struct HomeRoutePreference: View {
    let model: Dashboard
    let rule: Rule
    @Environment(\.panel) private var panel
    var columns = PreferenceColumns()
    private let policies: [Policy] = [.ask, .always(.foreground), .always(.external)]

    var selection: SwiftUI.Binding<Int?> {
        SwiftUI.Binding(get: {
            model.hasMixedPreferences(rule) ? nil : policies.firstIndex(of: rule.policy)
        }, set: { index in
            guard rule.enabled, let index, policies.indices.contains(index) else { return }
            model.edit(rule.binding, .policy(policies[index]))
        })
    }

    var body: some View {
        let b = rule.binding
        let local = model.name(b.key.scope.app.bundle)
        let options = ["每次询问", "始终用 " + local, "始终用 " + model.external(b)]
        HStack(spacing: 12) {
            Label(model.hasMixedPreferences(rule) ? "策略不同" : "下次按下时",
                  systemImage: "slider.horizontal.3")
                .foregroundStyle(.secondary).frame(width: panel.width(98), alignment: .leading)
            PreferenceRadios(titles: options, selection: selection, columns: columns,
                             groupLabel: "在 \(local) 中下次按下 \(model.layout.display(b.key.shortcut))")
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.system(size: HR.FontSize.body))
        .disabled(!rule.enabled)
    }
}

/// Measure both application columns once for the list. Short names never shift a radio.
struct PreferenceColumns {
    var local: CGFloat = 110
    var peer: CGFloat = 110
    let metrics: PanelMetrics
    var ask: CGFloat { max(93, metrics.width(96)) }
    init(metrics: PanelMetrics = PanelMetrics()) { self.metrics = metrics }
    var width: CGFloat { ask + local + peer }

    mutating func include(local: String, peer: String) {
        func measure(_ name: String) -> CGFloat {
            let text = ("始终用 " + name) as NSString
            let font = NSFont.systemFont(ofSize: metrics.font, weight: .semibold)
            return ceil(text.size(withAttributes: [.font: font]).width) + metrics.icon + 23 // radio, gap and insets
        }
        self.local = max(self.local, measure(local))
        self.peer = max(self.peer, measure(peer))
    }

    // Give each side half the remaining space, lending unused space to the longer side.
    func widths(in available: CGFloat) -> [CGFloat] {
        let space = max(0, min(width, available) - ask)
        let first = min(local, max(floor(space / 2), space - peer))
        return [ask, first, space - first]
    }
}

private struct PreferenceLayout: SwiftUI.Layout {
    let columns: PreferenceColumns
    let height: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: min(proposal.width ?? columns.width, columns.width), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (view, width) in zip(subviews, columns.widths(in: bounds.width)) {
            view.place(at: CGPoint(x: x, y: bounds.minY), proposal: .init(width: width, height: bounds.height))
            x += width
        }
    }
}

private struct PreferenceRadios: View {
    let titles: [String]
    @SwiftUI.Binding var selection: Int?
    let columns: PreferenceColumns
    let groupLabel: String
    @Environment(\.panel) private var panel
    @Environment(\.colorScheme) private var scheme
    @FocusState private var focus: Int?

    var body: some View {
        PreferenceLayout(columns: columns, height: panel.button) {
            ForEach(titles.indices, id: \.self) { index in
                let selected = selection == index
                Button { selection = index } label: {
                    HStack(spacing: 6) {
                        ZStack {
                            Circle().strokeBorder(.secondary.opacity(0.72), lineWidth: 1.25)
                            if selected {
                                Circle().fill(accent)
                                Image(systemName: "checkmark").font(.system(size: panel.width(9), weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }.frame(width: panel.icon, height: panel.icon)
                        Text(titles[index]).lineLimit(1).truncationMode(.tail)
                            .font(.system(size: panel.font, weight: selected ? .semibold : .regular))
                            .foregroundStyle(selected ? RouterTheme.emphasis(scheme) : Color.primary)
                    }
                    .padding(.horizontal, 6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .rowButton(showFocus: focus == index).help(titles[index]).focused($focus, equals: index)
                .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                    let previous = press.key == .leftArrow || press.key == .upArrow
                    let next = (index + (previous ? -1 : 1) + titles.count) % titles.count
                    focus = next
                    selection = next
                    return .handled
                }
            }
        }
        .accessibilityRepresentation {
            Picker(groupLabel, selection: $selection) {
                ForEach(titles.indices, id: \.self) { index in
                    Text(titles[index]).tag(Optional(index))
                }
            }.pickerStyle(.radioGroup).horizontalRadioGroupLayout()
        }
    }
}

struct DashboardView: View {
    private static let brandIcon = Bundle.main.url(forResource: "AppIcon", withExtension: "icns")
        .flatMap { NSImage(contentsOf: $0) }
    @Bindable var model: Dashboard
    @FocusState private var focusedTab: Screen?
    @Environment(\.colorScheme) private var scheme
    private var dark: Bool { scheme == .dark }
    var body: some View {
        GeometryReader { proxy in
            let panel = PanelMetrics(size: proxy.size)
            content(panel)
                .environment(\.panel, panel)
                .environment(\.keyMetrics, KeyMetrics(scale: panel.scale))
                .font(.system(size: panel.font))
                .toggleStyle(PanelSwitch())
                .disclosureGroupStyle(PanelDisclosure())
        }
        .frame(minWidth: HR.Window.minWidth, minHeight: HR.Window.minHeight)
    }

    private func content(_ panel: PanelMetrics) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 9) {
                    if let icon = Self.brandIcon {
                        Image(nsImage: icon).resizable().scaledToFit()
                            .frame(width: panel.width(41), height: panel.width(41)).padding(-4).accessibilityHidden(true)
                    } else {
                        Image(systemName: "arrow.triangle.branch").font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white).frame(width: 33, height: 33)
                            .background(accent, in: .rect(cornerRadius: 10))
                    }
                    Text("热键路由").font(.system(size: panel.width(17), weight: .semibold))
                }.padding(.horizontal, 10).padding(.bottom, panel.height(19)).padding(.top, 14)
                ForEach(Screen.allCases, id: \.self) { tab in
                    let selected = model.screen == tab
                    if tab == .settings {
                        Spacer()
                        Button { model.exportDiagnostics() } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "square.and.arrow.up").font(.system(size: panel.width(16))).frame(width: panel.width(21))
                                Text("诊断与反馈")
                                Spacer(minLength: 0)
                            }.font(.system(size: max(13, panel.width(14)))).padding(.horizontal, 12).frame(height: panel.height(HR.Control.navRow))
                                .contentShape(Rectangle())
                        }.rowButton()
                    }
                    Button {
                        focusedTab = tab
                        model.screen = tab
                        if tab == .apps { model.detail = nil; model.refreshApps() }
                        if tab == .function { model.topRow = FunctionLayer.hardware() }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: tab.icon).font(.system(size: panel.width(16))).frame(width: panel.width(21))
                            Text(tab.rawValue).fontWeight(selected ? .semibold : .regular)
                            Spacer()
                        }.font(.system(size: max(13, panel.width(14)))).padding(.horizontal, 12).frame(height: panel.height(HR.Control.navRow))
                        .foregroundStyle(selected ? RouterTheme.emphasis(scheme) : .primary)
                        .background(selected ? accent.opacity(dark ? 0.22 : 0.10) : .clear, in: .rect(cornerRadius: 10))
                        .contentShape(Rectangle())
                    }.rowButton(showFocus: false)
                    .focused($focusedTab, equals: tab)
                    .overlay {
                        if focusedTab == tab {
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(RouterTheme.emphasis(scheme), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                                .allowsHitTesting(false)
                        }
                    }
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                Divider().padding(.vertical, 8)
                Toggle(isOn: Binding(get: { model.active }, set: { enabled in
                    if enabled && (!model.ax || !model.listen) { model.permissions.show() }
                    else { model.toggle() }
                })) { Text("自动路由").frame(maxWidth: .infinity, alignment: .leading) }
                    .padding(.horizontal, 10)
                    .disabled(model.engine == nil || model.other)
                Button {
                    if !model.ax || !model.listen { model.permissions.show() }
                    else { model.screen = .settings }
                } label: {
                    HStack(spacing: 6) {
                        Circle().fill(model.active && model.ax && model.listen && !model.paused && model.status != "接管已停止" ? Color.green : .secondary).frame(width: 6,height: 6)
                        Text(model.other ? "其他实例正在接管" : model.paused ? "已暂停" : !model.ax || !model.listen ? "需要授权" : model.status == "接管已停止" ? model.status : model.active ? "自动路由已开启" : "只读观察中").meta()
                    }
                }.rowButton().padding(.leading, 10).padding(.top, 6)
            }
            .padding(.horizontal, HR.Space.section).padding(.vertical, panel.height(24)).frame(width: panel.sidebar)
            .background(Color.primary.opacity(dark ? 0.05 : 0.04))
            Divider()
            VStack(spacing: 0) {
                if let notice = model.feedbackPrompt.notice {
                    HStack {
                        Label(notice.kind.rawValue, systemImage: "exclamationmark.triangle")
                        Spacer()
                        Button("查看并反馈") {
                            model.exportDiagnostics(notice: notice.kind)
                            if model.report != nil { model.feedbackPrompt.dismiss(at: Date(), defaults: .standard) }
                        }
                        Button("忽略") { model.feedbackPrompt.dismiss(at: Date(), defaults: .standard) }
                    }.padding(12)
                }
                switch model.screen {
                case .home: HomeView(model: model)
                case .apps: CatalogView(model: model)
                case .function: FunctionView(model: model)
                case .history: HistoryView(model: model)
                case .settings: SettingsView(model: model)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(dark ? Color(nsColor: .windowBackgroundColor) : HR.Color.canvas)
        .tint(accent)
        .sheet(item: $model.report) { document in
            DiagnosticPreview(document: document) { model.report = nil }
        }
        .onChange(of: model.screen) { _, page in
            if focusedTab != nil { focusedTab = page }
        }
        .alert("热键路由", isPresented: Binding(get: { !model.error.isEmpty }, set: { if !$0 { model.error = "" } })) {
            Button("知道了") { model.error = "" }
        } message: { Text(model.error) }
    }
}

struct HomeView: View {
    @Environment(\.panel) private var panel
    @Bindable var model: Dashboard
    @State private var guide = false
    @State private var tryingDemo = false
    @State private var forget: BindingToRemove?
    @State private var showingDetails = false
    @Environment(\.colorScheme) private var scheme
    struct BindingToRemove: Identifiable {
        let value: RouterCore.Binding
        var id: RuleKey { value.key }
    }
    private static let illustration = Bundle.main.url(forResource: "Checkup", withExtension: "svg").flatMap { NSImage(contentsOf: $0) }
    var body: some View {
        let read = model.catalogs.filter { model.running.contains($0.key) && $0.value.available }
        let total = read.values.reduce(0) { $0 + Set($1.commands.map(\.shortcut)).count }
        VStack(spacing: 0) {
            homeContent(readCount: read.count, total: total)
            Divider()
            verificationBar
        }
        .sheet(isPresented: $tryingDemo) { ExampleChooser() }
        .alert(item:$forget) { entry in
            Alert(title:Text("忘记这条规则及偏好？"),message:Text("下次确认冲突后会重新询问。"),
                  primaryButton:.destructive(Text("忘记")) { model.edit(entry.value,.forget) },secondaryButton:.cancel(Text("取消")))
        }
    }

    private func checkupHeader(readCount: Int, total: Int) -> some View {
        let partial = model.partialCount
        let missing = model.missingCount
        let limited = partial + missing > 0 && model.ax
        return HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: HR.Space.small) {
                HStack(spacing: 10) {
                    Text("快捷键体检").pageTitle()
                    if let p = model.progress {
                        Text("正在读取 \(Int(p * 100))%").meta().monospacedDigit()
                    } else if model.ax, let checked = model.checked {
                        Label(checked.formatted(date: .omitted, time: .shortened) + (limited ? " 部分完成" : " 完成"),
                              systemImage: limited ? "exclamationmark.circle" : "checkmark.circle")
                            .font(.caption)
                            .foregroundStyle(limited ? (scheme == .dark ? HR.Color.cautionDark : HR.Color.cautionLight)
                                                     : (scheme == .dark ? HR.Color.readyDark : HR.Color.readyLight))
                    }
                }
                Text(!model.ax ? "开启辅助功能后，可读取应用菜单中的快捷键。" :
                     "已读取 \(readCount) 个应用 · \(total) 组可用快捷键 · \(model.systems.count) 个系统绑定")
                    .foregroundStyle(.secondary).monospacedDigit().fixedSize(horizontal: false, vertical: true)
                if let p = model.progress {
                    ProgressView(value: p).frame(maxWidth: 270).accessibilityLabel("体检进度")
                } else if limited {
                    HStack(spacing: 8) {
                        Text("部分读取 \(partial) 个 · 菜单不可用 \(missing) 个").meta()
                        Button("查看应用") { model.detail = nil; model.screen = .apps }.quietButton()
                    }
                }
                if model.progress != nil {
                    Button("取消") { model.cancelScan() }.secondaryButton().fixedSize()
                } else {
                    Button { model.ax ? model.checkup() : model.permissions.show() } label: {
                        Label(!model.ax ? "开启权限引导" : model.checked == nil ? "开始体检" : "重新体检",
                              systemImage: !model.ax ? "lock" : "arrow.clockwise")
                    }.primaryButton().fixedSize()
                }
            }.layoutPriority(1)
            Spacer(minLength: 0)
            if let image = Self.illustration {
                ViewThatFits(in: .horizontal) {
                    Image(nsImage: image).resizable().scaledToFit().frame(width: panel.width(220), height: panel.width(94))
                    Color.clear.frame(width: 0, height: 1)
                }
            }
        }
        .padding(.horizontal, panel.page).padding(.vertical, panel.height(20)).frame(minHeight: panel.height(142))
        .background(scheme == .dark ? HR.Color.paperDark : HR.Color.paper, in: .rect(cornerRadius: HR.Radius.banner))
    }

    private var shortcutLab: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("快捷键实验室", systemImage: "keyboard").sectionTitle()
                Spacer()
                if model.lab.until != nil || !model.lab.result.isEmpty {
                    Button(model.lab.until == nil ? "清除" : "取消") {
                        model.lab = ShortcutLab()
                    }.quietButton()
                }
                if !model.ax || !model.listen {
                    Button("权限引导") { model.permissions.show() }.secondaryButton()
                } else if model.lab.until == nil {
                    Button(model.lab.result.isEmpty ? "检测一次" : "重新检测") {
                        model.refreshLaunchers()
                        model.lab.start(at: ProcessInfo.processInfo.systemUptime)
                    }.secondaryButton().disabled(!model.labAvailable)
                }
            }
            if !model.lab.result.isEmpty {
                Text(model.lab.result).textSelection(.enabled)
                if !model.lab.receipt.isEmpty { Text(model.lab.receipt).meta() }
            } else if !model.labAvailable {
                Text("请开启辅助功能和输入监控，并恢复监听。").meta()
            } else {
                Text(model.lab.until == nil
                    ? "检测下一个组合键。原快捷键和路由仍会生效，请选用安全操作。"
                    : "30 秒内用鼠标切到目标应用，按一次组合键，再回来查看。").meta()
            }
        }.surface()
    }

    private func homeContent(readCount: Int, total: Int) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                checkupHeader(readCount: readCount, total: total)
                if let verified = model.verified, !model.active {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("上次核实的冲突").sectionTitle()
                            Text(verified.description)
                            Text(verified.time.formatted(date: .abbreviated, time: .standard)).meta()
                        }
                        Spacer()
                        Button("清除") { model.verified = nil }.quietButton()
                    }.surface()
                }
                shortcutLab
                if model.canReview, let check = model.lastCheck {
                    VStack(alignment:.leading,spacing:HR.Space.group) {
                        HStack {
                            Text("确认快捷键响应").sectionTitle()
                            Spacer()
                            Keycaps(check.detail.keys)
                        }
                        HStack(spacing:HR.Space.small) {
                            AppBadge(model:model,id:check.detail.front,size:28)
                            Text(model.name(check.detail.front)).lineLimit(1)
                            Image(systemName:"arrow.right").foregroundStyle(.secondary)
                            AppBadge(model:model,id:check.detail.peer,size:28)
                            Text(model.name(check.detail.peer)).lineLimit(1)
                        }
                        Text("仅在看到接收应用响应时确认。保存后回到原窗口，再按一次即可选择。").meta()
                        Button("确认已响应，下次询问") {
                            model.confirmResponse(check.detail.attempt,at:ProcessInfo.processInfo.systemUptime)
                        }.primaryButton()
                    }.surface()
                } else if !model.ax || !model.listen || model.routable.isEmpty {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("同一个快捷键，查找操作还是截图？").fontWeight(.semibold)
                            Text(!model.ax ? "无需授权即可试选。开启辅助功能后可读取应用菜单。" :
                                 !model.listen ? "现在可以体检。开启输入监控后才能识别按键冲突。" :
                                 "试试仅用一次，或为当前应用记住选择。").meta()
                        }
                        Spacer()
                        Button("体验示例") { tryingDemo = true }.secondaryButton().fixedSize()
                    }.surface()
                }
                VStack(spacing: 11) {
                    HStack {
                        heading("路由规则", model.routable.count)
                        Button { guide.toggle() } label: { Image(systemName:"info.circle") }.quietButton().help("选择器操作说明")
                        Spacer()
                        Text("已记住 \(model.routable.filter { $0.policy != .ask && !model.hasMixedPreferences($0) }.count) 条偏好").meta()
                    }
                    if model.routable.isEmpty {
                        Text("尚无路由规则。开启自动路由后，核实按键响应才能建立规则。").meta().surface(20)
                    } else {
                        ruleList
                    }
                    if !model.retained.isEmpty {
                        DisclosureGroup("仅保留记录 · \(model.retained.count) 条不拦截") {
                            ForEach(model.retained, id: \.binding.key) { rule in
                                let b = rule.binding
                                HStack {
                                    Keycaps(model.caps(b.key.shortcut))
                                    Text(model.name(b.key.scope.app.bundle)).fixedSize(horizontal: false, vertical: true)
                                    Spacer()
                                    Text(model.external(b) + " · " + b.external.label).meta().fixedSize(horizontal: false, vertical: true)
                                    Button("忘记", role: .destructive) { forget = BindingToRemove(value:b) }.quietButton()
                                }.padding(.vertical,6)
                            }
                        }.surface(12)
                    }
                    if guide {
                        HStack { Keycaps(["1"]); Text("仅本次"); Keycaps(["⌘","1"]); Text("执行并记住"); Spacer()
                            if let b = model.routable.first?.binding { Button("预览选择器") { model.preview(b) }.secondaryButton() }
                            else { Button("体验示例") { tryingDemo = true }.secondaryButton() }
                        }.surface(12)
                    }
                }
            }.frame(maxWidth: 1060).padding(panel.page).frame(maxWidth: .infinity)
        }
    }

    private var verificationBar: some View {
        let items = model.candidates
        let matches = model.launcherMatches
        let hasDetails = !items.isEmpty || !matches.isEmpty
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "waveform.path.ecg").foregroundStyle(RouterTheme.emphasis(scheme))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text("动态验证").fontWeight(.semibold)
                        Text(verification.status).meta()
                    }
                    Text(verification.message).meta().fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if hasDetails {
                    Button { showingDetails.toggle() } label: {
                        HStack(spacing: 4) {
                            Text(showingDetails ? "收起明细" : "查看同键设置")
                            PanelChevron(expanded: showingDetails)
                        }
                    }.quietButton().fixedSize().accessibilityValue(showingDetails ? "已展开" : "已收起")
                }
            }.padding(.vertical, 12)
            if showingDetails && hasDetails {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("这里仅列出相同的按键设置。是否互相影响，需要根据实际按键和应用响应判断。")
                            .meta().fixedSize(horizontal:false,vertical:true).padding(.horizontal,16).padding(.bottom,8)
                        ForEach(matches, id: \.shortcut) { match in
                            HStack {
                                Keycaps(model.caps(match.shortcut))
                                Text(match.names)
                                Spacer()
                                Text("唤起快捷键设置").meta()
                            }.padding(.horizontal,16).padding(.vertical,10)
                        }
                        let groups = Dictionary(grouping: items, by: \.app)
                        ForEach(groups.keys.sorted(),id: \.self) { app in
                            Divider()
                            HStack {
                                AppBadge(model:model,id:app,size:24)
                                Text(model.name(app)).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
                                Spacer()
                                Button("查看应用") { model.selectApp(app) }.quietButton()
                            }.padding(.horizontal,16).padding(.top,12)
                            ForEach(groups[app] ?? []) { row in
                                HStack(spacing:12) {
                                    Keycaps(model.caps(row.command.shortcut))
                                    Text(row.command.title.isEmpty ? model.name(app) : row.command.title).fixedSize(horizontal: false, vertical: true)
                                    Spacer()
                                    Text(row.other).meta().lineLimit(2).truncationMode(.middle).help(row.other)
                                }.padding(.horizontal,16).padding(.vertical,10)
                            }
                        }
                    }
                }.frame(maxHeight: 150)
            }
        }
        .padding(.horizontal, panel.page)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var verification: (status:String, message:String) {
        if model.other { return ("已暂停","其他实例正在接管快捷键。") }
        if model.status == "接管已停止" { return ("接管已停止","请在侧栏关闭再开启自动路由。") }
        if model.paused || model.status == "已保护" {
            return ("已暂停","恢复自动路由后会继续核对实际响应。")
        }
        if !model.ax || !model.listen { return ("需要授权","点按「权限引导」，按步骤开启所需权限。") }
        if !model.active || model.status == "仅读菜单" { return ("仅观察","当前只核对实际按键和响应，不会改变快捷键行为。") }
        return ("后台观察中","照常使用快捷键，确认冲突后会自动接入路由。")
    }
    func heading(_ text:String,_ count:Int) -> some View {
        HStack { Text(text).sectionTitle();Text("\(count)").meta().fontWeight(.semibold).padding(.horizontal,8).padding(.vertical,3).background(Color.primary.opacity(0.06),in:.rect(cornerRadius: HR.Radius.key)) }
    }
    private func identity(_ id: String?, _ action: String) -> some View {
        let name = model.name(id)
        return HStack(spacing: 8) {
            AppBadge(model: model, id: id, size: HR.Icon.rule)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.system(size: panel.font + 1, weight: .medium)).lineLimit(1).truncationMode(.middle)
                if !action.isEmpty { Text(action).meta().lineLimit(1) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(action.isEmpty ? name : name + " · " + action)
    }

    // Keep the key column as wide as the longest chord in this list.
    static func chordColumn(_ chords: [[String]], metrics: KeyMetrics = KeyMetrics()) -> CGFloat {
        let key = metrics.width
        return chords.reduce(CGFloat(112)) { widest, chord in
            let separator = Keycaps.connectorSize(for: chord.count) + 2 * Keycaps.spacing(for: chord.count)
            let faces = chord.reduce(CGFloat.zero) { width, label in
                let size = (label as NSString).size(withAttributes: [
                    .font: NSFont.systemFont(ofSize: metrics.font, weight: .semibold)
                ])
                return width + max(key, ceil(size.width) + 2 * HR.Space.keyInset + 1)
            }
            return max(widest, faces + CGFloat(max(0, chord.count - 1)) * separator + 16)
        }
    }

    private var ruleList: some View {
        let rules = model.routable
        let chordWidth = Self.chordColumn(rules.map { model.caps($0.binding.key.shortcut) },
                                          metrics: KeyMetrics(scale: panel.scale))
        let columns = rules.filter(\.enabled).reduce(into: PreferenceColumns(metrics: panel)) { columns, rule in
            let binding = rule.binding
            columns.include(local: model.name(binding.key.scope.app.bundle), peer: model.external(binding))
        }
        return VStack(spacing: HR.Space.group) {
            ForEach(rules, id: \.binding.conflictID) { rule in
                let b = rule.binding
                let keys = Keycaps(model.caps(b.key.shortcut))
                let apps = HStack(spacing: 0) {
                    identity(b.key.scope.app.bundle, model.action(b))
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
                    identity(b.external.ownerBundle, b.external.label)
                }
                VStack(spacing: 0) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 0) {
                            keys.frame(width: chordWidth, alignment: .leading)
                            Divider().frame(height: 30)
                            apps.frame(minWidth: 330, idealWidth: 330, maxWidth: .infinity)
                            ruleMenu(b, enabled: rule.enabled)
                        }
                        VStack(spacing: 10) {
                            HStack {
                                keys
                                Spacer()
                                ruleMenu(b, enabled: rule.enabled)
                            }
                            apps
                        }
                    }
                    .padding(.horizontal, panel.width(16)).padding(.vertical, panel.height(14))
                    Divider()
                    Group {
                        if rule.enabled {
                            HomeRoutePreference(model: model, rule: rule, columns: columns)
                        } else {
                            HStack {
                                Text("此规则已停用").meta()
                                Spacer()
                                Button("重新启用") { model.edit(b, .enabled(true)) }.secondaryButton()
                            }
                        }
                    }
                    .padding(.horizontal, panel.width(16)).padding(.vertical, panel.height(6))
                    .frame(maxWidth: .infinity, minHeight: panel.height(48), alignment: .leading)
                    .background { Rectangle().fill(Color.primary.opacity(0.035)) }
                }
                .clipShape(.rect(cornerRadius: HR.Radius.card))
                .surface(0)
            }
        }
    }

    private func ruleMenu(_ b: RouterCore.Binding, enabled: Bool) -> some View {
        let label = model.name(b.key.scope.app.bundle) + " · " + model.layout.display(b.key.shortcut) + " 的规则操作"
        return RuleMenuButton(title: label, enabled: enabled,
                              preview: { model.preview(b) },
                              toggle: { model.edit(b, .enabled(!enabled)) },
                              forget: { forget = BindingToRemove(value: b) })
            .padding(.leading, 10)
    }
}
