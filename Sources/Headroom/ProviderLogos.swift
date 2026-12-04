import AppKit
import SwiftUI
import HeadroomCore

/// Vector brand glyphs for each provider — drawn identically in AppKit
/// (`MenuBarIcon`) and SwiftUI (`MenuContentView`, `AccountRowView`).
enum ProviderLogos {
    static func accentColor(for provider: Provider) -> Color {
        switch provider {
        case .anthropic: Color(red: 0.85, green: 0.47, blue: 0.34) // Claude terracotta
        case .openai: Color(red: 0.08, green: 0.67, blue: 0.52)    // Codex emerald
        case .antigravity: Color(red: 0.48, green: 0.63, blue: 1.0) // Antigravity indigo-sky
        }
    }

    /// Draws the provider's logo centered in `rect` using the current fill/stroke color.
    static func draw(_ provider: Provider, in rect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }

        switch provider {
        case .anthropic:
            drawClaudeSpark(in: rect)
        case .openai:
            drawOpenAIKnot(in: rect)
        case .antigravity:
            drawAntigravitySparkle(in: rect)
        }
    }

    /// 8-ray Claude starburst spark.
    private static func drawClaudeSpark(in rect: NSRect) {
        let cx = rect.midX
        let cy = rect.midY
        let outerR = min(rect.width, rect.height) * 0.48
        let innerR = outerR * 0.24
        let rayWidth = max(1.1, outerR * 0.24)

        let path = NSBezierPath()
        for i in 0..<8 {
            let angle = CGFloat(i) * (.pi / 4)
            let dx = cos(angle)
            let dy = sin(angle)
            let start = NSPoint(x: cx + dx * innerR, y: cy + dy * innerR)
            let end = NSPoint(x: cx + dx * outerR, y: cy + dy * outerR)
            path.move(to: start)
            path.line(to: end)
        }
        path.lineWidth = rayWidth
        path.lineCapStyle = .round
        path.stroke()

        let hubR = innerR * 0.95
        NSBezierPath(ovalIn: NSRect(x: cx - hubR, y: cy - hubR, width: hubR * 2, height: hubR * 2)).fill()
    }

    /// OpenAI / Codex 6-petal geometric blossom knot.
    private static func drawOpenAIKnot(in rect: NSRect) {
        let cx = rect.midX
        let cy = rect.midY
        let r = min(rect.width, rect.height) * 0.44
        let petalR = r * 0.52
        let offset = r * 0.44
        let strokeW = max(1.05, r * 0.22)

        for i in 0..<6 {
            let angle = CGFloat(i) * (.pi / 3) - (.pi / 6)
            let px = cx + cos(angle) * offset
            let py = cy + sin(angle) * offset
            let oval = NSBezierPath(ovalIn: NSRect(
                x: px - petalR, y: py - petalR,
                width: petalR * 2, height: petalR * 2
            ))
            oval.lineWidth = strokeW
            oval.stroke()
        }
    }

    /// Antigravity / Gemini 4-point curved sparkle star.
    private static func drawAntigravitySparkle(in rect: NSRect) {
        let cx = rect.midX
        let cy = rect.midY
        let rx = rect.width * 0.48
        let ry = rect.height * 0.48
        let waist = 0.20

        let top = NSPoint(x: cx, y: cy + ry)
        let right = NSPoint(x: cx + rx, y: cy)
        let bottom = NSPoint(x: cx, y: cy - ry)
        let left = NSPoint(x: cx - rx, y: cy)

        let path = NSBezierPath()
        path.move(to: top)
        path.curve(
            to: right,
            controlPoint1: NSPoint(x: cx + rx * waist, y: cy + ry * waist),
            controlPoint2: NSPoint(x: cx + rx * waist, y: cy + ry * waist)
        )
        path.curve(
            to: bottom,
            controlPoint1: NSPoint(x: cx + rx * waist, y: cy - ry * waist),
            controlPoint2: NSPoint(x: cx + rx * waist, y: cy - ry * waist)
        )
        path.curve(
            to: left,
            controlPoint1: NSPoint(x: cx - rx * waist, y: cy - ry * waist),
            controlPoint2: NSPoint(x: cx - rx * waist, y: cy - ry * waist)
        )
        path.curve(
            to: top,
            controlPoint1: NSPoint(x: cx - rx * waist, y: cy + ry * waist),
            controlPoint2: NSPoint(x: cx - rx * waist, y: cy + ry * waist)
        )
        path.close()
        path.fill()
    }
}

struct ProviderLogoView: View {
    let provider: Provider
    var size: CGFloat = 13

    var body: some View {
        Image(nsImage: rendered)
            .renderingMode(.template)
            .resizable()
            .frame(width: size, height: size)
            .foregroundStyle(ProviderLogos.accentColor(for: provider))
    }

    private var rendered: NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            NSColor.black.setFill()
            NSColor.black.setStroke()
            ProviderLogos.draw(provider, in: rect.insetBy(dx: 0.5, dy: 0.5))
            return true
        }
        image.isTemplate = true
        return image
    }
}
