import AppKit
import RouterCore

/// Visual acknowledgement of a picker choice, not a dispatch receipt.
struct MenuChoice {
    let destination: Destination
    let expiresAt: TimeInterval

    init?(_ intent: SelectionIntent, automatic: Bool, now: TimeInterval) {
        guard !automatic else { return nil }
        switch intent {
        case .once(let target), .remember(let target): destination = target
        case .cancel: return nil
        }
        expiresAt = now + 1
    }
}

enum MenuMark: CaseIterable {
    case routing, foreground, external, paused, attention

    init(paused: Bool, blocked: Bool, authorized: Bool, choice: MenuChoice?, now: TimeInterval) {
        if paused { self = .paused }
        else if blocked || !authorized { self = .attention }
        else if let choice, now < choice.expiresAt {
            self = choice.destination == .foreground ? .foreground : .external
        } else { self = .routing }
    }

    private var showsChoice: Bool { self == .foreground || self == .external }

    func image() -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            self.draw(in: context)
            return true
        }
        image.isTemplate = !showsChoice
        return image
    }

    private func draw(in ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        // Use opaque ink to avoid seams where the strokes meet in the colour image.
        let ink: NSColor = showsChoice ? .labelColor.withAlphaComponent(1) : .black
        ctx.setLineCap(.round)
        // Centre a 16 × 13 pt glyph in the fixed 20 × 18 pt image. Keep all
        // destination centres on whole points at both 1× and 2× backing scales.
        let stroke: CGFloat = 1.5
        let midY: CGFloat = 9
        ctx.setLineWidth(stroke)

        for branch in [MenuMark.foreground, .external] {
            let dy: CGFloat = branch == .foreground ? 1 : -1
            let y = midY + 4 * dy
            let selected = self == branch
            let color = selected ? branch.accent : ink
            color.setStroke()
            ctx.move(to: CGPoint(x: 7, y: midY))
            ctx.addCurve(to: CGPoint(x: 13, y: y),
                         control1: CGPoint(x: 9.5, y: midY),
                         control2: CGPoint(x: 10.5, y: y))
            ctx.strokePath()
            let key = CGRect(x: 13, y: y - 2.5, width: 5, height: 5)
                .insetBy(dx: stroke / 2, dy: stroke / 2)
            ctx.addPath(CGPath(roundedRect: key, cornerWidth: 1, cornerHeight: 1, transform: nil))
            color.setFill()
            ctx.drawPath(using: selected ? .fillStroke : .stroke)
        }

        ink.setStroke()
        ink.setFill()
        switch self {
        case .routing, .foreground, .external:
            ctx.move(to: CGPoint(x: 5, y: midY))
            ctx.addLine(to: CGPoint(x: 7, y: midY))
            ctx.strokePath()
            let source = CGRect(x: 2, y: midY - 2, width: 4, height: 4)
            ctx.addPath(CGPath(roundedRect: source, cornerWidth: 1, cornerHeight: 1, transform: nil))
            ctx.fillPath()
        case .paused:
            for x: CGFloat in [2.75, 5.25] {
                ctx.move(to: CGPoint(x: x, y: midY - 2.5))
                ctx.addLine(to: CGPoint(x: x, y: midY + 2.5))
            }
            ctx.strokePath()
        case .attention:
            ctx.move(to: CGPoint(x: 4, y: midY))
            ctx.addLine(to: CGPoint(x: 4, y: midY + 3))
            ctx.strokePath()
            ctx.fillEllipse(in: CGRect(x: 3, y: midY - 3.75, width: 2, height: 2))
        }
    }

    private var accent: NSColor {
        let dark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if self == .foreground {
            return dark ? NSColor(srgbRed: 0.4, green: 0.78, blue: 1, alpha: 1)
                        : NSColor(srgbRed: 0, green: 0.36, blue: 0.9, alpha: 1)
        }
        return dark ? NSColor(srgbRed: 0.72, green: 0.62, blue: 1, alpha: 1)
                    : NSColor(srgbRed: 0.43, green: 0.2, blue: 0.89, alpha: 1)
    }
}
