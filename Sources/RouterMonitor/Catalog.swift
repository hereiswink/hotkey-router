import SwiftUI
import RouterDesign
import RouterDiscovery
import RouterCore

struct CatalogView: View {
    @Environment(\.panel) private var panel
    @Bindable var model: Dashboard
    @State private var scrollID: String?
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            if let id = model.detail { detail(id) } else {
                let visible = Installed.runningFirst(model.apps, running: model.running).filter { model.filter.isEmpty || $0.name.localizedCaseInsensitiveContains(model.filter) || $0.id.localizedCaseInsensitiveContains(model.filter) }
                HStack {
                    Text("应用快捷键").pageTitle()
                    Spacer()
                    Text("\(visible.count) 个应用").meta()
                    Button { model.refreshApps() } label: { Image(systemName:"arrow.clockwise") }.iconButton().help("刷新应用目录").accessibilityLabel("刷新应用目录")
                }
                PanelSearch(prompt: "搜索应用名称或标识符", text: $model.filter)
                Text("运行中的应用排在前面。打开详情时会重新读取菜单。").meta()
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(visible) { app in
                            Button { model.selectApp(app.id) } label: {
                                HStack(spacing: HR.Space.group) {
                                    AppBadge(model:model,id:app.id,size:HR.Icon.catalog)
                                    Text(app.name).font(.system(size:14,weight:.medium)).lineLimit(2).help(app.name)
                                    Spacer()
                                    if model.loading.contains(app.id) { ProgressView().controlSize(.small) }
                                    VStack(alignment: .trailing, spacing: 4) {
                                        HStack(spacing: HR.Space.inline) {
                                            if model.running.contains(app.id) && !model.loading.contains(app.id) {
                                                Image(systemName: "circle.fill").font(.system(size: 6))
                                                    .foregroundStyle(.secondary).accessibilityHidden(true)
                                            }
                                            Text(state(app.id)).meta()
                                        }
                                        if model.ax, model.running.contains(app.id), let info = model.reads[app.id] {
                                            Text(info.label).font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                    PanelChevron(expanded: false)
                                }.frame(height:panel.height(HR.Control.listRow)).padding(.horizontal,16).contentShape(Rectangle())
                            }.rowButton()
                            if app.id != visible.last?.id {
                                Divider().padding(.leading, HR.Space.section + HR.Space.group + panel.width(HR.Icon.catalog))
                            }
                        }
                    }.scrollTargetLayout().surface(0)
                    if visible.isEmpty {
                        ContentUnavailableView(model.filter.isEmpty ? "暂无应用" : "没有匹配的应用",
                                               systemImage: model.filter.isEmpty ? "square.grid.2x2" : "magnifyingglass",
                                               description: Text(model.filter.isEmpty ? "点按右上角的刷新按钮重新读取应用目录。" : "试试其他应用名称或标识符。"))
                            .frame(maxWidth: .infinity, minHeight: 200)
                    }
                }.scrollPosition(id:$scrollID)
            }
        }.padding(panel.page)
    }
    func state(_ id: String) -> String {
        guard model.running.contains(id) else { return "未启动" }
        guard model.ax else { return "需要辅助功能权限" }
        guard let data = model.catalogs[id] else { return "运行中 · 点按读取" }
        if !data.available { return "菜单不可用" }
        let summary = "\(data.commands.count) 项可用"
        let unavailable = data.disabled.isEmpty ? "" : " · \(data.disabled.count) 项当前不可用"
        return (data.partial ? "部分读取 · " : "") + summary + unavailable
    }
    func detail(_ id:String) -> some View {
        let running = model.running.contains(id)
        let reading = model.loading.contains(id)
        let data = running && model.ax ? model.catalogs[id] : nil
        let active = data?.commands ?? []
        let rows = model.shortcutRows(id, data: data)
        return VStack(alignment:.leading,spacing:16) {
            Button { model.detail = nil } label: { Label("应用快捷键",systemImage:"chevron.left") }.quietButton()
            HStack(spacing:12) {
                AppBadge(model:model,id:id,size:HR.Icon.detail)
                VStack(alignment:.leading,spacing:5) {
                    Text(model.name(id)).pageTitle().lineLimit(1).truncationMode(.middle).help(model.name(id))
                    Text("辅助功能菜单 · " + state(id)).meta()
                }
                Spacer()
                if reading { ProgressView().controlSize(.small) }
                Button(running ? "重新读取":"启动并读取") { model.inspect(id,launch:!running) }
                    .primaryButton().fixedSize().disabled(reading || !model.ax)
            }
            if running && model.ax {
                VStack(alignment: .leading, spacing: 4) {
                    if reading {
                        Text("正在更新菜单，完成前显示上次结果。").meta()
                    } else if let info = model.reads[id] {
                        HStack {
                            Text(info.label).meta()
                            if let change = info.change { Text(change).monospacedDigit().fontWeight(.medium) }
                        }
                    }
                    Text("后台读取时，部分菜单会暂时不可用。切回目标应用后会更新状态。").meta()
                }
            }
            if data?.partial == true {
                Label("仅显示已读取的菜单。切回应用打开相关窗口后，可重新读取。",systemImage:"info.circle").meta()
            }
            HStack {
                PanelSearch(prompt: "搜索动作或按键", text: $model.search)
                PanelSegments(title: "快捷键范围", choices: [(false, "全部快捷键"), (true, "全局同键")],
                              selection: $model.onlyConflicts).frame(width: panel.width(212))
            }
            if data?.available == true { Text("显示 \(rows.count) 项 · 同键只表示按键设置相同，未核实实际响应。").meta() }
            ScrollView {
                LazyVStack(spacing:0) {
                    ForEach(Array(rows.enumerated()),id:\.offset) { indexInList, row in
                        HStack(spacing: 10) {
                            ShortcutStatusBadge(status: row.status)
                            Text(row.command.title.isEmpty ? model.name(id) : row.command.title)
                                .lineLimit(2).foregroundStyle(row.status == .unavailable ? Color.secondary : Color.primary)
                            Spacer(minLength: 4)
                            if let detail = row.detail {
                                Text(detail).meta().lineLimit(1).help(detail).layoutPriority(-1)
                            }
                            Keycaps(model.caps(row.command.shortcut)).fixedSize()
                        }.padding(.horizontal,16).frame(minHeight:panel.height(48))
                        if indexInList + 1 < rows.count { Divider().padding(.horizontal, HR.Space.section) }
                    }
                }.surface(0)
                if rows.isEmpty {
                    if reading {
                        ProgressView("正在读取菜单").padding(32)
                    } else if !model.ax {
                        ContentUnavailableView {
                            Label("需要辅助功能权限", systemImage:"lock")
                        } description: {
                            Text("授权后才能读取应用菜单中的快捷键。")
                        } actions: {
                            Button("开启权限引导") { model.permissions.show(.accessibility) }.secondaryButton()
                        }
                    } else if !running {
                        ContentUnavailableView("应用未启动",systemImage:"app",description:Text("点击「启动并读取」查看这个应用的菜单快捷键。"))
                    } else if data?.available != true {
                        ContentUnavailableView("菜单暂不可用",systemImage:"menubar.rectangle",description:Text("打开应用窗口后重新读取。部分应用不会公开菜单。"))
                    } else if !active.isEmpty || data?.disabled.isEmpty == false {
                        ContentUnavailableView {
                            Label("没有符合筛选条件的快捷键",systemImage:"magnifyingglass")
                        } actions: {
                            Button("显示全部快捷键") { model.search = "";model.onlyConflicts = false }.secondaryButton()
                        }
                    } else {
                        ContentUnavailableView("菜单中未读到快捷键",systemImage:"keyboard",description:Text("应用内部和全局快捷键可能不会出现在菜单中。"))
                    }
                }
            }
        }
    }
}

/// This is a filter over the mappings we have read. It sends no key events.
private struct FunctionKeyStrip: View {
    @Environment(\.colorScheme) private var scheme
    let mapping: [Int:String]
    let bound: Set<UInt16>
    @SwiftUI.Binding var selection: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: HR.Space.small) {
            HStack {
                Text("键盘顶行").sectionTitle()
                Spacer()
                Text("圆点表示已读取的应用绑定").meta()
                Button("显示全部") { selection = nil }.quietButton().disabled(selection == nil)
            }
            ViewThatFits(in: .horizontal) {
                keys(columns: 12).frame(minWidth: 760)
                keys(columns: 6)
            }
        }
    }

    private func keys(columns: Int) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: HR.Space.small), count: columns),
                  spacing: HR.Space.small) {
            ForEach(0..<12, id: \.self) { index in
                key(at: index)
            }
        }
    }

    private func key(at index: Int) -> some View {
        let name = "F\(index + 1)"
        let label = mapping[index] ?? "未读取"
        let active = selection == index
        let hasCommand = bound.contains(Keys.functionCodes[index])
        let fill: Color = active ? RouterTheme.accent : Color(nsColor: .controlBackgroundColor)
        let text: Color = active ? HR.Color.onAccent : Color.primary
        let subtitle: Color = active ? HR.Color.onAccent : Color.secondary
        let dot: Color = active ? HR.Color.onAccent : RouterTheme.emphasis(scheme)
        return Button { selection = active ? nil : index } label: {
            VStack(spacing: 3) {
                Text(name).font(.system(size: HR.FontSize.navigation, weight: .semibold)).monospacedDigit()
                Text(label).font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.9)
                    .foregroundStyle(subtitle)
                Circle().fill(dot)
                    .frame(width: 4, height: 4).opacity(hasCommand ? 1 : 0)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .foregroundStyle(text)
            .background(fill,
                        in: .rect(cornerRadius: HR.Radius.button))
            .shadow(color: .black.opacity(0.09), radius: 0, y: 1)
            .contentShape(Rectangle())
        }
        .rowButton()
        .accessibilityLabel(name + "，" + label + (hasCommand ? "，有应用绑定" : ""))
        .accessibilityAddTraits(active ? .isSelected : [])
        .help(name + " · " + label + (active ? "，再次点按显示全部" : "，点按查看映射"))
    }
}

struct FunctionView: View {
    @Environment(\.panel) private var panel
    @Environment(\.colorScheme) private var scheme
    private var ink: Color { RouterTheme.emphasis(scheme) }
    @State private var selected: UUID?
    @State private var keyFilter: Int?

    static func visibleKeys(filter: Int?, eventCode: UInt16?) -> [Int] {
        if let filter, (0..<12).contains(filter) { return [filter] }
        if let eventCode, Keys.functionCodes.dropFirst(12).contains(eventCode) {
            return Array(Keys.functionCodes.indices)
        }
        return Array(0..<12)
    }
    @Bindable var model: Dashboard
    var body: some View {
        ScrollViewReader { proxy in
            let picked = model.events.first { $0.id == selected }
            let app = picked?.app ?? model.current
            let items = model.catalogs[app]?.commands ?? []
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    HStack {
                        Text("功能键").pageTitle()
                        Spacer()
                        if picked != nil { Button("返回实时") { selected = nil; keyFilter = nil }.quietButton() }
                        if !app.isEmpty {
                            AppBadge(model:model,id:app,size:26)
                            Text(model.name(app)).lineLimit(1)
                        }
                    }
                    VStack(alignment:.leading,spacing:12) {
                        Label("最近按键",systemImage:"waveform").sectionTitle()
                        if model.events.isEmpty {
                            Text("在这里或其他应用按下功能键。仅显示最近三次可见按键，不保存。").meta()
                        }
                        ForEach(model.events) { event in
                            Button {
                                selected = event.id
                                keyFilter = nil
                                if let code = event.key?.code {
                                    // The target row can be absent until the filter is cleared.
                                    DispatchQueue.main.async { proxy.scrollTo(code, anchor: .center) }
                                }
                            } label: {
                                HStack {
                                    AppBadge(model:model,id:event.app,size:22)
                                    Text(model.name(event.app)).lineLimit(1)
                                    Spacer()
                                    if let key = event.key {
                                        Keycaps(model.caps(key))
                                        Image(systemName: selected == event.id ? "checkmark.circle.fill" : "arrow.down")
                                            .foregroundStyle(ink).font(.system(size: panel.icon))
                                    } else { Text(event.label).meta() }
                                }.padding(.horizontal, HR.Space.small).frame(minHeight: panel.button)
                                    .background(selected == event.id ? RouterTheme.accent.opacity(0.09) : .clear,
                                                in: .rect(cornerRadius: HR.Radius.button))
                                    .contentShape(Rectangle())
                            }.rowButton().accessibilityAddTraits(selected == event.id ? .isSelected : []).disabled(event.key == nil)
                        }
                    }.surface()
                    FunctionKeyStrip(mapping: model.topRow, bound: Set(items.map { $0.shortcut.code }),
                                     selection: $keyFilter)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(keyFilter.map { "F\($0 + 1) 映射" } ?? "功能键映射").sectionTitle()
                        Text("按住 Fn 会改变发送的按键。部分媒体键由系统优先处理。").meta()
                    }
                    Grid(alignment:.leading,horizontalSpacing:panel.compact ? HR.Space.small : panel.width(HR.Space.section),verticalSpacing:panel.height(12)) {
                        GridRow {
                            Text("按键"); Text("顶行映射"); Text("系统绑定"); Text("应用命令")
                        }.meta().fontWeight(.medium)
                        ForEach(Self.visibleKeys(filter: keyFilter, eventCode: picked?.key?.code), id:\.self) { i in
                            Divider()
                            let code = Keys.functionCodes[i]
                            let bindings = model.systems.filter { $0.shortcut.code == code }
                            let matches = items.filter { $0.shortcut.code == code }
                            GridRow {
                                Keycaps(["F\(i+1)"]).id(code)
                                    .foregroundStyle(picked?.key?.code == code ? ink : Color.primary)
                                    .overlay(alignment: .leading) {
                                        if keyFilter == i || picked?.key?.code == code {
                                            Capsule().fill(ink).frame(width: 3, height: 18).offset(x: -8)
                                        }
                                    }
                                Text(model.topRow[i] ?? (i < 12 ? "未读取" : "—")).foregroundStyle(.secondary)
                                VStack(alignment:.leading) {
                                    if bindings.isEmpty { Text("—").foregroundStyle(.secondary) }
                                    ForEach(bindings,id:\.id) { b in
                                        VStack(alignment:.leading) { Keycaps(model.caps(b.shortcut)); Text(b.label).meta() }
                                    }
                                }.frame(maxWidth:.infinity,alignment:.leading)
                                VStack(alignment:.leading,spacing:5) {
                                    if matches.isEmpty { Text(model.catalogs[app]?.available == true ? "—" : "未读取").meta() }
                                    ForEach(Array(matches.enumerated()),id:\.offset) { _, command in
                                        let hit = model.catalogs[app]?.isSystemMenu(command) != true && bindings.contains { $0.shortcut == command.shortcut }
                                        VStack(alignment:.leading) { Keycaps(model.caps(command.shortcut)); Text((command.title.isEmpty ? model.name(app) : command.title) + (hit ? " · 同键" : "")).meta() }.foregroundStyle(hit ? (scheme == .dark ? HR.Color.cautionDark : HR.Color.cautionLight) : Color.primary)
                                    }
                                }.frame(maxWidth:.infinity,alignment:.leading)
                            }
                        }
                    }.surface()
                }.padding(panel.page)
            }
        }
    }
}

private struct ShortcutStatusBadge: View {
    @Environment(\.colorScheme) private var scheme
    let status: Dashboard.ShortcutRow.Status

    var body: some View {
        let (symbol, color): (String, Color) = switch status {
        case .available: ("checkmark.circle.fill", scheme == .dark ? HR.Color.readyDark : HR.Color.readyLight)
        case .unavailable: ("minus.circle", .secondary)
        case .sameKey: ("equal.circle", .secondary)
        }
        Label(status.rawValue, systemImage: symbol)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(color)
            .frame(width: 74, height: 24)
            .background(color.opacity(0.10), in: Capsule())
            .fixedSize()
    }
}
