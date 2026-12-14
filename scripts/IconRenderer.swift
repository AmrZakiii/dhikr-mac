import AppKit
import CoreGraphics
import CoreText
import Foundation

@main
enum IconRenderer {
    private struct IconSpec {
        let filename: String
        let pixels: Int
    }

    private static let specs: [IconSpec] = [
        IconSpec(filename: "icon_16x16.png", pixels: 16),
        IconSpec(filename: "icon_16x16@2x.png", pixels: 32),
        IconSpec(filename: "icon_32x32.png", pixels: 32),
        IconSpec(filename: "icon_32x32@2x.png", pixels: 64),
        IconSpec(filename: "icon_128x128.png", pixels: 128),
        IconSpec(filename: "icon_128x128@2x.png", pixels: 256),
        IconSpec(filename: "icon_256x256.png", pixels: 256),
        IconSpec(filename: "icon_256x256@2x.png", pixels: 512),
        IconSpec(filename: "icon_512x512.png", pixels: 512),
        IconSpec(filename: "icon_512x512@2x.png", pixels: 1024),
    ]

    static func main() {
        let args = CommandLine.arguments
        guard args.count >= 2 else {
            fputs("Usage: IconRenderer <output-iconset-dir>\n", stderr)
            exit(1)
        }

        let outputDir = URL(fileURLWithPath: args[1], isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
            for spec in specs {
                let data = try renderPNG(pixelSize: spec.pixels)
                let destination = outputDir.appendingPathComponent(spec.filename)
                try data.write(to: destination, options: .atomic)
            }
        } catch {
            fputs("IconRenderer error: \(error)\n", stderr)
            exit(1)
        }
    }

    private static func renderPNG(pixelSize: Int) throws -> Data {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: nil,
            width: pixelSize,
            height: pixelSize,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw NSError(domain: "IconRenderer", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to create CGContext"])
        }

        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setShouldSmoothFonts(true)
        ctx.interpolationQuality = .high

        let size = CGFloat(pixelSize)
        drawIcon(in: ctx, size: size, colorSpace: colorSpace)

        guard let cgImage = ctx.makeImage() else {
            throw NSError(domain: "IconRenderer", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to make CGImage"])
        }

        let rep = NSBitmapImageRep(cgImage: cgImage)
        rep.size = NSSize(width: pixelSize, height: pixelSize)
        guard let pngData = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "IconRenderer", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"])
        }
        return pngData
    }

    private static func drawIcon(in ctx: CGContext, size: CGFloat, colorSpace: CGColorSpace) {
        let isSmall = size <= 32
        // Apple macOS icon grid: ~9.77% margin on large icons (824/1024), slightly tighter on 16/32px for legibility.
        let marginRatio: CGFloat = isSmall ? 0.0625 : 0.09765625
        let inset = size * marginRatio
        let bodyRect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
        let cornerRadius = bodyRect.width * 0.225
        let squirclePath = continuousRoundedRectPath(in: bodyRect, cornerRadius: cornerRadius)

        // 1. Subtle macOS icon drop shadow (within margin)
        if !isSmall {
            ctx.saveGState()
            ctx.setShadow(
                offset: CGSize(width: 0, height: -size * 0.012),
                blur: size * 0.024,
                color: CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.28])!
            )
            ctx.addPath(squirclePath)
            ctx.setFillColor(srgb(0x193E35, colorSpace: colorSpace))
            ctx.fillPath()
            ctx.restoreGState()
        }

        // 2. Forest green background gradient clipped to squircle
        ctx.saveGState()
        ctx.addPath(squirclePath)
        ctx.clip()

        let bgColors = [
            srgb(0x215044, colorSpace: colorSpace), // subtle lifted forest top
            srgb(0x193E35, colorSpace: colorSpace), // exact brand forest mid
            srgb(0x112C25, colorSpace: colorSpace), // calm deep forest bottom
        ] as CFArray
        let bgLocations: [CGFloat] = [0.0, 0.48, 1.0]
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: bgLocations) {
            ctx.drawLinearGradient(
                gradient,
                start: CGPoint(x: bodyRect.midX, y: bodyRect.maxY),
                end: CGPoint(x: bodyRect.midX, y: bodyRect.minY),
                options: []
            )
        }

        // Very subtle top-center ambient highlight for native tactile depth
        if !isSmall {
            let glowColors = [
                srgb(0xA8CBB2, alpha: 0.09, colorSpace: colorSpace),
                srgb(0xA8CBB2, alpha: 0.0, colorSpace: colorSpace),
            ] as CFArray
            if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
                let glowCenter = CGPoint(x: bodyRect.midX, y: bodyRect.maxY - bodyRect.height * 0.14)
                ctx.drawRadialGradient(
                    glow,
                    startCenter: glowCenter,
                    startRadius: 0,
                    endCenter: glowCenter,
                    endRadius: bodyRect.width * 0.62,
                    options: []
                )
            }
        }
        ctx.restoreGState()

        // 3. Thin ivory/sage hairline inner border
        let borderWidth = max(0.75, bodyRect.width * (isSmall ? 0.032 : 0.0055))
        let borderRect = bodyRect.insetBy(dx: borderWidth / 2, dy: borderWidth / 2)
        let borderPath = continuousRoundedRectPath(
            in: borderRect,
            cornerRadius: max(1, cornerRadius - borderWidth / 2)
        )
        ctx.saveGState()
        ctx.addPath(borderPath)
        ctx.setLineWidth(borderWidth)
        ctx.replacePathWithStrokedPath()
        ctx.clip()
        let borderColors = [
            srgb(0xF5F3EB, alpha: isSmall ? 0.30 : 0.28, colorSpace: colorSpace),
            srgb(0xA8CBB2, alpha: isSmall ? 0.18 : 0.14, colorSpace: colorSpace),
        ] as CFArray
        if let borderGrad = CGGradient(colorsSpace: colorSpace, colors: borderColors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(
                borderGrad,
                start: CGPoint(x: bodyRect.midX, y: bodyRect.maxY),
                end: CGPoint(x: bodyRect.midX, y: bodyRect.minY),
                options: []
            )
        }
        ctx.restoreGState()

        // 4. Faint connecting thread circle + ring of 12 gold beads
        let center = CGPoint(x: bodyRect.midX, y: bodyRect.midY)
        let ringRadius = bodyRect.width * (isSmall ? 0.335 : 0.362)
        let beadRadius = bodyRect.width * (isSmall ? 0.056 : 0.0365)
        let threadWidth = max(0.75, bodyRect.width * (isSmall ? 0.026 : 0.008))

        ctx.saveGState()
        let threadRect = CGRect(
            x: center.x - ringRadius,
            y: center.y - ringRadius,
            width: ringRadius * 2,
            height: ringRadius * 2
        )
        ctx.setStrokeColor(srgb(0xD5CA9F, alpha: isSmall ? 0.45 : 0.34, colorSpace: colorSpace))
        ctx.setLineWidth(threadWidth)
        ctx.strokeEllipse(in: threadRect)
        ctx.restoreGState()

        let beadCount = 12
        for index in 0..<beadCount {
            // Start at 12 o'clock (π/2) and step clockwise
            let angle = Double.pi / 2.0 - Double(index) * (2.0 * Double.pi / Double(beadCount))
            let bx = center.x + CGFloat(cos(angle)) * ringRadius
            let by = center.y + CGFloat(sin(angle)) * ringRadius
            let r = (isSmall && index == 0) ? beadRadius * 1.18 : beadRadius
            let beadRect = CGRect(x: bx - r, y: by - r, width: r * 2, height: r * 2)

            if isSmall {
                ctx.setFillColor(srgb(0xD5CA9F, colorSpace: colorSpace))
                ctx.fillEllipse(in: beadRect)
            } else {
                // Soft shadow behind each bead
                ctx.saveGState()
                ctx.setShadow(
                    offset: CGSize(width: 0, height: -bodyRect.width * 0.004),
                    blur: bodyRect.width * 0.010,
                    color: CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.25])!
                )
                ctx.setFillColor(srgb(0xD5CA9F, colorSpace: colorSpace))
                ctx.fillEllipse(in: beadRect)
                ctx.restoreGState()

                // Subtle warm gold spherical gradient
                ctx.saveGState()
                ctx.addEllipse(in: beadRect)
                ctx.clip()
                let beadColors = [
                    srgb(0xEDE5C8, colorSpace: colorSpace),
                    srgb(0xD5CA9F, colorSpace: colorSpace),
                    srgb(0xB8A97C, colorSpace: colorSpace),
                ] as CFArray
                if let beadGrad = CGGradient(colorsSpace: colorSpace, colors: beadColors, locations: [0.0, 0.58, 1.0]) {
                    let highlightCenter = CGPoint(x: bx - r * 0.25, y: by + r * 0.30)
                    ctx.drawRadialGradient(
                        beadGrad,
                        startCenter: highlightCenter,
                        startRadius: 0,
                        endCenter: CGPoint(x: bx, y: by),
                        endRadius: r * 1.15,
                        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                    )
                }
                ctx.restoreGState()
            }
        }

        // 5. Centered Arabic wordmark "ذِكْر" in ivory #F5F3EB (omitted for 16px and 32px)
        if !isSmall {
            drawWordmark(in: ctx, center: center, bodyWidth: bodyRect.width, colorSpace: colorSpace)
        }
    }

    private static func drawWordmark(
        in ctx: CGContext,
        center: CGPoint,
        bodyWidth: CGFloat,
        colorSpace: CGColorSpace
    ) {
        let wordmark = "ذِكْر"
        let fontSize = bodyWidth * 0.252
        let font = NSFont.systemFont(ofSize: fontSize, weight: .bold)

        let paragraph = NSMutableParagraphStyle()
        paragraph.baseWritingDirection = .rightToLeft
        paragraph.alignment = .center

        let ivoryNS = NSColor(
            srgbRed: CGFloat(0xF5) / 255.0,
            green: CGFloat(0xF3) / 255.0,
            blue: CGFloat(0xEB) / 255.0,
            alpha: 1.0
        )

        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: ivoryNS,
            .paragraphStyle: paragraph,
        ]
        let attrString = NSAttributedString(string: wordmark, attributes: attributes)
        let line = CTLineCreateWithAttributedString(attrString)
        let glyphBounds = CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds, .useOpticalBounds])

        // Center actual glyph ink inside the bead ring
        let drawX = center.x - glyphBounds.midX
        let drawY = center.y - glyphBounds.midY

        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.setShadow(
            offset: CGSize(width: 0, height: -bodyWidth * 0.005),
            blur: bodyWidth * 0.014,
            color: CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.24])!
        )
        ctx.textPosition = CGPoint(x: drawX, y: drawY)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    /// Apple-style continuous rounded rectangle (squircle) path matching macOS app icon geometry.
    private static func continuousRoundedRectPath(in rect: CGRect, cornerRadius r: CGFloat) -> CGPath {
        let maxR = min(rect.width, rect.height) / 2
        let radius = min(r, maxR)
        // Continuous corner departure and control distance from corner vertex:
        // At t = 0.5, midpoint distance from corner is (ext + 3 * ctrl) / 8 ≈ 0.293 * r (matching r circular corner)
        // while keeping smooth curvature transition into the flat sides.
        let ext = min(radius * 1.28, maxR)
        let ctrl = radius * 0.355

        let minX = rect.minX
        let maxX = rect.maxX
        let minY = rect.minY
        let maxY = rect.maxY

        let path = CGMutablePath()
        // Start on top edge after top-left corner
        path.move(to: CGPoint(x: minX + ext, y: maxY))
        // Top edge -> top-right corner
        path.addLine(to: CGPoint(x: maxX - ext, y: maxY))
        path.addCurve(
            to: CGPoint(x: maxX, y: maxY - ext),
            control1: CGPoint(x: maxX - ctrl, y: maxY),
            control2: CGPoint(x: maxX, y: maxY - ctrl)
        )
        // Right edge -> bottom-right corner
        path.addLine(to: CGPoint(x: maxX, y: minY + ext))
        path.addCurve(
            to: CGPoint(x: maxX - ext, y: minY),
            control1: CGPoint(x: maxX, y: minY + ctrl),
            control2: CGPoint(x: maxX - ctrl, y: minY)
        )
        // Bottom edge -> bottom-left corner
        path.addLine(to: CGPoint(x: minX + ext, y: minY))
        path.addCurve(
            to: CGPoint(x: minX, y: minY + ext),
            control1: CGPoint(x: minX + ctrl, y: minY),
            control2: CGPoint(x: minX, y: minY + ctrl)
        )
        // Left edge -> top-left corner
        path.addLine(to: CGPoint(x: minX, y: maxY - ext))
        path.addCurve(
            to: CGPoint(x: minX + ext, y: maxY),
            control1: CGPoint(x: minX, y: maxY - ctrl),
            control2: CGPoint(x: minX + ctrl, y: maxY)
        )
        path.closeSubpath()
        return path
    }

    private static func srgb(_ hex: UInt32, alpha: CGFloat = 1.0, colorSpace: CGColorSpace) -> CGColor {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        return CGColor(colorSpace: colorSpace, components: [r, g, b, alpha])!
    }
}
