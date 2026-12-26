import SwiftUI
import RouterCore

public struct ChoiceRow: View {
    @Environment(\.colorScheme) private var scheme
    private enum Part: Hashable { case app, once, remember }
    @FocusState private var focusedPart: Part?
    private let followsHighlight: Bool
    private let target: Destination
    private let action: String
    private let app: String
    private let icon: Image
    private let highlighted: Bool
    private let remembering: Bool
    private let input: (SelectionSession.Input) -> Void

    public init(target: Destination, action: String, app: String, icon: Image,
                highlighted: Bool, remembering: Bool = false, followsHighlight: Bool = false,
                input: @escaping (SelectionSession.Input) -> Void) {
        self.target = target
        self.action = action
        self.app = app
        self.icon = icon
        self.highlighted = highlighted
        self.followsHighlight = followsHighlight
        self.remembering = remembering
        self.input = input
    }

    private var spokenTarget: String {
        action.isEmpty || action == app ? app : app + "，" + action
    }

    public var body: some View {
        HStack(spacing: 0) {
            Button {
                input(.choose(target, remember: false))
            } label: {
                HStack(spacing: HR.Space.group) {
                    icon.font(.system(size: 22))
                        .frame(width: HR.Icon.choice, height: HR.Icon.choice)
                        .foregroundStyle(RouterTheme.emphasis(scheme))
                        .background(Color.primary.opacity(0.045), in: .rect(cornerRadius: HR.Radius.track))
                    VStack(alignment: .leading, spacing: HR.Space.keyInset) {
                        Text(app).font(.system(size: HR.FontSize.action, weight: .semibold)).lineLimit(2)
                        if !action.isEmpty && action != app {
                            Text(action).font(.system(size: HR.FontSize.body)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 6)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focused($focusedPart, equals: .app)
            .focusEffectDisabled()
            .help(spokenTarget)
            .accessibilityLabel("\(spokenTarget)，仅本次")
            keyButton(remember: false)
            keyButton(remember: true)
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(height: HR.Control.choiceRow)
        .background(highlighted ? RouterTheme.accent.opacity(scheme == .dark ? 0.20 : 0.07) : Color.primary.opacity(0.03),
                    in: .rect(cornerRadius: HR.Radius.card))
        .overlay {
            RoundedRectangle(cornerRadius: HR.Radius.card)
                .stroke(highlighted ? RouterTheme.emphasis(scheme).opacity(0.52) : .clear)
                .allowsHitTesting(false)
        }
        .onHover { if $0 { input(.highlight(target)) } }
        .onChange(of: focusedPart) { _, part in
            if part != nil && !highlighted { input(.highlight(target)) }
        }
        .onChange(of: highlighted) { _, active in
            // Only key-window previews may move keyboard focus. Live routing
            // leaves the foreground application in control of the keyboard.
            if followsHighlight && active && focusedPart == nil { focusedPart = .app }
        }
    }

    private func keyButton(remember: Bool) -> some View {
        let digit = String(target.rawValue)
        let keys = remember ? ["⌘", digit] : [digit]
        let chord = Keycaps(keys, interactive: true)
        let hint = remember ? "执行并记住" : "仅本次"
        let part: Part = remember ? .remember : .once
        let emphasized = highlighted && (remembering ? remember : focusedPart == part)
        let tint = RouterTheme.accent.opacity(emphasized ? 0.15 : 0)
        let shortcut = KeyboardShortcut(KeyEquivalent(Character(digit)), modifiers: remember ? .command : [])
        return Button {
            input(.choose(target, remember: remember))
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: HR.Radius.button).fill(tint)
                VStack(spacing: 6) {
                    chord
                    Text(verbatim: hint)
                        .foregroundStyle(emphasized ? RouterTheme.emphasis(scheme) : Color.secondary)
                        .font(.system(size: HR.FontSize.caption))
                }
            }
            .contentShape(Rectangle())
            .frame(width: HR.Control.choiceWidth, height: HR.Control.choiceHeight)
        }
        .accessibilityLabel(Text(verbatim: "\(spokenTarget)，\(hint)，\(chord.spoken)"))
        .keyboardShortcut(shortcut)
        .buttonStyle(KeyActionStyle())
        .focused($focusedPart, equals: part)
        .focusEffectDisabled()
    }
}
