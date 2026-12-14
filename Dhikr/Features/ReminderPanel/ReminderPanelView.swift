import SwiftUI

/// Persistent floating reminder card displayed directly under the menu bar icon until the user resolves it.
struct ReminderPanelView: View {
    @EnvironmentObject private var env: AppEnvironment

    var body: some View {
        ReminderPanelContentView(
            env: env,
            coordinator: env.coordinator,
            settings: env.settings,
            notifications: env.notifications
        )
    }
}

private struct ReminderPanelContentView: View {
    @Environment(\.colorSchemeContrast) private var contrast

    @ObservedObject var env: AppEnvironment
    @ObservedObject var coordinator: SessionCoordinator
    @ObservedObject var settings: SettingsStore
    @ObservedObject var notifications: NotificationService

    @State private var cachedState: EngineState?
    @State private var cachedReminder: Reminder?

    private var activePending: (state: EngineState, reminder: Reminder)? {
        guard let state = coordinator.state,
              state.session.state == .active,
              let reminder = state.reminder,
              reminder.state == .pending else {
            return nil
        }
        return (state, reminder)
    }

    private var displayedContent: (state: EngineState, reminder: Reminder)? {
        if let activePending {
            return activePending
        }
        if let cachedState, let cachedReminder {
            return (cachedState, cachedReminder)
        }
        return nil
    }

    var body: some View {
        let _ = settings.language
        let outerShape = RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)

        Group {
            if let displayed = displayedContent {
                panelBody(state: displayed.state, reminder: displayed.reminder)
            } else {
                EmptyView()
            }
        }
        .frame(width: 320)
        .background(DS.background, in: outerShape)
        .overlay(
            outerShape.strokeBorder(
                DS.border(for: contrast),
                lineWidth: DS.borderWidth(for: contrast)
            )
        )
        .clipShape(outerShape)
        .onAppear {
            syncCachedReminder()
        }
        .onChange(of: coordinator.state) { _, _ in
            syncCachedReminder()
        }
    }

    private func panelBody(state: EngineState, reminder: Reminder) -> some View {
        let completed = coordinator.engine.totalCompleted(in: state)
        let target = coordinator.engine.totalTarget(in: state)
        let percent = target > 0 ? min(100, Int((Double(completed) / Double(target) * 100).rounded())) : 0

        return VStack(alignment: .leading, spacing: DS.Spacing.md) {
            // Header row (app mark + title + eyebrow, no close button)
            HStack(alignment: .center, spacing: DS.Spacing.sm) {
                BeadMark(size: 28)

                VStack(alignment: .leading, spacing: 1) {
                    Text(L10n.t("panel.title", "ReminderPanel"))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(DS.primaryText)

                    HStack(spacing: DS.Spacing.xs) {
                        StatusDot(color: DS.accent, size: 6)
                        Text(L10n.t("panel.eyebrow", "ReminderPanel"))
                            .font(DS.Font.meta)
                            .foregroundStyle(DS.secondaryText)
                    }
                }

                Spacer(minLength: 0)
            }

            // Phrase + count card
            DSCard(padding: DS.Spacing.lg, cornerRadius: DS.Radius.sm, fill: DS.tintedCard) {
                VStack(alignment: .center, spacing: DS.Spacing.sm) {
                    Text(reminder.phraseSnapshot)
                        .font(DS.Font.reminder)
                        .foregroundStyle(DS.primaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .environment(\.layoutDirection, .rightToLeft)
                        .frame(maxWidth: .infinity)

                    Text(Fmt.timesPhrase(reminder.count))
                        .font(DS.Font.bodyMedium)
                        .foregroundStyle(DS.secondaryText)
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(
                    L10n.t(
                        "panel.a11y.reminder",
                        "ReminderPanel",
                        reminder.phraseSnapshot,
                        Fmt.timesPhrase(reminder.count)
                    )
                )
            }

            // Session progress line
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                HStack(spacing: DS.Spacing.sm) {
                    Text(L10n.t("panel.progress.format", "ReminderPanel", "\(completed)", "\(target)"))
                        .font(DS.Font.meta)
                        .monospacedDigit()
                        .foregroundStyle(DS.secondaryText)

                    Spacer(minLength: DS.Spacing.xs)

                    Text("\(percent)%")
                        .font(DS.Font.meta)
                        .monospacedDigit()
                        .foregroundStyle(DS.secondaryText)
                }

                LinearProgressBar(value: completed, total: max(1, target), height: 4)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.t("panel.progress.a11y", "ReminderPanel", "\(completed)", "\(target)"))

            // Action buttons
            VStack(spacing: DS.Spacing.sm) {
                confirmButton(for: reminder)

                HStack(spacing: DS.Spacing.sm) {
                    let snoozeTitle = Fmt.snoozeActionTitle(minutes: settings.snoozeMinutes)

                    Button {
                        guard isDisplayedPending(reminder) else { return }
                        coordinator.snooze(requestId: reminder.notificationRequestId, minutes: nil)
                    } label: {
                        Text(snoozeTitle)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .buttonStyle(SecondaryButtonStyle(fullWidth: true))
                    .accessibilityLabel(L10n.t("panel.snooze.a11y", "ReminderPanel", snoozeTitle))

                    Button {
                        guard isDisplayedPending(reminder) else { return }
                        coordinator.skipCurrent()
                    } label: {
                        Text(L10n.t("panel.skip", "ReminderPanel"))
                            .lineLimit(1)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityLabel(L10n.t("panel.skip.a11y", "ReminderPanel"))
                }
            }
        }
        .padding(DS.Spacing.lg)
    }

    private func isDisplayedPending(_ displayed: Reminder) -> Bool {
        coordinator.state?.reminder?.notificationRequestId == displayed.notificationRequestId
            && coordinator.state?.reminder?.state == .pending
    }

    private func confirmButton(for displayed: Reminder) -> some View {
        Button {
            guard isDisplayedPending(displayed) else { return }
            coordinator.confirm(requestId: displayed.notificationRequestId)
        } label: {
            HStack(spacing: DS.Spacing.xs) {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                Text(L10n.t("panel.done", "ReminderPanel"))
            }
        }
        .buttonStyle(PrimaryButtonStyle(fullWidth: true))
        .accessibilityLabel(L10n.t("panel.done.a11y", "ReminderPanel"))
    }

    private func syncCachedReminder() {
        if let activePending {
            cachedState = activePending.state
            cachedReminder = activePending.reminder
        }
    }
}
