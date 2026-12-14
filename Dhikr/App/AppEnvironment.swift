import AppKit
import Combine
import SwiftUI

// OWNER: H3. Shared environment per docs/CONTRACT.md.
enum MainTab: String, CaseIterable, Hashable { case plan, history, presets, settings }

@MainActor
final class AppEnvironment: ObservableObject {
    let coordinator: SessionCoordinator
    let repository: DhikrRepository
    let settings: SettingsStore
    let notifications: NotificationService
    let loginItem: LoginItemService
    let isDemoMode: Bool
    let demoSpeed: Double

    @Published var mainTab: MainTab = .plan
    @Published var phrases: [Phrase] = []
    @Published var presets: [Preset] = []
    @Published var routine: Routine?
    @Published var routineOffer: RoutineDecision = .none
    @Published var errorMessage: String?

    private let clock: Clock
    private weak var windowManager: WindowManager?
    private weak var wakeTimer: WakeTimer?
    private var cancellables: Set<AnyCancellable> = []
    private var isStartingRoutine = false

    init(
        coordinator: SessionCoordinator,
        repository: DhikrRepository,
        settings: SettingsStore,
        notifications: NotificationService,
        loginItem: LoginItemService,
        clock: Clock = SystemClock(),
        windowManager: WindowManager? = nil,
        wakeTimer: WakeTimer? = nil,
        isDemoMode: Bool = false,
        demoSpeed: Double = 1.0
    ) {
        self.coordinator = coordinator
        self.repository = repository
        self.settings = settings
        self.notifications = notifications
        self.loginItem = loginItem
        self.clock = clock
        self.windowManager = windowManager
        self.wakeTimer = wakeTimer
        self.isDemoMode = isDemoMode
        self.demoSpeed = demoSpeed

        L10n.language = settings.language
        reloadMetadata()

        coordinator.$lastError
            .receive(on: RunLoop.main)
            .sink { [weak self] err in
                guard let self else { return }
                if let err {
                    self.errorMessage = Self.localizedCoordinatorError(err)
                }
            }
            .store(in: &cancellables)
    }

    func now() -> Date {
        clock.now()
    }

    func openMain(_ tab: MainTab) {
        mainTab = tab
        closePopover()
        resolvedWindowManager.show(.main, env: self)
    }

    func openOnboarding() {
        closePopover()
        resolvedWindowManager.show(.onboarding, env: self)
    }

    func closePopover() {
        let manager = resolvedWindowManager
        for window in NSApp.windows where window.isVisible {
            let className = String(describing: type(of: window))
            guard !manager.isManagedWindow(window),
                  !className.contains("NSStatusBarWindow") else {
                continue
            }
            if className.contains("MenuBarExtra")
                || className.contains("Popover")
                || window.level.rawValue >= NSWindow.Level.popUpMenu.rawValue {
                window.orderOut(nil)
                window.close()
            }
        }
    }

    func quit() {
        NSApp.terminate(nil)
    }

    func savePhrases(_ p: [Phrase]) {
        do {
            try repository.savePhrases(p)
            phrases = p.sorted { $0.sortOrder < $1.sortOrder }
            errorMessage = nil
        } catch {
            errorMessage = Self.localizedError(error, fallbackKey: "error.persistence_failed")
        }
    }

    func addCustomPhrase(textAr: String, textEn: String?) throws -> Phrase {
        let text = textAr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw PlanError.emptyPhrase }
        let trimmedEn = textEn?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedEn = (trimmedEn?.isEmpty == false) ? trimmedEn : nil
        let p = Phrase(
            textAr: text,
            textEn: normalizedEn,
            isCustom: true,
            sortOrder: (phrases.map(\.sortOrder).max() ?? -1) + 1,
            createdAt: Date()
        )
        let updated = phrases + [p]
        do {
            try repository.savePhrases(updated)
            phrases = updated.sorted { $0.sortOrder < $1.sortOrder }
            errorMessage = nil
            return p
        } catch {
            errorMessage = Self.localizedError(error, fallbackKey: "error.persistence_failed")
            throw error
        }
    }

    func deletePhrase(id: UUID) {
        savePhrases(phrases.filter { !($0.id == id && $0.isCustom) })
    }

    func savePreset(_ p: Preset) {
        do {
            try repository.savePreset(p)
            presets = try repository.loadPresets()
            errorMessage = nil
        } catch {
            errorMessage = Self.localizedError(error, fallbackKey: "error.persistence_failed")
        }
    }

    func deletePreset(id: UUID) {
        do {
            try repository.deletePreset(id: id)
            presets = try repository.loadPresets()
            routine = try repository.loadRoutine()
            wakeTimer?.refreshRoutineSchedule()
            errorMessage = nil
        } catch {
            errorMessage = Self.localizedError(error, fallbackKey: "error.persistence_failed")
        }
    }

    func duplicatePreset(id: UUID) {
        guard let source = presets.first(where: { $0.id == id }) else { return }
        let baseName = displayName(ofPreset: source)
        let copyName = L10n.t("preset.copy.format", "Common", baseName)
        let nextSortOrder = (presets.map(\.sortOrder).max() ?? -1) + 1
        let copy = Preset(
            id: UUID(),
            name: copyName,
            plan: source.plan,
            sortOrder: nextSortOrder
        )
        savePreset(copy)
    }

    func saveRoutine(_ r: Routine?) {
        do {
            try repository.saveRoutine(r)
            routine = r
            errorMessage = nil
            if r == nil || r?.enabled == false {
                routineOffer = .none
            }
            wakeTimer?.refreshRoutineSchedule()
        } catch {
            errorMessage = Self.localizedError(error, fallbackKey: "error.persistence_failed")
        }
    }

    func defaultPlan() -> Plan {
        if let lastPlan = settings.lastPlan {
            return lastPlan
        }
        return Plan(
            entries: phrases.sorted { $0.sortOrder < $1.sortOrder }.map { phrase in
                PlanEntry(
                    phraseId: phrase.id,
                    phraseSnapshot: phrase.textAr,
                    target: SeedPhrases.all.first(where: { $0.ar == phrase.textAr })?.defaultTarget ?? 0
                )
            },
            durationSeconds: 8 * 3600,
            batchSize: 10,
            mode: .smartMix
        )
    }

    func rememberLastPlan(_ p: Plan) {
        settings.lastPlan = p
    }

    func resetAllData() throws {
        try repository.deleteAllData()
        settings.lastPlan = nil
        coordinator.resetAfterDataDeletion()
        reloadMetadata()
        routineOffer = .none
        errorMessage = nil
        objectWillChange.send()
    }

    func displayName(ofPreset p: Preset) -> String {
        ["morning", "work", "evening"].contains(p.name) ? L10n.t("preset.\(p.name)") : p.name
    }

    // MARK: - Daily Routine

    func evaluateRoutine() {
        guard !isStartingRoutine else { return }
        let decision = coordinator.evaluateRoutine(calendar: .current)
        switch decision {
        case .none:
            routineOffer = .none

        case .startNow(let dateKey):
            if let current = coordinator.state, !current.session.state.isFinished {
                routineOffer = .offer(dateKey: dateKey)
                return
            }
            if notifications.authorization == .denied {
                routineOffer = .offer(dateKey: dateKey)
                return
            }
            guard let presetId = routine?.presetId else {
                routineOffer = .none
                return
            }
            startRoutineFlow(presetId: presetId, fallbackOfferDateKey: dateKey)

        case .offer:
            routineOffer = decision
        }
    }

    func acceptRoutineOffer() {
        guard !isStartingRoutine else { return }
        guard case .offer(let dateKey) = routineOffer, let presetId = routine?.presetId else {
            routineOffer = .none
            return
        }
        if let current = coordinator.state, !current.session.state.isFinished {
            errorMessage = L10n.t("error.session_already_active", "Common")
            return
        }
        if notifications.authorization == .denied {
            return
        }
        startRoutineFlow(presetId: presetId, fallbackOfferDateKey: dateKey)
    }

    func dismissRoutineOffer() {
        if case .offer(let dateKey) = routineOffer {
            coordinator.markRoutineOffered(dateKey: dateKey)
            routine = try? repository.loadRoutine()
        }
        routineOffer = .none
    }

    // MARK: - Keyboard Shortcut & Errors

    @discardableResult
    func confirmPendingShortcut() -> Bool {
        guard settings.doneShortcutEnabled else { return false }
        return coordinator.confirmCurrent()
    }

    func clearError() {
        errorMessage = nil
    }

    func clearErrors() {
        errorMessage = nil
        coordinator.clearError()
    }

    // MARK: - Private

    private var resolvedWindowManager: WindowManager {
        windowManager ?? WindowManager.shared
    }

    private func reloadMetadata() {
        do {
            phrases = try repository.loadPhrases()
            presets = try repository.loadPresets()
            routine = try repository.loadRoutine()
        } catch {
            errorMessage = Self.localizedError(error, fallbackKey: "error.persistence_failed")
        }
    }

    private func startRoutineFlow(presetId: UUID, fallbackOfferDateKey: String?) {
        guard !isStartingRoutine else { return }
        if notifications.authorization == .denied {
            if let fallbackOfferDateKey {
                routineOffer = .offer(dateKey: fallbackOfferDateKey)
            }
            return
        }

        isStartingRoutine = true
        if notifications.authorization == .notDetermined {
            Task { @MainActor [weak self] in
                guard let self else { return }
                defer { self.isStartingRoutine = false }
                let granted = await self.notifications.requestAuthorization()
                if !granted || self.notifications.authorization == .denied {
                    if let fallbackOfferDateKey {
                        self.routineOffer = .offer(dateKey: fallbackOfferDateKey)
                    }
                    return
                }
                self.performStartRoutine(presetId: presetId)
            }
        } else {
            defer { isStartingRoutine = false }
            performStartRoutine(presetId: presetId)
        }
    }

    private func performStartRoutine(presetId: UUID) {
        do {
            try coordinator.startRoutineSession(presetId: presetId)
            routine = try? repository.loadRoutine()
            routineOffer = .none
            errorMessage = nil
        } catch let err as CoordinatorError {
            errorMessage = Self.localizedCoordinatorError(err)
            if case .sessionAlreadyActive = err {
                return
            }
            routineOffer = .none
        } catch {
            errorMessage = Self.localizedError(error, fallbackKey: "error.unexpected")
            routineOffer = .none
        }
    }

    private static func localizedError(_ error: Error, fallbackKey: String) -> String {
        if let coordinatorError = error as? CoordinatorError {
            return localizedCoordinatorError(coordinatorError)
        }
        if let planError = error as? PlanError {
            return localizedPlanError(planError)
        }
        return L10n.t(fallbackKey, "Common")
    }

    private static func localizedCoordinatorError(_ error: CoordinatorError) -> String {
        switch error {
        case .sessionAlreadyActive:
            return L10n.t("error.session_already_active", "Common")
        case .noSession:
            return L10n.t("error.no_session", "Common")
        case .staleAction:
            return L10n.t("error.stale_action", "Common")
        case .persistenceFailed:
            return L10n.t("error.persistence_failed", "Common")
        case .invalidPlan(let planError):
            return localizedPlanError(planError)
        }
    }

    private static func localizedPlanError(_ planError: PlanError) -> String {
        switch planError {
        case .noPositiveTarget:
            return L10n.t("error.plan.no_positive_target", "Common")
        case .negativeTarget:
            return L10n.t("error.plan.negative_target", "Common")
        case .invalidDuration:
            return L10n.t("error.plan.invalid_duration", "Common")
        case .invalidBatchSize:
            return L10n.t("error.plan.invalid_batch_size", "Common")
        case .emptyPhrase:
            return L10n.t("error.plan.empty_phrase", "Common")
        case .intervalTooShort:
            return L10n.t("error.plan.interval_too_short", "Common")
        case .targetBelowConfirmed:
            return L10n.t("error.plan.target_below_confirmed", "Common")
        }
    }
}
