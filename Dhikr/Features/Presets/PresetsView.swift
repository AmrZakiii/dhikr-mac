import SwiftUI

private enum PresetEditorSheet: Identifiable {
    case edit(Preset)
    case createNew

    var id: String {
        switch self {
        case .edit(let preset): return "edit-\(preset.id.uuidString)"
        case .createNew: return "new-preset"
        }
    }
}

struct PresetsView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.colorSchemeContrast) private var contrast

    @ObservedObject var coordinator: SessionCoordinator
    @ObservedObject var settings: SettingsStore
    @ObservedObject var notifications: NotificationService

    @State private var activeSheet: PresetEditorSheet?
    @State private var presetPendingDelete: Preset?
    @State private var presetPendingFrequentStart: Preset?
    @State private var errorMessage: String?
    @State private var showNotificationsDeniedNotice: Bool = false
    @State private var isRequestingNotificationAuth: Bool = false

    private let columns = [
        GridItem(.flexible(), spacing: DS.Spacing.md),
        GridItem(.flexible(), spacing: DS.Spacing.md)
    ]

    private var hasUnfinishedSession: Bool {
        guard let state = coordinator.state else { return false }
        return !state.session.state.isFinished
    }

    var body: some View {
        let _ = settings.language

        MainWindowScrollContainer {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                headerSection
                noteCard

                if notifications.authorization == .denied || showNotificationsDeniedNotice {
                    notificationsDeniedCard
                }

                if hasUnfinishedSession {
                    activeSessionNoticeCard
                }

                presetsGrid
                dailyRoutineCard
            }
            .padding(.horizontal, DS.Spacing.xl)
            .padding(.vertical, DS.Spacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(DS.background)
        .onAppear {
            #if !SNAPSHOT
            notifications.refreshAuthorization()
            #endif
        }
        .onChange(of: notifications.authorization) { _, newAuth in
            if newAuth == .authorized || newAuth == .provisional {
                showNotificationsDeniedNotice = false
            }
        }
        .sheet(item: $activeSheet) { sheet in
            Group {
                switch sheet {
                case .edit(let preset):
                    PlanEditorView(context: .editPreset(preset)) {
                        activeSheet = nil
                    }
                case .createNew:
                    PlanEditorView(context: .editPreset(nil)) {
                        activeSheet = nil
                    }
                }
            }
            .frame(minWidth: 560, minHeight: 520)
            .background(DS.background)
        }
        .confirmationDialog(
            deleteDialogTitle,
            isPresented: Binding(
                get: { presetPendingDelete != nil },
                set: { if !$0 { presetPendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let preset = presetPendingDelete {
                Button(L10n.t("presets.delete.confirm", "Presets"), role: .destructive) {
                    env.deletePreset(id: preset.id)
                    presetPendingDelete = nil
                }
            }
            Button(L10n.t("presets.delete.cancel", "Presets"), role: .cancel) {
                presetPendingDelete = nil
            }
        } message: {
            Text(L10n.t("presets.delete.message", "Presets"))
        }
        .alert(
            L10n.t("presets.frequent.title", "Presets"),
            isPresented: Binding(
                get: { presetPendingFrequentStart != nil },
                set: { if !$0 { presetPendingFrequentStart = nil } }
            )
        ) {
            Button(L10n.t("presets.frequent.confirm", "Presets")) {
                if let preset = presetPendingFrequentStart {
                    presetPendingFrequentStart = nil
                    startPreset(preset, allowFrequent: true)
                }
            }
            Button(L10n.t("presets.frequent.cancel", "Presets"), role: .cancel) {
                presetPendingFrequentStart = nil
            }
        } message: {
            Text(L10n.t("presets.frequent.message", "Presets"))
        }
        .alert(
            L10n.t("presets.error.title", "Presets"),
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button(L10n.t("presets.error.ok", "Presets"), role: .cancel) {
                errorMessage = nil
            }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: - Header & Note

    private var headerSection: some View {
        HStack(alignment: .center, spacing: DS.Spacing.md) {
            Text(L10n.t("presets.title", "Presets"))
                .font(DS.Font.title)
                .foregroundStyle(DS.primaryText)
                .fixedSize(horizontal: false, vertical: true)

            Spacer()

            Button {
                activeSheet = .createNew
            } label: {
                Text(L10n.t("presets.new.button", "Presets"))
            }
            .buttonStyle(SecondaryButtonStyle())
        }
    }

    private var noteCard: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)

        return HStack(spacing: DS.Spacing.md) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(DS.accent)
                .frame(width: 3)

            Text(L10n.t("presets.note", "Presets"))
                .font(DS.Font.body)
                .foregroundStyle(DS.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)

            Spacer(minLength: 0)
        }
        .padding(.vertical, DS.Spacing.md)
        .padding(.horizontal, DS.Spacing.lg)
        .background(DS.tintedCard, in: shape)
        .overlay(
            shape.strokeBorder(
                DS.border(for: contrast).opacity(contrast == .increased ? 1.0 : 0.6),
                lineWidth: DS.borderWidth(for: contrast)
            )
        )
    }

    private var notificationsDeniedCard: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)

        return HStack(alignment: .center, spacing: DS.Spacing.md) {
            Image(systemName: "bell.slash.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(DS.warningText)
                .accessibilityHidden(true)

            Text(L10n.t("presets.notificationsDenied.message", "Presets"))
                .font(DS.Font.meta)
                .foregroundStyle(DS.primaryText)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)

            Spacer(minLength: DS.Spacing.sm)

            Button(L10n.t("presets.notificationsDenied.openSettings", "Presets")) {
                notifications.openSystemSettings()
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        .padding(.vertical, DS.Spacing.sm)
        .padding(.horizontal, DS.Spacing.md)
        .background(DS.card, in: shape)
        .overlay(
            shape.strokeBorder(
                DS.warning.opacity(0.55),
                lineWidth: DS.borderWidth(for: contrast)
            )
        )
    }

    private var activeSessionNoticeCard: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)

        return HStack(spacing: DS.Spacing.sm) {
            StatusDot(DS.warning, size: 8)
            Text(L10n.t("presets.activeSessionNotice", "Presets"))
                .font(DS.Font.meta)
                .foregroundStyle(DS.primaryText)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(.vertical, DS.Spacing.sm)
        .padding(.horizontal, DS.Spacing.md)
        .background(DS.subtleSurface, in: shape)
        .overlay(
            shape.strokeBorder(
                DS.warning.opacity(0.45),
                lineWidth: DS.borderWidth(for: contrast)
            )
        )
    }

    // MARK: - Presets Grid

    private var presetsGrid: some View {
        LazyVGrid(columns: columns, spacing: DS.Spacing.md) {
            ForEach(env.presets) { preset in
                presetCard(preset)
            }
            newPresetCard
        }
    }

    private func presetCard(_ preset: Preset) -> some View {
        let preview = PlanMath.preview(preset.plan, allowFrequent: true)
        let title = localizedPresetLabel(preset)
        let caption = presetCaption(preset)
        let durationText = Fmt.duration(preset.plan.durationSeconds)
        let modeBatchText = formatModeAndBatch(preset.plan)
        let startBlockedByDenied = notifications.authorization == .denied
        let startDisabled = hasUnfinishedSession || startBlockedByDenied || isRequestingNotificationAuth
        let startHint: String = {
            if startBlockedByDenied {
                return L10n.t("presets.notificationsDenied.hint", "Presets")
            }
            if hasUnfinishedSession {
                return L10n.t("presets.startDisabledHint", "Presets")
            }
            return ""
        }()

        return DSCard(padding: DS.Spacing.lg, fill: DS.card) {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                // Card title + subtle category caption
                HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.sm) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DS.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)

                    Spacer(minLength: DS.Spacing.xs)

                    if caption.caseInsensitiveCompare(title) != .orderedSame {
                        SectionCaption(caption)
                            .lineLimit(1)
                    }
                }

                // Big total + duration + mode/batch
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(Self.formatCount(preview.total))
                            .font(DS.Font.counter(26, weight: .bold))
                            .foregroundStyle(DS.primaryText)

                        Text(recitationUnit(for: preview.total))
                            .font(DS.Font.body)
                            .foregroundStyle(DS.secondaryText)
                    }

                    Text(durationText)
                        .font(DS.Font.bodyMedium)
                        .foregroundStyle(DS.secondaryText)

                    Text(modeBatchText)
                        .font(DS.Font.meta.monospacedDigit())
                        .foregroundStyle(DS.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)

                Rectangle()
                    .fill(DS.dividerColor(for: contrast))
                    .frame(height: 1)

                // Card actions
                HStack(spacing: DS.Spacing.sm) {
                    Button {
                        requestStart(preset)
                    } label: {
                        Text(L10n.t("presets.action.start", "Presets"))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(DS.onAccent)
                            .padding(.vertical, 6)
                            .padding(.horizontal, DS.Spacing.md)
                            .background(
                                DS.accentFill,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                            .opacity(startDisabled ? 0.45 : 1.0)
                    }
                    .buttonStyle(.plain)
                    .disabled(startDisabled)
                    .help(startHint)
                    .accessibilityHint(startHint)

                    Spacer(minLength: 0)

                    cardIconButton(
                        systemImage: "pencil",
                        label: L10n.t("presets.action.edit", "Presets")
                    ) {
                        activeSheet = .edit(preset)
                    }

                    cardIconButton(
                        systemImage: "plus.square.on.square",
                        label: L10n.t("presets.action.duplicate", "Presets")
                    ) {
                        env.duplicatePreset(id: preset.id)
                    }

                    cardIconButton(
                        systemImage: "trash",
                        label: L10n.t("presets.action.delete", "Presets"),
                        tint: DS.destructive
                    ) {
                        presetPendingDelete = preset
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 146, alignment: .topLeading)
        }
    }

    private func cardIconButton(
        systemImage: String,
        label: String,
        tint: Color = DS.secondaryText,
        action: @escaping () -> Void
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

        return Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(DS.subtleSurface, in: shape)
                .overlay(
                    shape.strokeBorder(
                        DS.border(for: contrast).opacity(contrast == .increased ? 1.0 : 0.55),
                        lineWidth: DS.borderWidth(for: contrast)
                    )
                )
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    private var newPresetCard: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)

        return Button {
            activeSheet = .createNew
        } label: {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                HStack {
                    SectionCaption(L10n.t("presets.new.caption", "Presets"))
                    Spacer()
                    Image(systemName: "plus.circle")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(DS.accentText)
                }

                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    Text(L10n.t("presets.new.title", "Presets"))
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(DS.primaryText)

                    Text(L10n.t("presets.new.subtitle", "Presets"))
                        .font(DS.Font.meta)
                        .foregroundStyle(DS.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 0)
            }
            .padding(DS.Spacing.lg)
            .frame(maxWidth: .infinity, minHeight: 146, alignment: .topLeading)
            .background(DS.subtleSurface.opacity(0.75), in: shape)
            .overlay(
                shape.strokeBorder(
                    DS.border(for: contrast),
                    style: StrokeStyle(
                        lineWidth: DS.borderWidth(for: contrast),
                        dash: [6, 4]
                    )
                )
            )
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.t("presets.new.button", "Presets"))
    }

    // MARK: - Daily Routine

    private var dailyRoutineCard: some View {
        let routineEnabled = env.routine?.enabled ?? false
        let fallbackPresetId = env.presets.first?.id
        let selectedPresetId: UUID? = {
            if let existing = env.routine?.presetId, env.presets.contains(where: { $0.id == existing }) {
                return existing
            }
            return fallbackPresetId
        }()
        let startMinutes = env.routine?.localStartMinutes ?? (9 * 60)

        let enabledBinding = Binding<Bool>(
            get: { env.routine?.enabled ?? false },
            set: { newEnabled in
                guard let presetId = selectedPresetId else { return }
                let updated = Routine(
                    id: env.routine?.id ?? UUID(),
                    presetId: presetId,
                    localStartMinutes: startMinutes,
                    enabled: newEnabled,
                    lastRunLocalDateKey: env.routine?.lastRunLocalDateKey
                )
                env.saveRoutine(updated)
            }
        )

        let presetBinding = Binding<UUID>(
            get: { selectedPresetId ?? UUID() },
            set: { newPresetId in
                let updated = Routine(
                    id: env.routine?.id ?? UUID(),
                    presetId: newPresetId,
                    localStartMinutes: startMinutes,
                    enabled: routineEnabled,
                    lastRunLocalDateKey: env.routine?.lastRunLocalDateKey
                )
                env.saveRoutine(updated)
            }
        )

        let timeBinding = Binding<Date>(
            get: { Self.date(fromMinutes: startMinutes) },
            set: { newDate in
                guard let presetId = selectedPresetId else { return }
                let minutes = Self.minutes(fromDate: newDate)
                let updated = Routine(
                    id: env.routine?.id ?? UUID(),
                    presetId: presetId,
                    localStartMinutes: minutes,
                    enabled: routineEnabled,
                    lastRunLocalDateKey: env.routine?.lastRunLocalDateKey
                )
                env.saveRoutine(updated)
            }
        )

        return DSCard(padding: DS.Spacing.lg) {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                HStack(alignment: .center, spacing: DS.Spacing.md) {
                    SectionCaption(L10n.t("presets.routine.title", "Presets"))
                    Spacer()
                    Toggle(L10n.t("presets.routine.toggle", "Presets"), isOn: enabledBinding)
                        .toggleStyle(DhikrSwitchToggleStyle())
                        .labelsHidden()
                        .disabled(env.presets.isEmpty)
                        .accessibilityLabel(L10n.t("presets.routine.toggle", "Presets"))
                }

                if env.presets.isEmpty {
                    Text(L10n.t("presets.routine.noPresets", "Presets"))
                        .font(DS.Font.body)
                        .foregroundStyle(DS.secondaryText)
                } else {
                    HStack(alignment: .center, spacing: DS.Spacing.lg) {
                        HStack(spacing: DS.Spacing.sm) {
                            Text(L10n.t("presets.routine.preset", "Presets"))
                                .font(DS.Font.bodyMedium)
                                .foregroundStyle(DS.primaryText)

                            Picker(L10n.t("presets.routine.preset", "Presets"), selection: presetBinding) {
                                ForEach(env.presets) { preset in
                                    Text(localizedPresetLabel(preset))
                                        .tag(preset.id)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .frame(minWidth: 150)
                        }

                        Spacer(minLength: DS.Spacing.md)

                        HStack(spacing: DS.Spacing.sm) {
                            Text(L10n.t("presets.routine.time", "Presets"))
                                .font(DS.Font.bodyMedium)
                                .foregroundStyle(DS.primaryText)

                            DhikrTimePicker(
                                label: L10n.t("presets.routine.time", "Presets"),
                                selection: timeBinding
                            )
                        }
                    }
                    .opacity(routineEnabled ? 1.0 : 0.65)
                }

                Text(L10n.t("presets.routine.explain", "Presets"))
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
            }
        }
    }

    // MARK: - Actions & Helpers

    private static let seededPresetIDs: Set<UUID> = [
        UUID(uuidString: "00000000-0000-4000-8001-000000000001")!,
        UUID(uuidString: "00000000-0000-4000-8001-000000000002")!,
        UUID(uuidString: "00000000-0000-4000-8001-000000000003")!,
    ]

    private static let reservedPresetKeys: Set<String> = ["morning", "work", "evening"]

    private func isSeededPresetKey(_ preset: Preset) -> Bool {
        Self.seededPresetIDs.contains(preset.id) && Self.reservedPresetKeys.contains(preset.name)
    }

    private func requestStart(_ preset: Preset) {
        if notifications.authorization == .denied {
            showNotificationsDeniedNotice = true
            return
        }
        let preview = PlanMath.preview(preset.plan, allowFrequent: false)
        if preview.errors.contains(.intervalTooShort) {
            let frequentPreview = PlanMath.preview(preset.plan, allowFrequent: true)
            if frequentPreview.isValid {
                presetPendingFrequentStart = preset
                return
            }
        }
        startPreset(preset, allowFrequent: false)
    }

    private func startPreset(_ preset: Preset, allowFrequent: Bool) {
        guard !isRequestingNotificationAuth else { return }
        if notifications.authorization == .denied {
            showNotificationsDeniedNotice = true
            return
        }
        if notifications.authorization == .notDetermined {
            isRequestingNotificationAuth = true
            Task { @MainActor in
                defer { isRequestingNotificationAuth = false }
                let granted = await env.notifications.requestAuthorization()
                if granted && env.notifications.authorization != .denied {
                    showNotificationsDeniedNotice = false
                    performStartPreset(preset, allowFrequent: allowFrequent)
                } else {
                    showNotificationsDeniedNotice = true
                }
            }
            return
        }
        performStartPreset(preset, allowFrequent: allowFrequent)
    }

    private func performStartPreset(_ preset: Preset, allowFrequent: Bool) {
        do {
            try env.coordinator.start(plan: preset.plan, presetId: preset.id, allowFrequent: allowFrequent)
            env.rememberLastPlan(preset.plan)
        } catch let err as CoordinatorError {
            switch err {
            case .sessionAlreadyActive:
                errorMessage = L10n.t("presets.error.sessionActive", "Presets")
            case .invalidPlan:
                errorMessage = L10n.t("presets.error.invalidPlan", "Presets")
            case .persistenceFailed:
                errorMessage = L10n.t("presets.error.persistence", "Presets")
            default:
                errorMessage = L10n.t("presets.error.generic", "Presets")
            }
        } catch {
            errorMessage = L10n.t("presets.error.generic", "Presets")
        }
    }

    private var deleteDialogTitle: String {
        guard let preset = presetPendingDelete else { return "" }
        return L10n.t("presets.delete.title", "Presets", localizedPresetLabel(preset))
    }

    /// Resolves display name via `env.displayName(ofPreset:)` only for seeded presets whose name
    /// matches a reserved key (`morning`, `work`, `evening`); custom presets are shown verbatim.
    private func localizedPresetLabel(_ preset: Preset) -> String {
        guard isSeededPresetKey(preset) else {
            return preset.name
        }
        return env.displayName(ofPreset: preset)
    }

    private func presetCaption(_ preset: Preset) -> String {
        guard isSeededPresetKey(preset) else {
            return L10n.t("preset.caption.custom", "Presets")
        }
        switch preset.name {
        case "morning":
            return L10n.t("preset.caption.morning", "Presets")
        case "work":
            return L10n.t("preset.caption.work", "Presets")
        case "evening":
            return L10n.t("preset.caption.evening", "Presets")
        default:
            return L10n.t("preset.caption.custom", "Presets")
        }
    }

    private func recitationUnit(for count: Int) -> String {
        let absCount = abs(count)
        if absCount == 1 {
            return L10n.t("presets.recitations.unit.one", "Presets")
        }
        let mod100 = absCount % 100
        if mod100 >= 3 && mod100 <= 10 {
            return L10n.t("presets.recitations.unit.few", "Presets")
        }
        if mod100 >= 11 && mod100 <= 99 {
            return L10n.t("presets.recitations.unit.many", "Presets")
        }
        return L10n.t("presets.recitations.unit.other", "Presets")
    }

    private func formatModeAndBatch(_ plan: Plan) -> String {
        let modeName: String
        switch plan.mode {
        case .single:
            modeName = L10n.t("presets.mode.single", "Presets")
            return L10n.t("presets.batch.single", "Presets", modeName)
        case .grouped:
            modeName = L10n.t("presets.mode.grouped", "Presets")
        case .smartMix:
            modeName = L10n.t("presets.mode.smartMix", "Presets")
        }
        return L10n.t("presets.batch.info", "Presets", modeName, plan.effectiveBatchSize)
    }

    private static let countFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .decimal
        return f
    }()

    private static func formatCount(_ value: Int) -> String {
        countFormatter.string(from: NSNumber(value: value)) ?? "\(value)"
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
