import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.colorSchemeContrast) private var contrast

    @ObservedObject var coordinator: SessionCoordinator
    @ObservedObject var settings: SettingsStore
    @ObservedObject var notifications: NotificationService
    @ObservedObject var loginItem: LoginItemService

    @State private var showResetConfirmation: Bool = false
    @State private var resetErrorMessage: String?

    private let snoozeOptions = [5, 15, 30]

    var body: some View {
        let _ = settings.language

        MainWindowScrollContainer {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                Text(L10n.t("settings.title", "Settings"))
                    .font(DS.Font.title)
                    .foregroundStyle(DS.primaryText)

                generalSection
                remindersSection
                shortcutsSection
                dataSection
                aboutSection
            }
            .padding(.horizontal, DS.Spacing.xl)
            .padding(.vertical, DS.Spacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(DS.background)
        .onAppear {
            #if !SNAPSHOT
            notifications.refreshAuthorization()
            loginItem.refreshStatus()
            #endif
        }
        .confirmationDialog(
            L10n.t("settings.data.resetDialog.title", "Settings"),
            isPresented: $showResetConfirmation,
            titleVisibility: .visible
        ) {
            Button(L10n.t("settings.data.resetDialog.confirm", "Settings"), role: .destructive) {
                performReset()
            }
            Button(L10n.t("settings.data.resetDialog.cancel", "Settings"), role: .cancel) {}
        } message: {
            Text(L10n.t("settings.data.resetDialog.message", "Settings"))
        }
        .alert(
            L10n.t("settings.data.resetDialog.title", "Settings"),
            isPresented: Binding(
                get: { resetErrorMessage != nil },
                set: { if !$0 { resetErrorMessage = nil } }
            )
        ) {
            Button(L10n.t("settings.data.resetDialog.cancel", "Settings"), role: .cancel) {
                resetErrorMessage = nil
            }
        } message: {
            Text(resetErrorMessage ?? "")
        }
    }

    // MARK: - General

    private var generalSection: some View {
        settingsGroup(title: L10n.t("settings.section.general", "Settings")) {
            // Language
            settingsRow(title: L10n.t("settings.language", "Settings")) {
                PillPicker(
                    options: AppLanguage.allCases,
                    selection: Binding(
                        get: { settings.language },
                        set: { newValue in
                            L10n.language = newValue
                            settings.language = newValue
                        }
                    )
                ) { lang in
                    switch lang {
                    case .ar: return L10n.t("settings.language.ar", "Settings")
                    case .en: return L10n.t("settings.language.en", "Settings")
                    }
                }
                .frame(width: 190)
                .accessibilityLabel(L10n.t("settings.language", "Settings"))
            }

            rowDivider

            // Appearance
            settingsRow(title: L10n.t("settings.appearance", "Settings")) {
                PillPicker(
                    options: AppAppearance.allCases,
                    selection: $settings.appearance
                ) { mode in
                    switch mode {
                    case .system: return L10n.t("settings.appearance.system", "Settings")
                    case .light: return L10n.t("settings.appearance.light", "Settings")
                    case .dark: return L10n.t("settings.appearance.dark", "Settings")
                    }
                }
                .frame(width: 240)
                .accessibilityLabel(L10n.t("settings.appearance", "Settings"))
            }

            rowDivider

            // Menu bar display
            settingsRow(title: L10n.t("settings.menubar", "Settings")) {
                PillPicker(
                    options: MenuBarDisplay.allCases,
                    selection: $settings.displayMode
                ) { mode in
                    switch mode {
                    case .iconOnly: return L10n.t("settings.menubar.iconOnly", "Settings")
                    case .progress: return L10n.t("settings.menubar.progress", "Settings")
                    case .countdown: return L10n.t("settings.menubar.countdown", "Settings")
                    }
                }
                .frame(width: 280)
                .accessibilityLabel(L10n.t("settings.menubar", "Settings"))
            }

            rowDivider

            // Launch at login
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                settingsRow(
                    title: L10n.t("settings.loginItem", "Settings"),
                    subtitle: loginItem.status == .requiresApproval ? nil : loginItemStatusText
                ) {
                    Toggle(
                        L10n.t("settings.loginItem", "Settings"),
                        isOn: Binding(
                            get: { loginItem.status == .enabled },
                            set: { loginItem.setEnabled($0) }
                        )
                    )
                    .toggleStyle(DhikrSwitchToggleStyle())
                    .labelsHidden()
                    .disabled(loginItem.status == .unavailable)
                    .accessibilityLabel(L10n.t("settings.loginItem", "Settings"))
                    .accessibilityHint(loginItemStatusText)
                }

                if loginItem.status == .requiresApproval {
                    HStack(alignment: .center, spacing: DS.Spacing.sm) {
                        StatusDot(DS.warning, size: 7)
                        Text(L10n.t("settings.loginItem.requiresApproval", "Settings"))
                            .font(DS.Font.meta)
                            .foregroundStyle(DS.warningText)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button(L10n.t("settings.loginItem.openSettings", "Settings")) {
                            loginItem.openLoginItemsSettings()
                        }
                        .buttonStyle(CompactSecondaryButtonStyle())
                    }
                }

                if let loginErr = loginItem.lastError, !loginErr.isEmpty {
                    HStack(alignment: .center, spacing: DS.Spacing.sm) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(DS.warningText)
                            .accessibilityHidden(true)
                        Text(L10n.t("settings.loginItem.error", "Settings"))
                            .font(DS.Font.meta)
                            .foregroundStyle(DS.warningText)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: DS.Spacing.sm)
                        if loginItem.status != .requiresApproval {
                            Button(L10n.t("settings.loginItem.openSettings", "Settings")) {
                                loginItem.openLoginItemsSettings()
                            }
                            .buttonStyle(CompactSecondaryButtonStyle())
                        }
                    }
                }
            }
        }
    }

    // MARK: - Notifications & Reminders

    private var remindersSection: some View {
        settingsGroup(title: L10n.t("settings.section.reminders", "Settings")) {
            // Notifications permission + actions
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                settingsRow(title: L10n.t("settings.notifications", "Settings")) {
                    HStack(spacing: 6) {
                        StatusDot(notificationStatusInfo.color, size: 7)
                        Text(notificationStatusInfo.label)
                            .font(DS.Font.bodyMedium)
                            .foregroundStyle(DS.primaryText)
                    }
                    .padding(.vertical, 4)
                    .padding(.horizontal, DS.Spacing.sm)
                    .background(
                        DS.subtleSurface,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                }

                HStack(spacing: DS.Spacing.sm) {
                    if notifications.authorization == .notDetermined {
                        Button(L10n.t("settings.notifications.allow", "Settings")) {
                            Task {
                                _ = await notifications.requestAuthorization()
                            }
                        }
                        .buttonStyle(CompactPrimaryButtonStyle())
                    }

                    Button(L10n.t("settings.notifications.openSettings", "Settings")) {
                        notifications.openSystemSettings()
                    }
                    .buttonStyle(CompactSecondaryButtonStyle())

                    Button(L10n.t("settings.notifications.sendTest", "Settings")) {
                        notifications.sendTestNotification()
                    }
                    .buttonStyle(CompactSecondaryButtonStyle())

                    Spacer(minLength: 0)
                }

                if let testMessage = displayTestStatus {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: isTestStatusError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(isTestStatusError ? DS.warningText : DS.accentText)
                            .padding(.top, 1)
                            .accessibilityHidden(true)
                        Text(testMessage)
                            .font(DS.Font.meta)
                            .foregroundStyle(isTestStatusError ? DS.warningText : DS.accentText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let deliveryErr = notifications.lastDeliveryError, !deliveryErr.isEmpty {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(DS.warningText)
                            .padding(.top, 1)
                            .accessibilityHidden(true)
                        Text(L10n.t("settings.notifications.deliveryError", "Settings"))
                            .font(DS.Font.meta)
                            .foregroundStyle(DS.warningText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Text(L10n.t("settings.notifications.testFootnote", "Settings"))
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            rowDivider

            // Silent sound toggle
            settingsRow(
                title: L10n.t("settings.sound.silent", "Settings"),
                subtitle: L10n.t("settings.sound.silentFootnote", "Settings")
            ) {
                Toggle(L10n.t("settings.sound.silent", "Settings"), isOn: $settings.silent)
                    .toggleStyle(DhikrSwitchToggleStyle())
                    .labelsHidden()
                    .accessibilityLabel(L10n.t("settings.sound.silent", "Settings"))
            }

            rowDivider

            // Snooze duration
            settingsRow(title: L10n.t("settings.snooze", "Settings")) {
                PillPicker(
                    options: snoozeOptions,
                    selection: $settings.snoozeMinutes
                ) { minutes in
                    Fmt.duration(TimeInterval(minutes * 60))
                }
                .frame(width: 240)
                .accessibilityLabel(L10n.t("settings.snooze", "Settings"))
            }

            rowDivider

            // Auto-pause
            settingsRow(
                title: L10n.t("settings.autoPause", "Settings"),
                subtitle: L10n.t("settings.autoPause.footnote", "Settings")
            ) {
                Toggle(L10n.t("settings.autoPause", "Settings"), isOn: $settings.autoPause)
                    .toggleStyle(DhikrSwitchToggleStyle())
                    .labelsHidden()
                    .accessibilityLabel(L10n.t("settings.autoPause", "Settings"))
            }

            rowDivider

            // Quiet hours
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                settingsRow(
                    title: L10n.t("settings.quietHours", "Settings"),
                    subtitle: L10n.t("settings.quietHours.footnote", "Settings")
                ) {
                    Toggle(
                        L10n.t("settings.quietHours", "Settings"),
                        isOn: Binding(
                            get: { settings.quietHoursEnabled },
                            set: { newValue in
                                settings.quietHoursEnabled = newValue
                                coordinator.refreshQuietHours()
                            }
                        )
                    )
                    .toggleStyle(DhikrSwitchToggleStyle())
                    .labelsHidden()
                    .accessibilityLabel(L10n.t("settings.quietHours", "Settings"))
                }

                if settings.quietHoursEnabled {
                    HStack(spacing: DS.Spacing.lg) {
                        HStack(spacing: DS.Spacing.sm) {
                            Text(L10n.t("settings.quietHours.start", "Settings"))
                                .font(DS.Font.bodyMedium)
                                .foregroundStyle(DS.primaryText)

                            DhikrTimePicker(
                                label: L10n.t("settings.quietHours.start", "Settings"),
                                selection: Binding(
                                    get: { Self.date(fromMinutes: settings.quietStartMinutes) },
                                    set: { newDate in
                                        settings.quietStartMinutes = Self.minutes(fromDate: newDate)
                                        coordinator.refreshQuietHours()
                                    }
                                )
                            )
                        }

                        HStack(spacing: DS.Spacing.sm) {
                            Text(L10n.t("settings.quietHours.end", "Settings"))
                                .font(DS.Font.bodyMedium)
                                .foregroundStyle(DS.primaryText)

                            DhikrTimePicker(
                                label: L10n.t("settings.quietHours.end", "Settings"),
                                selection: Binding(
                                    get: { Self.date(fromMinutes: settings.quietEndMinutes) },
                                    set: { newDate in
                                        settings.quietEndMinutes = Self.minutes(fromDate: newDate)
                                        coordinator.refreshQuietHours()
                                    }
                                )
                            )
                        }

                        Spacer(minLength: 0)
                    }
                    .padding(.top, DS.Spacing.xs)

                    if settings.quietStartMinutes == settings.quietEndMinutes {
                        Text(L10n.t("settings.quietHours.sameTimeNote", "Settings"))
                            .font(DS.Font.meta)
                            .foregroundStyle(DS.warningText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            rowDivider

            // Persistent reminder popup
            settingsRow(
                title: L10n.t("settings.reminderPopup", "Settings"),
                subtitle: L10n.t("settings.reminderPopup.footnote", "Settings")
            ) {
                Toggle(
                    L10n.t("settings.reminderPopup", "Settings"),
                    isOn: $settings.reminderPopupEnabled
                )
                .toggleStyle(DhikrSwitchToggleStyle())
                .labelsHidden()
                .accessibilityLabel(L10n.t("settings.reminderPopup", "Settings"))
                .accessibilityHint(L10n.t("settings.reminderPopup.footnote", "Settings"))
            }

            rowDivider

            // Reminder style (informational only)
            settingsRow(
                title: L10n.t("settings.reminderStyle", "Settings"),
                subtitle: L10n.t("settings.reminderStyle.footnote", "Settings")
            ) {
                Text(L10n.t("settings.reminderStyle.native", "Settings"))
                    .font(DS.Font.body)
                    .foregroundStyle(DS.secondaryText)
            }
        }
    }

    // MARK: - Shortcuts

    private var shortcutsSection: some View {
        settingsGroup(title: L10n.t("settings.section.shortcuts", "Settings")) {
            settingsRow(
                title: L10n.t("settings.shortcut.done", "Settings"),
                subtitle: L10n.t("settings.shortcut.footnote", "Settings")
            ) {
                Toggle(
                    L10n.t("settings.shortcut.done", "Settings"),
                    isOn: $settings.doneShortcutEnabled
                )
                .toggleStyle(DhikrSwitchToggleStyle())
                .labelsHidden()
                .accessibilityLabel(L10n.t("settings.shortcut.done", "Settings"))
            }
        }
    }

    // MARK: - Data

    private var dataSection: some View {
        settingsGroup(title: L10n.t("settings.section.data", "Settings")) {
            settingsRow(
                title: L10n.t("settings.data.reset", "Settings"),
                subtitle: L10n.t("settings.data.resetFootnote", "Settings")
            ) {
                Button(role: .destructive) {
                    showResetConfirmation = true
                } label: {
                    Text(L10n.t("settings.data.reset", "Settings"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(DS.destructive)
                        .padding(.vertical, 6)
                        .padding(.horizontal, DS.Spacing.md)
                        .background(
                            DS.destructive.opacity(0.10),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(DS.destructive.opacity(0.35), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - About & Quit

    private var aboutSection: some View {
        settingsGroup(title: L10n.t("settings.section.about", "Settings")) {
            HStack(alignment: .top, spacing: DS.Spacing.md) {
                BeadMark(size: 40)

                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.sm) {
                        Text(L10n.t("app.name", "Common"))
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(DS.primaryText)

                        Text(L10n.t("settings.about.version", "Settings", appVersion))
                            .font(DS.Font.meta.monospacedDigit())
                            .foregroundStyle(DS.secondaryText)
                    }

                    Text(L10n.t("settings.about.privacy", "Settings"))
                        .font(DS.Font.body)
                        .foregroundStyle(DS.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 0)
            }

            rowDivider

            settingsRow(title: L10n.t("settings.about.dataLocation", "Settings")) {
                Text("~/Library/Application Support/Dhikr")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(DS.secondaryText)
                    .textSelection(.enabled)
                    .environment(\.layoutDirection, .leftToRight)
            }

            rowDivider

            settingsRow(
                title: L10n.t("settings.help.title", "Settings"),
                subtitle: L10n.t("settings.help.footnote", "Settings")
            ) {
                Button {
                    env.openOnboarding()
                } label: {
                    Text(L10n.t("settings.help.showWelcome", "Settings"))
                }
                .buttonStyle(CompactSecondaryButtonStyle())
            }

            rowDivider

            HStack {
                Spacer()
                Button {
                    env.quit()
                } label: {
                    Text(L10n.t("settings.quit", "Settings"))
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    // MARK: - Layout Builders

    private func settingsGroup<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            SectionCaption(title)
                .padding(.horizontal, DS.Spacing.xs)

            DSCard(padding: DS.Spacing.lg) {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    content()
                }
            }
        }
    }

    private func settingsRow<Trailing: View>(
        title: String,
        subtitle: String? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(alignment: .center, spacing: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(DS.Font.bodyMedium)
                    .foregroundStyle(DS.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)

                if let subtitle {
                    Text(subtitle)
                        .font(DS.Font.meta)
                        .foregroundStyle(DS.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
            }

            Spacer(minLength: DS.Spacing.md)

            trailing()
        }
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(DS.dividerColor(for: contrast))
            .frame(height: 1)
    }

    // MARK: - Status & Helpers

    private var loginItemStatusText: String {
        switch loginItem.status {
        case .enabled:
            return L10n.t("settings.loginItem.enabled", "Settings")
        case .disabled:
            return L10n.t("settings.loginItem.disabled", "Settings")
        case .requiresApproval:
            return L10n.t("settings.loginItem.requiresApproval", "Settings")
        case .unavailable:
            return L10n.t("settings.loginItem.unavailable", "Settings")
        }
    }

    private var notificationStatusInfo: (label: String, color: Color) {
        switch notifications.authorization {
        case .authorized:
            return (L10n.t("settings.notifications.authorized", "Settings"), DS.accent)
        case .provisional:
            return (L10n.t("settings.notifications.provisional", "Settings"), DS.accent)
        case .denied:
            return (L10n.t("settings.notifications.denied", "Settings"), DS.destructive)
        case .notDetermined:
            return (L10n.t("settings.notifications.notDetermined", "Settings"), DS.warning)
        }
    }

    private var displayTestStatus: String? {
        guard let raw = notifications.testStatus, !raw.isEmpty else { return nil }
        if let err = notifications.lastDeliveryError, !err.isEmpty, raw.contains(err) {
            return L10n.t("settings.notifications.testFailed", "Settings")
        }
        return raw
    }

    private var isTestStatusError: Bool {
        if let err = notifications.lastDeliveryError, !err.isEmpty {
            return true
        }
        return notifications.authorization != .authorized && notifications.authorization != .provisional
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    private func performReset() {
        do {
            try env.resetAllData()
        } catch let repoError as RepositoryError {
            switch repoError {
            case .unsupportedSchemaVersion:
                resetErrorMessage = L10n.t("settings.data.resetError.schema", "Settings")
            case .readFailed, .simulatedFailure:
                resetErrorMessage = L10n.t("settings.data.resetError", "Settings")
            }
        } catch {
            resetErrorMessage = L10n.t("settings.data.resetError", "Settings")
        }
    }

    private static func date(fromMinutes minutes: Int) -> Date {
        let clamped = ((minutes % 1440) + 1440) % 1440
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        return cal.date(bySettingHour: clamped / 60, minute: clamped % 60, second: 0, of: today) ?? today
    }

    private static func minutes(fromDate date: Date) -> Int {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
    }
}

// MARK: - Compact Button Styles (local to SettingsView)

private struct CompactPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(DS.onAccent)
            .padding(.vertical, 6)
            .padding(.horizontal, DS.Spacing.md)
            .background(DS.accentFill, in: shape)
            .opacity(!isEnabled ? 0.45 : (configuration.isPressed ? 0.85 : 1.0))
            .contentShape(shape)
    }
}

private struct CompactSecondaryButtonStyle: ButtonStyle {
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(DS.primaryText)
            .padding(.vertical, 6)
            .padding(.horizontal, DS.Spacing.md)
            .background(configuration.isPressed ? DS.subtleSurface : DS.card, in: shape)
            .overlay(
                shape.strokeBorder(
                    DS.border(for: contrast),
                    lineWidth: DS.borderWidth(for: contrast)
                )
            )
            .contentShape(shape)
    }
}
