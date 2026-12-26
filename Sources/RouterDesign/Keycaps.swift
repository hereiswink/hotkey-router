import SwiftUI

public enum RouterTheme {
    public static let accent: Color = HR.Color.accent

    public static func emphasis(_ scheme: ColorScheme) -> Color {
        switch scheme {
        case .dark: HR.Color.inkDark
        default: HR.Color.inkLight
        }
    }
}

/// Read-only keycaps may grow with the dashboard. Never shrink below the
/// standard key size or resize the interactive keys in the chooser.
package struct KeyMetrics: Equatable {
    package let width, height, font: CGFloat
    package init(scale: CGFloat = 1) {
        let factor = min(1.14, max(1, scale))
        width = (HR.Control.keyWidth * factor).rounded()
        height = (HR.Control.keyHeight * factor).rounded()
        font = (HR.FontSize.caption * factor).rounded()
    }
}

private enum KeyMetricsKey: EnvironmentKey {
    static let defaultValue = KeyMetrics()
}

extension EnvironmentValues {
    package var keyMetrics: KeyMetrics {
        get { self[KeyMetricsKey.self] }
        set { self[KeyMetricsKey.self] = newValue }
    }
}

private struct KeyFace: View {
    let glyph: String
    let actionable: Bool
    @Environment(\.keyMetrics) private var metrics

    var body: some View {
        let rim = RoundedRectangle(cornerRadius: HR.Radius.key, style: .continuous)
        let depth: CGFloat = actionable ? HR.Control.keyDepth : 1
        let pointSize = actionable ? HR.FontSize.section : metrics.font
        let width = actionable ? HR.Control.keyAction : metrics.width
        let height = actionable ? HR.Control.keyAction : metrics.height

        Text(verbatim: glyph)
            .font(.system(size: pointSize, weight: .semibold, design: .rounded)).monospacedDigit()
            .padding(.horizontal, HR.Space.keyInset)
            .frame(minWidth: width, minHeight: height)
            .background {
                rim.fill(Color.primary.opacity(actionable ? 0.16 : 0.07)).offset(y: depth)
                rim.fill(Color(nsColor: .controlBackgroundColor))
                rim.strokeBorder(.primary.opacity(0.14), lineWidth: 1)
            }
    }
}

public struct Keycaps: View {
    private let sequence: [String]
    private let raised: Bool

    public init(_ keys: [String], interactive: Bool = false) {
        sequence = keys
        raised = interactive
    }

    package var spoken: String {
        sequence.map(HR.pronounce).joined(separator: " 加 ")
    }

    // Keep the spacing identical across rows, regardless of app name.
    package static func spacing(for count: Int) -> CGFloat { count >= 5 ? 1 : HR.Space.keyGap }
    package static func connectorSize(for count: Int) -> CGFloat { count >= 5 ? 9 : HR.FontSize.connector }

    public var body: some View {
        HStack(spacing: Self.spacing(for: sequence.count)) {
            ForEach(Array(sequence.enumerated()), id: \.offset) { position, glyph in
                KeyFace(glyph: glyph, actionable: raised)
                if position + 1 < sequence.count {
                    Text(verbatim: "+")
                        .foregroundStyle(.secondary)
                        .font(.system(size: Self.connectorSize(for: sequence.count), weight: .medium))
                }
            }
        }
        .fixedSize(horizontal: true, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken))
    }
}

struct KeyActionStyle: ButtonStyle {
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) var reduced
    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let tint = RouterTheme.accent.opacity(pressed ? 0.18 : (hovered ? 0.09 : 0))
        let background = RoundedRectangle(cornerRadius: HR.Radius.button)
        return configuration.label.background(background.fill(tint))
            .onHover { hovered = $0 }
            .offset(y: reduced || !pressed ? 0 : HR.Control.keyDepth)
    }
}
