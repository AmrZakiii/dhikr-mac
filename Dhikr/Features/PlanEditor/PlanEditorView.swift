import SwiftUI

/// Contexts supported by `PlanEditorView` (contract API shared with MainWindow & Presets).
enum PlanEditorContext: Equatable {
    case newSession
    case editActiveSession
    case editPreset(Preset?)
}

/// Full plan editor for configuring a new session, editing an active session, or creating/editing a preset.
struct PlanEditorView: View {
    @EnvironmentObject private var env: AppEnvironment

    let context: PlanEditorContext
    let onDone: (() -> Void)?

    init(context: PlanEditorContext = .newSession, onDone: (() -> Void)? = nil) {
        self.context = context
        self.onDone = onDone
    }

    var body: some View {
        PlanEditorContent(
            env: env,
            coordinator: env.coordinator,
            settings: env.settings,
            notifications: env.notifications,
            context: context,
            onDone: onDone
        )
    }
}

private struct PlanRowModel: Identifiable, Equatable {
    let id: UUID
    var targetId: UUID?       // existing SessionTarget.id in editActiveSession
    var phraseId: UUID?       // Phrase.id when backed by library
    var textAr: String
    var textEn: String?
    var isCustom: Bool
    var confirmed: Int        // >0 only in editActiveSession
    var target: Int
    var lastPositiveTarget: Int

    var isEnabled: Bool {
        target > confirmed
    }
}

private enum DurationChoice: Hashable {
    case hours(Int)
    case custom

    static let presets: [DurationChoice] = [.hours(2), .hours(4), .hours(6), .hours(8), .hours(12), .custom]
}

private enum BatchChoice: Hashable {
    case fixed(Int)
    case custom

    static let presets: [BatchChoice] = [.fixed(1), .fixed(5), .fixed(10), .fixed(20), .fixed(50), .custom]
}

private struct PlanEditorContent: View {
    @Environment(\.colorSchemeContrast) private var contrast

    @ObservedObject var env: AppEnvironment
    @ObservedObject var coordinator: SessionCoordinator
    @ObservedObject var settings: SettingsStore
    @ObservedObject var notifications: NotificationService

    let context: PlanEditorContext
    let onDone: (() -> Void)?

    @State private var rows: [PlanRowModel]
    @State private var durationChoice: DurationChoice
    @State private var customDurationMinutes: Int
    @State private var batchChoice: BatchChoice
    @State private var customBatchSize: Int
    @State private var mode: ReminderMode
    @State private var allowFrequentConfirmed: Bool

    // Preset name (used in .editPreset)
    @State private var presetName: String
    @State private var editingPresetId: UUID?
    @State private var editingPresetOriginalKey: String?
    @State private var editingPresetSortOrder: Int?

    // Add custom phrase composer
    @State private var showAddCustomPhrase: Bool = false
    @State private var newPhraseAr: String = ""
    @State private var newPhraseEn: String = ""
    @State private var customPhraseError: String?

    // Edit custom phrase sheet
    @State private var editingPhraseRowId: UUID?
    @State private var editPhraseAr: String = ""
    @State private var editPhraseEn: String = ""
    @State private var editPhraseError: String?

    // Active session identity for live confirmed-count sync
    @State private var loadedActiveSessionId: UUID?

    // Save as preset sheet (used in .newSession)
    @State private var showSavePresetSheet: Bool = false
    @State private var newPresetName: String = ""
    @State private var savePresetError: String?

    // Feedback & confirmations
    @State private var showApplyConfirmation: Bool = false
    @State private var statusBanner: String?
    @State private var actionError: String?

    init(
        env: AppEnvironment,
        coordinator: SessionCoordinator,
        settings: SettingsStore,
        notifications: NotificationService,
        context: PlanEditorContext,
        onDone: (() -> Void)?
    ) {
        self.env = env
        self.coordinator = coordinator
        self.settings = settings
        self.notifications = notifications
        self.context = context
        self.onDone = onDone

        let snapshot = Self.computeInitialState(env: env, coordinator: coordinator, context: context)
        self._rows = State(initialValue: snapshot.rows)
        self._durationChoice = State(initialValue: snapshot.durationChoice)
        self._customDurationMinutes = State(initialValue: snapshot.customDurationMinutes)
        self._batchChoice = State(initialValue: snapshot.batchChoice)
        self._customBatchSize = State(initialValue: snapshot.customBatchSize)
        self._mode = State(initialValue: snapshot.mode)
        self._allowFrequentConfirmed = State(initialValue: snapshot.allowFrequentConfirmed)
        self._presetName = State(initialValue: snapshot.presetName)
        self._editingPresetId = State(initialValue: snapshot.editingPresetId)
        self._editingPresetOriginalKey = State(initialValue: snapshot.editingPresetOriginalKey)
        self._editingPresetSortOrder = State(initialValue: snapshot.editingPresetSortOrder)
        self._loadedActiveSessionId = State(initialValue: snapshot.loadedActiveSessionId)
    }

    private var effectiveDurationSeconds: TimeInterval {
        switch durationChoice {
        case .hours(let h): return TimeInterval(h * 3600)
        case .custom: return TimeInterval(customDurationMinutes * 60)
        }
    }

    private var effectiveBatchSize: Int {
        if mode == .single { return 1 }
        switch batchChoice {
        case .fixed(let n): return n
        case .custom: return customBatchSize
        }
    }

    private var builtPlan: Plan {
        Plan(
            entries: rows.map { row in
                PlanEntry(phraseId: row.phraseId, phraseSnapshot: row.textAr, target: row.target)
            },
            durationSeconds: effectiveDurationSeconds,
            batchSize: effectiveBatchSize,
            mode: mode
        )
    }

    private var hasUnfinishedSession: Bool {
        guard let st = coordinator.state?.session.state else { return false }
        return !st.isFinished
    }

    private var activeSessionState: EngineState? {
        guard context == .editActiveSession,
              let state = coordinator.state,
              !state.session.state.isFinished else {
            return nil
        }
        return state
    }

    private var previewPlan: Plan {
        if let active = activeSessionState {
            let now = referenceNow
            let currentRemaining = coordinator.engine.remainingActive(in: active, now: now)
            let activeUsed = active.session.totalDurationSeconds - currentRemaining
            let newRemainingDuration = max(0, effectiveDurationSeconds - activeUsed)
            let remainingEntries = rows.map { row in
                PlanEntry(
                    phraseId: row.phraseId,
                    phraseSnapshot: row.textAr,
                    target: max(0, row.target - row.confirmed)
                )
            }
            return Plan(
                entries: remainingEntries,
                durationSeconds: newRemainingDuration,
                batchSize: effectiveBatchSize,
                mode: mode
            )
        }
        return builtPlan
    }

    private var fullPlanPreview: PlanPreview {
        PlanMath.preview(builtPlan, allowFrequent: allowFrequentConfirmed)
    }

    private var activePreview: PlanPreview {
        if context == .editActiveSession {
            let rem = PlanMath.preview(previewPlan, allowFrequent: allowFrequentConfirmed)
            let totalTarget = rows.reduce(0) { $0 + $1.target }
            return PlanPreview(
                total: totalTarget,
                batchCount: rem.batchCount,
                interval: rem.interval,
                warnings: rem.warnings,
                errors: fullPlanPreview.errors
            )
        }
        return fullPlanPreview
    }

    private var frequentWarningInterval: TimeInterval? {
        for w in activePreview.warnings {
            if case .frequent(let interval) = w {
                return interval
            }
        }
        return nil
    }

    private var displayedErrors: [PlanError] {
        activePreview.errors.filter { err in
            if case .intervalTooShort = err, !allowFrequentConfirmed {
                return activePreview.interval < PlanMath.defaultFrequentFloor
            }
            return true
        }
    }

    private var canSubmitPlan: Bool {
        let preview = activePreview
        if !displayedErrors.isEmpty { return false }
        if frequentWarningInterval != nil && !allowFrequentConfirmed { return false }
        if !preview.isValid && !(allowFrequentConfirmed && preview.errors == [.intervalTooShort] && preview.interval >= PlanMath.defaultFrequentFloor) {
            return false
        }
        switch context {
        case .newSession:
            return !hasUnfinishedSession && notifications.authorization != .denied
        case .editActiveSession:
            return activeSessionState != nil && hasActiveChanges
        case .editPreset:
            return !presetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var body: some View {
        let _ = settings.language

        AdaptiveScrollView(showsIndicators: true) {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                headerSection

                if let statusBanner {
                    inlineNotice(icon: "checkmark.circle.fill", tint: DS.accent, text: statusBanner)
                }

                if case .editPreset = context {
                    presetNameCard
                }

                phrasesCard
                scheduleSettingsCard
                statsPreviewSection
                warningsAndErrorsSection

                if context == .editActiveSession, let active = activeSessionState {
                    activeDiffCard(active)
                }

                footerActions
            }
            .padding(DS.Spacing.lg)
            .frame(maxWidth: 700, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(DS.background)
        .onAppear {
            notifications.refreshAuthorization()
            syncConfirmedCounts(from: coordinator.state)
        }
        .onChange(of: context) { _, _ in
            loadInitialState()
        }
        .onChange(of: coordinator.state) { _, newState in
            syncConfirmedCounts(from: newState)
        }
        .sheet(isPresented: $showSavePresetSheet) {
            savePresetSheet
        }
        .sheet(isPresented: Binding(
            get: { editingPhraseRowId != nil },
            set: { if !$0 { editingPhraseRowId = nil } }
        )) {
            editCustomPhraseSheet
        }
        .confirmationDialog(
            L10n.t("editActive.confirmTitle", "Plan"),
            isPresented: $showApplyConfirmation,
            titleVisibility: .visible
        ) {
            Button(L10n.t("editActive.confirmApply", "Plan")) {
                applyActivePlanEdits()
            }
            Button(L10n.t("action.cancel", "Plan"), role: .cancel) {}
        } message: {
            Text(L10n.t("editActive.confirmMessage", "Plan"))
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(alignment: .top, spacing: DS.Spacing.lg) {
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                Text(headerTitle)
                    .font(DS.Font.title)
                    .foregroundStyle(DS.primaryText)

                Text(headerSubtitle)
                    .font(DS.Font.body)
                    .foregroundStyle(DS.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                Text(L10n.t("header.note", "Plan"))
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }

            Spacer(minLength: DS.Spacing.md)

            Button {
                customPhraseError = nil
                showAddCustomPhrase.toggle()
            } label: {
                Text(L10n.t("phrases.addCustom", "Plan"))
            }
            .buttonStyle(SecondaryButtonStyle())
        }
    }

    private var headerTitle: String {
        switch context {
        case .newSession: return L10n.t("header.title.new", "Plan")
        case .editActiveSession: return L10n.t("header.title.editActive", "Plan")
        case .editPreset(nil): return L10n.t("header.title.newPreset", "Plan")
        case .editPreset(.some): return L10n.t("header.title.editPreset", "Plan")
        }
    }

    private var headerSubtitle: String {
        switch context {
        case .newSession: return L10n.t("header.subtitle.new", "Plan")
        case .editActiveSession: return L10n.t("header.subtitle.editActive", "Plan")
        case .editPreset(nil): return L10n.t("header.subtitle.newPreset", "Plan")
        case .editPreset(.some): return L10n.t("header.subtitle.editPreset", "Plan")
        }
    }

    // MARK: - Preset Name Card

    private var presetNameCard: some View {
        DSCard(padding: DS.Spacing.lg, cornerRadius: DS.Radius.md, fill: DS.card) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                Text(L10n.t("preset.name.label", "Plan"))
                    .font(DS.Font.bodyMedium)
                    .foregroundStyle(DS.primaryText)

                TextField(L10n.t("preset.name.placeholder", "Plan"), text: $presetName)
                    .textFieldStyle(.roundedBorder)
                    .font(DS.Font.body)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Phrases Card

    private var phrasesCard: some View {
        DSCard(padding: 0, cornerRadius: DS.Radius.md, fill: DS.card) {
            VStack(spacing: 0) {
                if showAddCustomPhrase {
                    addCustomPhraseComposer
                    Rectangle()
                        .fill(DS.dividerColor(for: contrast))
                        .frame(height: 1)
                }

                ForEach(rows) { row in
                    let isLast = row.id == rows.last?.id
                    phraseRowView(row: row)

                    if !isLast {
                        Rectangle()
                            .fill(DS.dividerColor(for: contrast))
                            .frame(height: 1)
                            .padding(.horizontal, DS.Spacing.lg)
                    }
                }
            }
        }
    }

    private func phraseRowView(row: PlanRowModel) -> some View {
        let rowId = row.id

        return HStack(alignment: .center, spacing: DS.Spacing.md) {
            Toggle(
                row.textAr,
                isOn: Binding<Bool>(
                    get: {
                        guard let current = rows.first(where: { $0.id == rowId }) else { return false }
                        return current.target > current.confirmed
                    },
                    set: { enabled in
                        guard let idx = rows.firstIndex(where: { $0.id == rowId }) else { return }
                        if enabled {
                            let restored = max(rows[idx].confirmed + 1, rows[idx].lastPositiveTarget)
                            rows[idx].target = restored
                        } else {
                            if rows[idx].target > rows[idx].confirmed {
                                rows[idx].lastPositiveTarget = rows[idx].target
                            }
                            rows[idx].target = rows[idx].confirmed
                        }
                        allowFrequentConfirmed = false
                        actionError = nil
                    }
                )
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)

            VStack(alignment: .leading, spacing: 2) {
                Text(row.textAr)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(row.target > 0 ? DS.primaryText : DS.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .environment(\.layoutDirection, .rightToLeft)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: DS.Spacing.sm) {
                    if settings.language == .en, let en = row.textEn, !en.isEmpty {
                        Text(en)
                            .font(DS.Font.meta)
                            .foregroundStyle(DS.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if context == .editActiveSession && row.confirmed > 0 {
                        Text(L10n.t("phrases.doneBadge", "Plan", "\(row.confirmed)"))
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(DS.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(DS.tintedCard, in: Capsule())
                    }
                }
            }

            if row.isCustom {
                Button {
                    beginEditingCustomRow(row)
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DS.secondaryText)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.t("phrases.edit", "Plan"))
            }

            if row.isCustom && row.confirmed == 0 {
                Button {
                    deleteCustomRow(row)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DS.secondaryText)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.t("phrases.delete", "Plan"))
            }

            CountStepper(
                value: Binding<Int>(
                    get: { rows.first(where: { $0.id == rowId })?.target ?? row.target },
                    set: { newValue in
                        guard let idx = rows.firstIndex(where: { $0.id == rowId }) else { return }
                        let clamped = max(rows[idx].confirmed, min(PlanMath.maxTargetCount, newValue))
                        rows[idx].target = clamped
                        if clamped > rows[idx].confirmed {
                            rows[idx].lastPositiveTarget = clamped
                        }
                        allowFrequentConfirmed = false
                        actionError = nil
                    }
                ),
                range: row.confirmed...PlanMath.maxTargetCount,
                step: 5
            )
            .accessibilityLabel(row.textAr)
        }
        .padding(.horizontal, DS.Spacing.lg)
        .padding(.vertical, DS.Spacing.sm)
    }

    private var addCustomPhraseComposer: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            let testimonyAlreadyExists = rows.contains { $0.textAr == SeedPhrases.testimony }
            if !testimonyAlreadyExists {
                HStack(spacing: DS.Spacing.sm) {
                    Text(L10n.t("phrases.custom.quickSuggestion", "Plan"))
                        .font(DS.Font.meta)
                        .foregroundStyle(DS.secondaryText)

                    Button {
                        addPhrase(textAr: SeedPhrases.testimony, textEn: "I bear witness that there is no deity but Allah")
                    } label: {
                        HStack(spacing: DS.Spacing.xs) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(DS.accent)
                            Text(SeedPhrases.testimony)
                                .font(DS.Font.bodyMedium)
                                .foregroundStyle(DS.primaryText)
                                .environment(\.layoutDirection, .rightToLeft)
                        }
                        .padding(.horizontal, DS.Spacing.sm)
                        .padding(.vertical, 5)
                        .background(DS.tintedCard, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(alignment: .top, spacing: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    Text(L10n.t("phrases.custom.arabicLabel", "Plan"))
                        .font(DS.Font.meta)
                        .foregroundStyle(DS.secondaryText)
                    TextField(L10n.t("phrases.custom.arabicPlaceholder", "Plan"), text: $newPhraseAr)
                        .textFieldStyle(.roundedBorder)
                        .environment(\.layoutDirection, .rightToLeft)
                }

                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    Text(L10n.t("phrases.custom.englishLabel", "Plan"))
                        .font(DS.Font.meta)
                        .foregroundStyle(DS.secondaryText)
                    TextField(L10n.t("phrases.custom.englishPlaceholder", "Plan"), text: $newPhraseEn)
                        .textFieldStyle(.roundedBorder)
                }
            }

            if let customPhraseError {
                Text(customPhraseError)
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.destructive)
            }

            HStack(spacing: DS.Spacing.sm) {
                Button(L10n.t("phrases.custom.add", "Plan")) {
                    addPhrase(textAr: newPhraseAr, textEn: newPhraseEn.isEmpty ? nil : newPhraseEn)
                }
                .buttonStyle(PrimaryButtonStyle())

                Button(L10n.t("phrases.custom.cancel", "Plan")) {
                    showAddCustomPhrase = false
                    newPhraseAr = ""
                    newPhraseEn = ""
                    customPhraseError = nil
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
        .padding(DS.Spacing.lg)
        .background(DS.subtleSurface.opacity(0.65))
    }

    // MARK: - Schedule Settings Card

    private var scheduleSettingsCard: some View {
        DSCard(padding: DS.Spacing.md, cornerRadius: DS.Radius.md, fill: DS.card) {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                // Duration
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    Text(L10n.t("duration.label", "Plan"))
                        .font(DS.Font.bodyMedium)
                        .foregroundStyle(DS.primaryText)

                    PillPicker(
                        options: DurationChoice.presets,
                        selection: Binding<DurationChoice>(
                            get: { durationChoice },
                            set: { next in
                                durationChoice = next
                                if case .hours(let h) = next {
                                    customDurationMinutes = h * 60
                                }
                                allowFrequentConfirmed = false
                                actionError = nil
                            }
                        ),
                        label: { choice in
                            switch choice {
                            case .hours(let h):
                                return L10n.t("duration.hourPill", "Plan", "\(h)")
                            case .custom:
                                return L10n.t("duration.custom", "Plan")
                            }
                        }
                    )

                    if durationChoice == .custom {
                        HStack(spacing: DS.Spacing.md) {
                            Text(L10n.t("duration.customMinutes", "Plan"))
                                .font(DS.Font.meta)
                                .foregroundStyle(DS.secondaryText)
                            Spacer()
                            CountStepper(
                                value: Binding<Int>(
                                    get: { customDurationMinutes },
                                    set: {
                                        customDurationMinutes = $0
                                        allowFrequentConfirmed = false
                                        actionError = nil
                                    }
                                ),
                                range: 5...1440,
                                step: 5
                            )
                        }
                        .padding(.top, DS.Spacing.xs)
                    }
                }

                Rectangle()
                    .fill(DS.dividerColor(for: contrast))
                    .frame(height: 1)

                // Batch size
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    Text(L10n.t("batch.label", "Plan"))
                        .font(DS.Font.bodyMedium)
                        .foregroundStyle(DS.primaryText)

                    PillPicker(
                        options: BatchChoice.presets,
                        selection: Binding<BatchChoice>(
                            get: { mode == .single ? .fixed(1) : batchChoice },
                            set: { next in
                                batchChoice = next
                                switch next {
                                case .fixed(1):
                                    mode = .single
                                    customBatchSize = 1
                                case .fixed(let n):
                                    if mode == .single { mode = .smartMix }
                                    customBatchSize = n
                                case .custom:
                                    if mode == .single { mode = .smartMix }
                                }
                                allowFrequentConfirmed = false
                                actionError = nil
                            }
                        ),
                        label: { choice in
                            switch choice {
                            case .fixed(let n): return "\(n)"
                            case .custom: return L10n.t("batch.custom", "Plan")
                            }
                        }
                    )

                    if mode == .single {
                        Text(L10n.t("batch.singleNote", "Plan"))
                            .font(DS.Font.meta)
                            .foregroundStyle(DS.secondaryText)
                    } else if batchChoice == .custom {
                        HStack(spacing: DS.Spacing.md) {
                            Text(L10n.t("batch.customCount", "Plan"))
                                .font(DS.Font.meta)
                                .foregroundStyle(DS.secondaryText)
                            Spacer()
                            CountStepper(
                                value: Binding<Int>(
                                    get: { customBatchSize },
                                    set: {
                                        customBatchSize = $0
                                        allowFrequentConfirmed = false
                                        actionError = nil
                                    }
                                ),
                                range: 1...PlanMath.maxBatchSize,
                                step: 1
                            )
                        }
                        .padding(.top, DS.Spacing.xs)
                    }
                }

                Rectangle()
                    .fill(DS.dividerColor(for: contrast))
                    .frame(height: 1)

                // Distribution mode
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    Text(L10n.t("mode.label", "Plan"))
                        .font(DS.Font.bodyMedium)
                        .foregroundStyle(DS.primaryText)

                    PillPicker(
                        options: [ReminderMode.single, .grouped, .smartMix],
                        selection: Binding<ReminderMode>(
                            get: { mode },
                            set: { next in
                                mode = next
                                if next != .single && batchChoice == .fixed(1) {
                                    batchChoice = .fixed(10)
                                    customBatchSize = 10
                                }
                                allowFrequentConfirmed = false
                                actionError = nil
                            }
                        ),
                        label: { UIFormat.modeTitle($0) }
                    )

                    Text(UIFormat.modeDescription(mode))
                        .font(DS.Font.meta)
                        .foregroundStyle(DS.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - Stats Preview (PDF p. 4)

    private var statsPreviewSection: some View {
        let preview = activePreview
        let endDate = estimatedEndDate

        return VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            HStack(spacing: DS.Spacing.md) {
                StatTile(
                    caption: L10n.t("stats.total", "Plan"),
                    value: "\(preview.total)"
                )
                StatTile(
                    caption: L10n.t("stats.reminders", "Plan"),
                    value: "\(preview.batchCount)"
                )
                StatTile(
                    caption: L10n.t("stats.every", "Plan"),
                    value: preview.batchCount > 0 && preview.interval > 0 ? Fmt.interval(preview.interval) : "—"
                )
            }

            if let endDate {
                Text(L10n.t("stats.estimatedEnd", "Plan", Fmt.time(endDate)))
                    .font(DS.Font.meta)
                    .monospacedDigit()
                    .foregroundStyle(DS.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var estimatedEndDate: Date? {
        let now = referenceNow
        if let active = activeSessionState {
            let currentRemaining = coordinator.engine.remainingActive(in: active, now: now)
            let activeUsed = active.session.totalDurationSeconds - currentRemaining
            let newRemaining = max(0, effectiveDurationSeconds - activeUsed)
            return now.addingTimeInterval(newRemaining)
        }
        guard effectiveDurationSeconds >= PlanMath.minDurationSeconds else { return nil }
        return now.addingTimeInterval(effectiveDurationSeconds)
    }

    // MARK: - Warnings & Validation Errors

    @ViewBuilder
    private var warningsAndErrorsSection: some View {
        if let interval = frequentWarningInterval {
            DSCard(padding: DS.Spacing.md, cornerRadius: DS.Radius.sm, fill: DS.card) {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    HStack(alignment: .top, spacing: DS.Spacing.sm) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(DS.warning)
                            .accessibilityHidden(true)
                        Text(L10n.t("warning.frequent", "Plan", Fmt.interval(interval)))
                            .font(DS.Font.meta)
                            .foregroundStyle(DS.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Toggle(L10n.t("warning.frequent.confirm", "Plan"), isOn: $allowFrequentConfirmed)
                        .font(DS.Font.meta)
                        .toggleStyle(.checkbox)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }

        if context == .newSession && hasUnfinishedSession {
            inlineNotice(icon: "info.circle.fill", tint: DS.warning, text: L10n.t("error.activeSessionExists", "Plan"))
        }

        if context == .newSession && notifications.authorization == .denied {
            DSCard(padding: DS.Spacing.md, cornerRadius: DS.Radius.sm, fill: DS.card) {
                HStack(spacing: DS.Spacing.md) {
                    Image(systemName: "bell.slash.fill")
                        .foregroundStyle(DS.warning)
                        .accessibilityHidden(true)
                    Text(L10n.t("error.notificationsDenied", "Plan"))
                        .font(DS.Font.meta)
                        .foregroundStyle(DS.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(L10n.t("banner.notif.openSettings", "Popover")) {
                        notifications.openSystemSettings()
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
            }
        }

        ForEach(displayedErrors, id: \.self) { err in
            inlineNotice(icon: "xmark.circle.fill", tint: DS.destructive, text: UIFormat.planErrorMessage(err))
        }

        if let actionError {
            inlineNotice(icon: "exclamationmark.triangle.fill", tint: DS.destructive, text: actionError)
        }
    }

    private func inlineNotice(icon: String, tint: Color, text: String) -> some View {
        DSCard(padding: DS.Spacing.md, cornerRadius: DS.Radius.sm, fill: DS.card) {
            HStack(alignment: .top, spacing: DS.Spacing.sm) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint)
                    .padding(.top, 1)
                    .accessibilityHidden(true)
                Text(text)
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
    }

    // MARK: - Active Session Diff Summary

    private var hasActiveChanges: Bool {
        guard let active = activeSessionState else { return false }
        let oldTotal = coordinator.engine.totalTarget(in: active)
        let newTotal = rows.reduce(0) { $0 + $1.target }
        if oldTotal != newTotal { return true }
        if abs(active.session.totalDurationSeconds - effectiveDurationSeconds) >= 1 { return true }
        if active.session.effectiveBatchSize != effectiveBatchSize { return true }
        if active.session.mode != mode { return true }
        let activeTargets = active.session.targets
        let editedPositive = rows.filter { $0.target > 0 }
        if activeTargets.count != editedPositive.count { return true }
        for (old, new) in zip(activeTargets, editedPositive) {
            if old.id != new.targetId || old.targetCount != new.target || old.phraseSnapshot != new.textAr { return true }
        }
        return false
    }

    private func activeDiffCard(_ active: EngineState) -> some View {
        let oldTotal = coordinator.engine.totalTarget(in: active)
        let newTotal = rows.reduce(0) { $0 + $1.target }
        let totalConfirmed = coordinator.engine.totalCompleted(in: active)
        let oldDuration = active.session.totalDurationSeconds
        let oldBatch = active.session.effectiveBatchSize
        let oldMode = active.session.mode

        return DSCard(padding: DS.Spacing.md, cornerRadius: DS.Radius.sm, fill: DS.tintedCard) {
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                Text(L10n.t("editActive.diffTitle", "Plan"))
                    .font(DS.Font.bodyMedium)
                    .foregroundStyle(DS.primaryText)

                if !hasActiveChanges {
                    Text(L10n.t("editActive.noChanges", "Plan"))
                        .font(DS.Font.meta)
                        .foregroundStyle(DS.secondaryText)
                } else {
                    if oldTotal != newTotal {
                        Text(L10n.t("editActive.diffTotal", "Plan", "\(oldTotal)", "\(newTotal)"))
                            .font(DS.Font.meta).monospacedDigit().foregroundStyle(DS.primaryText)
                    }
                    if abs(oldDuration - effectiveDurationSeconds) >= 1 {
                        Text(L10n.t("editActive.diffDuration", "Plan", Fmt.duration(oldDuration), Fmt.duration(effectiveDurationSeconds)))
                            .font(DS.Font.meta).monospacedDigit().foregroundStyle(DS.primaryText)
                    }
                    if oldBatch != effectiveBatchSize {
                        Text(L10n.t("editActive.diffBatch", "Plan", "\(oldBatch)", "\(effectiveBatchSize)"))
                            .font(DS.Font.meta).monospacedDigit().foregroundStyle(DS.primaryText)
                    }
                    if oldMode != mode {
                        Text(L10n.t("editActive.diffMode", "Plan", UIFormat.modeTitle(oldMode), UIFormat.modeTitle(mode)))
                            .font(DS.Font.meta).foregroundStyle(DS.primaryText)
                    }
                }

                Text(L10n.t("editActive.diffPreserved", "Plan", "\(totalConfirmed)"))
                    .font(DS.Font.meta)
                    .monospacedDigit()
                    .foregroundStyle(DS.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Footer Actions

    private var footerActions: some View {
        HStack(spacing: DS.Spacing.md) {
            switch context {
            case .newSession:
                Button(L10n.t("action.savePreset", "Plan")) {
                    newPresetName = ""
                    savePresetError = nil
                    showSavePresetSheet = true
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(!displayedErrors.isEmpty)

                Spacer()

                Button(L10n.t("action.start", "Plan")) {
                    handleStartNewSession()
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!canSubmitPlan)

            case .editActiveSession:
                if let onDone {
                    Button(L10n.t("action.cancel", "Plan")) {
                        onDone()
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }

                Spacer()

                Button(L10n.t("editActive.apply", "Plan")) {
                    showApplyConfirmation = true
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!canSubmitPlan)

            case .editPreset:
                Button(L10n.t("action.cancel", "Plan")) {
                    onDone?()
                }
                .buttonStyle(SecondaryButtonStyle())

                Spacer()

                Button(L10n.t("action.save", "Plan")) {
                    saveEditedPreset()
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!canSubmitPlan)
            }
        }
        .padding(.top, DS.Spacing.xs)
    }

    // MARK: - Save Preset Sheet

    private var savePresetSheet: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            Text(L10n.t("preset.save.sheetTitle", "Plan"))
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(DS.primaryText)

            Text(L10n.t("preset.save.sheetSubtitle", "Plan"))
                .font(DS.Font.meta)
                .foregroundStyle(DS.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            TextField(L10n.t("preset.name.placeholder", "Plan"), text: $newPresetName)
                .textFieldStyle(.roundedBorder)

            if let savePresetError {
                Text(savePresetError)
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.destructive)
            }

            HStack {
                Spacer()
                Button(L10n.t("preset.save.cancel", "Plan")) {
                    showSavePresetSheet = false
                }
                .buttonStyle(SecondaryButtonStyle())

                Button(L10n.t("preset.save.confirm", "Plan")) {
                    confirmSaveAsPreset()
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(DS.Spacing.xl)
        .frame(width: 360)
        .background(DS.background)
    }

    // MARK: - Edit Custom Phrase Sheet

    private var editCustomPhraseSheet: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            Text(L10n.t("phrases.edit.title", "Plan"))
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(DS.primaryText)

            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                Text(L10n.t("phrases.custom.arabicLabel", "Plan"))
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.secondaryText)
                TextField(L10n.t("phrases.custom.arabicPlaceholder", "Plan"), text: $editPhraseAr)
                    .textFieldStyle(.roundedBorder)
                    .environment(\.layoutDirection, .rightToLeft)
            }

            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                Text(L10n.t("phrases.custom.englishLabel", "Plan"))
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.secondaryText)
                TextField(L10n.t("phrases.custom.englishPlaceholder", "Plan"), text: $editPhraseEn)
                    .textFieldStyle(.roundedBorder)
            }

            if let editPhraseError {
                Text(editPhraseError)
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.destructive)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button(L10n.t("action.cancel", "Plan")) {
                    editingPhraseRowId = nil
                    editPhraseError = nil
                }
                .buttonStyle(SecondaryButtonStyle())

                Button(L10n.t("action.save", "Plan")) {
                    saveEditedCustomPhrase()
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(DS.Spacing.xl)
        .frame(width: 380)
        .background(DS.background)
    }

    // MARK: - Data Loading & Actions

    private struct InitialSnapshot {
        var rows: [PlanRowModel]
        var durationChoice: DurationChoice
        var customDurationMinutes: Int
        var batchChoice: BatchChoice
        var customBatchSize: Int
        var mode: ReminderMode
        var allowFrequentConfirmed: Bool
        var presetName: String
        var editingPresetId: UUID?
        var editingPresetOriginalKey: String?
        var editingPresetSortOrder: Int?
        var loadedActiveSessionId: UUID?
    }

    @MainActor
    private static func computeInitialState(
        env: AppEnvironment,
        coordinator: SessionCoordinator,
        context: PlanEditorContext
    ) -> InitialSnapshot {
        let sortedPhrases = env.phrases.sorted { $0.sortOrder < $1.sortOrder }

        func scheduleParts(durationSeconds: TimeInterval, batchSize: Int, mode: ReminderMode)
            -> (DurationChoice, Int, BatchChoice, Int, ReminderMode)
        {
            let totalMinutes = max(5, min(1440, Int((durationSeconds / 60).rounded())))
            let durChoice: DurationChoice = (totalMinutes % 60 == 0 && [2, 4, 6, 8, 12].contains(totalMinutes / 60))
                ? .hours(totalMinutes / 60)
                : .custom
            let effBatch = mode == .single ? 1 : max(1, batchSize)
            let bChoice: BatchChoice = [1, 5, 10, 20, 50].contains(effBatch) ? .fixed(effBatch) : .custom
            return (durChoice, totalMinutes, bChoice, effBatch, mode)
        }

        switch context {
        case .newSession:
            let plan = env.defaultPlan()
            let (dc, mins, bc, batch, m) = scheduleParts(durationSeconds: plan.durationSeconds, batchSize: plan.batchSize, mode: plan.mode)
            return InitialSnapshot(
                rows: buildRowsStatic(fromPlan: plan, library: sortedPhrases),
                durationChoice: dc, customDurationMinutes: mins,
                batchChoice: bc, customBatchSize: batch, mode: m,
                allowFrequentConfirmed: false,
                presetName: "", editingPresetId: nil, editingPresetOriginalKey: nil, editingPresetSortOrder: nil,
                loadedActiveSessionId: nil
            )

        case .editActiveSession:
            if let state = coordinator.state, !state.session.state.isFinished {
                let (dc, mins, bc, batch, m) = scheduleParts(
                    durationSeconds: state.session.totalDurationSeconds,
                    batchSize: state.session.batchSize,
                    mode: state.session.mode
                )
                var result: [PlanRowModel] = []
                var usedPhraseIds: Set<UUID> = []
                var usedTexts: Set<String> = []

                for target in state.session.targets {
                    let conf = coordinator.engine.confirmed(for: target, in: state)
                    let matchedPhrase = sortedPhrases.first {
                        (target.phraseId != nil && $0.id == target.phraseId) || $0.textAr == target.phraseSnapshot
                    }
                    if let pid = matchedPhrase?.id { usedPhraseIds.insert(pid) }
                    usedTexts.insert(target.phraseSnapshot)
                    result.append(PlanRowModel(
                        id: target.id,
                        targetId: target.id,
                        phraseId: target.phraseId ?? matchedPhrase?.id,
                        textAr: target.phraseSnapshot,
                        textEn: matchedPhrase?.textEn,
                        isCustom: matchedPhrase?.isCustom ?? false,
                        confirmed: conf,
                        target: target.targetCount,
                        lastPositiveTarget: max(target.targetCount, 50)
                    ))
                }

                for phrase in sortedPhrases where !usedPhraseIds.contains(phrase.id) && !usedTexts.contains(phrase.textAr) {
                    let defaultTarget = SeedPhrases.all.first(where: { $0.ar == phrase.textAr })?.defaultTarget ?? 50
                    result.append(PlanRowModel(
                        id: phrase.id,
                        targetId: nil,
                        phraseId: phrase.id,
                        textAr: phrase.textAr,
                        textEn: phrase.textEn,
                        isCustom: phrase.isCustom,
                        confirmed: 0,
                        target: 0,
                        lastPositiveTarget: defaultTarget
                    ))
                }

                return InitialSnapshot(
                    rows: result,
                    durationChoice: dc, customDurationMinutes: mins,
                    batchChoice: bc, customBatchSize: batch, mode: m,
                    allowFrequentConfirmed: state.session.allowFrequent,
                    presetName: "", editingPresetId: nil, editingPresetOriginalKey: nil, editingPresetSortOrder: nil,
                    loadedActiveSessionId: state.session.id
                )
            } else {
                let plan = env.defaultPlan()
                let (dc, mins, bc, batch, m) = scheduleParts(durationSeconds: plan.durationSeconds, batchSize: plan.batchSize, mode: plan.mode)
                return InitialSnapshot(
                    rows: buildRowsStatic(fromPlan: plan, library: sortedPhrases),
                    durationChoice: dc, customDurationMinutes: mins,
                    batchChoice: bc, customBatchSize: batch, mode: m,
                    allowFrequentConfirmed: false,
                    presetName: "", editingPresetId: nil, editingPresetOriginalKey: nil, editingPresetSortOrder: nil,
                    loadedActiveSessionId: nil
                )
            }

        case .editPreset(let preset):
            if let preset {
                let (dc, mins, bc, batch, m) = scheduleParts(durationSeconds: preset.plan.durationSeconds, batchSize: preset.plan.batchSize, mode: preset.plan.mode)
                let origKey = ["morning", "work", "evening"].contains(preset.name) ? preset.name : nil
                let name = origKey != nil ? env.displayName(ofPreset: preset) : preset.name
                return InitialSnapshot(
                    rows: buildRowsStatic(fromPlan: preset.plan, library: sortedPhrases),
                    durationChoice: dc, customDurationMinutes: mins,
                    batchChoice: bc, customBatchSize: batch, mode: m,
                    allowFrequentConfirmed: false,
                    presetName: name, editingPresetId: preset.id,
                    editingPresetOriginalKey: origKey, editingPresetSortOrder: preset.sortOrder,
                    loadedActiveSessionId: nil
                )
            } else {
                let plan = env.defaultPlan()
                let (dc, mins, bc, batch, m) = scheduleParts(durationSeconds: plan.durationSeconds, batchSize: plan.batchSize, mode: plan.mode)
                return InitialSnapshot(
                    rows: buildRowsStatic(fromPlan: plan, library: sortedPhrases),
                    durationChoice: dc, customDurationMinutes: mins,
                    batchChoice: bc, customBatchSize: batch, mode: m,
                    allowFrequentConfirmed: false,
                    presetName: "", editingPresetId: nil, editingPresetOriginalKey: nil, editingPresetSortOrder: nil,
                    loadedActiveSessionId: nil
                )
            }
        }
    }

    private func loadInitialState() {
        actionError = nil
        statusBanner = nil
        let snapshot = Self.computeInitialState(env: env, coordinator: coordinator, context: context)
        rows = snapshot.rows
        durationChoice = snapshot.durationChoice
        customDurationMinutes = snapshot.customDurationMinutes
        batchChoice = snapshot.batchChoice
        customBatchSize = snapshot.customBatchSize
        mode = snapshot.mode
        allowFrequentConfirmed = snapshot.allowFrequentConfirmed
        presetName = snapshot.presetName
        editingPresetId = snapshot.editingPresetId
        editingPresetOriginalKey = snapshot.editingPresetOriginalKey
        editingPresetSortOrder = snapshot.editingPresetSortOrder
        loadedActiveSessionId = snapshot.loadedActiveSessionId
    }

    private func syncConfirmedCounts(from state: EngineState?) {
        guard context == .editActiveSession,
              let state,
              !state.session.state.isFinished else {
            return
        }

        if let loadedId = loadedActiveSessionId, loadedId != state.session.id {
            loadInitialState()
            return
        }
        loadedActiveSessionId = state.session.id

        for target in state.session.targets {
            let newConfirmed = coordinator.engine.confirmed(for: target, in: state)
            if let idx = rows.firstIndex(where: {
                $0.targetId == target.id
                || (target.phraseId != nil && $0.phraseId == target.phraseId)
                || $0.textAr == target.phraseSnapshot
            }) {
                rows[idx].targetId = target.id
                rows[idx].confirmed = newConfirmed
                if rows[idx].target < newConfirmed {
                    rows[idx].target = newConfirmed
                }
                if rows[idx].lastPositiveTarget < newConfirmed {
                    rows[idx].lastPositiveTarget = newConfirmed
                }
            } else {
                let matchedPhrase = env.phrases.first {
                    (target.phraseId != nil && $0.id == target.phraseId) || $0.textAr == target.phraseSnapshot
                }
                rows.append(PlanRowModel(
                    id: target.id,
                    targetId: target.id,
                    phraseId: target.phraseId ?? matchedPhrase?.id,
                    textAr: target.phraseSnapshot,
                    textEn: matchedPhrase?.textEn,
                    isCustom: matchedPhrase?.isCustom ?? false,
                    confirmed: newConfirmed,
                    target: max(target.targetCount, newConfirmed),
                    lastPositiveTarget: max(target.targetCount, max(newConfirmed, 50))
                ))
            }
        }
    }

    private static func buildRowsStatic(fromPlan plan: Plan, library: [Phrase]) -> [PlanRowModel] {
        var result: [PlanRowModel] = []
        var seenPhraseIds: Set<UUID> = []
        var seenTexts: Set<String> = []

        let entriesByPhraseId: [UUID: PlanEntry] = Dictionary(
            plan.entries.compactMap { entry in entry.phraseId.map { ($0, entry) } },
            uniquingKeysWith: { first, _ in first }
        )
        let entriesByText: [String: PlanEntry] = Dictionary(
            plan.entries.map { ($0.phraseSnapshot, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        for phrase in library {
            let entry = entriesByPhraseId[phrase.id] ?? entriesByText[phrase.textAr]
            let target = entry?.target ?? 0
            let defaultPos = SeedPhrases.all.first(where: { $0.ar == phrase.textAr })?.defaultTarget ?? 50
            seenPhraseIds.insert(phrase.id)
            seenTexts.insert(phrase.textAr)
            result.append(PlanRowModel(
                id: phrase.id,
                targetId: nil,
                phraseId: phrase.id,
                textAr: phrase.textAr,
                textEn: phrase.textEn,
                isCustom: phrase.isCustom,
                confirmed: 0,
                target: target,
                lastPositiveTarget: target > 0 ? target : defaultPos
            ))
        }

        for entry in plan.entries where entry.target > 0 {
            if let pid = entry.phraseId, seenPhraseIds.contains(pid) { continue }
            if seenTexts.contains(entry.phraseSnapshot) { continue }
            result.append(PlanRowModel(
                id: entry.phraseId ?? UUID(),
                targetId: nil,
                phraseId: entry.phraseId,
                textAr: entry.phraseSnapshot,
                textEn: nil,
                isCustom: true,
                confirmed: 0,
                target: entry.target,
                lastPositiveTarget: entry.target
            ))
        }

        return result
    }

    private func isDuplicatePhrase(
        _ trimmedAr: String,
        excludingPhraseId: UUID? = nil,
        excludingRowId: UUID? = nil
    ) -> Bool {
        let inLibrary = env.phrases.contains { phrase in
            if let ex = excludingPhraseId, phrase.id == ex { return false }
            return phrase.textAr.trimmingCharacters(in: .whitespacesAndNewlines) == trimmedAr
        }
        if inLibrary { return true }
        return rows.contains { row in
            if let exRow = excludingRowId, row.id == exRow { return false }
            if let exPid = excludingPhraseId, row.phraseId == exPid { return false }
            return row.textAr.trimmingCharacters(in: .whitespacesAndNewlines) == trimmedAr
        }
    }

    private func addPhrase(textAr: String, textEn: String?) {
        let trimmed = textAr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            customPhraseError = L10n.t("phrases.custom.emptyError", "Plan")
            return
        }
        guard !isDuplicatePhrase(trimmed) else {
            customPhraseError = L10n.t("phrases.custom.duplicateError", "Plan")
            return
        }
        do {
            let phrase = try env.addCustomPhrase(textAr: trimmed, textEn: textEn)
            rows.append(PlanRowModel(
                id: phrase.id,
                targetId: nil,
                phraseId: phrase.id,
                textAr: phrase.textAr,
                textEn: phrase.textEn,
                isCustom: true,
                confirmed: 0,
                target: 50,
                lastPositiveTarget: 50
            ))
            newPhraseAr = ""
            newPhraseEn = ""
            customPhraseError = nil
            showAddCustomPhrase = false
        } catch PlanError.emptyPhrase {
            customPhraseError = L10n.t("phrases.custom.emptyError", "Plan")
        } catch {
            customPhraseError = L10n.t("error.persistence", "Plan")
        }
    }

    private func beginEditingCustomRow(_ row: PlanRowModel) {
        editingPhraseRowId = row.id
        editPhraseAr = row.textAr
        editPhraseEn = row.textEn ?? ""
        editPhraseError = nil
    }

    private func saveEditedCustomPhrase() {
        guard let rowId = editingPhraseRowId,
              let rowIdx = rows.firstIndex(where: { $0.id == rowId }) else {
            editingPhraseRowId = nil
            return
        }

        let trimmedAr = editPhraseAr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAr.isEmpty else {
            editPhraseError = L10n.t("phrases.custom.emptyError", "Plan")
            return
        }

        let row = rows[rowIdx]
        guard !isDuplicatePhrase(trimmedAr, excludingPhraseId: row.phraseId, excludingRowId: row.id) else {
            editPhraseError = L10n.t("phrases.custom.duplicateError", "Plan")
            return
        }

        let trimmedEn = editPhraseEn.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedEn = trimmedEn.isEmpty ? nil : trimmedEn

        if let pid = row.phraseId,
           let phraseIdx = env.phrases.firstIndex(where: { $0.id == pid && $0.isCustom }) {
            var updated = env.phrases
            updated[phraseIdx].textAr = trimmedAr
            updated[phraseIdx].textEn = normalizedEn
            env.savePhrases(updated)
            if env.errorMessage != nil {
                editPhraseError = L10n.t("error.persistence", "Plan")
                return
            }
        }

        rows[rowIdx].textAr = trimmedAr
        rows[rowIdx].textEn = normalizedEn
        editPhraseError = nil
        editingPhraseRowId = nil
    }

    private func deleteCustomRow(_ row: PlanRowModel) {
        if let pid = row.phraseId {
            env.deletePhrase(id: pid)
        }
        rows.removeAll { $0.id == row.id }
    }

    private func handleStartNewSession() {
        actionError = nil
        statusBanner = nil
        if notifications.authorization == .denied {
            actionError = L10n.t("error.notificationsDenied", "Plan")
            return
        }
        if notifications.authorization == .notDetermined {
            Task {
                let granted = await notifications.requestAuthorization()
                if granted {
                    startNewSessionNow()
                }
            }
            return
        }
        startNewSessionNow()
    }

    private func startNewSessionNow() {
        let plan = builtPlan
        env.rememberLastPlan(plan)
        do {
            try coordinator.start(plan: plan, presetId: nil, allowFrequent: allowFrequentConfirmed)
            actionError = nil
            onDone?()
        } catch let err as CoordinatorError {
            actionError = UIFormat.coordinatorErrorMessage(err)
        } catch {
            actionError = L10n.t("error.persistence", "Plan")
        }
    }

    private func applyActivePlanEdits() {
        actionError = nil
        statusBanner = nil
        let edits = rows.map { row in
            TargetEdit(
                targetId: row.targetId,
                phraseId: row.phraseId,
                phraseSnapshot: row.textAr,
                targetCount: row.target
            )
        }
        do {
            try coordinator.editPlan(
                edits: edits,
                durationSeconds: effectiveDurationSeconds,
                batchSize: effectiveBatchSize,
                mode: mode
            )
            env.rememberLastPlan(builtPlan)
            statusBanner = L10n.t("editActive.appliedBanner", "Plan")
            loadInitialState()
            onDone?()
        } catch let err as CoordinatorError {
            actionError = UIFormat.coordinatorErrorMessage(err)
        } catch {
            actionError = L10n.t("error.persistence", "Plan")
        }
    }

    private func confirmSaveAsPreset() {
        let trimmed = newPresetName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            savePresetError = L10n.t("preset.save.emptyError", "Plan")
            return
        }
        let nextOrder = (env.presets.map(\.sortOrder).max() ?? -1) + 1
        let preset = Preset(name: trimmed, plan: builtPlan, sortOrder: nextOrder)
        env.savePreset(preset)
        showSavePresetSheet = false
        statusBanner = L10n.t("preset.savedBanner", "Plan", trimmed)
    }

    private func saveEditedPreset() {
        let trimmed = presetName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            actionError = L10n.t("preset.save.emptyError", "Plan")
            return
        }
        let storedName: String
        if let key = editingPresetOriginalKey, trimmed == L10n.t("preset.\(key)") {
            storedName = key
        } else {
            storedName = trimmed
        }
        let sortOrder = editingPresetSortOrder ?? ((env.presets.map(\.sortOrder).max() ?? -1) + 1)
        let preset = Preset(
            id: editingPresetId ?? UUID(),
            name: storedName,
            plan: builtPlan,
            sortOrder: sortOrder
        )
        env.savePreset(preset)
        onDone?()
    }

    private var referenceNow: Date {
        #if SNAPSHOT
        return snapshotNow
        #else
        return Date()
        #endif
    }
}
