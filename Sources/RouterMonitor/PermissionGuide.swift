import AppKit
import Observation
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

    static func allowsVisibility(for bundleIdentifier: String?, revealingInFinder: Bool) -> Bool {
        guard let bundleIdentifier else { return false }
        if bundleIdentifier == "com.apple.systempreferences" { return true }
        return revealingInFinder && bundleIdentifier == "com.apple.finder"
    }
}

@MainActor
@Observable
final class PermissionGuideModel {
    var steps: PermissionSteps
    var opened: PrivacyPane?
    var recentlyGranted: PrivacyPane?
    var failed = false
    var showDragHelp = false

    init(steps: PermissionSteps = PermissionSteps(accessibility: false, inputMonitoring: false)) {
        self.steps = steps
    }
}

private struct PermissionGuideHostView: View {
    let model: PermissionGuideModel
    let select: (PrivacyPane) -> Void
    let open: (PrivacyPane) -> Void
    let revealInFinder: () -> Void
    let toggleDragHelp: () -> Void
    let close: () -> Void

    var body: some View {
        PermissionGuideView(
            steps: model.steps,
            opened: model.opened,
            failed: model.failed,
            recentlyGranted: model.recentlyGranted,
            showDragHelp: model.showDragHelp,
            select: select,
            open: open,
            revealInFinder: revealInFinder,
            toggleDragHelp: toggleDragHelp,
            close: close
        )
    }
}

struct PermissionGuideView: View {
    let steps: PermissionSteps
    let opened: PrivacyPane?
    let failed: Bool
    var recentlyGranted: PrivacyPane? = nil
    var showDragHelp = false
    var select: ((PrivacyPane) -> Void)? = nil
    let open: (PrivacyPane) -> Void
    var revealInFinder: (() -> Void)? = nil
    var toggleDragHelp: (() -> Void)? = nil
    let close: () -> Void
    var application = Bundle.main.bundleURL

    @Environment(\.colorScheme) private var scheme
    @State private var localDragHelp = false

    private var dragExpanded: Bool {
        toggleDragHelp != nil ? showDragHelp : localDragHelp
    }

    private var readyColor: Color {
        scheme == .dark ? HR.Color.readyDark : HR.Color.readyLight
    }

    private var accentColor: Color {
        RouterTheme.emphasis(scheme)
    }

    private var cardFill: Color {
        scheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.035)
    }

    private var cardStroke: Color {
        scheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.08)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            stepBar
            if let pane = steps.next {
                activeStepBody(for: pane)
            } else {
                completedBody
            }
        }
        .padding(18)
        .frame(width: 326, alignment: .leading)
        .background(.ultraThickMaterial)
        .tint(accent)
        .animation(.easeOut(duration: 0.2), value: steps)
        .animation(.easeOut(duration: 0.2), value: dragExpanded)
    }

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill((steps.next == nil ? readyColor : accentColor).opacity(0.15))
                    .frame(width: 28, height: 28)
                Image(systemName: steps.next == nil ? "checkmark.seal.fill" : "hand.raised.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(steps.next == nil ? readyColor : accentColor)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("权限引导").font(.system(size: 14, weight: .semibold))
                Text("纯本地运行 · 无需屏幕录制").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(steps.completed) / 2")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(steps.next == nil ? readyColor : .secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background((steps.next == nil ? readyColor.opacity(0.14) : cardFill), in: Capsule())
            Button(action: close) { Image(systemName: "xmark") }
                .iconButton()
                .accessibilityLabel("关闭引导")
                .keyboardShortcut(.cancelAction)
        }
    }

    private var stepBar: some View {
        HStack(spacing: 8) {
            stepPill(.accessibility, index: 1)
            stepPill(.inputMonitoring, index: 2)
        }
    }

    private func stepPill(_ pane: PrivacyPane, index: Int) -> some View {
        let granted = steps.granted(pane)
        let current = steps.next == pane
        let tint: Color = granted ? readyColor : current ? accentColor : .secondary
        let pill = HStack(spacing: 6) {
            if granted {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(readyColor)
            } else {
                Text("\(index)")
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .foregroundStyle(current ? .white : .secondary)
                    .frame(width: 17, height: 17)
                    .background(current ? accentColor : Color.secondary.opacity(0.22), in: Circle())
            }
            Text(pane.title)
                .font(.system(size: 12.5, weight: current || granted ? .semibold : .medium))
                .foregroundStyle(current || granted ? .primary : .secondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(current ? tint.opacity(0.11) : granted ? readyColor.opacity(0.08) : cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(current ? tint.opacity(0.45) : granted ? readyColor.opacity(0.28) : cardStroke, lineWidth: 1)
        )
        .accessibilityValue(granted ? "已授权" : current ? "当前步骤" : "未授权")

        return Group {
            if let select, !granted, !current {
                Button { select(pane) } label: { pill }
                    .buttonStyle(.plain)
            } else {
                pill
            }
        }
    }

    @ViewBuilder
    private func activeStepBody(for pane: PrivacyPane) -> some View {
        if let done = recentlyGranted ?? (opened != nil && opened != pane && steps.granted(opened!) ? opened : nil) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(readyColor)
                Text("\(done.title)已开启，继续完成最后一步").font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(readyColor)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(readyColor.opacity(0.11), in: .rect(cornerRadius: 9))
        }

        // Visual System Settings switch mock card — makes the target unmistakable at a glance
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                Image(systemName: "gearshape.fill").font(.system(size: 10.5))
                Text("系统设置 › 隐私与安全性 › \(pane.title)")
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                appIconView(size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text("热键路由").font(.system(size: 13, weight: .semibold))
                    Text("在列表中打开此开关").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                mockSwitch
            }
            .padding(10)
            .background(scheme == .dark ? HR.Color.paperDark : HR.Color.paper, in: .rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(cardStroke, lineWidth: 1))

            Text(pane == .accessibility
                 ? "仅用于读取前台菜单快捷键并执行你选择的命令，不读取窗口正文。"
                 : "仅用于识别实体组合按键，100% 本地处理，不记录日常打字内容。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardFill, in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(cardStroke, lineWidth: 1))

        if failed {
            HStack(alignment: .top, spacing: 7) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(RouterTheme.danger(scheme))
                Text("未能自动打开系统设置，请按上方路径手动前往。")
                    .font(.system(size: 12))
                    .foregroundStyle(RouterTheme.danger(scheme))
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if opened == pane {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("正在等待授权… 如系统提示重新打开应用，请按提示操作。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(accentColor.opacity(0.08), in: .rect(cornerRadius: 9))
        }

        // Collapsible drag-and-drop fallback so the primary view stays clean and uncluttered
        VStack(alignment: .leading, spacing: 8) {
            Button {
                if let toggleDragHelp { toggleDragHelp() } else { localDragHelp.toggle() }
            } label: {
                HStack(spacing: 5) {
                    Text("列表里找不到「热键路由」？")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: dragExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if dragExpanded {
                dragFallbackCard
            }
        }
        .padding(.horizontal, 2)

        HStack(spacing: 10) {
            Button("稍后再说", action: close).quietButton()
            Spacer()
            Button(opened == pane ? "重新打开设置" : "前往\(pane.title)") { open(pane) }
                .primaryButton()
        }
    }

    private var completedBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(readyColor)
                    Text("两项权限已就绪").font(.system(size: 17, weight: .bold))
                }
                Text("现在可以回到首页开始快捷键体检，或在「快捷键实验室」实测组合键。自动路由沿用你的原有设置。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(readyColor.opacity(0.1), in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(readyColor.opacity(0.28), lineWidth: 1))

            HStack {
                Spacer()
                Button("返回热键路由", action: close).primaryButton()
            }
        }
    }

    private var mockSwitch: some View {
        ZStack(alignment: .trailing) {
            Capsule()
                .fill(accentColor)
                .frame(width: 34, height: 19)
            Circle()
                .fill(.white)
                .frame(width: 15, height: 15)
                .shadow(color: .black.opacity(0.18), radius: 1.5, y: 1)
                .padding(.trailing, 2)
        }
        .padding(3)
        .overlay(Capsule().stroke(accentColor.opacity(0.4), lineWidth: 1.5))
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func appIconView(size: CGFloat) -> some View {
        if application.pathExtension == "app" {
            Image(nsImage: NSWorkspace.shared.icon(forFile: application.path))
                .resizable()
                .frame(width: size, height: size)
        } else {
            Image(systemName: "command.square.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(accentColor)
                .frame(width: size, height: size)
        }
    }

    private var dragFallbackCard: some View {
        HStack(spacing: 11) {
            if application.pathExtension == "app" {
                Image(nsImage: NSWorkspace.shared.icon(forFile: application.path))
                    .resizable()
                    .frame(width: 38, height: 38)
                    .padding(4)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                            .foregroundStyle(accentColor.opacity(0.6))
                    )
                    .onDrag { NSItemProvider(object: application as NSURL) }
                    .accessibilityLabel("拖动热键路由到权限列表")
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("直接拖动左侧图标进系统设置列表，或点列表左下角「＋」添加。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if application.pathExtension == "app" {
                    Button("在访达中显示应用") {
                        if let revealInFinder {
                            revealInFinder()
                        } else {
                            NSWorkspace.shared.activateFileViewerSelecting([application])
                        }
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 12, weight: .medium))
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardFill, in: .rect(cornerRadius: 11))
    }
}

/// Only an explicit user action opens System Settings. The guide never operates a switch.
@MainActor
final class PermissionGuide {
    private var panel: NSPanel?
    private var hostingView: NSHostingView<PermissionGuideHostView>?
    private var model = PermissionGuideModel()
    private var follow: Task<Void, Never>?
    private weak var parent: NSWindow?
    private var lastSettingsRect: CGRect?
    private var lastPlacedOrigin: CGPoint?
    private var revealingInFinder = false

    func show(_ preferred: PrivacyPane? = nil) {
        dismiss()
        parent = NSApp.mainWindow
        model = PermissionGuideModel(
            steps: PermissionSteps(
                accessibility: AXIsProcessTrusted(),
                inputMonitoring: CGPreflightListenEventAccess(),
                preferred: preferred
            )
        )

        let window = NSPanel(
            contentRect: .zero,
            styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        window.title = "热键路由权限引导"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isMovableByWindowBackground = true
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]

        let root = PermissionGuideHostView(
            model: model,
            select: { [weak self] pane in
                guard let self else { return }
                self.model.steps.preferred = pane
                self.model.failed = false
                self.resizePanelKeepingTop()
            },
            open: { [weak self] pane in
                guard let self, let url = pane.destination else { return }
                self.revealingInFinder = false
                self.model.steps.preferred = pane
                self.model.failed = !NSWorkspace.shared.open(url)
                self.model.opened = self.model.failed ? nil : pane
                self.resizePanelKeepingTop()
            },
            revealInFinder: { [weak self] in
                guard let self else { return }
                self.revealingInFinder = true
                NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
            },
            toggleDragHelp: { [weak self] in
                guard let self else { return }
                self.model.showDragHelp.toggle()
                self.resizePanelKeepingTop()
            },
            close: { [weak self] in
                guard let self else { return }
                let owner = self.parent
                self.dismiss()
                NSApp.activate(ignoringOtherApps: true)
                owner?.makeKeyAndOrderFront(nil)
            }
        )

        let host = NSHostingView(rootView: root)
        window.contentView = host
        window.setContentSize(host.fittingSize)
        panel = window
        hostingView = host

        if let area = parent?.screen?.visibleFrame ?? NSScreen.main?.visibleFrame {
            window.setFrame(PanelLayout.centered(window.frame.size, in: area), display: true)
            lastPlacedOrigin = window.frame.origin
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
        guard panel != nil, model.steps.accessibility != ax || model.steps.inputMonitoring != listen else { return }
        if !model.steps.accessibility && ax {
            model.recentlyGranted = .accessibility
        } else if !model.steps.inputMonitoring && listen {
            model.recentlyGranted = .inputMonitoring
        }
        model.steps.accessibility = ax
        model.steps.inputMonitoring = listen
        model.failed = false
        if model.steps.next == nil {
            model.showDragHelp = false
            revealingInFinder = false
        }
        resizePanelKeepingTop()
    }

    private func resizePanelKeepingTop() {
        guard let panel, let host = hostingView else { return }
        host.layoutSubtreeIfNeeded()
        let newSize = host.fittingSize
        guard abs(panel.frame.height - newSize.height) > 1 || abs(panel.frame.width - newSize.width) > 1 else { return }
        var frame = panel.frame
        let top = frame.maxY
        frame.size = newSize
        frame.origin.y = top - newSize.height
        panel.setFrame(frame, display: true, animate: true)
        lastPlacedOrigin = panel.frame.origin
    }

    private func position() async {
        guard let panel, let front = NSWorkspace.shared.frontmostApplication else { return }
        if front.processIdentifier == getpid() {
            if !panel.isVisible { panel.orderFront(nil) }
            return
        }
        guard GuidePlacement.allowsVisibility(for: front.bundleIdentifier, revealingInFinder: revealingInFinder) else {
            if panel.isVisible { panel.orderOut(nil) }
            return
        }
        // When user clicked "Reveal in Finder", keep guide visible where it sits without chasing Finder windows.
        if front.bundleIdentifier == "com.apple.finder" {
            if !panel.isVisible { panel.orderFrontRegardless() }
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
        let settingsMoved = lastSettingsRect != rect
        let userDragged: Bool = {
            guard let lastPlacedOrigin else { return false }
            return hypot(panel.frame.origin.x - lastPlacedOrigin.x, panel.frame.origin.y - lastPlacedOrigin.y) > 4
        }()
        if settingsMoved || !userDragged {
            let frame = GuidePlacement.frame(beside: rect, display: display, screen: screen.frame,
                                             visible: screen.visibleFrame, size: panel.frame.size)
            if panel.frame != frame {
                panel.setFrame(frame, display: true, animate: lastSettingsRect != nil)
            }
            lastSettingsRect = rect
            lastPlacedOrigin = frame.origin
        }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    func dismiss() {
        follow?.cancel()
        follow = nil
        panel?.orderOut(nil)
        panel = nil
        hostingView = nil
        parent = nil
        lastSettingsRect = nil
        lastPlacedOrigin = nil
        revealingInFinder = false
    }
}
