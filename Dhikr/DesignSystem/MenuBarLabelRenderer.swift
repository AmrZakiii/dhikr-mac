import AppKit

/// Composes the menu-bar label (bead icon, optional status glyphs, optional text)
/// into a single cached template NSImage so MenuBarExtra's label stays structurally stable.
@MainActor
enum MenuBarLabelRenderer {
    private static let height: CGFloat = 18
    private static let spacing: CGFloat = 4
    private static let pausedAlpha: CGFloat = 0.45

    private struct CacheKey: Hashable {
        let progressStep: Int?
        let paused: Bool
        let denied: Bool
        let text: String?
    }

    private static var cachedKey: CacheKey?
    private static var cachedImage: NSImage?

    static func render(progress: Double?, paused: Bool, denied: Bool, text: String?) -> NSImage {
        let progressStep: Int? = progress.flatMap { value in
            guard value.isFinite else { return nil }
            let clamped = min(max(value, 0.0), 1.0)
            if clamped <= 0.0 {
                return 0
            }
            if clamped >= 0.999 {
                return 12
            }
            return min(11, max(1, Int((clamped * 12.0).rounded())))
        }
        let normalizedText = (text?.isEmpty == false) ? text : nil
        let key = CacheKey(
            progressStep: progressStep,
            paused: paused,
            denied: denied,
            text: normalizedText
        )

        if key == cachedKey, let cachedImage {
            return cachedImage
        }

        let quantizedProgress = progressStep.map { Double($0) / 12.0 }
        let baseIcon = MenuBarIcon.image(progress: quantizedProgress)
        let beadImage = paused ? dimmedTemplateImage(from: baseIcon, alpha: pausedAlpha) : baseIcon

        let pauseSymbol: NSImage? = paused
            ? configuredSymbol(named: "pause.fill", pointSize: 8.5, weight: .bold)
            : nil
        let deniedSymbol: NSImage? = denied
            ? configuredSymbol(named: "exclamationmark.circle.fill", pointSize: 9.5, weight: .semibold)
            : nil

        let attributedText: NSAttributedString?
        let textSize: NSSize
        if let normalizedText {
            let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.black
            ]
            let attr = NSAttributedString(string: normalizedText, attributes: attributes)
            attributedText = attr
            textSize = attr.size()
        } else {
            attributedText = nil
            textSize = .zero
        }

        let rendered: NSImage
        if pauseSymbol == nil && deniedSymbol == nil && attributedText == nil {
            rendered = beadImage
        } else {
            var totalWidth = beadImage.size.width
            if let pauseSymbol {
                totalWidth += spacing + pauseSymbol.size.width
            }
            if let deniedSymbol {
                totalWidth += spacing + deniedSymbol.size.width
            }
            if attributedText != nil {
                totalWidth += spacing + ceil(textSize.width)
            }

            let canvasSize = NSSize(width: ceil(totalWidth), height: height)
            let image = NSImage(size: canvasSize, flipped: false) { _ in
                var x: CGFloat = 0

                let beadRect = NSRect(
                    x: x,
                    y: (height - beadImage.size.height) / 2.0,
                    width: beadImage.size.width,
                    height: beadImage.size.height
                )
                beadImage.draw(
                    in: beadRect,
                    from: NSRect(origin: .zero, size: beadImage.size),
                    operation: .sourceOver,
                    fraction: 1.0
                )
                x += beadImage.size.width

                if let pauseSymbol {
                    x += spacing
                    let symbolRect = NSRect(
                        x: x,
                        y: (height - pauseSymbol.size.height) / 2.0,
                        width: pauseSymbol.size.width,
                        height: pauseSymbol.size.height
                    )
                    pauseSymbol.draw(
                        in: symbolRect,
                        from: NSRect(origin: .zero, size: pauseSymbol.size),
                        operation: .sourceOver,
                        fraction: 1.0
                    )
                    x += pauseSymbol.size.width
                }

                if let deniedSymbol {
                    x += spacing
                    let symbolRect = NSRect(
                        x: x,
                        y: (height - deniedSymbol.size.height) / 2.0,
                        width: deniedSymbol.size.width,
                        height: deniedSymbol.size.height
                    )
                    deniedSymbol.draw(
                        in: symbolRect,
                        from: NSRect(origin: .zero, size: deniedSymbol.size),
                        operation: .sourceOver,
                        fraction: 1.0
                    )
                    x += deniedSymbol.size.width
                }

                if let attributedText {
                    x += spacing
                    let textOrigin = NSPoint(
                        x: x,
                        y: (height - textSize.height) / 2.0
                    )
                    attributedText.draw(at: textOrigin)
                }

                return true
            }
            image.isTemplate = true
            rendered = image
        }

        cachedKey = key
        cachedImage = rendered
        return rendered
    }

    static func dimmedTemplateImage(from source: NSImage, alpha: CGFloat) -> NSImage {
        let size = source.size
        let image = NSImage(size: size, flipped: false) { rect in
            source.draw(in: rect, from: NSRect(origin: .zero, size: size), operation: .sourceOver, fraction: alpha)
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func configuredSymbol(named name: String, pointSize: CGFloat, weight: NSFont.Weight) -> NSImage? {
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil) else {
            return nil
        }
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
            .applying(.preferringMonochrome())
        let configured = base.withSymbolConfiguration(config) ?? base
        configured.isTemplate = true
        return configured
    }
}
