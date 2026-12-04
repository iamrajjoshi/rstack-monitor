// Draws the rstack-monitor app icon and writes an .icns (plus optional PNG preview).
//
//     swift Tools/make-icon.swift Resources/AppIcon.icns [Screenshots/icon.png]
import AppKit

let side: CGFloat = 1024
let bodyInset: CGFloat = 100
let bodyRadius: CGFloat = 185

func drawIcon(into size: CGFloat) -> NSImage {
    let scale = size / side
    return NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
        guard let context = NSGraphicsContext.current?.cgContext else { return false }
        context.scaleBy(x: scale, y: scale)

        let body = NSRect(
            x: bodyInset,
            y: bodyInset,
            width: side - 2 * bodyInset,
            height: side - 2 * bodyInset
        )
        let bodyPath = NSBezierPath(roundedRect: body, xRadius: bodyRadius, yRadius: bodyRadius)

        // Obsidian gradient + subtle rstack dot-matrix texture
        NSGraphicsContext.saveGraphicsState()
        bodyPath.setClip()
        let background = NSGradient(
            starting: NSColor(srgbRed: 0.085, green: 0.095, blue: 0.12, alpha: 1),
            ending: NSColor(srgbRed: 0.035, green: 0.04, blue: 0.052, alpha: 1)
        )!
        background.draw(in: body, angle: -90)

        NSColor(white: 1.0, alpha: 0.06).setFill()
        let dotStep: CGFloat = 34
        let dotSize: CGFloat = 5
        var y = body.minY + dotStep / 2
        while y < body.maxY {
            var x = body.minX + dotStep / 2
            while x < body.maxX {
                NSBezierPath(rect: NSRect(x: x, y: y, width: dotSize, height: dotSize)).fill()
                x += dotStep
            }
            y += dotStep
        }
        NSGraphicsContext.restoreGraphicsState()

        // Crisp hairline border
        bodyPath.lineWidth = 10
        NSColor(white: 1.0, alpha: 0.10).setStroke()
        bodyPath.stroke()

        // Three vertical provider telemetry bars (Claude terracotta, Codex emerald, Antigravity indigo-sky)
        struct BarSpec {
            let level: CGFloat
            let topColor: NSColor
            let bottomColor: NSColor
        }

        let specs: [BarSpec] = [
            BarSpec(
                level: 0.72,
                topColor: NSColor(srgbRed: 0.92, green: 0.53, blue: 0.39, alpha: 1),
                bottomColor: NSColor(srgbRed: 0.76, green: 0.36, blue: 0.24, alpha: 1)
            ),
            BarSpec(
                level: 0.44,
                topColor: NSColor(srgbRed: 0.14, green: 0.80, blue: 0.62, alpha: 1),
                bottomColor: NSColor(srgbRed: 0.06, green: 0.56, blue: 0.42, alpha: 1)
            ),
            BarSpec(
                level: 0.86,
                topColor: NSColor(srgbRed: 0.56, green: 0.70, blue: 1.0, alpha: 1),
                bottomColor: NSColor(srgbRed: 0.36, green: 0.49, blue: 0.92, alpha: 1)
            ),
        ]

        let barWidth: CGFloat = 128
        let barHeight: CGFloat = 490
        let barGap: CGFloat = 68
        let totalWidth = CGFloat(specs.count) * barWidth + CGFloat(specs.count - 1) * barGap
        let startX = (side - totalWidth) / 2
        let startY: CGFloat = (side - barHeight) / 2
        let barRadius: CGFloat = 42

        for (index, spec) in specs.enumerated() {
            let x = startX + CGFloat(index) * (barWidth + barGap)
            let trackRect = NSRect(x: x, y: startY, width: barWidth, height: barHeight)
            let trackPath = NSBezierPath(roundedRect: trackRect, xRadius: barRadius, yRadius: barRadius)

            // Recessed dark track
            NSColor(white: 1.0, alpha: 0.075).setFill()
            trackPath.fill()
            trackPath.lineWidth = 6
            NSColor(white: 1.0, alpha: 0.10).setStroke()
            trackPath.stroke()

            // Filled level clipped inside track
            let inner = trackRect.insetBy(dx: 14, dy: 14)
            let innerRadius = max(12, barRadius - 12)
            let fillHeight = inner.height * spec.level
            let fillRect = NSRect(x: inner.minX, y: inner.minY, width: inner.width, height: fillHeight)
            let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: innerRadius, yRadius: innerRadius)

            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: inner, xRadius: innerRadius, yRadius: innerRadius).setClip()
            let grad = NSGradient(starting: spec.topColor, ending: spec.bottomColor)!
            grad.draw(in: fillRect, angle: -90)
            // Subtle top specular highlight on the bar cap
            fillPath.lineWidth = 4
            NSColor(white: 1.0, alpha: 0.25).setStroke()
            fillPath.stroke()
            NSGraphicsContext.restoreGraphicsState()
        }

        // Crisp subtle pace reference line across the bars
        let paceY = startY + barHeight * 0.62
        let paceLine = NSBezierPath()
        paceLine.move(to: NSPoint(x: startX - 28, y: paceY))
        paceLine.line(to: NSPoint(x: startX + totalWidth + 28, y: paceY))
        paceLine.lineWidth = 6
        paceLine.setLineDash([16, 14], count: 2, phase: 0)
        NSColor(white: 1.0, alpha: 0.28).setStroke()
        paceLine.stroke()

        return true
    }
}

func pngData(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    rep.size = NSSize(width: pixels, height: pixels)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    drawIcon(into: CGFloat(pixels)).draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/AppIcon.icns"
let previewPNG = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : nil

let iconset = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("rstack-monitor-\(UUID().uuidString).iconset")
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

for (point, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let name = scale == 1 ? "icon_\(point)x\(point).png" : "icon_\(point)x\(point)@2x.png"
    try! pngData(point * scale).write(to: iconset.appendingPathComponent(name))
}

let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", output]
try! task.run()
task.waitUntilExit()
try? FileManager.default.removeItem(at: iconset)

if let previewPNG {
    try! pngData(512).write(to: URL(fileURLWithPath: previewPNG))
}

print(task.terminationStatus == 0 ? "wrote \(output)" : "iconutil failed")
