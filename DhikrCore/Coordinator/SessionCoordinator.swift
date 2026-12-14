import Combine
import Foundation

/// Serializes all session mutations, persistence-before-effects, notifications, wake scheduling, and quiet hours.
@MainActor
public final class SessionCoordinator: ObservableObject {
    public static let autoResumeWindow: TimeInterval = 600

    public let engine: SessionEngine

    @Published public private(set) var state: EngineState?
    @Published public private(set) var lastError: CoordinatorError?
    @Published public private(set) var standaloneEventsVersion: Int = 0

    private let repository: DhikrRepository
    private let notifier: NotificationScheduling
    private let wake: WakeScheduling
    private let clock: Clock
    private let settings: () -> CoordinatorSettings
    private let heartbeatStore: HeartbeatStore
    private let calendar: Calendar
    private var hasLaunched: Bool = false

    public init(
        engine: SessionEngine = SessionEngine(),
        repository: DhikrRepository,
        notifier: NotificationScheduling,
        wake: WakeScheduling,
        clock: Clock = SystemClock(),
        settings: @escaping () -> CoordinatorSettings,
        heartbeatStore: HeartbeatStore,
        calendar: Calendar = .current
    ) {
        self.engine = engine
        self.repository = repository
        self.notifier = notifier
        self.wake = wake
        self.clock = clock
        self.settings = settings
        self.heartbeatStore = heartbeatStore
        self.calendar = calendar
    }

    // MARK: - Convenience getters

    public var nextReminderDate: Date? {
        guard let state, state.session.state == .active, let reminder = state.reminder else {
            return nil
        }
        switch reminder.state {
        case .scheduled:
            return reminder.dueAt
        case .snoozed:
            return reminder.snoozedUntil ?? reminder.dueAt
        default:
            return nil
        }
    }

    public var isOnTrack: Bool {
        guard let state else { return true }
        return engine.isOnTrack(in: state, now: clock.now())
    }

    // MARK: - Lifecycle

    /// Restores persisted session on app launch.
    ///
    /// Automatically resumes a session after a quick, clean shutdown when `cleanShutdown == true`,
    /// a prior heartbeat exists within `0...autoResumeWindow` seconds of `now`, and the persisted
    /// session was unfinished and paused solely with `.launchRecovery` (captured before stripping
    /// stale `.sleep`/`.inactive` reasons). Auto-resume removes `.launchRecovery` before applying
    /// quiet hours and advancing the engine, so quiet hours still re-pause if active at `now`.
    ///
    /// For crashes, gaps exceeding `autoResumeWindow`, or sessions carrying any other pause reason,
    /// active sessions are paused with `.launchRecovery` anchored at `min(now, lastHeartbeat ?? now)`
    /// and paused sessions remain paused until the user resumes.
    public func launch() {
        hasLaunched = true
        let loaded: EngineState?
        do {
            loaded = try repository.loadCurrentState()
        } catch {
            lastError = .persistenceFailed(error.localizedDescription)
            wake.scheduleWake(at: nil)
            return
        }

        let now = clock.now()
        let wasCleanShutdown = heartbeatStore.cleanShutdown
        let previousHeartbeat = heartbeatStore.lastHeartbeat
        let recoveryAnchor = min(now, previousHeartbeat ?? now)
        heartbeatStore.cleanShutdown = false

        guard var candidate = loaded else {
            state = nil
            lastError = nil
            heartbeatStore.lastHeartbeat = now
            wake.scheduleWake(at: nil)
            return
        }

        let loadedSessionState = candidate.session.state
        let loadedPauseReasons = candidate.session.pauseReasons

        var effects: [EngineEffect] = []

        // Drop stale process-scoped pause reasons from a prior process lifecycle before recovery.
        if candidate.session.state == .paused {
            candidate.session.pauseReasons.subtract([.sleep, .inactive])
            if candidate.session.pauseReasons.isEmpty {
                candidate.session.pauseReasons.insert(.launchRecovery)
            }
        }

        if candidate.session.state == .active {
            effects.append(contentsOf: engine.pause(&candidate, reason: .launchRecovery, now: recoveryAnchor))
        }

        let canAutoResume: Bool = {
            guard wasCleanShutdown,
                  let previousHeartbeat,
                  !loadedSessionState.isFinished,
                  loadedSessionState == .paused,
                  loadedPauseReasons == [.launchRecovery] else {
                return false
            }
            let gap = now.timeIntervalSince(previousHeartbeat)
            return gap >= 0 && gap <= Self.autoResumeWindow
        }()

        if canAutoResume {
            effects.append(contentsOf: engine.resume(&candidate, reasons: [.launchRecovery], now: now))
        }

        effects.append(contentsOf: applyQuietHours(&candidate, now: now))
        effects.append(contentsOf: engine.advance(&candidate, now: now))

        if candidate != loaded || !effects.isEmpty {
            if !commit(candidate, effects: effects, now: now, updateHeartbeat: true) {
                // Keep recovered (paused, heartbeat-anchored) state in memory so downtime is never consumed;
                // if auto-resume had activated the candidate, re-pause it so we never leave an active session
                // without a scheduled notification or wake, cancel any prior live reminder, and retry
                // persistence on the next successful commit.
                if candidate.session.state == .active {
                    _ = engine.pause(&candidate, reason: .launchRecovery, now: now)
                }
                state = candidate
                let cancelOnly = compactedEffects(effects).filter {
                    if case .cancelNotification = $0 { return true }
                    return false
                }
                if !cancelOnly.isEmpty {
                    applyEffects(cancelOnly)
                } else if let live = loaded?.reminder, live.state.isLive {
                    notifier.cancel(requestIds: [live.notificationRequestId])
                }
                wake.scheduleWake(at: nil)
            }
        } else {
            state = candidate
            lastError = nil
            heartbeatStore.lastHeartbeat = now
            rescheduleWake(for: candidate, now: now)
        }
    }

    /// Graceful shutdown hook: pauses any unfinished session with `.launchRecovery`, always cancels live
    /// notifications even if persistence fails, and sets `cleanShutdown` to mean "clean quit and safe to
    /// auto-resume" (`true` when no unfinished session exists or the session was `.active` immediately before
    /// the quit pause; `false` when it was already `.paused`).
    public func prepareForQuit() {
        let now = clock.now()
        let cleanAndSafeToAutoResume: Bool
        if var candidate = state, !candidate.session.state.isFinished {
            cleanAndSafeToAutoResume = candidate.session.state == .active
            let liveId = (candidate.reminder?.state.isLive == true) ? candidate.reminder?.notificationRequestId : nil
            let effects = engine.pause(&candidate, reason: .launchRecovery, now: now)
            if !commit(candidate, effects: effects, now: now, updateHeartbeat: true) {
                if let liveId {
                    notifier.cancel(requestIds: [liveId])
                }
                wake.scheduleWake(at: nil)
            }
        } else {
            cleanAndSafeToAutoResume = true
            wake.scheduleWake(at: nil)
        }
        heartbeatStore.cleanShutdown = cleanAndSafeToAutoResume
    }

    /// Resets in-memory coordinator state after `repository.deleteAllData()`, canceling any live reminder.
    /// Clears the last surfaced error (UI dismiss).
    public func clearError() { lastError = nil }

    public func resetAfterDataDeletion() {
        if let reminder = state?.reminder, reminder.state.isLive {
            notifier.cancel(requestIds: [reminder.notificationRequestId])
        }
        state = nil
        lastError = nil
        wake.scheduleWake(at: nil)
    }

    /// Cancels any OS notification request IDs that do not match the current active session's live reminder.
    /// If called before `launch()`, loads persisted state from the repository first (becoming a no-op if
    /// loading fails) so a live persisted reminder is not mistakenly treated as an orphan prior to launch recovery.
    public func reconcile(liveRequestIds: Set<String>) {
        let currentState: EngineState?
        if hasLaunched || state != nil {
            currentState = state
        } else {
            do {
                currentState = try repository.loadCurrentState()
            } catch {
                lastError = .persistenceFailed(error.localizedDescription)
                return
            }
        }

        let expectedLiveId: String?
        if let currentState, currentState.session.state == .active, let reminder = currentState.reminder, reminder.state.isLive {
            expectedLiveId = reminder.notificationRequestId
        } else {
            expectedLiveId = nil
        }
        let orphans = liveRequestIds.filter { $0 != expectedLiveId }.sorted()
        if !orphans.isEmpty {
            notifier.cancel(requestIds: orphans)
        }
    }

    /// Periodic wake / due / boundary handler.
    public func handleWake() {
        guard var candidate = state else {
            wake.scheduleWake(at: nil)
            return
        }
        guard !candidate.session.state.isFinished else {
            wake.scheduleWake(at: nil)
            return
        }

        let now = clock.now()
        let prev = candidate
        var effects = applyQuietHours(&candidate, now: now)
        effects.append(contentsOf: engine.advance(&candidate, now: now))

        if candidate != prev || !effects.isEmpty {
            _ = commit(candidate, effects: effects, now: now, updateHeartbeat: true)
        } else {
            if candidate.session.state == .active {
                heartbeatStore.lastHeartbeat = now
            }
            rescheduleWake(for: candidate, now: now)
        }
    }

    /// Re-evaluates quiet hours immediately (e.g. after settings change).
    public func refreshQuietHours() {
        let now = clock.now()
        guard var candidate = state, !candidate.session.state.isFinished else {
            rescheduleWake(for: state, now: now)
            return
        }
        let prev = candidate
        let effects = applyQuietHours(&candidate, now: now)
        if candidate != prev || !effects.isEmpty {
            _ = commit(candidate, effects: effects, now: now, updateHeartbeat: true)
        } else {
            rescheduleWake(for: candidate, now: now)
        }
    }

    // MARK: - Session lifecycle actions

    public func start(plan: Plan, presetId: UUID? = nil, allowFrequent: Bool = false) throws {
        if let current = state, !current.session.state.isFinished {
            lastError = .sessionAlreadyActive
            throw CoordinatorError.sessionAlreadyActive
        }

        let now = clock.now()
        var candidate: EngineState
        var effects: [EngineEffect]
        do {
            (candidate, effects) = try engine.start(
                plan: plan,
                presetId: presetId,
                now: now,
                timeZone: calendar.timeZone,
                allowFrequent: allowFrequent
            )
        } catch let planError as PlanError {
            let err = CoordinatorError.invalidPlan(planError)
            lastError = err
            throw err
        }

        effects.append(contentsOf: applyQuietHours(&candidate, now: now))

        do {
            try repository.save(candidate)
        } catch {
            let err = CoordinatorError.persistenceFailed(error.localizedDescription)
            lastError = err
            throw err
        }

        state = candidate
        lastError = nil
        applyEffects(compactedEffects(effects))
        heartbeatStore.lastHeartbeat = now
        heartbeatStore.cleanShutdown = false
        rescheduleWake(for: candidate, now: now)
    }

    @discardableResult
    public func end() -> Bool {
        guard var candidate = state, !candidate.session.state.isFinished else { return false }
        let now = clock.now()
        let effects = engine.end(&candidate, now: now)
        return commit(candidate, effects: effects, now: now)
    }

    @discardableResult
    public func extend(bySeconds seconds: TimeInterval) -> Bool {
        guard var candidate = state else { return false }
        let now = clock.now()
        let prev = candidate
        var effects = engine.extend(&candidate, by: seconds, now: now)
        guard candidate != prev else { return false }
        if candidate.session.state == .active {
            effects.append(contentsOf: applyQuietHours(&candidate, now: now))
        }
        return commit(candidate, effects: effects, now: now)
    }

    public func editPlan(
        edits: [TargetEdit],
        durationSeconds: TimeInterval? = nil,
        batchSize: Int? = nil,
        mode: ReminderMode? = nil
    ) throws {
        guard var candidate = state else {
            lastError = .noSession
            throw CoordinatorError.noSession
        }
        guard !candidate.session.state.isFinished else {
            lastError = .staleAction
            throw CoordinatorError.staleAction
        }

        let now = clock.now()
        let effects: [EngineEffect]
        do {
            effects = try engine.editPlan(
                &candidate,
                edits: edits,
                durationSeconds: durationSeconds,
                batchSize: batchSize,
                mode: mode,
                now: now
            )
        } catch let planError as PlanError {
            let err = CoordinatorError.invalidPlan(planError)
            lastError = err
            throw err
        }

        do {
            try repository.save(candidate)
        } catch {
            let err = CoordinatorError.persistenceFailed(error.localizedDescription)
            lastError = err
            throw err
        }

        state = candidate
        lastError = nil
        applyEffects(compactedEffects(effects))
        heartbeatStore.lastHeartbeat = now
        rescheduleWake(for: candidate, now: now)
    }

    // MARK: - Reminder actions

    @discardableResult
    public func confirm(requestId: String) -> Bool {
        guard var candidate = state,
              let (reminderId, generation) = Reminder.parse(requestId: requestId),
              candidate.reminder?.id == reminderId,
              candidate.reminder?.generation == generation else {
            return false
        }

        let now = clock.now()
        var effects = engine.advance(&candidate, now: now)
        let eventCountBefore = candidate.events.count
        let confirmEffects = engine.confirm(&candidate, reminderId: reminderId, generation: generation, now: now)
        guard candidate.events.count > eventCountBefore else {
            if candidate != state || !effects.isEmpty {
                _ = commit(candidate, effects: effects, now: now)
            }
            return false
        }
        effects.append(contentsOf: confirmEffects)
        return commit(candidate, effects: effects, now: now)
    }

    @discardableResult
    public func snooze(requestId: String, minutes: Int? = nil) -> Bool {
        guard var candidate = state,
              let (reminderId, generation) = Reminder.parse(requestId: requestId),
              candidate.reminder?.id == reminderId,
              candidate.reminder?.generation == generation else {
            return false
        }

        let now = clock.now()
        var effects = engine.advance(&candidate, now: now)
        let snoozeMinutes = minutes ?? settings().snoozeMinutes
        let snoozeEffects = engine.snooze(&candidate, reminderId: reminderId, generation: generation, minutes: snoozeMinutes, now: now)
        guard !snoozeEffects.isEmpty else {
            if candidate != state || !effects.isEmpty {
                _ = commit(candidate, effects: effects, now: now)
            }
            return false
        }
        effects.append(contentsOf: snoozeEffects)
        return commit(candidate, effects: effects, now: now)
    }

    @discardableResult
    public func confirmCurrent() -> Bool {
        guard let requestId = state?.reminder?.notificationRequestId else { return false }
        return confirm(requestId: requestId)
    }

    @discardableResult
    public func snoozeCurrent(minutes: Int? = nil) -> Bool {
        guard let requestId = state?.reminder?.notificationRequestId else { return false }
        return snooze(requestId: requestId, minutes: minutes)
    }

    @discardableResult
    public func skipCurrent() -> Bool {
        guard var candidate = state,
              let reminder = candidate.reminder,
              reminder.state.isLive else {
            return false
        }

        let now = clock.now()
        var effects = engine.advance(&candidate, now: now)
        let skipEffects = engine.skip(&candidate, reminderId: reminder.id, generation: reminder.generation, now: now)
        guard !skipEffects.isEmpty else {
            if candidate != state || !effects.isEmpty {
                _ = commit(candidate, effects: effects, now: now)
            }
            return false
        }
        effects.append(contentsOf: skipEffects)
        return commit(candidate, effects: effects, now: now)
    }

    // MARK: - Manual logging

    @discardableResult
    public func logManual(targetId: UUID, count: Int) -> Int {
        guard var candidate = state else { return 0 }
        let now = clock.now()
        var effects = engine.advance(&candidate, now: now)
        let (credited, manualEffects) = engine.logManual(&candidate, targetId: targetId, count: count, now: now)
        guard credited > 0 else { return 0 }
        effects.append(contentsOf: manualEffects)
        guard commit(candidate, effects: effects, now: now) else { return 0 }
        return credited
    }

    @discardableResult
    public func logStandalone(phrase: Phrase, count: Int) -> Bool {
        guard count >= 1 else { return false }
        let event = SessionEngine.manualEventOutsideSession(
            phrase: phrase,
            count: count,
            now: clock.now(),
            timeZone: calendar.timeZone,
            id: engine.config.makeID()
        )
        do {
            try repository.appendStandaloneEvent(event)
        } catch {
            lastError = .persistenceFailed(error.localizedDescription)
            return false
        }
        lastError = nil
        standaloneEventsVersion += 1
        return true
    }

    // MARK: - Pause / Resume & System hooks

    @discardableResult
    public func pauseByUser() -> Bool {
        pause(reason: .manual)
    }

    @discardableResult
    public func resumeByUser(notificationsAuthorized: Bool) -> Bool {
        guard var candidate = state, !candidate.session.state.isFinished else { return false }
        let now = clock.now()
        var reasonsToRemove: Set<PauseReason> = [.manual, .launchRecovery]
        if notificationsAuthorized {
            reasonsToRemove.insert(.permissionDenied)
        }

        var effects: [EngineEffect] = []
        if let qh = settings().quietHours, qh.isEnabled {
            if qh.contains(now, calendar: calendar) {
                effects.append(contentsOf: engine.pause(&candidate, reason: .quietHours, now: now))
            } else {
                reasonsToRemove.insert(.quietHours)
            }
        } else {
            reasonsToRemove.insert(.quietHours)
        }

        effects.append(contentsOf: engine.resume(&candidate, reasons: reasonsToRemove, now: now))
        guard candidate != state || !effects.isEmpty else { return false }
        return commit(candidate, effects: effects, now: now)
    }

    public func systemWillSleep() {
        guard settings().autoPause else { return }
        _ = pause(reason: .sleep)
    }

    public func systemDidWake() {
        _ = resumeSystem(reason: .sleep)
    }

    public func sessionResignedActive() {
        guard settings().autoPause else { return }
        _ = pause(reason: .inactive)
    }

    public func sessionBecameActive() {
        _ = resumeSystem(reason: .inactive)
    }

    public func notificationAuthorizationChanged(_ authorized: Bool) {
        if !authorized {
            _ = pause(reason: .permissionDenied)
        }
        // Regrant never auto-resumes; user must explicitly resume.
    }

    // MARK: - Daily routine

    public func evaluateRoutine(calendar overrideCalendar: Calendar? = nil) -> RoutineDecision {
        guard let routine = try? repository.loadRoutine(),
              routine.enabled,
              let presets = try? repository.loadPresets(),
              presets.contains(where: { $0.id == routine.presetId }) else {
            return .none
        }
        let hasUnfinished = state.map { !$0.session.state.isFinished } ?? false
        return RoutineEvaluator.evaluate(
            routine: routine,
            now: clock.now(),
            calendar: overrideCalendar ?? calendar,
            hasUnfinishedSession: hasUnfinished
        )
    }

    public func startRoutineSession(presetId: UUID) throws {
        if let current = state, !current.session.state.isFinished {
            lastError = .sessionAlreadyActive
            throw CoordinatorError.sessionAlreadyActive
        }

        let loadedRoutine: Routine?
        let presets: [Preset]
        do {
            loadedRoutine = try repository.loadRoutine()
            presets = try repository.loadPresets()
        } catch {
            let err = CoordinatorError.persistenceFailed(error.localizedDescription)
            lastError = err
            throw err
        }

        let now = clock.now()
        let todayKey = RoutineEvaluator.dateKey(for: now, calendar: calendar)

        guard var routine = loadedRoutine, routine.enabled else {
            lastError = .staleAction
            throw CoordinatorError.staleAction
        }

        if let lastKey = routine.lastRunLocalDateKey, lastKey >= todayKey {
            lastError = .staleAction
            throw CoordinatorError.staleAction
        }

        guard let preset = presets.first(where: { $0.id == presetId }) else {
            routine.lastRunLocalDateKey = todayKey
            try? repository.saveRoutine(routine)
            lastError = .staleAction
            throw CoordinatorError.staleAction
        }

        try start(plan: preset.plan, presetId: preset.id, allowFrequent: false)

        routine.lastRunLocalDateKey = todayKey
        do {
            try repository.saveRoutine(routine)
        } catch {
            lastError = .persistenceFailed(error.localizedDescription)
        }
    }

    public func markRoutineOffered(dateKey: String) {
        do {
            guard var routine = try repository.loadRoutine() else { return }
            routine.lastRunLocalDateKey = dateKey
            try repository.saveRoutine(routine)
            lastError = nil
        } catch {
            lastError = .persistenceFailed(error.localizedDescription)
        }
    }

    // MARK: - Private helpers

    private func pause(reason: PauseReason) -> Bool {
        guard var candidate = state, !candidate.session.state.isFinished else { return false }
        let now = clock.now()
        let prev = candidate
        let effects = engine.pause(&candidate, reason: reason, now: now)
        guard candidate != prev || !effects.isEmpty else { return false }
        return commit(candidate, effects: effects, now: now)
    }

    private func resumeSystem(reason: PauseReason) -> Bool {
        guard var candidate = state, !candidate.session.state.isFinished else { return false }
        let now = clock.now()
        let prev = candidate
        var effects: [EngineEffect] = []

        if candidate.session.state == .paused {
            var reasonsToRemove: Set<PauseReason> = [reason]
            if let qh = settings().quietHours, qh.isEnabled {
                if qh.contains(now, calendar: calendar) {
                    effects.append(contentsOf: engine.pause(&candidate, reason: .quietHours, now: now))
                } else {
                    reasonsToRemove.insert(.quietHours)
                }
            } else {
                reasonsToRemove.insert(.quietHours)
            }
            effects.append(contentsOf: engine.resume(&candidate, reasons: reasonsToRemove, now: now))
        } else if candidate.session.state == .active {
            effects.append(contentsOf: applyQuietHours(&candidate, now: now))
            effects.append(contentsOf: engine.advance(&candidate, now: now))
        }

        guard candidate != prev || !effects.isEmpty else {
            if candidate.session.state == .active {
                heartbeatStore.lastHeartbeat = now
                rescheduleWake(for: candidate, now: now)
            }
            return false
        }
        return commit(candidate, effects: effects, now: now)
    }

    private func applyQuietHours(_ state: inout EngineState, now: Date) -> [EngineEffect] {
        guard !state.session.state.isFinished else { return [] }
        if let qh = settings().quietHours, qh.isEnabled {
            if qh.contains(now, calendar: calendar) {
                return engine.pause(&state, reason: .quietHours, now: now)
            } else {
                return engine.resume(&state, reasons: [.quietHours], now: now)
            }
        } else {
            return engine.resume(&state, reasons: [.quietHours], now: now)
        }
    }

    private func commit(
        _ candidate: EngineState,
        effects: [EngineEffect],
        now: Date,
        updateHeartbeat: Bool = true
    ) -> Bool {
        do {
            try repository.save(candidate)
        } catch {
            lastError = .persistenceFailed(error.localizedDescription)
            return false
        }

        state = candidate
        lastError = nil
        applyEffects(compactedEffects(effects))
        if updateHeartbeat {
            heartbeatStore.lastHeartbeat = now
        }
        rescheduleWake(for: candidate, now: now)
        return true
    }

    private func applyEffects(_ effects: [EngineEffect]) {
        let silent = settings().silent
        for effect in effects {
            switch effect {
            case .scheduleNotification(let reminder):
                notifier.schedule(reminder, silent: silent)
            case .cancelNotification(let requestId):
                notifier.cancel(requestIds: [requestId])
            }
        }
    }

    private func compactedEffects(_ effects: [EngineEffect]) -> [EngineEffect] {
        var result: [EngineEffect] = []
        for effect in effects {
            if case .cancelNotification(let requestId) = effect,
               let idx = result.lastIndex(where: {
                   if case .scheduleNotification(let r) = $0 {
                       return r.notificationRequestId == requestId
                   }
                   return false
               }) {
                result.remove(at: idx)
            } else {
                result.append(effect)
            }
        }
        return result
    }

    private func rescheduleWake(for state: EngineState?, now: Date) {
        guard let state, !state.session.state.isFinished else {
            wake.scheduleWake(at: nil)
            return
        }

        let qhBoundary: Date?
        if let qh = settings().quietHours, qh.isEnabled {
            qhBoundary = qh.nextBoundary(after: now, calendar: calendar)
        } else {
            qhBoundary = nil
        }

        if state.session.state == .active {
            var candidates: [Date] = [now.addingTimeInterval(60)]
            if let engineWake = engine.nextWakeDate(state) {
                candidates.append(engineWake)
            }
            if let qhBoundary {
                candidates.append(qhBoundary)
            }
            wake.scheduleWake(at: candidates.min())
        } else if state.session.state == .paused && state.session.pauseReasons == [.quietHours] {
            wake.scheduleWake(at: qhBoundary)
        } else {
            wake.scheduleWake(at: nil)
        }
    }
}
