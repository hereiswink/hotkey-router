import SwiftUI
import RouterCore
import RouterDesign

@main
struct HotkeyRouterApp: App {
    var body: some Scene {
        Window("热键路由", id: "preview") {
            PreviewScreen().tint(RouterTheme.accent)
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)
    }
}

/// Local sample only. No system-wide listener, persistence or app automation.
private struct PreviewScreen: View {
    @State private var session = SelectionSession()
    @FocusState private var acceptsNavigation: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("选择应用").font(.system(size: HR.FontSize.panel, weight: .semibold))
                Text("预览").font(.system(size: HR.FontSize.caption, weight: .medium))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .foregroundStyle(RouterTheme.emphasis(scheme))
                    .background(RouterTheme.accent.opacity(0.1), in: Capsule())
                Spacer()
                Keycaps(["⇧", "⌘", "A"])
            }
            .padding(.bottom, HR.Space.group)
            VStack(spacing: 8) {
                ForEach(Destination.allCases, id: \.self) { target in
                    ChoiceRow(target: target, action: name(target),
                              app: target == .foreground ? "IntelliJ IDEA" : "Lark",
                              icon: Image(systemName: target == .foreground ? "magnifyingglass" : "camera"),
                              highlighted: session.highlighted == target, followsHighlight: true) { event in
                        session.accept(event)
                    }
                }
            }
            .disabled(session.outcome != nil)

            Spacer(minLength: 8)
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(feedback).font(.system(size: HR.FontSize.body, weight: .medium))
                    Text("仅供预览，不会执行或记住").font(.system(size: HR.FontSize.caption)).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                Spacer()
                if session.outcome == nil {
                    Button("取消") { session.accept(.cancel) }
                        .keyboardShortcut(.cancelAction)
                } else {
                    Button("再试一次") {
                        session = SelectionSession()
                        acceptsNavigation = true
                    }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(HR.Space.panel)
        .frame(width: HR.Window.chooserWidth, height: HR.Window.chooserHeight)
        .focusable()
        .focused($acceptsNavigation)
        .focusEffectDisabled()
        .onAppear { acceptsNavigation = true }
        .onMoveCommand { direction in
            if direction == .up { session.accept(.highlight(.foreground)) }
            if direction == .down { session.accept(.highlight(.external)) }
        }
        .onKeyPress(.return) {
            guard session.outcome == nil else { return .ignored }
            session.accept(.confirm)
            return .handled
        }
    }

    private func name(_ target: Destination) -> String {
        target == .foreground ? "查找操作" : "截图"
    }

    private var feedback: String {
        switch session.outcome {
        case .cancel: return "已取消选择"
        case .once(let target): return "已选择“\(name(target))”，仅本次"
        case .remember(let target): return "已选择“\(name(target))”，模拟记住此选择"
        case nil: return "回车选择“\(name(session.highlighted))”  ·  Esc 取消"
        }
    }
}
