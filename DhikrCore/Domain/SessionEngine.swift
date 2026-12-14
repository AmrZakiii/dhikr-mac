import Foundation

public struct EngineConfig: Sendable {
    public var minInterval: TimeInterval
    public var frequentFloor: TimeInterval
    public var finalGrace: TimeInterval
    public var makeID: @Sendable () -> UUID

    public init(
        minInterval: TimeInterval = 120,
        frequentFloor: TimeInterval = 15,
        finalGrace: TimeInterval = 300,
        makeID: @escaping @Sendable () -> UUID = { UUID() }
    ) {
        self.minInterval = minInterval
        self.frequentFloor = frequentFloor
        self.finalGrace = finalGrace
        self.makeID = makeID
    }
}

public struct TargetEdit: Equatable, Hashable, Sendable {
    public var targetId: UUID?
    public var phraseId: UUID?
    public var phraseSnapshot: String
    public var targetCount: Int

    public init(
        targetId: UUID? = nil,
        phraseId: UUID? = nil,
        phraseSnapshot: String,
        targetCount: Int
    ) {
        self.targetId = targetId
        self.phraseId = phraseId
        self.phraseSnapshot = phraseSnapshot
        self.targetCount = targetCount
    }
}

public struct SessionEngine: Sendable {
    public static let maxTotalDurationSeconds: TimeInterval = 7 * 86_400
    public var config: EngineConfig

    public init(config: EngineConfig = EngineConfig()) {
        self.config = config
    }

    // MARK: - Derived helpers

    public func confirmed(for target: SessionTarget, in state: EngineState) -> Int {
        Scheduler.confirmed(target, events: state.events)
    }

    public func remaining(for target: SessionTarget, in state: EngineState) -> Int {
        Scheduler.remaining(target, events: state.events)
    }

    public func totalTarget(in state: EngineState) -> Int {
        state.session.targets.reduce(0) { $0 + $1.targetCount }
    }

    public func totalCompleted(in state: EngineState) -> Int {
        state.events.reduce(0) { $0 + $1.count }
    }

    public func remainingBatches(in state: EngineState) -> Int {
        Scheduler.remainingBatches(session: state.session, events: state.events)
    }

    public func remainingActive(in state: EngineState, now: Date) -> TimeInterval {
        guard state.session.state == .active else {
            return max(0, state.session.remainingActiveSeconds)
        }
        let anchor = state.session.lastActiveAt ?? now
        let elapsed = max(0, now.timeIntervalSince(anchor))
        return max(0, state.session.remainingActiveSeconds - elapsed)
    }

    public func projectedEnd(in state: EngineState, now: Date) -> Date? {
        guard state.session.state == .active else { return nil }
        return now.addingTimeInterval(remainingActive(in: state, now: now))
    }

    public func isOnTrack(in state: EngineState, now: Date) -> Bool {
        let batches = remainingBatches(in: state)
        let floor = state.session.allowFrequent ? config.frequentFloor : config.minInterval
        return remainingActive(in: state, now: now) >= TimeInterval(batches) * floor
    }

    public func nextWakeDate(_ state: EngineState) -> Date? {
        guard state.session.state == .active else { return nil }

        let deadline = activeDeadline(for: state.session)

        if let reminder = state.reminder, reminder.state.isLive {
            switch reminder.state {
            case .scheduled:
                return earliestDate(reminder.dueAt, deadline)
            case .snoozed:
                let wake = reminder.snoozedUntil ?? reminder.dueAt
                return earliestDate(wake, deadline)
            case .pending:
                // During final-batch grace, expiresAt supersedes deadline.
                if let expiresAt = reminder.expiresAt {
                    return expiresAt
                }
                return deadline
            default:
                break
            }
        }

        return deadline
    }

    // MARK: - Actions

    public func start(
        plan: Plan,
        presetId: UUID? = nil,
        now: Date,
        timeZone: TimeZone = .current,
        allowFrequent: Bool = false
    ) throws -> (EngineState, [EngineEffect]) {
        try PlanMath.validate(
            plan,
            allowFrequent: allowFrequent,
            minInterval: config.minInterval,
            frequentFloor: config.frequentFloor
        )

        let targets: [SessionTarget] = plan.entries
            .filter { $0.target > 0 }
            .enumerated()
            .map { index, entry in
                SessionTarget(
                    id: config.makeID(),
                    phraseId: entry.phraseId,
                    phraseSnapshot: entry.phraseSnapshot.trimmingCharacters(in: .whitespacesAndNewlines),
                    targetCount: entry.target,
                    sortOrder: index
                )
            }

        let session = Session(
            id: config.makeID(),
            presetId: presetId,
            startedAt: now,
            endedAt: nil,
            state: .active,
            totalDurationSeconds: plan.durationSeconds,
            remainingActiveSeconds: plan.durationSeconds,
            lastActiveAt: now,
            pauseReasons: [],
            rotationCursor: 0,
            planRevision: 0,
            timezoneId: timeZone.identifier,
            mode: plan.mode,
            batchSize: plan.batchSize,
            allowFrequent: allowFrequent,
            targets: targets
        )

        var state = EngineState(session: session, reminder: nil, events: [])
        let effects = scheduleNext(&state, now: now)
        return (state, effects)
    }

    public func advance(_ state: inout EngineState, now: Date) -> [EngineEffect] {
        var effects: [EngineEffect] = []

        while true {
            guard state.session.state == .active else { break }

            let deadline = activeDeadline(for: state.session) ?? now
            var changed = false

            // 1. Check completion early if no remaining batches.
            if remainingBatches(in: state) == 0 {
                if var live = state.reminder, live.state.isLive {
                    live.state = .canceled
                    live.handledAt = now
                    state.reminder = live
                    effects.append(.cancelNotification(requestId: live.notificationRequestId))
                }
                state.session.remainingActiveSeconds = remainingActive(in: state, now: now)
                state.session.lastActiveAt = nil
                state.session.state = .completed
                state.session.endedAt = now
                break
            }

            // 2. Scheduled or snoozed due -> pending (including late wakes past deadline).
            if var reminder = state.reminder, reminder.state.isLive {
                if reminder.state == .scheduled && now >= reminder.dueAt {
                    reminder.state = .pending
                    reminder.expiresAt = pendingExpiry(
                        from: reminder.dueAt,
                        plannedInterval: reminder.plannedInterval,
                        deadline: deadline
                    )
                    state.reminder = reminder
                    changed = true
                } else if reminder.state == .snoozed {
                    let snoozeDate = reminder.snoozedUntil ?? reminder.dueAt
                    if now >= snoozeDate {
                        reminder.state = .pending
                        reminder.expiresAt = pendingExpiry(
                            from: snoozeDate,
                            plannedInterval: reminder.plannedInterval,
                            deadline: deadline
                        )
                        state.reminder = reminder
                        changed = true
                    }
                }
            }

            // 3. Pending expired -> .expired + cancel + rotate cursor.
            if var reminder = state.reminder,
               reminder.state == .pending,
               let expiresAt = reminder.expiresAt,
               now >= expiresAt {
                reminder.state = .expired
                reminder.handledAt = now
                state.reminder = reminder
                effects.append(.cancelNotification(requestId: reminder.notificationRequestId))
                rotateCursor(for: reminder.targetId, in: &state)
                changed = true
            }

            // 4. Budget deadline reached.
            if now >= deadline {
                if let reminder = state.reminder,
                   reminder.state == .pending,
                   let expiresAt = reminder.expiresAt,
                   expiresAt > now {
                    // Waiting in final-batch grace window.
                    if !changed { break }
                    continue
                }

                if var reminder = state.reminder, reminder.state.isLive {
                    reminder.state = .expired
                    reminder.handledAt = now
                    state.reminder = reminder
                    effects.append(.cancelNotification(requestId: reminder.notificationRequestId))
                    rotateCursor(for: reminder.targetId, in: &state)
                }

                state.session.remainingActiveSeconds = 0
                state.session.lastActiveAt = nil
                state.session.state = remainingBatches(in: state) == 0 ? .completed : .timeExpired
                state.session.endedAt = now
                break
            }

            // 5. Schedule next if no live reminder and budget remains.
            if state.reminder?.state.isLive != true,
               remainingBatches(in: state) > 0,
               remainingActive(in: state, now: now) > 0 {
                let scheduledEffects = scheduleNext(&state, now: now)
                if !scheduledEffects.isEmpty {
                    effects.append(contentsOf: scheduledEffects)
                    changed = true
                }
            }

            if !changed { break }
        }

        return effects
    }

    public func confirm(
        _ state: inout EngineState,
        reminderId: UUID,
        generation: Int,
        now: Date,
        timeZone: TimeZone? = nil
    ) -> [EngineEffect] {
        guard state.session.state == .active else { return [] }
        guard var reminder = state.reminder,
              reminder.id == reminderId,
              reminder.generation == generation,
              reminder.state == .pending || reminder.state == .snoozed else {
            return []
        }

        if reminder.state == .pending {
            guard let expiresAt = reminder.expiresAt, now < expiresAt else { return [] }
        } else if reminder.state == .snoozed {
            if let deadline = activeDeadline(for: state.session), now >= deadline {
                return []
            }
        }

        guard !state.events.contains(where: { $0.reminderId == reminderId }) else {
            return []
        }

        guard let targetIndex = state.session.targets.firstIndex(where: { $0.id == reminder.targetId }) else {
            return []
        }

        let target = state.session.targets[targetIndex]
        let rem = Scheduler.remaining(target, events: state.events)
        let credited = min(reminder.count, rem)

        if credited > 0 {
            let resolvedTimeZoneId = (timeZone ?? TimeZone(identifier: state.session.timezoneId) ?? .current).identifier
            let event = CompletionEvent(
                id: config.makeID(),
                sessionId: state.session.id,
                targetId: target.id,
                phraseId: target.phraseId,
                phraseSnapshot: target.phraseSnapshot,
                count: credited,
                source: .notification,
                reminderId: reminder.id,
                generation: reminder.generation,
                createdAt: now,
                timezoneId: resolvedTimeZoneId
            )
            state.events.append(event)
        }

        reminder.state = .confirmed
        reminder.handledAt = now
        state.reminder = reminder

        var effects: [EngineEffect] = [.cancelNotification(requestId: reminder.notificationRequestId)]
        state.session.rotationCursor = Scheduler.rotatedCursor(
            after: targetIndex,
            targetCount: state.session.targets.count
        )
        effects.append(contentsOf: advance(&state, now: now))
        return effects
    }

    public func snooze(
        _ state: inout EngineState,
        reminderId: UUID,
        generation: Int,
        minutes: Int,
        now: Date
    ) -> [EngineEffect] {
        guard minutes > 0 else { return [] }
        guard state.session.state == .active else { return [] }
        guard var reminder = state.reminder,
              reminder.id == reminderId,
              reminder.generation == generation,
              reminder.state == .pending || reminder.state == .snoozed else {
            return []
        }

        if reminder.state == .pending {
            guard let expiresAt = reminder.expiresAt, now < expiresAt else { return [] }
        }
        if let deadline = activeDeadline(for: state.session), now >= deadline {
            return []
        }

        let oldRequestId = reminder.notificationRequestId
        reminder.generation += 1
        reminder.notificationRequestId = Reminder.requestId(reminder.id, reminder.generation)
        reminder.state = .snoozed
        let targetDate = now.addingTimeInterval(TimeInterval(minutes) * 60)
        reminder.snoozedUntil = targetDate
        reminder.dueAt = targetDate
        reminder.expiresAt = nil
        state.reminder = reminder

        return [
            .cancelNotification(requestId: oldRequestId),
            .scheduleNotification(reminder),
        ]
    }

    public func skip(
        _ state: inout EngineState,
        reminderId: UUID,
        generation: Int,
        now: Date
    ) -> [EngineEffect] {
        guard state.session.state == .active else { return [] }
        guard var reminder = state.reminder,
              reminder.id == reminderId,
              reminder.generation == generation,
              reminder.state.isLive else {
            return []
        }

        if reminder.state == .pending {
            guard let expiresAt = reminder.expiresAt, now < expiresAt else { return [] }
        } else if let deadline = activeDeadline(for: state.session), now >= deadline {
            return []
        }

        reminder.state = .skipped
        reminder.handledAt = now
        state.reminder = reminder

        var effects: [EngineEffect] = [.cancelNotification(requestId: reminder.notificationRequestId)]
        rotateCursor(for: reminder.targetId, in: &state)
        effects.append(contentsOf: advance(&state, now: now))
        return effects
    }

    public func logManual(
        _ state: inout EngineState,
        targetId: UUID,
        count: Int,
        now: Date,
        timeZone: TimeZone? = nil
    ) -> (credited: Int, effects: [EngineEffect]) {
        guard count >= 1 else { return (0, []) }
        guard state.session.state == .active || state.session.state == .paused else { return (0, []) }
        guard let target = state.session.targets.first(where: { $0.id == targetId }) else { return (0, []) }

        let oldRemaining = Scheduler.remaining(target, events: state.events)
        let credited = min(count, oldRemaining)
        guard credited > 0 else { return (0, []) }

        let resolvedTimeZoneId = (timeZone ?? TimeZone(identifier: state.session.timezoneId) ?? .current).identifier
        let event = CompletionEvent(
            id: config.makeID(),
            sessionId: state.session.id,
            targetId: target.id,
            phraseId: target.phraseId,
            phraseSnapshot: target.phraseSnapshot,
            count: credited,
            source: .manual,
            reminderId: nil,
            generation: nil,
            createdAt: now,
            timezoneId: resolvedTimeZoneId
        )
        state.events.append(event)

        let newRemaining = oldRemaining - credited
        var effects: [EngineEffect] = []
        var reissuedRequestId: String? = nil

        if var reminder = state.reminder, reminder.state.isLive, reminder.targetId == targetId {
            if newRemaining == 0 {
                reminder.state = .canceled
                reminder.handledAt = now
                state.reminder = reminder
                effects.append(.cancelNotification(requestId: reminder.notificationRequestId))
            } else if newRemaining < reminder.count {
                let oldRequestId = reminder.notificationRequestId
                reminder.generation += 1
                reminder.notificationRequestId = Reminder.requestId(reminder.id, reminder.generation)
                reminder.count = min(state.session.effectiveBatchSize, newRemaining)
                if reminder.state == .pending {
                    reminder.dueAt = now
                    let deadline = activeDeadline(for: state.session) ?? now
                    reminder.expiresAt = pendingExpiry(
                        from: now,
                        plannedInterval: reminder.plannedInterval,
                        deadline: deadline
                    )
                }
                state.reminder = reminder
                reissuedRequestId = reminder.notificationRequestId
                effects.append(.cancelNotification(requestId: oldRequestId))
                effects.append(.scheduleNotification(reminder))
            }
        }

        if state.session.state == .active {
            let advanceEffects = advance(&state, now: now)
            if let reqId = reissuedRequestId,
               advanceEffects.contains(.cancelNotification(requestId: reqId)) {
                // Avoid emitting a schedule+cancel pair for the same new requestId in one call.
                effects.removeAll { effect in
                    if case .scheduleNotification(let scheduled) = effect,
                       scheduled.notificationRequestId == reqId {
                        return true
                    }
                    return false
                }
                effects.append(contentsOf: advanceEffects.filter { $0 != .cancelNotification(requestId: reqId) })
            } else {
                effects.append(contentsOf: advanceEffects)
            }
        } else if state.session.state == .paused && remainingBatches(in: state) == 0 {
            state.session.state = .completed
            state.session.endedAt = now
            state.session.lastActiveAt = nil
        }

        return (credited, effects)
    }

    public func pause(
        _ state: inout EngineState,
        reason: PauseReason,
        now: Date
    ) -> [EngineEffect] {
        guard !state.session.state.isFinished else { return [] }
        state.session.pauseReasons.insert(reason)

        guard state.session.state == .active else { return [] }

        state.session.remainingActiveSeconds = remainingActive(in: state, now: now)
        state.session.lastActiveAt = nil
        state.session.state = .paused

        var effects: [EngineEffect] = []
        if var reminder = state.reminder, reminder.state.isLive {
            reminder.state = .canceled
            reminder.handledAt = now
            state.reminder = reminder
            effects.append(.cancelNotification(requestId: reminder.notificationRequestId))
        }
        return effects
    }

    public func resume(
        _ state: inout EngineState,
        reasons: Set<PauseReason>,
        now: Date
    ) -> [EngineEffect] {
        guard state.session.state == .paused else { return [] }
        state.session.pauseReasons.subtract(reasons)
        guard state.session.pauseReasons.isEmpty else { return [] }

        state.session.state = .active
        state.session.lastActiveAt = now
        return advance(&state, now: now)
    }

    public func end(_ state: inout EngineState, now: Date) -> [EngineEffect] {
        guard state.session.state == .active || state.session.state == .paused else { return [] }

        state.session.remainingActiveSeconds = remainingActive(in: state, now: now)
        state.session.lastActiveAt = nil
        state.session.state = .ended
        state.session.endedAt = now

        var effects: [EngineEffect] = []
        if var reminder = state.reminder, reminder.state.isLive {
            reminder.state = .canceled
            reminder.handledAt = now
            state.reminder = reminder
            effects.append(.cancelNotification(requestId: reminder.notificationRequestId))
        }
        return effects
    }

    public func extend(
        _ state: inout EngineState,
        by seconds: TimeInterval,
        now: Date
    ) -> [EngineEffect] {
        guard seconds.isFinite && seconds > 0 else { return [] }
        guard state.session.state == .active
            || state.session.state == .paused
            || state.session.state == .timeExpired else {
            return []
        }
        guard remainingBatches(in: state) > 0 else { return [] }

        let headroom = max(0, Self.maxTotalDurationSeconds - state.session.totalDurationSeconds)
        let allowed = min(seconds, headroom)
        guard allowed > 0 else { return [] }

        switch state.session.state {
        case .active:
            state.session.remainingActiveSeconds = remainingActive(in: state, now: now) + allowed
            state.session.totalDurationSeconds += allowed
            state.session.lastActiveAt = now
            return advance(&state, now: now)

        case .paused:
            state.session.remainingActiveSeconds += allowed
            state.session.totalDurationSeconds += allowed
            return []

        case .timeExpired:
            state.session.totalDurationSeconds += allowed
            state.session.remainingActiveSeconds = max(0, state.session.remainingActiveSeconds) + allowed
            state.session.state = .active
            state.session.endedAt = nil
            state.session.lastActiveAt = now
            return advance(&state, now: now)

        case .completed, .ended:
            return []
        }
    }

    public func editPlan(
        _ state: inout EngineState,
        edits: [TargetEdit],
        durationSeconds: TimeInterval? = nil,
        batchSize: Int? = nil,
        mode: ReminderMode? = nil,
        now: Date
    ) throws -> [EngineEffect] {
        guard state.session.state == .active || state.session.state == .paused else { return [] }

        if let durationSeconds {
            guard durationSeconds.isFinite
                && durationSeconds >= PlanMath.minDurationSeconds
                && durationSeconds <= PlanMath.maxDurationSeconds else {
                throw PlanError.invalidDuration
            }
        }

        let newMode = mode ?? state.session.mode
        let newBatchSize = batchSize ?? state.session.batchSize
        let effectiveBatch = newMode == .single ? 1 : newBatchSize
        // Cap batchSize at PlanMath.maxBatchSize (10_000) to avoid overflow.
        if effectiveBatch < PlanMath.minBatchSize || effectiveBatch > PlanMath.maxBatchSize {
            throw PlanError.invalidBatchSize
        }

        // Deduplicate repeated non-nil targetIds, silently keeping only the FIRST edit.
        var seenEditTargetIds: Set<UUID> = []
        let dedupedEdits = edits.filter { edit in
            guard let tid = edit.targetId else { return true }
            return seenEditTargetIds.insert(tid).inserted
        }

        let existingById = Dictionary(uniqueKeysWithValues: state.session.targets.map { ($0.id, $0) })
        var keptExistingIds: Set<UUID> = []
        var assembledTargets: [SessionTarget] = []

        // Targets > PlanMath.maxTargetCount (100_000) are rejected with existing `.negativeTarget`
        // (no new PlanError cases allowed).
        for edit in dedupedEdits {
            if edit.targetCount < 0 || edit.targetCount > PlanMath.maxTargetCount {
                throw PlanError.negativeTarget
            }
            if let tid = edit.targetId, let existing = existingById[tid] {
                let conf = Scheduler.confirmed(existing, events: state.events)
                if edit.targetCount < conf {
                    throw PlanError.targetBelowConfirmed(existing.id)
                }
                keptExistingIds.insert(existing.id)
                if edit.targetCount > 0 {
                    assembledTargets.append(
                        SessionTarget(
                            id: existing.id,
                            phraseId: existing.phraseId,
                            phraseSnapshot: existing.phraseSnapshot,
                            targetCount: edit.targetCount,
                            sortOrder: assembledTargets.count
                        )
                    )
                }
            } else if edit.targetCount > 0 {
                let trimmed = edit.phraseSnapshot.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    throw PlanError.emptyPhrase
                }
                assembledTargets.append(
                    SessionTarget(
                        id: edit.targetId ?? config.makeID(),
                        phraseId: edit.phraseId,
                        phraseSnapshot: trimmed,
                        targetCount: edit.targetCount,
                        sortOrder: assembledTargets.count
                    )
                )
            }
        }

        guard dedupedEdits.contains(where: { $0.targetCount > 0 }) else {
            throw PlanError.noPositiveTarget
        }

        // Preserve unmentioned existing targets that already have confirmed progress.
        for existing in state.session.targets where !keptExistingIds.contains(existing.id) {
            let conf = Scheduler.confirmed(existing, events: state.events)
            if conf > 0 {
                assembledTargets.append(
                    SessionTarget(
                        id: existing.id,
                        phraseId: existing.phraseId,
                        phraseSnapshot: existing.phraseSnapshot,
                        targetCount: conf,
                        sortOrder: assembledTargets.count
                    )
                )
            }
        }

        let currentRemaining = remainingActive(in: state, now: now)
        if let durationSeconds {
            let activeUsed = state.session.totalDurationSeconds - currentRemaining
            state.session.totalDurationSeconds = durationSeconds
            state.session.remainingActiveSeconds = max(0, durationSeconds - activeUsed)
        } else {
            state.session.remainingActiveSeconds = currentRemaining
        }
        state.session.lastActiveAt = state.session.state == .active ? now : nil

        state.session.mode = newMode
        state.session.batchSize = newBatchSize
        state.session.targets = assembledTargets
        state.session.planRevision += 1
        state.session.rotationCursor = 0

        var effects: [EngineEffect] = []
        if var reminder = state.reminder, reminder.state.isLive {
            reminder.state = .canceled
            reminder.handledAt = now
            state.reminder = reminder
            effects.append(.cancelNotification(requestId: reminder.notificationRequestId))
        }

        if state.session.state == .active {
            effects.append(contentsOf: advance(&state, now: now))
        } else if state.session.state == .paused && remainingBatches(in: state) == 0 {
            state.session.state = .completed
            state.session.endedAt = now
            state.session.lastActiveAt = nil
        }

        return effects
    }

    public static func manualEventOutsideSession(
        phrase: Phrase,
        count: Int,
        now: Date,
        timeZone: TimeZone = .current,
        id: UUID = UUID()
    ) -> CompletionEvent {
        CompletionEvent(
            id: id,
            sessionId: nil,
            targetId: nil,
            phraseId: phrase.id,
            phraseSnapshot: phrase.textAr,
            count: max(0, count),
            source: .manual,
            reminderId: nil,
            generation: nil,
            createdAt: now,
            timezoneId: timeZone.identifier
        )
    }

    // MARK: - Private helpers

    private func scheduleNext(_ state: inout EngineState, now: Date) -> [EngineEffect] {
        guard state.session.state == .active else { return [] }
        guard state.reminder?.state.isLive != true else { return [] }

        let batches = Scheduler.remainingBatches(session: state.session, events: state.events)
        let remActive = remainingActive(in: state, now: now)
        guard batches > 0, remActive > 0,
              let next = Scheduler.nextBatch(session: state.session, events: state.events) else {
            return []
        }

        let target = state.session.targets[next.targetIndex]
        let interval = remActive / TimeInterval(batches)
        let floor = state.session.allowFrequent ? config.frequentFloor : config.minInterval
        let planned = max(interval, floor)
        let dueAt = now.addingTimeInterval(planned)

        let reminder = Reminder(
            id: config.makeID(),
            sessionId: state.session.id,
            targetId: target.id,
            phraseSnapshot: target.phraseSnapshot,
            count: next.count,
            dueAt: dueAt,
            expiresAt: nil,
            state: .scheduled,
            generation: 0,
            snoozedUntil: nil,
            handledAt: nil,
            plannedInterval: planned
        )
        state.reminder = reminder
        return [.scheduleNotification(reminder)]
    }

    private func pendingExpiry(
        from triggerDate: Date,
        plannedInterval: TimeInterval,
        deadline: Date
    ) -> Date {
        let window = max(config.minInterval, plannedInterval)
        let normalExpiry = triggerDate.addingTimeInterval(window)
        if normalExpiry <= deadline {
            return normalExpiry
        }
        let graceCap = max(triggerDate, deadline).addingTimeInterval(config.finalGrace)
        return min(normalExpiry, graceCap)
    }

    private func activeDeadline(for session: Session) -> Date? {
        guard session.state == .active, let anchor = session.lastActiveAt else { return nil }
        return anchor.addingTimeInterval(session.remainingActiveSeconds)
    }

    private func rotateCursor(for targetId: UUID, in state: inout EngineState) {
        guard let idx = state.session.targets.firstIndex(where: { $0.id == targetId }) else { return }
        state.session.rotationCursor = Scheduler.rotatedCursor(
            after: idx,
            targetCount: state.session.targets.count
        )
    }

    private func earliestDate(_ a: Date, _ b: Date?) -> Date {
        guard let b else { return a }
        return a < b ? a : b
    }
}
