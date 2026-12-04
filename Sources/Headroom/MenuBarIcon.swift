import SwiftUI
import AppKit
import HeadroomCore

/// Renders the menu bar status item as a single template `NSImage` containing
/// each provider's vector logo, percentage, and mini fill bar.
enum MenuBarIcon {
    private static let height: CGFloat = 18
    private static let logoSize: CGFloat = 12
    private static let logoToMetric: CGFloat = 4
    private static let betweenReadings: CGFloat = 10
    private static let compactGaugeWidth: CGFloat = 5
    private static let barHeight: CGFloat = 2
    private static let dotSize: CGFloat = 4
    private static let beforeDot: CGFloat = 6

    private static var textFont: NSFont {
        .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
    }

    @MainActor
    static func label(for model: AppModel) -> some View {
        let rendered: NSImage
        if model.aggregatesMenuBar {
            let agg = model.aggregatedMenuBarReading
            rendered = aggregatedImage(
                fill: agg.fill,
                text: model.showsPercentInMenuBar ? agg.text : nil,
                renewalDue: model.hasRenewalDue()
            )
        } else {
            rendered = image(
                readings: model.menuBarReadings,
                showsPercent: model.showsPercentInMenuBar,
                renewalDue: model.hasRenewalDue()
            )
        }
        return Image(nsImage: rendered)
    }

    /// Single compact 3-bar rstack glyph + aggregated percentage + mini fill bar.
    static func aggregatedImage(
        fill: Double?,
        text: String?,
        renewalDue: Bool = false
    ) -> NSImage {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: textFont,
            .foregroundColor: NSColor.black,
        ]
        let displayText = text ?? (fill == nil ? nil : nil)
        let textSize = displayText.map { ($0 as NSString).size(withAttributes: attributes) } ?? .zero

        var width: CGFloat = logoSize
        if displayText != nil {
            width += logoToMetric + max(textSize.width, 24)
        } else {
            width += logoToMetric + compactGaugeWidth
        }
        if renewalDue { width += beforeDot + dotSize }

        let image = NSImage(size: NSSize(width: ceil(width), height: height), flipped: false) { _ in
            var x: CGFloat = 0
            // Mini 3-bar rstack telemetry glyph
            drawThreeBarGlyph(in: NSRect(x: x, y: (height - logoSize) / 2, width: logoSize, height: logoSize))
            x += logoSize + logoToMetric

            if let displayText {
                let colWidth = max(textSize.width, 24)
                let textX = x + (colWidth - textSize.width) / 2
                let textY = (height - textSize.height) / 2 + 1.5
                (displayText as NSString).draw(at: NSPoint(x: textX, y: textY), withAttributes: attributes)
                drawHorizontalBar(
                    fill: fill,
                    in: NSRect(x: x, y: 1.5, width: colWidth, height: barHeight)
                )
                x += colWidth
            } else {
                drawVerticalGauge(
                    fill: fill,
                    in: NSRect(x: x, y: 2, width: compactGaugeWidth, height: height - 4)
                )
                x += compactGaugeWidth
            }

            if renewalDue {
                x += beforeDot
                NSColor.black.setFill()
                NSBezierPath(ovalIn: NSRect(
                    x: x,
                    y: (height - dotSize) / 2,
                    width: dotSize,
                    height: dotSize
                )).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func drawThreeBarGlyph(in rect: NSRect) {
        let barW: CGFloat = 2.6
        let gap: CGFloat = 1.7
        let heights: [CGFloat] = [0.72, 0.48, 0.92]
        let totalW = CGFloat(heights.count) * barW + CGFloat(heights.count - 1) * gap
        let startX = rect.minX + (rect.width - totalW) / 2
        NSColor.black.setFill()
        for (i, h) in heights.enumerated() {
            let bx = startX + CGFloat(i) * (barW + gap)
            let bh = max(3, rect.height * h)
            NSBezierPath(
                roundedRect: NSRect(x: bx, y: rect.minY, width: barW, height: bh),
                xRadius: 1.0,
                yRadius: 1.0
            ).fill()
        }
    }

    static func image(
        readings: [MenuBarReading],
        showsPercent: Bool,
        renewalDue: Bool = false
    ) -> NSImage {
        if readings.isEmpty {
            return fallbackGlyph()
        }

        let attributes: [NSAttributedString.Key: Any] = [
            .font: textFont,
            .foregroundColor: NSColor.black,
        ]

        struct Item {
            let provider: Provider
            let fill: Double?
            let text: String?
            let textSize: NSSize
        }

        let items: [Item] = readings.map { reading in
            let text = showsPercent ? (reading.text ?? "–") : nil
            let size = text.map { ($0 as NSString).size(withAttributes: attributes) } ?? .zero
            return Item(provider: reading.provider, fill: reading.fill, text: text, textSize: size)
        }

        var width: CGFloat = 0
        for (index, item) in items.enumerated() {
            if index > 0 { width += betweenReadings }
            width += logoSize + logoToMetric
            if item.text != nil {
                width += max(item.textSize.width, 22)
            } else {
                width += compactGaugeWidth
            }
        }
        if renewalDue { width += beforeDot + dotSize }

        let image = NSImage(size: NSSize(width: ceil(width), height: height), flipped: false) { _ in
            var x: CGFloat = 0
            for (index, item) in items.enumerated() {
                if index > 0 { x += betweenReadings }

                // Provider vector logo
                NSColor.black.setFill()
                NSColor.black.setStroke()
                let logoRect = NSRect(
                    x: x,
                    y: (height - logoSize) / 2,
                    width: logoSize,
                    height: logoSize
                )
                ProviderLogos.draw(item.provider, in: logoRect)
                x += logoSize + logoToMetric

                if let text = item.text {
                    let colWidth = max(item.textSize.width, 22)
                    // Percentage text stacked cleanly above a 2pt progress bar
                    let textX = x + (colWidth - item.textSize.width) / 2
                    let textY = (height - item.textSize.height) / 2 + 1.5
                    (text as NSString).draw(at: NSPoint(x: textX, y: textY), withAttributes: attributes)

                    drawHorizontalBar(
                        fill: item.fill,
                        in: NSRect(x: x, y: 1.5, width: colWidth, height: barHeight)
                    )
                    x += colWidth
                } else {
                    drawVerticalGauge(
                        fill: item.fill,
                        in: NSRect(x: x, y: 2, width: compactGaugeWidth, height: height - 4)
                    )
                    x += compactGaugeWidth
                }
            }

            if renewalDue {
                x += beforeDot
                NSColor.black.setFill()
                NSBezierPath(ovalIn: NSRect(
                    x: x,
                    y: (height - dotSize) / 2,
                    width: dotSize,
                    height: dotSize
                )).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func drawHorizontalBar(fill: Double?, in rect: NSRect) {
        let radius = rect.height / 2
        NSColor.black.withAlphaComponent(0.25).setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()

        guard let fill, fill > 0 else { return }
        let ratio = min(max(fill / 100, 0), 1)
        let fillWidth = max(2, rect.width * ratio)
        NSColor.black.setFill()
        NSBezierPath(
            roundedRect: NSRect(x: rect.minX, y: rect.minY, width: fillWidth, height: rect.height),
            xRadius: radius,
            yRadius: radius
        ).fill()
    }

    private static func drawVerticalGauge(fill: Double?, in rect: NSRect) {
        let radius: CGFloat = 2
        let outline = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        outline.lineWidth = 1.1
        NSColor.black.setStroke()
        outline.stroke()

        guard let fill, fill > 0 else { return }
        let inner = rect.insetBy(dx: 1.2, dy: 1.2)
        let ratio = min(max(fill / 100, 0), 1)
        let fillHeight = max(1, inner.height * ratio)
        NSColor.black.setFill()
        NSBezierPath(rect: NSRect(x: inner.minX, y: inner.minY, width: inner.width, height: fillHeight)).fill()
    }

    private static func fallbackGlyph() -> NSImage {
        let image = NSImage(size: NSSize(width: 14, height: height), flipped: false) { _ in
            drawVerticalGauge(fill: nil, in: NSRect(x: 1, y: 2, width: 12, height: height - 4))
            return true
        }
        image.isTemplate = true
        return image
    }
}
