import SwiftUI

// MARK: - DSCard

/// Rounded card container with adaptive surface and Increase Contrast–aware border.
struct DSCard<Content: View>: View {
    @Environment(\.colorSchemeContrast) private var contrast

    private let padding: CGFloat
    private let cornerRadius: CGFloat
    private let fill: Color
    private let content: Content

    init(
        padding: CGFloat = DS.Spacing.lg,
        cornerRadius: CGFloat = DS.Radius.md,
        fill: Color = DS.card,
        @ViewBuilder content: () -> Content
    ) {
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.fill = fill
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .padding(padding)
            .background(fill, in: shape)
            .overlay(
                shape.strokeBorder(
                    DS.border(for: contrast),
                    lineWidth: DS.borderWidth(for: contrast)
                )
            )
    }
}

// MARK: - ProgressRing

/// Circular progress ring starting at 12 o'clock with rounded cap and Reduce Motion support.
struct ProgressRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    let progress: Double
    let lineWidth: CGFloat

    init(progress: Double, lineWidth: CGFloat = 8) {
        self.progress = progress
        self.lineWidth = lineWidth
    }

    private var clampedProgress: Double {
        min(max(progress, 0), 1)
    }

    private var percentageText: String {
        "\(Int((clampedProgress * 100).rounded()))%"
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(
                    contrast == .increased ? DS.border(for: contrast).opacity(0.65) : DS.ringTrack,
                    lineWidth: lineWidth
                )

            Circle()
                .trim(from: 0, to: clampedProgress)
                .stroke(
                    DS.accent,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: clampedProgress)
        }
        .padding(lineWidth / 2)
        .accessibilityElement(children: .ignore)
        .accessibilityValue(percentageText)
    }
}

// MARK: - PillPicker

/// Segmented pill selector with lighter sage active fill and keyboard accessibility.
struct PillPicker<T: Hashable>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    let options: [T]
    @Binding var selection: T
    let label: (T) -> String

    init(
        options: [T],
        selection: Binding<T>,
        label: @escaping (T) -> String
    ) {
        self.options = options
        self._selection = selection
        self.label = label
    }

    var body: some View {
        let trackShape = RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
        let pillShape = RoundedRectangle(cornerRadius: DS.Radius.sm - 3, style: .continuous)

        HStack(spacing: DS.Spacing.xs) {
            ForEach(options, id: \.self) { option in
                let isSelected = selection == option
                Button {
                    if reduceMotion {
                        selection = option
                    } else {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            selection = option
                        }
                    }
                } label: {
                    Text(label(option))
                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium).monospacedDigit())
                        .foregroundStyle(isSelected ? DS.pillSelectedText : DS.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .padding(.horizontal, DS.Spacing.sm)
                        .background(
                            Group {
                                if isSelected {
                                    pillShape.fill(DS.pillSelectedFill)
                                } else {
                                    Color.clear
                                }
                            }
                        )
                        .overlay(
                            Group {
                                if isSelected && contrast == .increased {
                                    pillShape.strokeBorder(DS.border(for: contrast), lineWidth: 1)
                                }
                            }
                        )
                        .contentShape(pillShape)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(DS.subtleSurface, in: trackShape)
        .overlay(
            trackShape.strokeBorder(
                DS.border(for: contrast).opacity(contrast == .increased ? 1.0 : 0.6),
                lineWidth: DS.borderWidth(for: contrast)
            )
        )
    }
}

// MARK: - StatTile

/// Compact metric tile showing an uppercase caption above a bold tabular numeral.
struct StatTile: View {
    @Environment(\.colorSchemeContrast) private var contrast

    let caption: String
    let value: String

    init(caption: String, value: String) {
        self.caption = caption
        self.value = value
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)

        VStack(spacing: DS.Spacing.xs) {
            Text(caption)
                .font(DS.Font.caption)
                .foregroundStyle(DS.secondaryText)
                .textCase(.uppercase)
                .tracking(DS.captionTracking)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Text(value)
                .font(DS.Font.counter(22, weight: .bold))
                .foregroundStyle(DS.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, DS.Spacing.md)
        .padding(.horizontal, DS.Spacing.md)
        .background(DS.subtleSurface, in: shape)
        .overlay(
            shape.strokeBorder(
                DS.border(for: contrast).opacity(contrast == .increased ? 1.0 : 0.5),
                lineWidth: DS.borderWidth(for: contrast)
            )
        )
        .accessibilityElement(children: .combine)
    }
}

// MARK: - CountStepper

/// Compact − / editable number / + pill with numeric filtering and tabular numerals.
struct CountStepper: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @FocusState private var isFocused: Bool

    @Binding var value: Int
    let range: ClosedRange<Int>
    let step: Int

    @State private var text: String

    init(
        value: Binding<Int>,
        range: ClosedRange<Int> = 0...100_000,
        step: Int = 1
    ) {
        self._value = value
        self.range = range
        self.step = max(1, step)
        self._text = State(initialValue: "\(value.wrappedValue)")
    }

    private var canDecrement: Bool {
        value > range.lowerBound
    }

    private var canIncrement: Bool {
        value < range.upperBound
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        HStack(spacing: 0) {
            Button {
                decrement()
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(canDecrement ? DS.primaryText : DS.secondaryText.opacity(0.4))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canDecrement)
            .accessibilityLabel(L10n.t("a11y.decrease", "Settings"))

            TextField("", text: $text)
                .font(DS.Font.counter(13, weight: .semibold))
                .foregroundStyle(DS.primaryText)
                .multilineTextAlignment(.center)
                .textFieldStyle(.plain)
                .focused($isFocused)
                .frame(minWidth: 44, maxWidth: 60)
                .padding(.vertical, 4)
                .onSubmit {
                    commitText()
                }
                .onChange(of: text) { _, newValue in
                    handleTextEdit(newValue)
                }
                .onChange(of: isFocused) { _, focused in
                    if !focused {
                        commitText()
                    }
                }
                .onChange(of: value) { _, newValue in
                    let clamped = min(max(newValue, range.lowerBound), range.upperBound)
                    if Int(text) != clamped {
                        text = "\(clamped)"
                    }
                }

            Button {
                increment()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(canIncrement ? DS.primaryText : DS.secondaryText.opacity(0.4))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canIncrement)
            .accessibilityLabel(L10n.t("a11y.increase", "Settings"))
        }
        .background(DS.subtleSurface, in: shape)
        .overlay(
            shape.strokeBorder(
                DS.border(for: contrast),
                lineWidth: DS.borderWidth(for: contrast)
            )
        )
        .fixedSize(horizontal: true, vertical: false)
    }

    private func decrement() {
        isFocused = false
        let next = max(range.lowerBound, value - step)
        value = next
        text = "\(next)"
    }

    private func increment() {
        isFocused = false
        let next = min(range.upperBound, value + step)
        value = next
        text = "\(next)"
    }

    private func handleTextEdit(_ raw: String) {
        let filtered = Self.filterDigits(raw)
        if filtered != raw {
            text = filtered
        }
        guard !filtered.isEmpty, let parsed = Int(filtered) else {
            return
        }
        if parsed > range.upperBound {
            value = range.upperBound
            text = "\(range.upperBound)"
        } else if parsed >= range.lowerBound {
            value = parsed
        }
    }

    private func commitText() {
        let filtered = Self.filterDigits(text)
        let parsed = Int(filtered) ?? value
        let clamped = min(max(parsed, range.lowerBound), range.upperBound)
        value = clamped
        text = "\(clamped)"
    }

    /// Keeps ASCII digits and normalizes Arabic-Indic (`٠-٩`) and Extended Arabic-Indic (`۰-۹`) digits.
    private static func filterDigits(_ input: String) -> String {
        var result = ""
        result.reserveCapacity(input.count)
        for scalar in input.unicodeScalars {
            let v = scalar.value
            if v >= 0x30 && v <= 0x39 {
                result.unicodeScalars.append(scalar)
            } else if v >= 0x0660 && v <= 0x0669 {
                if let ascii = UnicodeScalar(0x30 + (v - 0x0660)) {
                    result.unicodeScalars.append(ascii)
                }
            } else if v >= 0x06F0 && v <= 0x06F9 {
                if let ascii = UnicodeScalar(0x30 + (v - 0x06F0)) {
                    result.unicodeScalars.append(ascii)
                }
            }
        }
        return result
    }
}

// MARK: - Button Styles

/// Primary action button: forest fill / ivory text in light mode; sage-ivory fill / forest text in dark mode.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    private let fullWidth: Bool

    init(fullWidth: Bool = false) {
        self.fullWidth = fullWidth
    }

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)

        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(DS.onAccent)
            .padding(.vertical, 10)
            .padding(.horizontal, DS.Spacing.lg)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background(DS.accentFill, in: shape)
            .overlay(
                shape.strokeBorder(
                    contrast == .increased ? DS.border(for: contrast) : Color.clear,
                    lineWidth: contrast == .increased ? 1.5 : 0
                )
            )
            .opacity(!isEnabled ? 0.45 : (configuration.isPressed ? 0.86 : 1.0))
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.99 : 1.0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(shape)
    }
}

/// Secondary button: adaptive card fill with contrast-aware subtle border.
struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    private let fullWidth: Bool

    init(fullWidth: Bool = false) {
        self.fullWidth = fullWidth
    }

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)

        configuration.label
            .font(DS.Font.bodyMedium)
            .foregroundStyle(DS.primaryText)
            .padding(.vertical, 10)
            .padding(.horizontal, DS.Spacing.lg)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background(configuration.isPressed ? DS.subtleSurface : DS.card, in: shape)
            .overlay(
                shape.strokeBorder(
                    DS.border(for: contrast),
                    lineWidth: DS.borderWidth(for: contrast)
                )
            )
            .opacity(isEnabled ? 1.0 : 0.45)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(shape)
    }
}

// MARK: - SectionCaption

/// Small uppercase tracked section header caption.
struct SectionCaption: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    init(text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(DS.Font.caption)
            .foregroundStyle(DS.secondaryText)
            .textCase(.uppercase)
            .tracking(DS.captionTracking)
    }
}

// MARK: - StatusDot

/// Small circular status indicator dot.
struct StatusDot: View {
    let color: Color
    let size: CGFloat

    init(color: Color = DS.accent, size: CGFloat = 7) {
        self.color = color
        self.size = size
    }

    init(_ color: Color, size: CGFloat = 7) {
        self.color = color
        self.size = size
    }

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

// MARK: - BeadMark

/// Scalable vector app mark: forest rounded square, ring of 12 gold beads, and ivory "ذِكْر" wordmark.
struct BeadMark: View {
    @Environment(\.colorSchemeContrast) private var contrast

    let size: CGFloat

    init(size: CGFloat = 44) {
        self.size = size
    }

    private var showWordmark: Bool {
        size >= 26
    }

    var body: some View {
        let cornerRadius = size * 0.225
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        ZStack {
            shape
                .fill(
                    LinearGradient(
                        colors: [
                            Color(nsColor: NSColor(srgbRed: 0x1F / 255.0, green: 0x4C / 255.0, blue: 0x41 / 255.0, alpha: 1)),
                            DS.forest,
                            Color(nsColor: NSColor(srgbRed: 0x12 / 255.0, green: 0x2F / 255.0, blue: 0x28 / 255.0, alpha: 1))
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

            Canvas { ctx, canvasSize in
                let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
                let ringRadius = canvasSize.width * (showWordmark ? 0.345 : 0.33)
                let threadWidth = max(0.6, canvasSize.width * (showWordmark ? 0.011 : 0.025))
                let beadRadius = canvasSize.width * (showWordmark ? 0.036 : 0.058)

                let threadRect = CGRect(
                    x: center.x - ringRadius,
                    y: center.y - ringRadius,
                    width: ringRadius * 2,
                    height: ringRadius * 2
                )
                ctx.stroke(
                    Path(ellipseIn: threadRect),
                    with: .color(DS.gold.opacity(showWordmark ? 0.32 : 0.45)),
                    lineWidth: threadWidth
                )

                for index in 0..<12 {
                    let angle = -.pi / 2 + Double(index) * (.pi / 6)
                    let bx = center.x + CGFloat(cos(angle)) * ringRadius
                    let by = center.y + CGFloat(sin(angle)) * ringRadius
                    let rect = CGRect(
                        x: bx - beadRadius,
                        y: by - beadRadius,
                        width: beadRadius * 2,
                        height: beadRadius * 2
                    )
                    ctx.fill(Path(ellipseIn: rect), with: .color(DS.gold))
                }
            }

            if showWordmark {
                Text("ذِكْر")
                    .font(.system(size: size * 0.27, weight: .bold))
                    .foregroundStyle(DS.ivory)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .environment(\.layoutDirection, .rightToLeft)
            }
        }
        .overlay(
            shape.strokeBorder(
                DS.sage.opacity(contrast == .increased ? 0.65 : 0.28),
                lineWidth: max(0.75, size * 0.016)
            )
        )
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.t("app.name", "Common"))
    }
}

// MARK: - LinearProgressBar

/// Horizontal capsule progress bar respecting Reduce Motion and layout direction.
struct LinearProgressBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    let value: Double
    let total: Double
    let height: CGFloat
    let tint: Color

    init(
        value: Int,
        total: Int,
        height: CGFloat = 6,
        tint: Color = DS.accent
    ) {
        self.value = Double(value)
        self.total = Double(total)
        self.height = height
        self.tint = tint
    }

    init(
        value: Double,
        total: Double,
        height: CGFloat = 6,
        tint: Color = DS.accent
    ) {
        self.value = value
        self.total = total
        self.height = height
        self.tint = tint
    }

    private var fraction: Double {
        guard total > 0 else { return 0 }
        return min(max(value / total, 0), 1)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(contrast == .increased ? DS.border(for: contrast).opacity(0.45) : DS.ringTrack)

                if fraction > 0 {
                    Capsule()
                        .fill(tint)
                        .frame(width: max(height, proxy.size.width * CGFloat(fraction)))
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: fraction)
                }
            }
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityValue("\(Int((fraction * 100).rounded()))%")
    }
}
