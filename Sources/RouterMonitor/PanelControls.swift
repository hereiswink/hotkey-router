import SwiftUI
import RouterDesign

/// Keep the independent popovers at their designed size. Only the dashboard
/// supplies different metrics, based on its actual content area.
struct PanelMetrics: Equatable {
    let scale: CGFloat
    let vertical: CGFloat

    init(size: CGSize = .init(width: HR.Window.initialWidth, height: HR.Window.initialHeight)) {
        scale = min(1.14, max(0.92, 1 + (size.width - HR.Window.initialWidth) / 2350))
        vertical = min(scale, max(0.92, 1 + (size.height - HR.Window.initialHeight) / 1800))
    }
    func width(_ value: CGFloat) -> CGFloat { (value * scale).rounded() }
    func height(_ value: CGFloat) -> CGFloat { (value * vertical).rounded() }
    var page: CGFloat { width(HR.Space.page) }
    var sidebar: CGFloat { max(174, width(HR.Window.sidebar)) }
    var button: CGFloat { max(32, height(HR.Control.button)) }
    var font: CGFloat { max(13, width(HR.FontSize.body)) }
    var icon: CGFloat { width(15) }
    var compact: Bool { scale < 0.96 }
}

private enum PanelMetricsKey: EnvironmentKey {
    static let defaultValue = PanelMetrics()
}

extension EnvironmentValues {
    var panel: PanelMetrics {
        get { self[PanelMetricsKey.self] }
        set { self[PanelMetricsKey.self] = newValue }
    }
}

struct PanelHeading: ViewModifier {
    let size: CGFloat
    @Environment(\.panel) private var panel
    func body(content: Content) -> some View {
        content.font(.system(size: max(size - 1, panel.width(size)), weight: .semibold))
    }
}

extension RouterTheme {
    static func danger(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 1, green: 0.49, blue: 0.53) : Color(red: 0.71, green: 0.14, blue: 0.24)
    }
}

extension View {
    func primaryButton() -> some View { routerButton(RouterAction(prominent: true)) }
    func secondaryButton() -> some View { routerButton(RouterAction()) }
    func quietButton() -> some View { routerButton(RouterAction(kind: .quiet)) }
    func iconButton(active: Bool = false) -> some View { routerButton(RouterAction(kind: .icon, active: active)) }
    /// Supply an existing focus binding's value for grouped controls.
    /// Menus and sidebar tabs draw their own focus indicator.
    @ViewBuilder func rowButton(showFocus: Bool? = nil) -> some View {
        if let showFocus {
            buttonStyle(RouterAction(kind: .row, showFocus: showFocus)).focusEffectDisabled()
        } else {
            routerButton(RouterAction(kind: .row))
        }
    }

    func routerButton(_ style: RouterAction) -> some View {
        modifier(PanelButtonFocus(style: style))
    }
}

private struct PanelButtonFocus: ViewModifier {
    let style: RouterAction
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        var current = style
        current.showFocus = focused
        return content.buttonStyle(current).focused($focused).focusEffectDisabled()
    }
}

struct RouterAction: ButtonStyle {
    enum Kind { case standard, quiet, icon, row }
    var prominent = false
    var expanded = false
    var kind: Kind = .standard
    var active = false
    var showFocus = false
    @Environment(\.panel) private var panel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: HR.Radius.button, style: .continuous)
        let danger = configuration.role == .destructive
        let ink = danger ? RouterTheme.danger(scheme) : RouterTheme.emphasis(scheme)
        let raised = enabled && (hovered || configuration.isPressed)
        let back = danger ? Color.red : active ? accent : Color.primary
        let fill: Color = prominent ? accent : active ? back.opacity(0.16)
            : kind == .standard || kind == .icon ? back.opacity(scheme == .dark ? 0.12 : 0.055) : .clear
        let inset: CGFloat = kind == .standard ? (expanded ? 8 : panel.width(13)) : kind == .quiet ? 6 : 0
        configuration.label
            .font(.system(size: kind == .icon ? panel.icon : panel.font, weight: prominent || kind == .icon ? .semibold : .medium))
            .lineLimit(kind == .row ? nil : 1)
            .padding(.horizontal, inset)
            .frame(width: kind == .icon ? panel.button : nil)
            .frame(maxWidth: expanded ? .infinity : nil, minHeight: kind == .row ? nil : kind == .quiet ? 26 : panel.button)
            .foregroundStyle(prominent ? HR.Color.onAccent : kind == .row && !danger ? Color.primary : ink)
            .background(fill, in: shape)
            .overlay(shape.fill((prominent ? Color.black : back).opacity(raised ? configuration.isPressed ? 0.18 : 0.09 : 0))
                .allowsHitTesting(false))
            .overlay {
                if showFocus && enabled {
                    shape.inset(by: 2)
                        .strokeBorder(prominent ? Color.white : RouterTheme.emphasis(scheme),
                                      style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                        .allowsHitTesting(false)
                }
            }
            .contentShape(shape)
            .opacity(enabled ? 1 : 0.45)
            .onHover { hovered = $0 }
            .animation(reduced ? nil : .easeOut(duration: 0.12), value: hovered)
    }
}

struct PanelSearch: View {
    let prompt: String
    @SwiftUI.Binding var text: String
    @FocusState private var focused: Bool
    @Environment(\.panel) private var panel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: HR.Radius.button, style: .continuous)
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(prompt, text: $text).textFieldStyle(.plain).focused($focused)
                .focusEffectDisabled().accessibilityLabel(prompt)
            if !text.isEmpty {
                Button { text = ""; focused = true } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }.quietButton().accessibilityLabel("清除搜索")
            }
        }
        .padding(.horizontal, 10).frame(height: panel.button)
        .background(Color(nsColor: .controlBackgroundColor), in: shape)
        .overlay(shape.strokeBorder(focused ? RouterTheme.emphasis(scheme) : .primary.opacity(0.13),
                                    lineWidth: focused ? 1.5 : 1).allowsHitTesting(false))
    }
}

struct PanelSwitch: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.panel) private var panel

    func makeBody(configuration: Configuration) -> some View {
        let height = panel.height(19)
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 9) {
                configuration.label
                Capsule().fill(configuration.isOn ? accent : Color.primary.opacity(0.25))
                    .frame(width: panel.height(34), height: height)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(.white).frame(width: height - 4, height: height - 4)
                            .shadow(color: .black.opacity(0.15), radius: 1, y: 1).padding(2)
                    }
                    .animation(reduced ? nil : .easeOut(duration: 0.15), value: configuration.isOn)
            }.frame(minHeight: 28).contentShape(Rectangle())
        }
        .rowButton()
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}

struct PanelDisclosure: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { configuration.isExpanded.toggle() } label: {
                HStack {
                    configuration.label
                    Spacer()
                    PanelChevron(expanded: configuration.isExpanded)
                }.frame(minHeight: 30).contentShape(Rectangle())
            }.rowButton().accessibilityValue(configuration.isExpanded ? "已展开" : "已收起")
            if configuration.isExpanded { configuration.content }
        }
    }
}

struct PanelChevron: View {
    let expanded: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
            .foregroundStyle(RouterTheme.emphasis(scheme)).frame(width: 18, height: 18)
            .rotationEffect(.degrees(expanded ? 90 : 0))
            .animation(reduced ? nil : .easeOut(duration: 0.15), value: expanded)
            .accessibilityHidden(true)
    }
}

/// Native picker semantics for VoiceOver, with the same focus and selected
/// appearance for every inline filter.
struct PanelSegments<Value: Hashable>: View {
    let title: String
    let choices: [(Value, String)]
    @SwiftUI.Binding var selection: Value
    @Environment(\.panel) private var panel
    @FocusState private var focus: Int?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let selectedFill = scheme == .dark ? Color.primary.opacity(0.14) : HR.Color.paper
        HStack(spacing: 2) {
            ForEach(choices.indices, id: \.self) { index in
                let (value, label) = choices[index]
                let selected = selection == value
                Button { selection = value } label: {
                    Text(label).font(.system(size: panel.font, weight: selected ? .semibold : .regular)).monospacedDigit()
                        .lineLimit(1).frame(maxWidth: .infinity).frame(height: panel.button - 6)
                        .foregroundStyle(selected ? RouterTheme.emphasis(scheme) : Color.primary)
                        .background(selected ? selectedFill : .clear, in: .rect(cornerRadius: HR.Radius.segment))
                        .contentShape(Rectangle())
                }
                .rowButton(showFocus: focus == index).focused($focus, equals: index)
                .onKeyPress(keys: [.leftArrow, .rightArrow]) { key in
                    let next = (index + (key.key == .leftArrow ? -1 : 1) + choices.count) % choices.count
                    focus = next
                    selection = choices[next].0
                    return .handled
                }
            }
        }
        .padding(3).background(Color.primary.opacity(0.065), in: .rect(cornerRadius: HR.Radius.track))
        .accessibilityRepresentation {
            Picker(title, selection: $selection) {
                ForEach(choices.indices, id: \.self) { index in
                    Text(choices[index].1).tag(choices[index].0)
                }
            }.pickerStyle(.segmented)
        }
    }
}

struct RuleActions: View {
    let enabled: Bool
    let preview: () -> Void
    let toggle: () -> Void
    let forget: () -> Void
    @FocusState private var focus: Int?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.panel) private var panel

    var body: some View {
        VStack(spacing: 2) {
            item(0, "预览选择器", "rectangle.on.rectangle", preview)
            item(1, enabled ? "停用规则" : "启用规则", enabled ? "pause.circle" : "play.circle", toggle)
            Divider().padding(.vertical, 3).padding(.horizontal, 8)
            item(2, "忘记规则", "trash", forget)
        }
        .padding(7).frame(width: panel.width(172))
        .background(scheme == .dark ? HR.Color.paperDark : HR.Color.paper)
        .onAppear { focus = 0 }
        .onKeyPress(keys: [.upArrow, .downArrow]) { key in
            let down = key.key == .downArrow
            focus = ((focus ?? (down ? 2 : 0)) + (down ? 1 : 2)) % 3
            return .handled
        }
    }

    private func item(_ index: Int, _ title: String, _ symbol: String, _ run: @escaping () -> Void) -> some View {
        Button(role: index == 2 ? .destructive : nil, action: run) {
            HStack(spacing: 9) {
                Image(systemName: symbol).font(.system(size: panel.icon, weight: .medium))
                    .foregroundStyle(index == 2 ? RouterTheme.danger(scheme) : RouterTheme.emphasis(scheme))
                    .frame(width: 20).accessibilityHidden(true)
                Text(title)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).frame(height: panel.button).contentShape(Rectangle())
        }.rowButton(showFocus: false).focused($focus, equals: index)
        .background(focus == index ? accent.opacity(0.11) : .clear, in: .rect(cornerRadius: HR.Radius.button))
        .onHover { if $0 { focus = index } }
        .onKeyPress(.return) { run(); return .handled }
    }
}

struct RuleMenuButton: View {
    let title: String
    let enabled: Bool
    let preview: () -> Void
    let toggle: () -> Void
    let forget: () -> Void
    @State private var open = false
    var body: some View {
        Button { open.toggle() } label: {
            Image(systemName: "ellipsis")
        }
        .iconButton(active: open).help(title).accessibilityLabel(title)
        .accessibilityValue(open ? "已展开" : "已收起")
        .popover(isPresented: $open, arrowEdge: .bottom) {
            RuleActions(enabled: enabled, preview: { open = false; preview() },
                        toggle: { open = false; toggle() }, forget: { open = false; forget() })
                .onExitCommand { open = false }
        }
    }
}
