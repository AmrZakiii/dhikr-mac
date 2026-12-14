import SwiftUI

/// Accessible capsule switch style for real SwiftUI `Toggle` controls.
/// Adapts to Reduce Motion and Increase Contrast, and renders cleanly in both live UI and snapshots.
struct DhikrSwitchToggleStyle: ToggleStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        let isOn = configuration.isOn
        Button {
            if reduceMotion {
                configuration.isOn.toggle()
            } else {
                withAnimation(.easeInOut(duration: 0.16)) {
                    configuration.isOn.toggle()
                }
            }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? DS.accent : DS.subtleSurface)
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                isOn ? DS.accent : DS.border(for: contrast),
                                lineWidth: DS.borderWidth(for: contrast)
                            )
                    )

                Circle()
                    .fill(Color.white)
                    .shadow(color: Color.black.opacity(0.14), radius: 1, x: 0, y: 1)
                    .padding(2)
            }
            .frame(width: 38, height: 22)
            .opacity(isEnabled ? 1.0 : 0.45)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityRemoveTraits(.isButton)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(L10n.t(isOn ? "a11y.toggle.on" : "a11y.toggle.off", "Settings"))
    }
}

/// Time-of-day picker using native `DatePicker(.hourAndMinute)` at runtime and a crisp
/// formatted time pill under `#if SNAPSHOT` (where `ImageRenderer` cannot draw `NSDatePicker`).
struct DhikrTimePicker: View {
    @Environment(\.colorSchemeContrast) private var contrast

    let label: String
    @Binding var selection: Date

    var body: some View {
        #if SNAPSHOT
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        Text(Fmt.time(selection))
            .font(DS.Font.counter(12.5, weight: .medium))
            .foregroundStyle(DS.primaryText)
            .padding(.vertical, 5)
            .padding(.horizontal, DS.Spacing.sm)
            .background(DS.subtleSurface, in: shape)
            .overlay(
                shape.strokeBorder(
                    DS.border(for: contrast),
                    lineWidth: DS.borderWidth(for: contrast)
                )
            )
        #else
        DatePicker(
            label,
            selection: $selection,
            displayedComponents: .hourAndMinute
        )
        .labelsHidden()
        .datePickerStyle(.compact)
        .accessibilityLabel(label)
        #endif
    }
}
