import AppKit
import SwiftUI
import RouterDesign
import RouterCore

@MainActor
final class PickerFocus: ObservableObject {
    @Published var row = Destination.foreground
    @Published var remembering = false
}

@MainActor
enum RoutePanel {
    static let cardSize = CGSize(width: HR.Window.chooserWidth, height: HR.Window.chooserHeight)
    static func show(front: NSRunningApplication, peer: NSRunningApplication?, title: String, external: String, keys: [String], hints: Bool, focus: PickerFocus = PickerFocus(), preview: Dashboard? = nil, binding: RouterCore.Binding? = nil,
                     screen: NSScreen? = nil, choose: @escaping (SelectionIntent) -> Void) -> NSPanel {
        let bid = binding?.key.scope.app.bundle
        let other = binding?.external.ownerBundle
        let content = RouteCard(localTitle: title, localName: preview?.name(bid) ?? front.localizedName ?? "前台应用",
                                peerName: preview?.name(other) ?? peer?.localizedName ?? peer?.bundleIdentifier ?? "macOS",
                                localIcon: preview?.image(bid) ?? front.icon, peerIcon: preview?.image(other) ?? peer?.icon, external: external, keys: keys, hints: hints, demo: preview != nil, focus: focus, choose: choose)
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: cardSize),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.animationBehavior = .none
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        if preview != nil {
            panel.styleMask = [.borderless,.titled,.closable]
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
        }
        let host = NSHostingView(rootView: content)
        host.sizingOptions = []
        panel.setContentSize(cardSize)
        panel.contentView = host
        if let area = (screen ?? NSScreen.main)?.visibleFrame {
            panel.setFrameOrigin(PanelLayout.centered(panel.frame.size, in: area).origin)
        }
        if preview != nil {
            panel.makeKeyAndOrderFront(nil)
        } else { panel.orderFrontRegardless() }
        return panel
    }
}

struct RouteCard: View {
    @Environment(\.colorScheme) private var scheme
    let localTitle: String
    let localName: String
    let peerName: String
    let localIcon: NSImage?
    let peerIcon: NSImage?
    let external: String
    let keys: [String]
    let hints: Bool
    let demo: Bool
    @ObservedObject var focus: PickerFocus
    let choose: (SelectionIntent) -> Void
    @State private var session = SelectionSession()

    var body: some View {
        VStack(spacing: HR.Space.group) {
            HStack {
                Text(demo ? "预览 · 不执行或记住" : "选择应用").font(.system(size: HR.FontSize.panel, weight: .semibold)).fixedSize()
                if !demo {
                    Text("偏好仅对当前应用生效").lineLimit(1).meta().help(localName)
                }
                Spacer()
                Keycaps(keys)
            }
            ForEach(Destination.allCases, id: \.self) { dest in
                let local = dest == .foreground
                let image = local ? localIcon : peerIcon
                ChoiceRow(target: dest, action: local ? localTitle : external,
                          app: local ? localName : peerName,
                          icon: image.map { Image(nsImage: $0).resizable() } ?? Image(systemName: "globe"),
                          highlighted: focus.row == dest, remembering: focus.remembering,
                          followsHighlight: demo) { event in
                    if case .highlight(let direction) = event { focus.row = direction }
                    if let intent = session.accept(event) { choose(intent) }
                }
            }
            HStack(spacing: HR.Space.small) {
                if hints {
                    let number = focus.row.rawValue
                    let numberKey = String(number)
                    Keycaps([numberKey])
                    Text("仅本次").fixedSize()
                    Divider().frame(height: 14)
                    Keycaps(["⌘",numberKey])
                    Text("执行并记住").fixedSize().foregroundStyle(focus.remembering ? RouterTheme.emphasis(scheme) : .secondary)
                }
                Spacer()
                Button("Esc 取消") { choose(.cancel) }.quietButton().keyboardShortcut(.cancelAction)
            }.font(.system(size: HR.FontSize.caption)).foregroundStyle(.secondary)
                .frame(height:HR.Control.keyHeight)
        }
        .onMoveCommand { direction in
            if direction == .up { focus.row = .foreground }
            if direction == .down { focus.row = .external }
        }
        .padding(HR.Space.panel)
        .frame(width: RoutePanel.cardSize.width, height: RoutePanel.cardSize.height)
        .modifier(MenuSurface(centered:true))
    }
}

/// This sheet deliberately has no Dashboard, router or storage reference.
struct ExampleChooser: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var focus = PickerFocus()
    @State private var result: SelectionIntent?
    @State private var round = 0

    var body: some View {
        VStack(spacing: 14) {
            Text("在 IntelliJ IDEA 中按下 ⇧⌘A").font(.headline)
            if let result {
                VStack(spacing: 14) {
                    Text(Self.explain(result))
                    Text("演示没有执行操作，也没有保存偏好。").meta()
                    Button("再试一次") {
                        focus.row = .foreground
                        round += 1
                        self.result = nil
                    }
                    .primaryButton()
                }.frame(width: RoutePanel.cardSize.width, height: RoutePanel.cardSize.height).multilineTextAlignment(.center)
                    .modifier(MenuSurface(continuing:true, centered:true))
                Text("只在当前应用记住选择。即使没有回执，也会保存偏好。").meta().hidden()
            } else {
                RouteCard(localTitle: "查找操作", localName: "IntelliJ IDEA", peerName: "Lark",
                          localIcon: nil, peerIcon: nil, external: "截图", keys: ["⇧","⌘","A"],
                          hints: true, demo: true, focus: focus) { select($0) }
                    .id(round)
                Text("只在当前应用记住选择。即使没有回执，也会保存偏好。").meta()
            }
            Button("结束体验") { dismiss() }.secondaryButton()
        }.padding(24)
    }

    private func select(_ intent: SelectionIntent) {
        guard result == nil else { return }
        if intent == .cancel { dismiss() } else { result = intent }
    }

    nonisolated static func explain(_ intent: SelectionIntent) -> String {
        switch intent {
        case .once(let target): return target == .foreground ? "仅本次查找操作，下次仍会询问。" : "仅本次截图，下次仍会询问。"
        case .remember(.foreground): return "已记住选择，下次在 IDEA 中使用查找操作。回到首页选「每次询问」即可撤销。"
        case .remember(.external): return "已记住选择，下次在 IDEA 中使用 Lark。本次截图未收到回执。"
        case .cancel: return "已取消"
        }
    }
}
