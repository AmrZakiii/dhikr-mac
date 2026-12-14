import SwiftUI

struct MainWindowView: View {
    @EnvironmentObject private var env: AppEnvironment

    private let referenceDate: Date?

    init(referenceDate: Date? = nil) {
        self.referenceDate = referenceDate
    }

    var body: some View {
        MainWindowContent(
            coordinator: env.coordinator,
            settings: env.settings,
            notifications: env.notifications,
            loginItem: env.loginItem,
            referenceDate: referenceDate
        )
    }
}

private struct MainWindowContent: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.colorSchemeContrast) private var contrast

    @ObservedObject var coordinator: SessionCoordinator
    @ObservedObject var settings: SettingsStore
    @ObservedObject var notifications: NotificationService
    @ObservedObject var loginItem: LoginItemService

    let referenceDate: Date?

    private var hasUnfinishedSession: Bool {
        guard let state = coordinator.state else { return false }
        return !state.session.state.isFinished
    }

    var body: some View {
        // Touch settings.language so SwiftUI invalidates all localized labels on runtime switch.
        let _ = settings.language

        VStack(spacing: 0) {
            topBar
            Rectangle()
                .fill(DS.dividerColor(for: contrast))
                .frame(height: 1)

            tabContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 720, minHeight: 600)
        .background(DS.background)
    }

    private var topBar: some View {
        HStack(spacing: DS.Spacing.lg) {
            HStack(spacing: DS.Spacing.sm) {
                BeadMark(size: 28)
                Text(L10n.t("app.name", "Common"))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(DS.primaryText)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(L10n.t("main.window.title", "Settings"))

            Spacer(minLength: DS.Spacing.md)

            PillPicker(
                options: MainTab.allCases,
                selection: $env.mainTab
            ) { tab in
                tabTitle(for: tab)
            }
            .frame(maxWidth: 420)
            .accessibilityLabel(L10n.t("main.window.title", "Settings"))
        }
        .padding(.horizontal, DS.Spacing.xl)
        .padding(.vertical, DS.Spacing.md)
        .background(DS.background)
    }

    @ViewBuilder
    private var tabContent: some View {
        switch env.mainTab {
        case .plan:
            PlanEditorView(context: hasUnfinishedSession ? .editActiveSession : .newSession)
        case .history:
            HistoryView(
                coordinator: coordinator,
                settings: settings,
                referenceDate: referenceDate
            )
        case .presets:
            PresetsView(
                coordinator: coordinator,
                settings: settings,
                notifications: notifications
            )
        case .settings:
            SettingsView(
                coordinator: coordinator,
                settings: settings,
                notifications: notifications,
                loginItem: loginItem
            )
        }
    }

    private func tabTitle(for tab: MainTab) -> String {
        switch tab {
        case .plan:
            return L10n.t("main.tab.plan", "Settings")
        case .history:
            return L10n.t("main.tab.history", "Settings")
        case .presets:
            return L10n.t("main.tab.presets", "Settings")
        case .settings:
            return L10n.t("main.tab.settings", "Settings")
        }
    }
}
