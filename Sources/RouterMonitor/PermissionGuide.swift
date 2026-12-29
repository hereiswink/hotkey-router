import AppKit
import SwiftUI
import RouterDesign

struct PermissionSteps: Equatable {
    var accessibility: Bool
    var inputMonitoring: Bool
    var preferred: PrivacyPane?

    func granted(_ pane: PrivacyPane) -> Bool {
        pane == .accessibility ? accessibility : inputMonitoring
    }

    var next: PrivacyPane? {
        if let preferred, !granted(preferred) { return preferred }
        if !accessibility { return .accessibility }
        return inputMonitoring ? nil : .inputMonitoring
    }

    var completed: Int { (accessibility ? 1 : 0) + (inputMonitoring ? 1 : 0) }
}

enum GuidePlacement {
    // WindowServer origins are top-left. Convert relative to the selected display.
    static func frame(beside bounds: CGRect, display: CGRect, screen: CGRect,
                      visible: CGRect, size: CGSize) -> CGRect {
        let target = CGRect(x: screen.minX + bounds.minX - display.minX,
                            y: screen.maxY - (bounds.maxY - display.minY),
                            width: bounds.width, height: bounds.height)
        let gap: CGFloat = 12
        let right = target.maxX + gap
        let left = target.minX - gap - size.width
        // On narrow displays prefer the sidebar over covering the permission switches.
        let x = right + size.width <= visible.maxX ? right : left
        let y = target.maxY - size.height - 36
        return CGRect(x: max(visible.minX, min(x, visible.maxX - size.width)),
                      y: max(visible.minY, min(y, visible.maxY - size.height)),
                      width: size.width, height: size.height)
    }
}

struct PermissionGuideView: View {
    let steps: PermissionSteps
    let opened: PrivacyPane?
    let failed: Bool
    let open: (PrivacyPane) -> Void
    let close: () -> Void
    var application = Bundle.main.bundleURL
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("热键路由 · 权限引导").font(.headline)
                Spacer()
                Text("\(steps.completed) / 2").meta()
                Button(action: close) { Image(systemName: "xmark") }
                    .iconButton().accessibilityLabel("关闭引导").keyboardShortcut(.cancelAction)
            }
            HStack(spacing: 12) {
                step(.accessibility)
                step(.inputMonitoring)
            }
            if let pane = steps.next {
                Text("开启\(pane.title)").font(.title2.bold())
                Text(pane == .accessibility ? "读取菜单中的快捷键，并按你的选择执行菜单命令。" :
                     "识别实际按下的组合键，核对哪个应用响应。不保存输入正文。")
                    .fixedSize(horizontal: false, vertical: true)
                Text("在「系统设置 → 隐私与安全性 → \(pane.title)」中，打开「热键路由」旁的开关。")
                    .fixedSize(horizontal: false, vertical: true)
                dragRow
                if failed {
                    Text("没有打开设置页，请按上方路径手动前往。").foregroundStyle(RouterTheme.danger(scheme))
                } else if opened == pane {
                    Text("正在检查授权。如果系统提示重新打开应用，请按提示操作。").meta()
                } else if let opened, steps.granted(opened) {
                    Text("\(opened.title)已开启。点下方按钮继续。").meta()
                }
                HStack {
                    Button("稍后再说", action: close).quietButton()
                    Spacer()
                    Button(opened == pane ? "重新打开设置" : "前往\(pane.title)") { open(pane) }.primaryButton()
                }
            } else {
                Label("两项权限已开启", systemImage: "checkmark.circle.fill").font(.title2.bold())
                Text("可回到首页体检。键盘监听可用时，可在「快捷键实验室」检测按键。自动路由沿用原有设置。")
                    .fixedSize(horizontal: false, vertical: true)
                Button("返回热键路由", action: close).primaryButton()
            }
        }
        .padding(18).frame(width: 326, alignment: .leading)
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(accent)
    }

    private func step(_ pane: PrivacyPane) -> some View {
        let granted = steps.granted(pane)
        let current = steps.next == pane
        let color: Color = granted ? (scheme == .dark ? HR.Color.readyDark : HR.Color.readyLight) :
            current ? RouterTheme.emphasis(scheme) : .secondary
        return VStack(alignment: .leading, spacing: 7) {
            Capsule().fill(color.opacity(granted || current ? 1 : 0.2)).frame(height: 3)
            Label(pane.title, systemImage: granted ? "checkmark.circle.fill" : current ? "circle.inset.filled" : "circle")
                .font(.subheadline.weight(.medium)).foregroundStyle(color)
                .accessibilityValue(granted ? "已授权" : current ? "当前步骤" : "未授权")
        }
    }

    private var dragRow: some View {
        HStack(spacing: 12) {
            if application.pathExtension == "app" {
                Image(nsImage: NSWorkspace.shared.icon(forFile: application.path))
                    .resizable().frame(width: 48, height: 48)
                    .onDrag { NSItemProvider(object: application as NSURL) }
                    .accessibilityLabel("拖动热键路由到权限列表")
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("列表里找不到？").fontWeight(.medium)
                Text("把图标拖进列表，或点「＋」添加应用。").meta().fixedSize(horizontal: false, vertical: true)
                if application.pathExtension == "app" {
                    Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([application]) }
                        .buttonStyle(.link).font(.callout)
                }
            }
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.055), in: .rect(cornerRadius: 12))
    }
}

/// Only an explicit user action opens System Settings. The guide never operates a switch.
@MainActor
final class PermissionGuide {
    private var panel: NSPanel?
    private var follow: Task<Void, Never>?
    private var steps = PermissionSteps(accessibility: false, inputMonitoring: false)
    private var opened: PrivacyPane?
    private var failed = false
    private weak var parent: NSWindow?

    func show(_ preferred: PrivacyPane? = nil) {
        dismiss()
        parent = NSApp.mainWindow
        steps = PermissionSteps(accessibility: AXIsProcessTrusted(),
                                inputMonitoring: CGPreflightListenEventAccess(), preferred: preferred)
        let window = NSPanel(contentRect: .zero, styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        window.title = "热键路由权限引导"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel = window
        render()
        if let area = parent?.screen?.visibleFrame ?? NSScreen.main?.visibleFrame {
            window.setFrame(PanelLayout.centered(window.frame.size, in: area), display: true)
        }
        window.makeKeyAndOrderFront(nil)
        follow = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, let self, self.panel != nil else { return }
                await self.position()
            }
        }
    }

    // Reuse the monitor's permission checks, including after returning from Settings.
    func update(ax: Bool, listen: Bool) {
        guard panel != nil, steps.accessibility != ax || steps.inputMonitoring != listen else { return }
        steps.accessibility = ax
        steps.inputMonitoring = listen
        failed = false
        render()
    }

    private func render() {
        guard let panel else { return }
        let content = PermissionGuideView(steps: steps, opened: opened, failed: failed, open: { [weak self] pane in
            guard let self, let url = pane.destination else { return }
            self.failed = !NSWorkspace.shared.open(url)
            self.opened = self.failed ? nil : pane
            self.render()
        }, close: { [weak self] in
            guard let self else { return }
            let owner = self.parent
            self.dismiss()
            NSApp.activate(ignoringOtherApps: true)
            owner?.makeKeyAndOrderFront(nil)
        })
        let host = NSHostingView(rootView: content)
        panel.contentView = host
        panel.setContentSize(host.fittingSize)
    }

    private func position() async {
        guard let panel, let front = NSWorkspace.shared.frontmostApplication else { return }
        if front.processIdentifier == getpid() {
            if !panel.isVisible { panel.orderFront(nil) }
            return
        }
        guard front.bundleIdentifier == "com.apple.systempreferences" else {
            if panel.isVisible { panel.orderOut(nil) }
            return
        }
        let pid = front.processIdentifier
        let rect = await Task.detached(priority: .utility) {
            WindowSnapshot.rows().flatMap { WindowSnapshot.frontWindow(pid, rows: $0) }
        }.value
        guard !Task.isCancelled, self.panel === panel, NSWorkspace.shared.frontmostApplication == front else { return }
        guard let rect, let screen = NSScreen.forWindow(rect), let display = screen.displayBounds else {
            panel.orderOut(nil)
            return
        }
        let frame = GuidePlacement.frame(beside: rect, display: display, screen: screen.frame,
                                         visible: screen.visibleFrame, size: panel.frame.size)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    func dismiss() {
        follow?.cancel()
        follow = nil
        panel?.orderOut(nil)
        panel = nil
        parent = nil
        opened = nil
        failed = false
    }
}
