import SwiftUI

/// Five-step first-launch onboarding flow (spec §4.1).
struct OnboardingView: View {
    @EnvironmentObject private var env: AppEnvironment

    private let initialStep: Int

    init(initialStep: Int = 0) {
        self.initialStep = min(max(initialStep, 0), 4)
    }

    var body: some View {
        OnboardingContent(
            env: env,
            coordinator: env.coordinator,
            settings: env.settings,
            notifications: env.notifications,
            loginItem: env.loginItem,
            initialStep: initialStep
        )
    }
}

private struct OnboardingContent: View {
    @Environment(\.colorSchemeContrast) private var contrast

    @ObservedObject var env: AppEnvironment
    @ObservedObject var coordinator: SessionCoordinator
    @ObservedObject var settings: SettingsStore
    @ObservedObject var notifications: NotificationService
    @ObservedObject var loginItem: LoginItemService

    @State private var step: Int
    @State private var loginOptIn: Bool = false
    @State private var draftPlan: Plan?
    @State private var allowFrequentConfirmed: Bool = false
    @State private var finishError: String?

    private let totalSteps = 5

    init(
        env: AppEnvironment,
        coordinator: SessionCoordinator,
        settings: SettingsStore,
        notifications: NotificationService,
        loginItem: LoginItemService,
        initialStep: Int
    ) {
        self.env = env
        self.coordinator = coordinator
        self.settings = settings
        self.notifications = notifications
        self.loginItem = loginItem
        self._step = State(initialValue: initialStep)
        self._loginOptIn = State(initialValue: loginItem.status == .enabled || loginItem.status == .requiresApproval)
    }

    private var currentPlan: Plan {
        draftPlan ?? env.defaultPlan()
    }

    private var planPreview: PlanPreview {
        PlanMath.preview(currentPlan, allowFrequent: allowFrequentConfirmed)
    }

    private var hasFrequentWarning: Bool {
        planPreview.warnings.contains {
            if case .frequent = $0 { return true }
            return false
        }
    }

    private var planHasBlockingErrors: Bool {
        let nonFrequentErrors = planPreview.errors.filter { err in
            if case .intervalTooShort = err, !allowFrequentConfirmed {
                return planPreview.interval < PlanMath.defaultFrequentFloor
            }
            return true
        }
        return !nonFrequentErrors.isEmpty || (hasFrequentWarning && !allowFrequentConfirmed)
    }

    var body: some View {
        let _ = settings.language

        VStack(spacing: 0) {
            stepHeader
                .padding(.horizontal, DS.Spacing.xl)
                .padding(.top, DS.Spacing.lg)
                .padding(.bottom, DS.Spacing.md)

            Rectangle()
                .fill(DS.dividerColor(for: contrast))
                .frame(height: 1)

            Group {
                switch step {
                case 0: welcomeStep
                case 1: loginStep
                case 2: planStep
                case 3: notificationsStep
                default: finishStep
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle()
                .fill(DS.dividerColor(for: contrast))
                .frame(height: 1)

            navigationFooter
                .padding(.horizontal, DS.Spacing.xl)
                .padding(.vertical, DS.Spacing.md)
        }
        .frame(minWidth: 500, idealWidth: 560, minHeight: 500, idealHeight: 540)
        .background(DS.background)
        .onAppear {
            if draftPlan == nil {
                draftPlan = env.defaultPlan()
            }
            loginItem.refreshStatus()
            loginOptIn = (loginItem.status == .enabled || loginItem.status == .requiresApproval)
            notifications.refreshAuthorization()
        }
        .onChange(of: loginItem.status) { _, newStatus in
            loginOptIn = (newStatus == .enabled || newStatus == .requiresApproval)
        }
        .onChange(of: settings.lastPlan) { _, newPlan in
            if let newPlan {
                draftPlan = newPlan
            }
        }
    }

    // MARK: - Top Progress Header

    private var stepHeader: some View {
        HStack(spacing: DS.Spacing.md) {
            HStack(spacing: 6) {
                ForEach(0..<totalSteps, id: \.self) { index in
                    Capsule()
                        .fill(index <= step ? DS.accent : DS.ringTrack)
                        .frame(width: index == step ? 22 : 8, height: 6)
                }
            }
            .accessibilityHidden(true)

            Spacer()

            Text(L10n.t("nav.stepProgress", "Onboarding", "\(step + 1)", "\(totalSteps)"))
                .font(DS.Font.meta)
                .monospacedDigit()
                .foregroundStyle(DS.secondaryText)
        }
    }

    // MARK: - Step 1: Welcome

    private var welcomeStep: some View {
        AdaptiveScrollView(showsIndicators: false) {
            VStack(spacing: DS.Spacing.lg) {
                VStack(spacing: DS.Spacing.sm) {
                    BeadMark(size: 72)

                    Text(L10n.t("welcome.title", "Onboarding"))
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(DS.primaryText)

                    Text(L10n.t("welcome.subtitle", "Onboarding"))
                        .font(DS.Font.bodyMedium)
                        .foregroundStyle(DS.accent)

                    Text(L10n.t("welcome.body", "Onboarding"))
                        .font(DS.Font.body)
                        .foregroundStyle(DS.secondaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, DS.Spacing.md)
                }

                DSCard(padding: DS.Spacing.lg, cornerRadius: DS.Radius.md, fill: DS.card) {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        HStack(spacing: DS.Spacing.xs) {
                            Image(systemName: "lock.shield")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(DS.accent)
                                .accessibilityHidden(true)
                            Text(L10n.t("welcome.privacy.title", "Onboarding"))
                                .font(DS.Font.bodyMedium)
                                .foregroundStyle(DS.primaryText)
                        }

                        privacyRow(L10n.t("welcome.privacy.item1", "Onboarding"))
                        privacyRow(L10n.t("welcome.privacy.item2", "Onboarding"))
                        privacyRow(L10n.t("welcome.privacy.item3", "Onboarding"))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack(spacing: DS.Spacing.md) {
                    Text(L10n.t("welcome.language", "Onboarding"))
                        .font(DS.Font.bodyMedium)
                        .foregroundStyle(DS.primaryText)

                    Spacer()

                    PillPicker(
                        options: [AppLanguage.ar, .en],
                        selection: Binding<AppLanguage>(
                            get: { settings.language },
                            set: { lang in
                                L10n.language = lang
                                settings.language = lang
                            }
                        ),
                        label: { lang in
                            lang == .ar
                                ? L10n.t("welcome.language.ar", "Onboarding")
                                : L10n.t("welcome.language.en", "Onboarding")
                        }
                    )
                    .frame(width: 200)
                }
            }
            .padding(DS.Spacing.xl)
        }
    }

    private func privacyRow(_ text: String) -> some View {
        HStack(alignment: .top, spacing: DS.Spacing.sm) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(DS.accent)
                .padding(.top, 2)
                .accessibilityHidden(true)
            Text(text)
                .font(DS.Font.meta)
                .foregroundStyle(DS.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Step 2: Launch at Login

    private var loginStep: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.lg) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                Image(systemName: "power.circle")
                    .font(.system(size: 32, weight: .regular))
                    .foregroundStyle(DS.accent)
                    .accessibilityHidden(true)

                Text(L10n.t("login.title", "Onboarding"))
                    .font(DS.Font.title)
                    .foregroundStyle(DS.primaryText)

                Text(L10n.t("login.body", "Onboarding"))
                    .font(DS.Font.body)
                    .foregroundStyle(DS.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            DSCard(padding: DS.Spacing.lg, cornerRadius: DS.Radius.md, fill: DS.card) {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    Toggle(
                        L10n.t("login.toggle", "Onboarding"),
                        isOn: Binding<Bool>(
                            get: { loginOptIn },
                            set: { enabled in
                                loginOptIn = enabled
                                loginItem.setEnabled(enabled)
                            }
                        )
                    )
                    .toggleStyle(.switch)
                    .font(DS.Font.bodyMedium)

                    Text(L10n.t("login.note", "Onboarding"))
                        .font(DS.Font.meta)
                        .foregroundStyle(DS.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: DS.Spacing.sm) {
                        StatusDot(color: loginStatusColor, size: 7)
                        Text(loginStatusText)
                            .font(DS.Font.meta)
                            .foregroundStyle(DS.primaryText)

                        Spacer()

                        if loginItem.status == .requiresApproval {
                            Button(L10n.t("login.openSettings", "Onboarding")) {
                                loginItem.openLoginItemsSettings()
                            }
                            .buttonStyle(SecondaryButtonStyle())
                        }
                    }

                    if loginItem.status == .requiresApproval {
                        HStack(alignment: .top, spacing: DS.Spacing.xs) {
                            Image(systemName: "info.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(DS.warning)
                                .padding(.top, 1)
                                .accessibilityHidden(true)
                            Text(L10n.t("login.requiresApprovalGuidance", "Onboarding"))
                                .font(DS.Font.meta)
                                .foregroundStyle(DS.warning)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if let lastError = loginItem.lastError, !lastError.isEmpty {
                        HStack(alignment: .top, spacing: DS.Spacing.xs) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(DS.destructive)
                                .padding(.top, 1)
                                .accessibilityHidden(true)
                            Text(lastError)
                                .font(DS.Font.meta)
                                .foregroundStyle(DS.destructive)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Spacer(minLength: 0)
        }
        .padding(DS.Spacing.xl)
    }

    private var loginStatusText: String {
        switch loginItem.status {
        case .enabled: return L10n.t("login.status.enabled", "Onboarding")
        case .disabled: return L10n.t("login.status.disabled", "Onboarding")
        case .requiresApproval: return L10n.t("login.status.requiresApproval", "Onboarding")
        case .unavailable: return L10n.t("login.status.unavailable", "Onboarding")
        }
    }

    private var loginStatusColor: Color {
        switch loginItem.status {
        case .enabled: return DS.accent
        case .disabled: return DS.secondaryText
        case .requiresApproval: return DS.warning
        case .unavailable: return DS.secondaryText
        }
    }

    // MARK: - Step 3: Plan Selection

    private var planStep: some View {
        let plan = currentPlan
        let preview = planPreview

        return AdaptiveScrollView(showsIndicators: true) {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    Text(L10n.t("plan.title", "Onboarding"))
                        .font(DS.Font.title)
                        .foregroundStyle(DS.primaryText)

                    Text(L10n.t("plan.body", "Onboarding"))
                        .font(DS.Font.body)
                        .foregroundStyle(DS.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(L10n.t("plan.note", "Onboarding"))
                        .font(DS.Font.meta)
                        .foregroundStyle(DS.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // Compact phrase targets list
                DSCard(padding: 0, cornerRadius: DS.Radius.md, fill: DS.card) {
                    VStack(spacing: 0) {
                        ForEach(plan.entries, id: \.onboardingEntryKey) { entry in
                            let entryKey = entry.onboardingEntryKey
                            let isLast = entryKey == plan.entries.last?.onboardingEntryKey

                            HStack(spacing: DS.Spacing.sm) {
                                Toggle(
                                    entry.phraseSnapshot,
                                    isOn: Binding<Bool>(
                                        get: {
                                            guard let idx = entryIndex(forKey: entryKey, in: currentPlan.entries) else {
                                                return entry.target > 0
                                            }
                                            return currentPlan.entries[idx].target > 0
                                        },
                                        set: { enabled in
                                            mutatePlan { p in
                                                guard let idx = entryIndex(forKey: entryKey, in: p.entries) else { return }
                                                let fallback = SeedPhrases.all.first(where: { $0.ar == p.entries[idx].phraseSnapshot })?.defaultTarget ?? 50
                                                p.entries[idx].target = enabled ? fallback : 0
                                            }
                                        }
                                    )
                                )
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)

                                Text(entry.phraseSnapshot)
                                    .font(DS.Font.bodyMedium)
                                    .foregroundStyle(entry.target > 0 ? DS.primaryText : DS.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .environment(\.layoutDirection, .rightToLeft)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                CountStepper(
                                    value: Binding<Int>(
                                        get: {
                                            guard let idx = entryIndex(forKey: entryKey, in: currentPlan.entries) else {
                                                return entry.target
                                            }
                                            return currentPlan.entries[idx].target
                                        },
                                        set: { val in
                                            mutatePlan { p in
                                                guard let idx = entryIndex(forKey: entryKey, in: p.entries) else { return }
                                                p.entries[idx].target = max(0, min(PlanMath.maxTargetCount, val))
                                            }
                                        }
                                    ),
                                    range: 0...PlanMath.maxTargetCount,
                                    step: 10
                                )
                            }
                            .padding(.horizontal, DS.Spacing.md)
                            .padding(.vertical, DS.Spacing.sm)

                            if !isLast {
                                Rectangle()
                                    .fill(DS.dividerColor(for: contrast))
                                    .frame(height: 1)
                                    .padding(.horizontal, DS.Spacing.md)
                            }
                        }
                    }
                }

                // Duration, batch, mode compact controls
                DSCard(padding: DS.Spacing.md, cornerRadius: DS.Radius.md, fill: DS.card) {
                    VStack(alignment: .leading, spacing: DS.Spacing.md) {
                        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                            Text(L10n.t("plan.duration", "Onboarding"))
                                .font(DS.Font.meta)
                                .foregroundStyle(DS.secondaryText)

                            PillPicker(
                                options: [2, 4, 6, 8, 12],
                                selection: Binding<Int>(
                                    get: { Int((plan.durationSeconds / 3600).rounded()) },
                                    set: { hours in
                                        mutatePlan { $0.durationSeconds = TimeInterval(hours * 3600) }
                                    }
                                ),
                                label: { L10n.t("duration.hourPill", "Plan", "\($0)") }
                            )
                        }

                        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                            Text(L10n.t("plan.batch", "Onboarding"))
                                .font(DS.Font.meta)
                                .foregroundStyle(DS.secondaryText)

                            PillPicker(
                                options: [1, 5, 10, 20],
                                selection: Binding<Int>(
                                    get: { plan.effectiveBatchSize },
                                    set: { batch in
                                        mutatePlan {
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

                        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                            Text(L10n.t("plan.mode", "Onboarding"))
                                .font(DS.Font.meta)
                                .foregroundStyle(DS.secondaryText)

                            PillPicker(
                                options: [ReminderMode.single, .grouped, .smartMix],
                                selection: Binding<ReminderMode>(
                                    get: { plan.mode },
                                    set: { next in
                                        mutatePlan {
                                            $0.mode = next
                                            if next != .single && $0.batchSize <= 1 {
                                                $0.batchSize = 10
                                            }
                                        }
                                    }
                                ),
                                label: { UIFormat.modeTitle($0) }
                            )
                        }

                        HStack {
                            Spacer()
                            Button {
                                env.rememberLastPlan(currentPlan)
                                env.openMain(.plan)
                            } label: {
                                Text(L10n.t("plan.moreOptions", "Onboarding"))
                                    .font(DS.Font.meta)
                                    .foregroundStyle(DS.accent)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Compact live schedule summary
                DSCard(padding: DS.Spacing.md, cornerRadius: DS.Radius.sm, fill: DS.tintedCard) {
                    Text(
                        L10n.t(
                            "plan.preview",
                            "Onboarding",
                            "\(preview.total)",
                            UIFormat.reminderCount(preview.batchCount),
                            preview.batchCount > 0 ? Fmt.interval(preview.interval) : "—"
                        )
                    )
                    .font(DS.Font.bodyMedium)
                    .monospacedDigit()
                    .foregroundStyle(DS.primaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if hasFrequentWarning {
                    DSCard(padding: DS.Spacing.md, cornerRadius: DS.Radius.sm, fill: DS.card) {
                        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                            Text(L10n.t("warning.frequent", "Plan", Fmt.interval(preview.interval)))
                                .font(DS.Font.meta)
                                .foregroundStyle(DS.warning)
                                .fixedSize(horizontal: false, vertical: true)

                            Toggle(L10n.t("warning.frequent.confirm", "Plan"), isOn: $allowFrequentConfirmed)
                                .font(DS.Font.meta)
                                .toggleStyle(.checkbox)
                        }
                    }
                }

                ForEach(preview.errors.filter { err in
                    if case .intervalTooShort = err, !allowFrequentConfirmed {
                        return preview.interval < PlanMath.defaultFrequentFloor
                    }
                    return true
                }, id: \.self) { err in
                    Text(UIFormat.planErrorMessage(err))
                        .font(DS.Font.meta)
                        .foregroundStyle(DS.destructive)
                }
            }
            .padding(DS.Spacing.xl)
        }
    }

    // MARK: - Step 4: Notifications

    private var notificationsStep: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.lg) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                Image(systemName: notifications.authorization == .denied ? "bell.slash" : "bell.badge")
                    .font(.system(size: 32, weight: .regular))
                    .foregroundStyle(notifications.authorization == .denied ? DS.warning : DS.accent)
                    .accessibilityHidden(true)

                Text(L10n.t("notif.title", "Onboarding"))
                    .font(DS.Font.title)
                    .foregroundStyle(DS.primaryText)

                Text(L10n.t("notif.body", "Onboarding"))
                    .font(DS.Font.body)
                    .foregroundStyle(DS.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            DSCard(padding: DS.Spacing.lg, cornerRadius: DS.Radius.md, fill: DS.card) {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    HStack(spacing: DS.Spacing.sm) {
                        StatusDot(color: notificationStatusColor, size: 8)
                        Text(notificationStatusText)
                            .font(DS.Font.bodyMedium)
                            .foregroundStyle(DS.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    switch notifications.authorization {
                    case .notDetermined:
                        Button(L10n.t("notif.allow", "Onboarding")) {
                            Task { _ = await notifications.requestAuthorization() }
                        }
                        .buttonStyle(PrimaryButtonStyle())

                    case .denied:
                        Text(L10n.t("notif.deniedNote", "Onboarding"))
                            .font(DS.Font.meta)
                            .foregroundStyle(DS.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)

                        Button(L10n.t("notif.openSettings", "Onboarding")) {
                            notifications.openSystemSettings()
                        }
                        .buttonStyle(SecondaryButtonStyle())

                    case .authorized, .provisional:
                        EmptyView()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Spacer(minLength: 0)
        }
        .padding(DS.Spacing.xl)
    }

    private var notificationStatusColor: Color {
        switch notifications.authorization {
        case .authorized, .provisional: return DS.accent
        case .notDetermined: return DS.secondaryText
        case .denied: return DS.warning
        }
    }

    private var notificationStatusText: String {
        switch notifications.authorization {
        case .authorized: return L10n.t("notif.status.authorized", "Onboarding")
        case .provisional: return L10n.t("notif.status.provisional", "Onboarding")
        case .notDetermined: return L10n.t("notif.status.notDetermined", "Onboarding")
        case .denied: return L10n.t("notif.status.denied", "Onboarding")
        }
    }

    // MARK: - Step 5: Finish

    private var finishStep: some View {
        let plan = currentPlan
        let preview = planPreview
        let isDenied = notifications.authorization == .denied

        return VStack(spacing: DS.Spacing.lg) {
            Spacer(minLength: 0)

            BeadMark(size: 56)

            VStack(spacing: DS.Spacing.sm) {
                Text(L10n.t("finish.title", "Onboarding"))
                    .font(DS.Font.title)
                    .foregroundStyle(DS.primaryText)

                Text(L10n.t("finish.body", "Onboarding"))
                    .font(DS.Font.body)
                    .foregroundStyle(DS.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            DSCard(padding: DS.Spacing.md, cornerRadius: DS.Radius.md, fill: DS.tintedCard) {
                Text(
                    L10n.t(
                        "finish.summary",
                        "Onboarding",
                        UIFormat.dhikrCount(preview.total),
                        Fmt.duration(plan.durationSeconds),
                        L10n.t("idle.distribution.every", "Popover", Fmt.interval(preview.interval))
                    )
                )
                .font(DS.Font.bodyMedium)
                .monospacedDigit()
                .foregroundStyle(DS.primaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
            }

            if isDenied {
                Text(L10n.t("finish.deniedHint", "Onboarding"))
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.warning)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let finishError {
                Text(finishError)
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.destructive)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: DS.Spacing.md) {
                Button(L10n.t("finish.later", "Onboarding")) {
                    completeOnboarding(startSession: false)
                }
                .buttonStyle(SecondaryButtonStyle(fullWidth: true))

                Button(L10n.t("finish.startNow", "Onboarding")) {
                    completeOnboarding(startSession: true)
                }
                .buttonStyle(PrimaryButtonStyle(fullWidth: true))
                .disabled(isDenied || planHasBlockingErrors)
            }

            Text(L10n.t("finish.tip", "Onboarding"))
                .font(DS.Font.meta)
                .foregroundStyle(DS.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(DS.Spacing.xl)
    }

    // MARK: - Footer Navigation

    private var navigationFooter: some View {
        HStack {
            if step > 0 {
                Button(L10n.t("nav.back", "Onboarding")) {
                    step = max(0, step - 1)
                }
                .buttonStyle(SecondaryButtonStyle())
            } else {
                Spacer().frame(width: 1)
            }

            Spacer()

            if step < totalSteps - 1 {
                Button(L10n.t("nav.next", "Onboarding")) {
                    if step == 2 {
                        env.rememberLastPlan(currentPlan)
                    }
                    step = min(totalSteps - 1, step + 1)
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(step == 2 && planHasBlockingErrors)
            }
        }
    }

    // MARK: - Helpers

    private func entryIndex(forKey key: String, in entries: [PlanEntry]) -> Int? {
        entries.firstIndex { $0.onboardingEntryKey == key }
    }

    private func mutatePlan(_ transform: (inout Plan) -> Void) {
        var updated = currentPlan
        transform(&updated)
        draftPlan = updated
        allowFrequentConfirmed = false
        env.rememberLastPlan(updated)
    }

    private func completeOnboarding(startSession: Bool) {
        finishError = nil
        let plan = currentPlan
        env.rememberLastPlan(plan)

        if !startSession {
            settings.onboardingComplete = true
            WindowManager.shared.close(.onboarding)
            return
        }

        if notifications.authorization == .notDetermined {
            Task {
                let granted = await notifications.requestAuthorization()
                if granted {
                    startAndClose(plan: plan)
                }
            }
            return
        }

        if notifications.authorization == .denied {
            return
        }

        startAndClose(plan: plan)
    }

    private func startAndClose(plan: Plan) {
        do {
            try coordinator.start(plan: plan, presetId: nil, allowFrequent: allowFrequentConfirmed)
            settings.onboardingComplete = true
            WindowManager.shared.close(.onboarding)
        } catch let err as CoordinatorError {
            finishError = UIFormat.coordinatorErrorMessage(err)
        } catch {
            finishError = L10n.t("banner.error.generic", "Popover")
        }
    }
}

private extension PlanEntry {
    var onboardingEntryKey: String {
        phraseId?.uuidString ?? phraseSnapshot
    }
}
