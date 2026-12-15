import AppKit
import SwiftUI

/// Root content of the macOS MenuBarExtra popover (width 360, adaptive height up to ~620 with scroll).
struct PopoverRootView: View {
    @EnvironmentObject private var env: AppEnvironment
    var initialShowHelp: Bool = false

    var body: some View {
        PopoverContentView(
            env: env,
            coordinator: env.coordinator,
            settings: env.settings,
            notifications: env.notifications,
            initialShowHelp: initialShowHelp
        )
    }
}

private struct PopoverContentView: View {
    @Environment(\.colorSchemeContrast) private var contrast

    @ObservedObject var env: AppEnvironment
    @ObservedObject var coordinator: SessionCoordinator
    @ObservedObject var settings: SettingsStore
    @ObservedObject var notifications: NotificationService

    @State private var draftPlan: Plan?
    @State private var allowFrequentConfirmed: Bool = false
    @State private var showManualCounter: Bool = false
    @State private var showHelp: Bool
    @State private var configuringNewSession: Bool = false
    @State private var showEndConfirmation: Bool = false
    @State private var localCoordinatorError: CoordinatorError?
    @State private var localFallbackErrorKey: String?

    init(
        env: AppEnvironment,
        coordinator: SessionCoordinator,
        settings: SettingsStore,
        notifications: NotificationService,
        initialShowHelp: Bool = false
    ) {
        self.env = env
        self.coordinator = coordinator
        self.settings = settings
        self.notifications = notifications
        self._showHelp = State(initialValue: initialShowHelp)
    }

    private let durationChoicesHours: [Int] = [2, 4, 6, 8, 12]
    private let batchChoices: [Int] = [1, 5, 10]

    private var currentPlan: Plan {
        draftPlan ?? env.defaultPlan()
    }

    private var sessionState: SessionState? {
        coordinator.state?.session.state
    }

    private var hasUnfinishedSession: Bool {
        guard let st = sessionState else { return false }
        return !st.isFinished
    }

    private var isShowingIdleConfig: Bool {
        if hasUnfinishedSession { return false }
        if coordinator.state == nil { return true }
        return configuringNewSession
    }

    private var isNotificationsAuthorized: Bool {
        notifications.authorization == .authorized || notifications.authorization == .provisional
    }

    private var liveActionableReminder: Reminder? {
        guard let state = coordinator.state,
              state.session.state == .active,
              let reminder = state.reminder,
              reminder.state == .pending || reminder.state == .snoozed else {
            return nil
        }
        return reminder
    }

    var body: some View {
        // Trigger body evaluation on runtime language switches.
        let _ = settings.language

        VStack(spacing: 0) {
            headerView
                .padding(.horizontal, DS.Spacing.lg)
                .padding(.top, DS.Spacing.lg)
                .padding(.bottom, DS.Spacing.md)

            if hasUnfinishedSession, let state = coordinator.state, state.session.state == .paused {
                pinnedResumeBar(state)
                    .padding(.horizontal, DS.Spacing.lg)
                    .padding(.bottom, DS.Spacing.md)
            }

            AdaptiveScrollView(
                showsIndicators: false,
                maxHeight: max(320, (NSScreen.main?.visibleFrame.height ?? 800) - 220)
            ) {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    if showHelp {
                        helpSectionCard
                    }

                    bannersSection
                    progressSection

                    if let pending = liveActionableReminder {
                        pendingReminderCard(pending)
                    }

                    if hasUnfinishedSession, let state = coordinator.state {
                        activeOrPausedSection(state)
                    } else if isShowingIdleConfig {
                        idleConfigurationSection
                    } else if let state = coordinator.state {
                        finishedSessionSection(state)
                    }

                    if showManualCounter {
                        ManualCounterView(
                            enableShortcut: liveActionableReminder == nil || !settings.doneShortcutEnabled
                        ) {
                            showManualCounter = false
                        }
                    }
                }
                .padding(.horizontal, DS.Spacing.lg)
                .padding(.bottom, DS.Spacing.md)
            }

            Rectangle()
                .fill(DS.dividerColor(for: contrast))
                .frame(height: 1)

            footerView
                .padding(.horizontal, DS.Spacing.lg)
                .padding(.vertical, DS.Spacing.md)
        }
        .frame(width: 360)
        .background(DS.background)
        .onAppear {
            if draftPlan == nil {
                draftPlan = env.defaultPlan()
            }
            notifications.refreshAuthorization()
        }
        .onChange(of: settings.lastPlan) { _, newPlan in
            if let newPlan {
                draftPlan = newPlan
            }
        }
        .onChange(of: coordinator.state?.session.state) { _, newState in
            if let newState, !newState.isFinished {
                configuringNewSession = false
            }
        }
        .confirmationDialog(
            L10n.t("active.end.confirm.title", "Popover"),
            isPresented: $showEndConfirmation,
            titleVisibility: .visible
        ) {
            Button(L10n.t("active.end.confirm.action", "Popover"), role: .destructive) {
                coordinator.end()
            }
            Button(L10n.t("active.end.confirm.cancel", "Popover"), role: .cancel) {}
        } message: {
            Text(L10n.t("active.end.confirm.message", "Popover"))
        }
    }

    // MARK: - Header

    private var headerView: some View {
        HStack(alignment: .center, spacing: DS.Spacing.md) {
            BeadMark(size: 36)

            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t("header.title", "Popover"))
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(DS.primaryText)
                Text(L10n.t("header.tagline", "Popover"))
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.secondaryText)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: DS.Spacing.sm)

            Button {
                env.openMain(.settings)
            } label: {
                HStack(spacing: DS.Spacing.xs) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13, weight: .medium))
                    Text(L10n.t("header.settings", "Popover"))
                        .font(DS.Font.meta)
                }
                .foregroundStyle(DS.secondaryText)
                .padding(.vertical, 6)
                .padding(.horizontal, DS.Spacing.sm)
                .background(DS.subtleSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.t("header.settings", "Popover"))
        }
    }

    // MARK: - Pinned Resume Bar

    private func pinnedResumeBar(_ state: EngineState) -> some View {
        let resumeBlockedByPermission = state.session.pauseReasons.contains(.permissionDenied)
            && !isNotificationsAuthorized
        let reasonText = primaryPauseReason(in: state.session.pauseReasons)
            .map(UIFormat.pauseReasonLabel)
            ?? L10n.t("state.paused", "Popover")
        let resumeTitle = L10n.t("active.resume", "Popover")

        return VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            HStack(spacing: 6) {
                StatusDot(color: DS.warning, size: 6)
                Text(reasonText)
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.secondaryText)
                    .lineLimit(1)
            }

            Button {
                clearLocalError()
                coordinator.resumeByUser(notificationsAuthorized: isNotificationsAuthorized)
            } label: {
                HStack(spacing: DS.Spacing.xs) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 12))
                    Text(resumeTitle)
                }
            }
            .buttonStyle(PrimaryButtonStyle(fullWidth: true))
            .disabled(resumeBlockedByPermission)
            .accessibilityLabel(resumeTitle)

            if resumeBlockedByPermission {
                Text(L10n.t("active.resume.disabledHint", "Popover"))
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 2)
            }
        }
    }

    private func primaryPauseReason(in reasons: Set<PauseReason>) -> PauseReason? {
        let order: [PauseReason] = [.permissionDenied, .launchRecovery, .manual, .quietHours, .sleep, .inactive]
        return order.first { reasons.contains($0) }
    }

    // MARK: - Banners

    @ViewBuilder
    private var bannersSection: some View {
        if notifications.authorization == .denied {
            bannerCard(
                icon: "bell.slash.fill",
                tint: DS.warning,
                title: L10n.t("banner.notif.denied.title", "Popover"),
                message: L10n.t("banner.notif.denied.body", "Popover")
            ) {
                Button(L10n.t("banner.notif.openSettings", "Popover")) {
                    notifications.openSystemSettings()
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        } else if notifications.authorization == .notDetermined {
            bannerCard(
                icon: "bell.badge",
                tint: DS.accent,
                title: L10n.t("banner.notif.notDetermined.title", "Popover"),
                message: L10n.t("banner.notif.notDetermined.body", "Popover")
            ) {
                Button(L10n.t("banner.notif.allow", "Popover")) {
                    Task { _ = await notifications.requestAuthorization() }
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }

        if let state = coordinator.state,
           state.session.state == .paused,
           state.session.pauseReasons.contains(.launchRecovery) {
            bannerCard(
                icon: "arrow.clockwise.circle",
                tint: DS.accent,
                title: L10n.t("banner.recovery.title", "Popover"),
                message: L10n.t("banner.recovery.body", "Popover")
            ) {
                EmptyView()
            }
        }

        if env.routineOffer != .none {
            routineOfferBanner
        }

        if let error = currentBannerError {
            bannerCard(
                icon: "exclamationmark.triangle.fill",
                tint: DS.destructive,
                title: error.title,
                message: error.message
            ) {
                Button(L10n.t("banner.routine.dismiss", "Popover")) {
                    localCoordinatorError = nil
                    localFallbackErrorKey = nil
                    env.clearError()
                    coordinator.clearError()
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    private var currentBannerError: (title: String, message: String)? {
        if let err = localCoordinatorError {
            return (UIFormat.coordinatorErrorTitle(err), UIFormat.coordinatorErrorMessage(err))
        }
        if let key = localFallbackErrorKey {
            let titleKey = key == "banner.error.generic" ? "banner.error.title" : "banner.error.actionTitle"
            return (L10n.t(titleKey, "Popover"), L10n.t(key, "Popover"))
        }
        if let err = coordinator.lastError {
            return (UIFormat.coordinatorErrorTitle(err), UIFormat.coordinatorErrorMessage(err))
        }
        if let envError = env.errorMessage, !envError.isEmpty {
            if envError == L10n.t("error.session_already_active", "Common") {
                return (L10n.t("banner.error.actionTitle", "Popover"), L10n.t("banner.error.alreadyActive", "Popover"))
            }
            return (L10n.t("banner.error.title", "Popover"), L10n.t("banner.error.generic", "Popover"))
        }
        return nil
    }

    @ViewBuilder
    private var routineOfferBanner: some View {
        let dateKey: String? = {
            switch env.routineOffer {
            case .none: return nil
            case .startNow(let k), .offer(let k): return k
            }
        }()

        if let dateKey {
            if hasUnfinishedSession {
                bannerCard(
                    icon: "calendar.badge.clock",
                    tint: DS.accent,
                    title: L10n.t("banner.routine.overlap.title", "Popover"),
                    message: L10n.t("banner.routine.overlap.body", "Popover")
                ) {
                    Button(L10n.t("banner.routine.dismiss", "Popover")) {
                        env.dismissRoutineOffer()
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
            } else {
                let presetName: String = {
                    if let rid = env.routine?.presetId,
                       let preset = env.presets.first(where: { $0.id == rid }) {
                        return env.displayName(ofPreset: preset)
                    }
                    return L10n.t("header.title", "Popover")
                }()

                bannerCard(
                    icon: "calendar.badge.clock",
                    tint: DS.accent,
                    title: L10n.t("banner.routine.title", "Popover"),
                    message: L10n.t("banner.routine.body", "Popover", presetName)
                ) {
                    HStack(spacing: DS.Spacing.sm) {
                        Button(L10n.t("banner.routine.start", "Popover")) {
                            startRoutineOffer(dateKey: dateKey)
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(notifications.authorization == .denied)

                        Button(L10n.t("banner.routine.notToday", "Popover")) {
                            env.dismissRoutineOffer()
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    }
                }
            }
        }
    }

    private func bannerCard<Actions: View>(
        icon: String,
        tint: Color,
        title: String,
        message: String,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        DSCard(padding: DS.Spacing.md, cornerRadius: DS.Radius.sm, fill: DS.card) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(tint)
                        .padding(.top, 1)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(DS.Font.bodyMedium)
                            .foregroundStyle(DS.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(message)
                            .font(DS.Font.meta)
                            .foregroundStyle(DS.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                actions()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Progress Section

    private var progressSection: some View {
        let metrics = progressMetrics

        return DSCard(padding: DS.Spacing.lg, cornerRadius: DS.Radius.md, fill: DS.card) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(alignment: .center, spacing: DS.Spacing.lg) {
                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        Text(metrics.caption)
                            .font(DS.Font.meta)
                            .foregroundStyle(DS.secondaryText)

                        Text(UIFormat.dhikrCount(metrics.primaryNumber))
                            .font(DS.Font.counter(24, weight: .bold))
                            .foregroundStyle(DS.primaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)

                        Text(L10n.t("progress.remaining", "Popover", "\(metrics.remaining)"))
                            .font(DS.Font.meta)
                            .monospacedDigit()
                            .foregroundStyle(DS.secondaryText)

                        HStack(spacing: 6) {
                            StatusDot(color: metrics.stateColor, size: 7)
                            Text(metrics.stateLabel)
                                .font(DS.Font.meta)
                                .foregroundStyle(DS.primaryText)
                        }
                        .padding(.top, 2)
                    }

                    Spacer(minLength: DS.Spacing.sm)

                    ZStack {
                        ProgressRing(progress: metrics.fraction, lineWidth: 9)
                            .environment(\.layoutDirection, .leftToRight)
                            .frame(width: 100, height: 100)

                        VStack(spacing: 2) {
                            Text("\(metrics.percent)%")
                                .font(DS.Font.counter(20, weight: .bold))
                                .foregroundStyle(DS.primaryText)
                            Text("\(metrics.completed) / \(metrics.total)")
                                .font(.system(size: 11, weight: .medium).monospacedDigit())
                                .foregroundStyle(DS.secondaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(
                        L10n.t(
                            "progress.ring.accessibility",
                            "Popover",
                            "\(metrics.percent)%",
                            "\(metrics.completed)",
                            "\(metrics.total)"
                        )
                    )
                }

                if let pauseSummary = metrics.pauseReasonsText {
                    Text(pauseSummary)
                        .font(DS.Font.meta)
                        .foregroundStyle(DS.warning)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
            }
        }
    }

    private struct ProgressMetrics {
        let caption: String
        let primaryNumber: Int
        let completed: Int
        let total: Int
        let remaining: Int
        let fraction: Double
        let percent: Int
        let stateLabel: String
        let stateColor: Color
        let pauseReasonsText: String?
    }

    private var progressMetrics: ProgressMetrics {
        if !isShowingIdleConfig, let state = coordinator.state {
            let total = coordinator.engine.totalTarget(in: state)
            let completed = coordinator.engine.totalCompleted(in: state)
            let remaining = max(0, total - completed)
            let fraction = total > 0 ? min(1, Double(completed) / Double(total)) : 0
            let percent = Int((fraction * 100).rounded())
            let pauseSummary: String? = (state.session.state == .paused && !state.session.pauseReasons.isEmpty)
                ? UIFormat.pauseReasonsSummary(state.session.pauseReasons)
                : nil

            let caption: String
            if isSessionToday(state.session) {
                caption = L10n.t("progress.caption.today", "Popover")
            } else if state.session.state.isFinished {
                caption = L10n.t("progress.caption.lastSession", "Popover")
            } else {
                caption = L10n.t("progress.caption.current", "Popover")
            }

            return ProgressMetrics(
                caption: caption,
                primaryNumber: completed,
                completed: completed,
                total: total,
                remaining: remaining,
                fraction: fraction,
                percent: percent,
                stateLabel: UIFormat.sessionStateLabel(state.session.state),
                stateColor: UIFormat.sessionStateColor(state.session.state),
                pauseReasonsText: pauseSummary
            )
        } else {
            let preview = PlanMath.preview(currentPlan, allowFrequent: allowFrequentConfirmed)
            return ProgressMetrics(
                caption: L10n.t("progress.caption.ready", "Popover"),
                primaryNumber: preview.total,
                completed: 0,
                total: preview.total,
                remaining: preview.total,
                fraction: 0,
                percent: 0,
                stateLabel: L10n.t("state.ready", "Popover"),
                stateColor: DS.secondaryText,
                pauseReasonsText: nil
            )
        }
    }

    // MARK: - Pending / Snoozed Reminder Card

    private func pendingReminderCard(_ reminder: Reminder) -> some View {
        DSCard(padding: DS.Spacing.lg, cornerRadius: DS.Radius.md, fill: DS.tintedCard) {
            VStack(alignment: .center, spacing: DS.Spacing.md) {
                HStack(spacing: DS.Spacing.xs) {
                    StatusDot(color: reminder.state == .snoozed ? DS.warning : DS.accent, size: 7)
                    Text(L10n.t(reminder.state == .snoozed ? "pending.snoozed.caption" : "pending.caption", "Popover"))
                        .font(DS.Font.caption)
                        .foregroundStyle(DS.secondaryText)

                    Spacer()

                    if reminder.state == .snoozed, let until = reminder.snoozedUntil {
                        Text(L10n.t("pending.snoozed.until", "Popover", Fmt.time(until)))
                            .font(DS.Font.meta)
                            .monospacedDigit()
                            .foregroundStyle(DS.secondaryText)
                    }
                }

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

                VStack(spacing: DS.Spacing.sm) {
                    confirmButton
                    HStack(spacing: DS.Spacing.sm) {
                        Button {
                            coordinator.snoozeCurrent()
                        } label: {
                            Text(Fmt.snoozeActionTitle(minutes: settings.snoozeMinutes))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .buttonStyle(SecondaryButtonStyle(fullWidth: true))

                        Button {
                            coordinator.skipCurrent()
                        } label: {
                            Text(L10n.t("pending.skip", "Popover"))
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var confirmButton: some View {
        let button = Button {
            coordinator.confirmCurrent()
        } label: {
            HStack(spacing: DS.Spacing.xs) {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                Text(L10n.t("pending.done", "Popover"))
            }
        }
        .buttonStyle(PrimaryButtonStyle(fullWidth: true))

        if settings.doneShortcutEnabled {
            button.keyboardShortcut(.return, modifiers: .command)
        } else {
            button
        }
    }

    // MARK: - Idle Configuration

    private var idleConfigurationSection: some View {
        let plan = currentPlan
        let preview = PlanMath.preview(plan, allowFrequent: allowFrequentConfirmed)
        let hasFrequentWarning = preview.warnings.contains {
            if case .frequent = $0 { return true }
            return false
        }
        let nonFrequentErrors = preview.errors.filter { error in
            if case .intervalTooShort = error, !allowFrequentConfirmed {
                return preview.interval < PlanMath.defaultFrequentFloor
            }
            return true
        }
        let canStartPlan = preview.isValid
            && (!hasFrequentWarning || allowFrequentConfirmed)
            && notifications.authorization != .denied

        return VStack(alignment: .leading, spacing: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                Text(L10n.t("idle.duration.label", "Popover"))
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.secondaryText)

                PillPicker(
                    options: durationChoicesHours,
                    selection: Binding<Int>(
                        get: { Int((plan.durationSeconds / 3600).rounded()) },
                        set: { hours in
                            updateDraftPlan { $0.durationSeconds = TimeInterval(hours * 3600) }
                        }
                    ),
                    label: { hours in
                        L10n.t("idle.duration.hourShort", "Popover", "\(hours)")
                    }
                )
            }

            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                Text(L10n.t("idle.batch.label", "Popover"))
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.secondaryText)

                PillPicker(
                    options: batchChoices,
                    selection: Binding<Int>(
                        get: { plan.effectiveBatchSize },
                        set: { batch in
                            updateDraftPlan {
                                $0.batchSize = batch
                                if batch == 1 {
                                    $0.mode = .single
                                } else if $0.mode == .single {
                                    $0.mode = .smartMix
                                }
                            }
                        }
                    ),
                    label: { "\($0)" }
                )
            }

            // Distribution summary card (matches PDF p.3)
            DSCard(padding: DS.Spacing.md, cornerRadius: DS.Radius.md, fill: DS.tintedCard) {
                VStack(spacing: DS.Spacing.xs) {
                    Text(L10n.t("idle.distribution.caption", "Popover"))
                        .font(DS.Font.meta)
                        .foregroundStyle(DS.secondaryText)

                    Text(L10n.t("idle.distribution.every", "Popover", Fmt.interval(preview.interval)))
                        .font(.system(size: 19, weight: .bold).monospacedDigit())
                        .foregroundStyle(DS.primaryText)

                    Text(
                        L10n.t(
                            "idle.distribution.detail",
                            "Popover",
                            UIFormat.reminderCount(preview.batchCount),
                            Fmt.duration(plan.durationSeconds)
                        )
                    )
                    .font(DS.Font.meta)
                    .monospacedDigit()
                    .foregroundStyle(DS.secondaryText)
                }
                .frame(maxWidth: .infinity)
            }

            if hasFrequentWarning {
                DSCard(padding: DS.Spacing.md, cornerRadius: DS.Radius.sm, fill: DS.card) {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        HStack(alignment: .top, spacing: DS.Spacing.xs) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(DS.warning)
                                .accessibilityHidden(true)
                            Text(L10n.t("idle.frequent.warning", "Popover"))
                                .font(DS.Font.meta)
                                .foregroundStyle(DS.primaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Toggle(L10n.t("idle.frequent.confirm", "Popover"), isOn: $allowFrequentConfirmed)
                            .font(DS.Font.meta)
                            .toggleStyle(.checkbox)
                    }
                }
            }

            ForEach(nonFrequentErrors, id: \.self) { err in
                Text(UIFormat.planErrorMessage(err))
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.destructive)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: DS.Spacing.sm) {
                Button {
                    handleStartTapped()
                } label: {
                    Text(L10n.t("idle.start", "Popover"))
                }
                .buttonStyle(PrimaryButtonStyle(fullWidth: true))
                .disabled(!canStartPlan)

                if notifications.authorization == .denied {
                    Text(L10n.t("idle.start.deniedHint", "Popover"))
                        .font(DS.Font.meta)
                        .foregroundStyle(DS.secondaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity)
                }

                Button {
                    env.openMain(.plan)
                } label: {
                    Text(L10n.t("idle.customize", "Popover"))
                        .font(DS.Font.meta)
                        .foregroundStyle(DS.accent)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - Active / Paused Section

    private func activeOrPausedSection(_ state: EngineState) -> some View {
        let isPaused = state.session.state == .paused
        let remainingBatches = coordinator.engine.remainingBatches(in: state)

        return VStack(alignment: .leading, spacing: DS.Spacing.md) {
            if liveActionableReminder == nil {
                nextReminderCard(state: state, remainingBatches: remainingBatches)
            }

            VStack(spacing: DS.Spacing.sm) {
                if !isPaused {
                    Button {
                        clearLocalError()
                        coordinator.pauseByUser()
                    } label: {
                        HStack(spacing: DS.Spacing.xs) {
                            Image(systemName: "pause.fill")
                                .font(.system(size: 12))
                            Text(L10n.t("active.pause", "Popover"))
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle(fullWidth: true))
                }

                HStack(spacing: DS.Spacing.xs) {
                    compactSecondaryButton(
                        title: L10n.t("active.manualCount", "Popover"),
                        icon: "plus.circle"
                    ) {
                        showManualCounter.toggle()
                    }

                    compactSecondaryButton(
                        title: L10n.t("active.editPlan", "Popover"),
                        icon: "slider.horizontal.3"
                    ) {
                        env.openMain(.plan)
                    }

                    compactSecondaryButton(
                        title: L10n.t("active.endSession", "Popover"),
                        icon: "stop.circle",
                        destructive: true
                    ) {
                        showEndConfirmation = true
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func nextReminderCard(state: EngineState, remainingBatches: Int) -> some View {
        if state.session.state == .active, let reminder = state.reminder, reminder.state == .scheduled {
            DSCard(padding: DS.Spacing.md, cornerRadius: DS.Radius.md, fill: DS.tintedCard) {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    let now = referenceDate(from: context.date)
                    let secondsUntil = max(0, reminder.dueAt.timeIntervalSince(now))
                    let onTrack = coordinator.isOnTrack

                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        HStack(spacing: DS.Spacing.xs) {
                            Text(L10n.t("active.next.caption", "Popover"))
                                .font(DS.Font.meta)
                                .foregroundStyle(DS.secondaryText)

                            Spacer()

                            HStack(spacing: 5) {
                                StatusDot(color: onTrack ? DS.accent : DS.warning, size: 6)
                                Text(L10n.t(onTrack ? "active.track.onTrack" : "active.track.behind", "Popover"))
                                    .font(DS.Font.meta)
                                    .foregroundStyle(onTrack ? DS.secondaryText : DS.warning)
                            }
                        }

                        HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.sm) {
                            Text(reminder.phraseSnapshot)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(DS.primaryText)
                                .fixedSize(horizontal: false, vertical: true)
                                .environment(\.layoutDirection, .rightToLeft)

                            Spacer(minLength: DS.Spacing.xs)

                            Text(countdownLabel(secondsUntil: secondsUntil))
                                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                                .foregroundStyle(DS.accent)
                                .lineLimit(1)
                        }

                        HStack(spacing: DS.Spacing.xs) {
                            Text(Fmt.timesPhrase(reminder.count))
                                .font(DS.Font.meta)
                                .monospacedDigit()
                                .foregroundStyle(DS.secondaryText)

                            Text("·")
                                .font(DS.Font.meta)
                                .foregroundStyle(DS.secondaryText)

                            Text(L10n.t("active.next.at", "Popover", Fmt.time(reminder.dueAt)))
                                .font(DS.Font.meta)
                                .monospacedDigit()
                                .foregroundStyle(DS.secondaryText)
                        }

                        Text(
                            L10n.t(
                                "active.next.intervalAndBatches",
                                "Popover",
                                Fmt.interval(reminder.plannedInterval),
                                UIFormat.reminderCount(remainingBatches)
                            )
                        )
                        .font(DS.Font.meta)
                        .monospacedDigit()
                        .foregroundStyle(DS.secondaryText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } else {
            DSCard(padding: DS.Spacing.md, cornerRadius: DS.Radius.md, fill: DS.tintedCard) {
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    Text(L10n.t("active.next.pausedCaption", "Popover"))
                        .font(DS.Font.bodyMedium)
                        .foregroundStyle(DS.primaryText)

                    Text(L10n.t("active.next.pausedNote", "Popover"))
                        .font(DS.Font.meta)
                        .foregroundStyle(DS.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(
                        L10n.t(
                            "progress.plannedSummary",
                            "Popover",
                            UIFormat.reminderCount(remainingBatches),
                            Fmt.duration(state.session.remainingActiveSeconds)
                        )
                    )
                    .font(DS.Font.meta)
                    .monospacedDigit()
                    .foregroundStyle(DS.secondaryText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func compactSecondaryButton(
        title: String,
        icon: String,
        destructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(destructive ? DS.destructive : DS.primaryText)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .padding(.horizontal, 4)
            .background(DS.card, in: RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                    .strokeBorder(DS.border(for: contrast), lineWidth: DS.borderWidth(for: contrast))
            )
            .contentShape(RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Finished States (Completed / TimeExpired / Ended)

    @ViewBuilder
    private func finishedSessionSection(_ state: EngineState) -> some View {
        let total = coordinator.engine.totalTarget(in: state)
        let completed = coordinator.engine.totalCompleted(in: state)
        let remaining = max(0, total - completed)

        switch state.session.state {
        case .completed:
            DSCard(padding: DS.Spacing.lg, cornerRadius: DS.Radius.md, fill: DS.tintedCard) {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        Text(L10n.t(isSessionToday(state.session) ? "completed.title" : "completed.title.past", "Popover"))
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(DS.primaryText)
                            .fixedSize(horizontal: false, vertical: true)

                        Text(L10n.t("completed.summary", "Popover", UIFormat.dhikrCount(completed)))
                            .font(DS.Font.meta)
                            .monospacedDigit()
                            .foregroundStyle(DS.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button {
                        configuringNewSession = true
                    } label: {
                        Text(L10n.t("completed.startNew", "Popover"))
                    }
                    .buttonStyle(PrimaryButtonStyle(fullWidth: true))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

        case .timeExpired:
            DSCard(padding: DS.Spacing.lg, cornerRadius: DS.Radius.md, fill: DS.card) {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        Text(L10n.t("expired.title", "Popover"))
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(DS.primaryText)

                        Text(
                            L10n.t(
                                "expired.summary",
                                "Popover",
                                "\(completed)",
                                "\(total)",
                                "\(remaining)"
                            )
                        )
                        .font(DS.Font.meta)
                        .monospacedDigit()
                        .foregroundStyle(DS.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack(spacing: DS.Spacing.sm) {
                        Button {
                            coordinator.extend(bySeconds: 30 * 60)
                        } label: {
                            Text(L10n.t("expired.extend30", "Popover"))
                        }
                        .buttonStyle(PrimaryButtonStyle(fullWidth: true))

                        Button {
                            coordinator.extend(bySeconds: 60 * 60)
                        } label: {
                            Text(L10n.t("expired.extend60", "Popover"))
                        }
                        .buttonStyle(SecondaryButtonStyle(fullWidth: true))
                    }

                    Button {
                        configuringNewSession = true
                    } label: {
                        Text(L10n.t("expired.finish", "Popover"))
                    }
                    .buttonStyle(SecondaryButtonStyle(fullWidth: true))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

        case .ended:
            DSCard(padding: DS.Spacing.lg, cornerRadius: DS.Radius.md, fill: DS.card) {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        Text(L10n.t("ended.title", "Popover"))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(DS.primaryText)

                        Text(L10n.t("ended.summary", "Popover", "\(completed)", "\(total)"))
                            .font(DS.Font.meta)
                            .monospacedDigit()
                            .foregroundStyle(DS.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button {
                        configuringNewSession = true
                    } label: {
                        Text(L10n.t("ended.startNew", "Popover"))
                    }
                    .buttonStyle(PrimaryButtonStyle(fullWidth: true))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

        default:
            EmptyView()
        }
    }

    // MARK: - In-Popover Help

    private var helpSectionCard: some View {
        let bullets: [String] = [
            L10n.t("help.bullet.reminders", "Popover"),
            L10n.t("help.bullet.actions", "Popover"),
            L10n.t("help.bullet.pause", "Popover"),
            L10n.t("help.bullet.privacy", "Popover"),
            L10n.t("help.bullet.notifications", "Popover"),
            L10n.t("help.bullet.quit", "Popover")
        ]

        return DSCard(padding: DS.Spacing.md, cornerRadius: DS.Radius.md, fill: DS.card) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(spacing: DS.Spacing.sm) {
                    Image(systemName: "questionmark.circle")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DS.accent)
                        .accessibilityHidden(true)

                    Text(L10n.t("help.title", "Popover"))
                        .font(DS.Font.bodyMedium)
                        .foregroundStyle(DS.primaryText)

                    Spacer()

                    Button {
                        showHelp = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DS.secondaryText)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.t("help.close", "Popover"))
                }

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(bullets.enumerated()), id: \.offset) { _, bullet in
                        HStack(alignment: .top, spacing: DS.Spacing.xs) {
                            Text("•")
                                .font(DS.Font.meta)
                                .foregroundStyle(DS.accent)
                                .accessibilityHidden(true)
                            Text(bullet)
                                .font(DS.Font.meta)
                                .foregroundStyle(DS.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Footer

    private var appVersion: String {
        if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
           !version.isEmpty {
            return version
        }
        return "1.0"
    }

    private var footerView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: DS.Spacing.xs) {
                HStack(spacing: 6) {
                    footerLink(L10n.t("footer.manual", "Popover")) {
                        showHelp = false
                        showManualCounter.toggle()
                    }
                    footerDot
                    footerLink(L10n.t("footer.history", "Popover")) {
                        env.openMain(.history)
                    }
                    footerDot
                    footerLink(L10n.t("footer.settings", "Popover")) {
                        env.openMain(.settings)
                    }
                }

                Spacer(minLength: DS.Spacing.xs)

                HStack(spacing: 6) {
                    footerLink(L10n.t("footer.help", "Popover")) {
                        showHelp.toggle()
                    }
                    footerDot
                    footerLink(L10n.t("footer.quit", "Popover")) {
                        env.quit()
                    }
                }
            }

            Text(L10n.t("footer.version", "Popover", appVersion))
                .font(.system(size: 10.5, weight: .regular))
                .foregroundStyle(DS.secondaryText.opacity(0.8))
                .lineLimit(1)
        }
    }

    private var footerDot: some View {
        Text("·")
            .font(DS.Font.meta)
            .foregroundStyle(DS.secondaryText.opacity(0.6))
            .accessibilityHidden(true)
    }

    private func footerLink(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(DS.Font.meta)
                .foregroundStyle(DS.secondaryText)
                .lineLimit(1)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Actions & Helpers

    private func clearLocalError() {
        localCoordinatorError = nil
        localFallbackErrorKey = nil
    }

    private func isSessionToday(_ session: Session) -> Bool {
        let targetDate: Date = session.state.isFinished
            ? (session.endedAt ?? session.startedAt)
            : session.startedAt
        #if SNAPSHOT
        return Calendar.current.isDate(targetDate, inSameDayAs: snapshotNow)
        #else
        return Calendar.current.isDateInToday(targetDate)
        #endif
    }

    private func updateDraftPlan(_ mutate: (inout Plan) -> Void) {
        var updated = currentPlan
        mutate(&updated)
        draftPlan = updated
        allowFrequentConfirmed = false
        clearLocalError()
        env.rememberLastPlan(updated)
    }

    private func handleStartTapped() {
        clearLocalError()
        if notifications.authorization == .denied {
            return
        }
        if notifications.authorization == .notDetermined {
            Task {
                let granted = await notifications.requestAuthorization()
                if granted {
                    startSessionNow()
                }
            }
            return
        }
        startSessionNow()
    }

    private func startSessionNow() {
        let plan = currentPlan
        env.rememberLastPlan(plan)
        do {
            try coordinator.start(plan: plan, presetId: nil, allowFrequent: allowFrequentConfirmed)
            configuringNewSession = false
            allowFrequentConfirmed = false
            clearLocalError()
        } catch let err as CoordinatorError {
            localCoordinatorError = err
            localFallbackErrorKey = nil
        } catch {
            localCoordinatorError = nil
            localFallbackErrorKey = "banner.error.invalidPlan"
        }
    }

    private func startRoutineOffer(dateKey: String) {
        guard let routine = env.routine else {
            env.routineOffer = .none
            return
        }
        if notifications.authorization == .notDetermined {
            Task {
                let granted = await notifications.requestAuthorization()
                if granted {
                    executeStartRoutine(presetId: routine.presetId)
                }
            }
            return
        }
        if notifications.authorization == .denied {
            return
        }
        executeStartRoutine(presetId: routine.presetId)
    }

    private func executeStartRoutine(presetId: UUID) {
        do {
            try coordinator.startRoutineSession(presetId: presetId)
            env.routine = try? env.repository.loadRoutine()
            env.routineOffer = .none
            configuringNewSession = false
            clearLocalError()
        } catch let err as CoordinatorError {
            localCoordinatorError = err
            localFallbackErrorKey = nil
        } catch {
            localCoordinatorError = nil
            localFallbackErrorKey = "banner.error.generic"
        }
    }

    private func countdownLabel(secondsUntil: TimeInterval) -> String {
        if secondsUntil < 60 {
            return L10n.t("active.next.soon", "Popover")
        }
        return L10n.t("active.next.after", "Popover", Fmt.interval(secondsUntil))
    }

    private func referenceDate(from timelineDate: Date) -> Date {
        #if SNAPSHOT
        return snapshotNow
        #else
        return timelineDate
        #endif
    }
}
