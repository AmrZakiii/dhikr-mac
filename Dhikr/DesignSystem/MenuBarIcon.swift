import AppKit

/// Vector template icon renderer for the macOS menu bar (18×18 pt).
/// Draws a monochrome prayer-bead ring with a larger top "imam" bead and an optional progress arc.
enum MenuBarIcon {
    static func image(progress: Double? = nil) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let ringRadius: CGFloat = 6.3
            let beadRadius: CGFloat = 1.05
            let imamRadius: CGFloat = 1.55
            let beadCount = 12

            let clampedProgress = progress.map { min(max($0, 0), 1) }

            // Subtle connecting thread circle
            let threadRect = NSRect(
                x: center.x - ringRadius,
                y: center.y - ringRadius,
                width: ringRadius * 2,
                height: ringRadius * 2
            )
            let threadPath = NSBezierPath(ovalIn: threadRect)
            threadPath.lineWidth = 0.75
            NSColor.black.withAlphaComponent(clampedProgress == nil ? 0.38 : 0.28).setStroke()
            threadPath.stroke()

            // Optional clockwise progress arc starting at 12 o'clock
            if let p = clampedProgress, p > 0.001 {
                let arcPath = NSBezierPath()
                if p >= 0.999 {
                    arcPath.appendOval(in: threadRect)
                } else {
                    let startAngle: CGFloat = 90
                    let endAngle: CGFloat = 90 - CGFloat(p) * 360
                    arcPath.appendArc(
                        withCenter: center,
                        radius: ringRadius,
                        startAngle: startAngle,
                        endAngle: endAngle,
                        clockwise: true
                    )
                }
                arcPath.lineWidth = 1.55
                arcPath.lineCapStyle = .round
                NSColor.black.withAlphaComponent(0.92).setStroke()
                arcPath.stroke()
            }

            // 12 beads around the ring (index 0 at 12 o'clock is the larger imam bead)
            for index in 0..<beadCount {
                let angle = Double.pi / 2.0 - Double(index) * (2.0 * Double.pi / Double(beadCount))
                let bx = center.x + CGFloat(cos(angle)) * ringRadius
                let by = center.y + CGFloat(sin(angle)) * ringRadius
                let radius = (index == 0) ? imamRadius : beadRadius

                let alpha: CGFloat
                if let p = clampedProgress {
                    if index == 0 {
                        alpha = 1.0
                    } else {
                        let threshold = Double(index) / Double(beadCount)
                        alpha = (p + 0.0001 >= threshold) ? 1.0 : 0.38
                    }
                } else {
                    alpha = 1.0
                }

                let beadRect = NSRect(
                    x: bx - radius,
                    y: by - radius,
                    width: radius * 2,
                    height: radius * 2
                )
                NSColor.black.withAlphaComponent(alpha).setFill()
                NSBezierPath(ovalIn: beadRect).fill()
            }

            return true
        }
        image.isTemplate = true
        return image
    }
}
