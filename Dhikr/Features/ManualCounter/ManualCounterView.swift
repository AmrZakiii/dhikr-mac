import SwiftUI

/// Inline or sheet manual counter supporting both active/paused session targets and standalone entries.
struct ManualCounterView: View {
    @EnvironmentObject private var env: AppEnvironment
    var enableShortcut: Bool = true
    var onClose: (() -> Void)? = nil

    var body: some View {
        ManualCounterContent(
            env: env,
            coordinator: env.coordinator,
            settings: env.settings,
            enableShortcut: enableShortcut,
            onClose: onClose
        )
    }
}

private struct ManualCounterContent: View {
    @ObservedObject var env: AppEnvironment
    @ObservedObject var coordinator: SessionCoordinator
    @ObservedObject var settings: SettingsStore
    var enableShortcut: Bool
    var onClose: (() -> Void)?

    @State private var selectedTargetId: UUID?
    @State private var selectedPhraseId: UUID?
    @State private var countText: String = "1"
    @State private var feedbackMessage: String?
    @State private var feedbackIsError: Bool = false

    private var unfinishedState: EngineState? {
        guard let state = coordinator.state, !state.session.state.isFinished else { return nil }
        return state
    }

    private var remainingTargets: [(target: SessionTarget, remaining: Int)] {
        guard let state = unfinishedState else { return [] }
        return state.session.targets.compactMap { target in
            let rem = coordinator.engine.remaining(for: target, in: state)
            return rem > 0 ? (target, rem) : nil
        }
    }

    private var sortedPhrases: [Phrase] {
        env.phrases.sorted { $0.sortOrder < $1.sortOrder }
    }

    private var parsedCount: Int? {
        guard let value = Int(Self.normalizeDigits(countText)), value >= 1 else { return nil }
        return value
    }

    private var isSessionMode: Bool {
        unfinishedState != nil && !remainingTargets.isEmpty
    }

    var body: some View {
        let _ = settings.language

        DSCard(padding: DS.Spacing.md, cornerRadius: DS.Radius.md, fill: DS.card) {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                headerRow

                if isSessionMode {
                    sessionPhraseSection
                } else {
                    standalonePhraseSection
                }

                countInputRow

                if enableShortcut {
                    Text(L10n.t("manual.shortcutHint", "Popover"))
                        .font(DS.Font.meta)
                        .foregroundStyle(DS.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }

                if let feedbackMessage {
                    HStack(spacing: DS.Spacing.xs) {
                        Image(systemName: feedbackIsError ? "exclamationmark.circle" : "checkmark.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(feedbackIsError ? DS.warning : DS.accent)
                            .accessibilityHidden(true)
                        Text(feedbackMessage)
                            .font(DS.Font.meta)
                            .foregroundStyle(feedbackIsError ? DS.warning : DS.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .onAppear { syncSelection() }
        .onChange(of: coordinator.state?.session.id) { _, _ in syncSelection() }
        .onChange(of: coordinator.state?.events.count) { _, _ in syncSelection() }
        .onChange(of: env.phrases.count) { _, _ in syncSelection() }
    }

    private var headerRow: some View {
        HStack(spacing: DS.Spacing.sm) {
            Text(L10n.t("manual.title", "Popover"))
                .font(DS.Font.bodyMedium)
                .foregroundStyle(DS.primaryText)

            Spacer()

            if let onClose {
                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DS.secondaryText)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.t("manual.close", "Popover"))
            }
        }
    }

    private var sessionPhraseSection: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Text(L10n.t("manual.phrase", "Popover"))
                .font(DS.Font.meta)
                .foregroundStyle(DS.secondaryText)

            Picker(L10n.t("manual.phrase", "Popover"), selection: Binding<UUID?>(
                get: { selectedTargetId ?? remainingTargets.first?.target.id },
                set: { selectedTargetId = $0 }
            )) {
                ForEach(remainingTargets, id: \.target.id) { item in
                    Text("\(item.target.phraseSnapshot) (\(item.remaining))")
                        .tag(Optional(item.target.id))
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(maxWidth: .infinity, alignment: .leading)

            if let selected = selectedSessionTarget {
                Text(L10n.t("manual.remainingHint", "Popover", "\(selected.remaining)"))
                    .font(DS.Font.meta)
                    .monospacedDigit()
                    .foregroundStyle(DS.secondaryText)
            }
        }
    }

    private var standalonePhraseSection: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Text(L10n.t("manual.phrase", "Popover"))
                .font(DS.Font.meta)
                .foregroundStyle(DS.secondaryText)

            if sortedPhrases.isEmpty {
                Text(L10n.t("manual.noPhrases", "Popover"))
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.secondaryText)
            } else {
                Picker(L10n.t("manual.phrase", "Popover"), selection: Binding<UUID?>(
                    get: { selectedPhraseId ?? sortedPhrases.first?.id },
                    set: { selectedPhraseId = $0 }
                )) {
                    ForEach(sortedPhrases) { phrase in
                        Text(phrase.textAr)
                            .tag(Optional(phrase.id))
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(L10n.t("manual.standaloneHint", "Popover"))
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var countInputRow: some View {
        HStack(spacing: DS.Spacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t("manual.count", "Popover"))
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.secondaryText)

                HStack(spacing: 0) {
                    Button {
                        adjustCount(by: -1)
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 26, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled((parsedCount ?? 1) <= 1)
                    .accessibilityLabel(L10n.t("manual.decrease", "Popover"))

                    TextField("1", text: $countText)
                        .font(DS.Font.counter(13, weight: .semibold))
                        .multilineTextAlignment(.center)
                        .textFieldStyle(.plain)
                        .frame(width: 52)
                        .onChange(of: countText) { _, newValue in
                            let filtered = Self.normalizeDigits(newValue)
                            if filtered != newValue {
                                countText = filtered
                            }
                        }
                        .onSubmit {
                            submit()
                        }
                        .accessibilityLabel(L10n.t("manual.count", "Popover"))

                    Button {
                        adjustCount(by: 1)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 26, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.t("manual.increase", "Popover"))
                }
                .background(DS.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(DS.cardBorder, lineWidth: 1)
                )
            }

            Spacer(minLength: DS.Spacing.sm)

            logButton
                .padding(.top, 14)
        }
    }

    @ViewBuilder
    private var logButton: some View {
        let button = Button {
            submit()
        } label: {
            Text(L10n.t("manual.log", "Popover"))
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(!canSubmit)

        if enableShortcut {
            button.keyboardShortcut(.return, modifiers: .command)
        } else {
            button
        }
    }

    private var selectedSessionTarget: (target: SessionTarget, remaining: Int)? {
        if let id = selectedTargetId, let found = remainingTargets.first(where: { $0.target.id == id }) {
            return found
        }
        return remainingTargets.first
    }

    private var selectedStandalonePhrase: Phrase? {
        if let id = selectedPhraseId, let found = sortedPhrases.first(where: { $0.id == id }) {
            return found
        }
        return sortedPhrases.first
    }

    private var canSubmit: Bool {
        guard parsedCount != nil else { return false }
        if isSessionMode {
            return selectedSessionTarget != nil
        } else {
            return selectedStandalonePhrase != nil
        }
    }

    private func adjustCount(by delta: Int) {
        let current = parsedCount ?? 1
        let next = min(100_000, max(1, current + delta))
        countText = "\(next)"
    }

    private func syncSelection() {
        if isSessionMode {
            if let id = selectedTargetId, remainingTargets.contains(where: { $0.target.id == id }) {
                return
            }
            selectedTargetId = remainingTargets.first?.target.id
        } else {
            if let id = selectedPhraseId, sortedPhrases.contains(where: { $0.id == id }) {
                return
            }
            selectedPhraseId = sortedPhrases.first?.id
        }
    }

    private func submit() {
        guard let requested = parsedCount, requested >= 1 else {
            feedbackIsError = true
            feedbackMessage = L10n.t("manual.invalidCount", "Popover")
            return
        }

        if isSessionMode, let selected = selectedSessionTarget {
            let credited = coordinator.logManual(targetId: selected.target.id, count: requested)
            if credited > 0 {
                feedbackIsError = false
                if credited < requested {
                    feedbackMessage = L10n.t("manual.loggedCapped", "Popover", "\(credited)", "\(selected.remaining)")
                } else {
                    feedbackMessage = L10n.t("manual.logged", "Popover", "\(credited)")
                }
                countText = "1"
                syncSelection()
            } else {
                feedbackIsError = true
                feedbackMessage = L10n.t("manual.noRemaining", "Popover")
            }
        } else if let phrase = selectedStandalonePhrase {
            let ok = coordinator.logStandalone(phrase: phrase, count: requested)
            if ok {
                feedbackIsError = false
                feedbackMessage = L10n.t("manual.savedStandalone", "Popover", "\(requested)")
                countText = "1"
            } else {
                feedbackIsError = true
                feedbackMessage = L10n.t("banner.error.generic", "Popover")
            }
        }
    }

    private static func normalizeDigits(_ input: String) -> String {
        var result = ""
        result.reserveCapacity(input.count)
        for scalar in input.unicodeScalars {
            let v = scalar.value
            if v >= 0x30 && v <= 0x39 {
                result.unicodeScalars.append(scalar)
            } else if v >= 0x0660 && v <= 0x0669, let ascii = UnicodeScalar(0x30 + (v - 0x0660)) {
                result.unicodeScalars.append(ascii)
            } else if v >= 0x06F0 && v <= 0x06F9, let ascii = UnicodeScalar(0x30 + (v - 0x06F0)) {
                result.unicodeScalars.append(ascii)
            }
        }
        return result
    }
}
