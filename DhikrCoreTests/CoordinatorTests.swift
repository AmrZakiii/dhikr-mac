import XCTest
@testable import DhikrCore

private final class FakeClock: Clock {
    var current: Date
    init(_ now: Date) { self.current = now }
    func now() -> Date { current }
    func advance(by seconds: TimeInterval) {
        current = current.addingTimeInterval(seconds)
    }
}

private final class FakeNotifier: NotificationScheduling {
    struct ScheduledCall: Equatable {
        let reminder: Reminder
        let silent: Bool
    }
    var scheduled: [ScheduledCall] = []
    var canceled: [[String]] = []

    var scheduledIds: [String] { scheduled.map(\.reminder.notificationRequestId) }
    var canceledIds: [String] { canceled.flatMap { $0 } }

    func schedule(_ reminder: Reminder, silent: Bool) {
        scheduled.append(ScheduledCall(reminder: reminder, silent: silent))
    }

    func cancel(requestIds: [String]) {
        canceled.append(requestIds)
    }

    func reset() {
        scheduled.removeAll()
        canceled.removeAll()
    }
}

private final class FakeWake: WakeScheduling {
    var scheduledDates: [Date?] = []
    var lastDate: Date? { scheduledDates.last ?? nil }

    func scheduleWake(at date: Date?) {
        scheduledDates.append(date)
    }
}

private final class FakeHeartbeat: HeartbeatStore {
    var lastHeartbeat: Date?
    var cleanShutdown: Bool = false
}

final class CoordinatorTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func utcCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }

    private func makeSUT(
        now: Date? = nil,
        repo: InMemoryRepository = InMemoryRepository(),
        settings: CoordinatorSettings = CoordinatorSettings(),
        heartbeat: FakeHeartbeat = FakeHeartbeat(),
        calendar: Calendar? = nil
    ) -> (
        coordinator: SessionCoordinator,
        clock: FakeClock,
        notifier: FakeNotifier,
        wake: FakeWake,
        repo: InMemoryRepository,
        heartbeat: FakeHeartbeat,
        updateSettings: (CoordinatorSettings) -> Void
    ) {
        let clock = FakeClock(now ?? t0)
        let notifier = FakeNotifier()
        let wake = FakeWake()
        var currentSettings = settings
        let cal = calendar ?? utcCalendar()
        let coordinator = MainActor.assumeIsolated {
            SessionCoordinator(
                engine: SessionEngine(),
                repository: repo,
                notifier: notifier,
                wake: wake,
                clock: clock,
                settings: { currentSettings },
                heartbeatStore: heartbeat,
                calendar: cal
            )
        }
        return (coordinator, clock, notifier, wake, repo, heartbeat, { currentSettings = $0 })
    }

    private func simplePlan(target: Int = 10, duration: TimeInterval = 600, batchSize: Int = 5) -> Plan {
        Plan(
            entries: [PlanEntry(phraseId: nil, phraseSnapshot: "سُبْحَانَ اللَّهِ", target: target)],
            durationSeconds: duration,
            batchSize: batchSize,
            mode: .grouped
        )
    }

    func testHappyPathStartWakeConfirmToCompletionAndNotifierCalls() throws {
        let sut = makeSUT()
        try MainActor.assumeIsolated {
            try sut.coordinator.start(plan: simplePlan(target: 10, duration: 600, batchSize: 5))
            let first = try XCTUnwrap(sut.coordinator.state?.reminder)
            XCTAssertEqual(first.state, .scheduled)
            XCTAssertEqual(first.dueAt.timeIntervalSince(t0), 300, accuracy: 0.001)
            XCTAssertEqual(sut.notifier.scheduledIds, [first.notificationRequestId])
            XCTAssertEqual(sut.wake.lastDate, t0.addingTimeInterval(60))

            // Wake at first due date -> becomes pending
            sut.clock.advance(by: 300)
            sut.coordinator.handleWake()
            XCTAssertEqual(sut.coordinator.state?.reminder?.state, .pending)

            // Confirm first batch by requestId -> cancels old, schedules second
            XCTAssertTrue(sut.coordinator.confirm(requestId: first.notificationRequestId))
            XCTAssertTrue(sut.notifier.canceledIds.contains(first.notificationRequestId))
            let second = try XCTUnwrap(sut.coordinator.state?.reminder)
            XCTAssertTrue(second.id != first.id)
            XCTAssertEqual(sut.notifier.scheduledIds.last, second.notificationRequestId)
            XCTAssertEqual(sut.coordinator.engine.totalCompleted(in: sut.coordinator.state!), 5)

            // Wake at second due date and confirmCurrent -> completes session
            sut.clock.current = second.dueAt
            sut.coordinator.handleWake()
            XCTAssertTrue(sut.coordinator.confirmCurrent())
            XCTAssertEqual(sut.coordinator.state?.session.state, .completed)
            XCTAssertEqual(sut.coordinator.engine.totalCompleted(in: sut.coordinator.state!), 10)
            XCTAssertNil(sut.coordinator.nextReminderDate)
            XCTAssertNil(sut.wake.lastDate)
        }
    }

    func testDuplicateConfirmAndStaleGenerationAreNoOps() throws {
        let sut = makeSUT()
        try MainActor.assumeIsolated {
            try sut.coordinator.start(plan: simplePlan(target: 15, duration: 900, batchSize: 5))
            let first = try XCTUnwrap(sut.coordinator.state?.reminder)

            sut.clock.current = first.dueAt
            sut.coordinator.handleWake()

            // Snooze once so generation bumps from 0 -> 1
            XCTAssertTrue(sut.coordinator.snooze(requestId: first.notificationRequestId, minutes: 2))
            let snoozed = try XCTUnwrap(sut.coordinator.state?.reminder)
            XCTAssertEqual(snoozed.generation, 1)

            let scheduledBefore = sut.notifier.scheduled.count
            let canceledBefore = sut.notifier.canceled.count

            // Stale generation #0 confirm must be a no-op
            XCTAssertFalse(sut.coordinator.confirm(requestId: first.notificationRequestId))
            XCTAssertEqual(sut.coordinator.state?.events.count, 0)
            XCTAssertEqual(sut.notifier.scheduled.count, scheduledBefore)
            XCTAssertEqual(sut.notifier.canceled.count, canceledBefore)

            // Confirm current generation #1
            XCTAssertTrue(sut.coordinator.confirm(requestId: snoozed.notificationRequestId))
            XCTAssertEqual(sut.coordinator.state?.events.count, 1)

            let scheduledAfterConfirm = sut.notifier.scheduled.count
            let canceledAfterConfirm = sut.notifier.canceled.count

            // Duplicate confirm of #1 must be a no-op
            XCTAssertFalse(sut.coordinator.confirm(requestId: snoozed.notificationRequestId))
            XCTAssertEqual(sut.coordinator.state?.events.count, 1)
            XCTAssertEqual(sut.notifier.scheduled.count, scheduledAfterConfirm)
            XCTAssertEqual(sut.notifier.canceled.count, canceledAfterConfirm)
        }
    }

    func testSnoozeUsesSettingsMinutesByDefault() throws {
        let sut = makeSUT(settings: CoordinatorSettings(silent: true, snoozeMinutes: 15, autoPause: true, quietHours: nil))
        try MainActor.assumeIsolated {
            try sut.coordinator.start(plan: simplePlan(target: 10, duration: 1800, batchSize: 5))
            let first = try XCTUnwrap(sut.coordinator.state?.reminder)
            XCTAssertEqual(sut.notifier.scheduled.last?.silent, true)

            sut.clock.current = first.dueAt
            sut.coordinator.handleWake()

            XCTAssertTrue(sut.coordinator.snoozeCurrent())
            let snoozed = try XCTUnwrap(sut.coordinator.state?.reminder)
            XCTAssertEqual(snoozed.state, .snoozed)
            XCTAssertEqual(snoozed.generation, 1)
            XCTAssertEqual(snoozed.dueAt.timeIntervalSince(first.dueAt), 15 * 60, accuracy: 0.001)
            XCTAssertTrue(sut.notifier.canceledIds.contains(first.notificationRequestId))
            XCTAssertEqual(sut.notifier.scheduled.last?.reminder.notificationRequestId, snoozed.notificationRequestId)
            XCTAssertEqual(sut.notifier.scheduled.last?.silent, true)
        }
    }

    func testPersistenceFailureKeepsOldStateSetsLastErrorAndAppliesNoEffects() throws {
        let sut = makeSUT()
        try MainActor.assumeIsolated {
            // 1. Start fails on save
            sut.repo.failNextSave = true
            XCTAssertThrowsError(try sut.coordinator.start(plan: simplePlan())) { error in
                XCTAssertEqual(error as? CoordinatorError, .persistenceFailed(RepositoryError.simulatedFailure.localizedDescription))
            }
            XCTAssertNil(sut.coordinator.state)
            XCTAssertEqual(sut.notifier.scheduled.count, 0)
            XCTAssertEqual(sut.notifier.canceled.count, 0)
            XCTAssertNotNil(sut.coordinator.lastError)

            // 2. Successful start, then fail on confirm
            try sut.coordinator.start(plan: simplePlan(target: 10, duration: 600, batchSize: 5))
            let r1 = try XCTUnwrap(sut.coordinator.state?.reminder)
            sut.clock.current = r1.dueAt
            sut.coordinator.handleWake()
            let savedBefore = try XCTUnwrap(sut.coordinator.state)
            let schedBefore = sut.notifier.scheduled.count
            let cancelBefore = sut.notifier.canceled.count

            sut.repo.failNextSave = true
            XCTAssertFalse(sut.coordinator.confirm(requestId: r1.notificationRequestId))
            XCTAssertEqual(sut.coordinator.state, savedBefore)
            XCTAssertEqual(sut.notifier.scheduled.count, schedBefore)
            XCTAssertEqual(sut.notifier.canceled.count, cancelBefore)
            XCTAssertEqual(sut.coordinator.lastError, .persistenceFailed(RepositoryError.simulatedFailure.localizedDescription))

            // 3. Standalone log failure does not bump version
            let versionBefore = sut.coordinator.standaloneEventsVersion
            let phrase = try XCTUnwrap(try sut.repo.loadPhrases().first)
            sut.repo.failNextSave = true
            XCTAssertFalse(sut.coordinator.logStandalone(phrase: phrase, count: 3))
            XCTAssertEqual(sut.coordinator.standaloneEventsVersion, versionBefore)
            XCTAssertNotNil(sut.coordinator.lastError)
        }
    }

    func testLaunchWithActiveSessionPausesAtLastHeartbeatWithoutConsumingDowntime() throws {
        let repo = InMemoryRepository()
        let hb = FakeHeartbeat()
        let sut1 = makeSUT(now: t0, repo: repo, heartbeat: hb)

        var firstReqId = ""
        try MainActor.assumeIsolated {
            try sut1.coordinator.start(plan: simplePlan(target: 10, duration: 600, batchSize: 5))
            firstReqId = try XCTUnwrap(sut1.coordinator.state?.reminder?.notificationRequestId)
            // Heartbeat at t0 + 40
            sut1.clock.advance(by: 40)
            sut1.coordinator.handleWake()
            XCTAssertEqual(hb.lastHeartbeat, t0.addingTimeInterval(40))
        }

        // Crash and relaunch 2 hours later at t0 + 7200
        let sut2 = makeSUT(now: t0.addingTimeInterval(7200), repo: repo, heartbeat: hb)
        MainActor.assumeIsolated {
            sut2.coordinator.launch()
            let restored = sut2.coordinator.state
            XCTAssertEqual(restored?.session.state, .paused)
            XCTAssertEqual(restored?.session.pauseReasons, [.launchRecovery])
            // Anchored at lastHeartbeat (t0 + 40), so remaining = 600 - 40 = 560
            XCTAssertEqual(restored?.session.remainingActiveSeconds ?? -1, 560, accuracy: 0.001)
            XCTAssertTrue(sut2.notifier.scheduled.isEmpty)
            XCTAssertTrue(sut2.notifier.canceledIds.contains(firstReqId))
            XCTAssertNil(sut2.wake.lastDate)
        }
    }

    func testPrepareForQuitThenLaunchAndResumeByUserHasNoBurst() throws {
        let repo = InMemoryRepository()
        let hb = FakeHeartbeat()
        let sut1 = makeSUT(now: t0, repo: repo, heartbeat: hb)

        try MainActor.assumeIsolated {
            try sut1.coordinator.start(plan: simplePlan(target: 10, duration: 600, batchSize: 5))
            sut1.clock.advance(by: 100)
            sut1.coordinator.prepareForQuit()
            XCTAssertEqual(sut1.coordinator.state?.session.state, .paused)
            XCTAssertEqual(sut1.coordinator.state?.session.pauseReasons, [.launchRecovery])
            XCTAssertTrue(hb.cleanShutdown)
            XCTAssertNil(sut1.wake.lastDate)
        }

        let relaunchTime = t0.addingTimeInterval(3600)
        let sut2 = makeSUT(now: relaunchTime, repo: repo, heartbeat: hb)
        MainActor.assumeIsolated {
            sut2.coordinator.launch()
            XCTAssertFalse(hb.cleanShutdown)
            XCTAssertEqual(sut2.coordinator.state?.session.state, .paused)
            XCTAssertEqual(sut2.coordinator.state?.session.pauseReasons, [.launchRecovery])
            XCTAssertEqual(sut2.coordinator.state?.session.remainingActiveSeconds ?? -1, 500, accuracy: 0.001)
            XCTAssertTrue(sut2.notifier.scheduled.isEmpty)

            // User resumes at relaunchTime + 10 -> active, next due = now + 500/2 = now + 250 (no burst)
            sut2.clock.advance(by: 10)
            let resumeTime = sut2.clock.now()
            XCTAssertTrue(sut2.coordinator.resumeByUser(notificationsAuthorized: true))
            XCTAssertEqual(sut2.coordinator.state?.session.state, .active)
            let next = sut2.coordinator.state?.reminder
            XCTAssertEqual(next?.state, .scheduled)
            XCTAssertEqual(next?.dueAt.timeIntervalSince(resumeTime) ?? -1, 250, accuracy: 0.001)
        }
    }

    func testSleepAndSessionInactiveRespectAutoPauseAndResumeByUserDoesNotClearSleep() throws {
        let sut = makeSUT(settings: CoordinatorSettings(silent: false, snoozeMinutes: 5, autoPause: true, quietHours: nil))
        try MainActor.assumeIsolated {
            try sut.coordinator.start(plan: simplePlan(target: 10, duration: 600, batchSize: 5))

            // Sleep pauses
            sut.clock.advance(by: 10)
            sut.coordinator.systemWillSleep()
            XCTAssertEqual(sut.coordinator.state?.session.state, .paused)
            XCTAssertEqual(sut.coordinator.state?.session.pauseReasons, [.sleep])

            // resumeByUser does NOT clear .sleep
            XCTAssertFalse(sut.coordinator.resumeByUser(notificationsAuthorized: true))
            XCTAssertEqual(sut.coordinator.state?.session.state, .paused)
            XCTAssertEqual(sut.coordinator.state?.session.pauseReasons, [.sleep])

            // systemDidWake clears .sleep
            sut.clock.advance(by: 100)
            sut.coordinator.systemDidWake()
            XCTAssertEqual(sut.coordinator.state?.session.state, .active)

            // Session inactive pauses and active resumes
            sut.coordinator.sessionResignedActive()
            XCTAssertEqual(sut.coordinator.state?.session.pauseReasons, [.inactive])
            sut.coordinator.sessionBecameActive()
            XCTAssertEqual(sut.coordinator.state?.session.state, .active)

            // When autoPause == false, sleep/inactive hooks are ignored
            sut.updateSettings(CoordinatorSettings(silent: false, snoozeMinutes: 5, autoPause: false, quietHours: nil))
            sut.coordinator.systemWillSleep()
            XCTAssertEqual(sut.coordinator.state?.session.state, .active)
            sut.coordinator.sessionResignedActive()
            XCTAssertEqual(sut.coordinator.state?.session.state, .active)
        }
    }

    func testPermissionDeniedPausesAndRegrantDoesNotAutoResume() throws {
        let sut = makeSUT()
        try MainActor.assumeIsolated {
            try sut.coordinator.start(plan: simplePlan(target: 10, duration: 600, batchSize: 5))
            sut.coordinator.notificationAuthorizationChanged(false)
            XCTAssertEqual(sut.coordinator.state?.session.state, .paused)
            XCTAssertEqual(sut.coordinator.state?.session.pauseReasons, [.permissionDenied])

            // Regrant must NOT auto-resume
            sut.coordinator.notificationAuthorizationChanged(true)
            XCTAssertEqual(sut.coordinator.state?.session.state, .paused)
            XCTAssertEqual(sut.coordinator.state?.session.pauseReasons, [.permissionDenied])

            // resumeByUser(authorized: false) still blocked
            XCTAssertFalse(sut.coordinator.resumeByUser(notificationsAuthorized: false))
            XCTAssertEqual(sut.coordinator.state?.session.state, .paused)

            // resumeByUser(authorized: true) clears .permissionDenied and resumes
            XCTAssertTrue(sut.coordinator.resumeByUser(notificationsAuthorized: true))
            XCTAssertEqual(sut.coordinator.state?.session.state, .active)
        }
    }

    func testQuietHoursMidnightWrapPauseResumeAndPreservesManualPause() throws {
        // Quiet hours 22:00 - 07:00 UTC
        let qh = QuietHours(startMinutes: 22 * 60, endMinutes: 7 * 60)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let start2130 = cal.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: 21, minute: 30))!
        let at2200 = cal.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: 22, minute: 0))!
        let at2300 = cal.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: 23, minute: 0))!
        let at0700 = cal.date(from: DateComponents(year: 2026, month: 6, day: 2, hour: 7, minute: 0))!

        let sut = makeSUT(
            now: start2130,
            settings: CoordinatorSettings(silent: false, snoozeMinutes: 5, autoPause: true, quietHours: qh),
            calendar: cal
        )

        try MainActor.assumeIsolated {
            try sut.coordinator.start(plan: simplePlan(target: 10, duration: 3600, batchSize: 5))
            // Wake should be min(now+60, engineWake, 22:00) = start2130 + 60
            XCTAssertEqual(sut.wake.lastDate, start2130.addingTimeInterval(60))

            // Enter quiet hours at 22:00
            sut.clock.current = at2200
            sut.coordinator.handleWake()
            XCTAssertEqual(sut.coordinator.state?.session.state, .paused)
            XCTAssertEqual(sut.coordinator.state?.session.pauseReasons, [.quietHours])
            // Wake scheduled at 07:00 exit boundary
            XCTAssertEqual(sut.wake.lastDate, at0700)

            // User also pauses manually at 23:00
            sut.clock.current = at2300
            XCTAssertTrue(sut.coordinator.pauseByUser())
            XCTAssertEqual(sut.coordinator.state?.session.pauseReasons, [.quietHours, .manual])

            // At 07:00 quiet hours ends: .quietHours is removed, .manual remains
            sut.clock.current = at0700
            sut.coordinator.handleWake()
            XCTAssertEqual(sut.coordinator.state?.session.state, .paused)
            XCTAssertEqual(sut.coordinator.state?.session.pauseReasons, [.manual])

            // User resumes -> now active
            XCTAssertTrue(sut.coordinator.resumeByUser(notificationsAuthorized: true))
            XCTAssertEqual(sut.coordinator.state?.session.state, .active)

            // Changing quiet hours via refreshQuietHours pauses immediately if now inside
            let currentHour = cal.component(.hour, from: sut.clock.now())
            sut.updateSettings(CoordinatorSettings(
                silent: false, snoozeMinutes: 5, autoPause: true,
                quietHours: QuietHours(startMinutes: currentHour * 60, endMinutes: (currentHour + 2) * 60)
            ))
            sut.coordinator.refreshQuietHours()
            XCTAssertEqual(sut.coordinator.state?.session.state, .paused)
            XCTAssertEqual(sut.coordinator.state?.session.pauseReasons, [.quietHours])
        }
    }

    func testReconcileCancelsOrphanIdsAndKeepsLiveId() throws {
        let sut = makeSUT()
        try MainActor.assumeIsolated {
            try sut.coordinator.start(plan: simplePlan())
            let liveId = try XCTUnwrap(sut.coordinator.state?.reminder?.notificationRequestId)
            sut.coordinator.reconcile(liveRequestIds: [liveId, "orphan-1", "orphan-2"])
            XCTAssertEqual(sut.notifier.canceledIds, ["orphan-1", "orphan-2"])

            sut.notifier.reset()
            sut.coordinator.pauseByUser()
            sut.coordinator.reconcile(liveRequestIds: [liveId, "orphan-3"])
            XCTAssertEqual(Set(sut.notifier.canceledIds), Set([liveId, "orphan-3"]))
        }
    }

    func testStartRefusedWhileUnfinishedSessionExists() throws {
        let sut = makeSUT()
        try MainActor.assumeIsolated {
            try sut.coordinator.start(plan: simplePlan())
            XCTAssertThrowsError(try sut.coordinator.start(plan: simplePlan())) { error in
                XCTAssertEqual(error as? CoordinatorError, .sessionAlreadyActive)
            }
            XCTAssertEqual(sut.coordinator.lastError, .sessionAlreadyActive)

            // Ending allows starting a new session
            XCTAssertTrue(sut.coordinator.end())
            XCTAssertNoThrow(try sut.coordinator.start(plan: simplePlan()))
        }
    }

    func testStandaloneAndManualLoggingAndRoutineSession() throws {
        let sut = makeSUT()
        try MainActor.assumeIsolated {
            let phrases = try sut.repo.loadPhrases()
            let presets = try sut.repo.loadPresets()
            let morning = try XCTUnwrap(presets.first { $0.name == "morning" })

            // Standalone outside session
            XCTAssertTrue(sut.coordinator.logStandalone(phrase: phrases[0], count: 10))
            XCTAssertEqual(sut.coordinator.standaloneEventsVersion, 1)
            let events = try sut.repo.allEvents()
            XCTAssertEqual(events.count, 1)
            XCTAssertNil(events[0].sessionId)
            XCTAssertEqual(events[0].count, 10)

            // Routine evaluation & startRoutineSession
            let cal = utcCalendar()
            let comps = cal.dateComponents([.hour, .minute], from: sut.clock.now())
            let startMins = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
            let routine = Routine(presetId: morning.id, localStartMinutes: startMins, enabled: true)
            try sut.repo.saveRoutine(routine)

            let todayKey = RoutineEvaluator.dateKey(for: sut.clock.now(), calendar: cal)
            XCTAssertEqual(sut.coordinator.evaluateRoutine(calendar: cal), .startNow(dateKey: todayKey))

            try sut.coordinator.startRoutineSession(presetId: morning.id)
            XCTAssertEqual(sut.coordinator.state?.session.presetId, morning.id)
            XCTAssertEqual(try sut.repo.loadRoutine()?.lastRunLocalDateKey, todayKey)
            XCTAssertEqual(sut.coordinator.evaluateRoutine(calendar: cal), .none)

            // Manual logging inside active session
            let targetId = try XCTUnwrap(sut.coordinator.state?.session.targets.first?.id)
            let credited = sut.coordinator.logManual(targetId: targetId, count: 7)
            XCTAssertEqual(credited, 7)
            XCTAssertEqual(sut.coordinator.engine.totalCompleted(in: sut.coordinator.state!), 7)
        }
    }

    func testExtendEditPlanAndSkipCurrent() throws {
        let sut = makeSUT()
        try MainActor.assumeIsolated {
            try sut.coordinator.start(plan: simplePlan(target: 10, duration: 600, batchSize: 5))
            let r1 = try XCTUnwrap(sut.coordinator.state?.reminder)
            sut.clock.current = r1.dueAt
            sut.coordinator.handleWake()

            XCTAssertTrue(sut.coordinator.skipCurrent())
            let r2 = try XCTUnwrap(sut.coordinator.state?.reminder)
            XCTAssertTrue(r2.id != r1.id)
            XCTAssertTrue(sut.notifier.canceledIds.contains(r1.notificationRequestId))

            XCTAssertTrue(sut.coordinator.extend(bySeconds: 300))
            XCTAssertEqual(sut.coordinator.state?.session.totalDurationSeconds, 900)

            let existingTarget = try XCTUnwrap(sut.coordinator.state?.session.targets.first)
            try sut.coordinator.editPlan(
                edits: [TargetEdit(targetId: existingTarget.id, phraseId: existingTarget.phraseId, phraseSnapshot: existingTarget.phraseSnapshot, targetCount: 15)],
                durationSeconds: 1200,
                batchSize: 5,
                mode: .grouped
            )
            XCTAssertEqual(sut.coordinator.state?.session.planRevision, 1)
            XCTAssertEqual(sut.coordinator.state?.session.targets.first?.targetCount, 15)

            // Failed editPlan keeps old state, applies no effects, sets lastError
            let stateBeforeEditFail = sut.coordinator.state
            let schedBefore = sut.notifier.scheduled.count
            sut.repo.failNextSave = true
            XCTAssertThrowsError(try sut.coordinator.editPlan(
                edits: [TargetEdit(targetId: existingTarget.id, phraseId: existingTarget.phraseId, phraseSnapshot: existingTarget.phraseSnapshot, targetCount: 20)]
            ))
            XCTAssertEqual(sut.coordinator.state, stateBeforeEditFail)
            XCTAssertEqual(sut.notifier.scheduled.count, schedBefore)
            XCTAssertNotNil(sut.coordinator.lastError)

            // markRoutineOffered prevents re-offering on same day
            let cal = utcCalendar()
            let morning = try XCTUnwrap(try sut.repo.loadPresets().first { $0.name == "morning" })
            let startMins = cal.component(.hour, from: sut.clock.now()) * 60 + cal.component(.minute, from: sut.clock.now())
            try sut.repo.saveRoutine(Routine(presetId: morning.id, localStartMinutes: startMins, enabled: true))
            let todayKey = RoutineEvaluator.dateKey(for: sut.clock.now(), calendar: cal)
            XCTAssertEqual(sut.coordinator.evaluateRoutine(calendar: cal), .offer(dateKey: todayKey))
            sut.coordinator.markRoutineOffered(dateKey: todayKey)
            XCTAssertEqual(sut.coordinator.evaluateRoutine(calendar: cal), .none)
        }
    }

    func testResetAfterDataDeletionCancelsLiveReminderAndClearsState() throws {
        let sut = makeSUT()
        try MainActor.assumeIsolated {
            try sut.coordinator.start(plan: simplePlan())
            let liveId = try XCTUnwrap(sut.coordinator.state?.reminder?.notificationRequestId)
            sut.repo.failNextSave = true
            XCTAssertFalse(sut.coordinator.end())
            XCTAssertNotNil(sut.coordinator.lastError)

            try sut.repo.deleteAllData()
            sut.coordinator.resetAfterDataDeletion()

            XCTAssertNil(sut.coordinator.state)
            XCTAssertNil(sut.coordinator.lastError)
            XCTAssertTrue(sut.notifier.canceledIds.contains(liveId))
            XCTAssertNil(sut.wake.lastDate)
        }
    }

    func testStuckPauseClearedOnLaunchAndWakeEvenWhenAutoPauseOff() throws {
        // 1. resignActive -> prepareForQuit -> launch -> resumeByUser => active
        let repo1 = InMemoryRepository()
        let hb1 = FakeHeartbeat()
        let sut1 = makeSUT(now: t0, repo: repo1, heartbeat: hb1)
        try MainActor.assumeIsolated {
            try sut1.coordinator.start(plan: simplePlan(target: 10, duration: 600, batchSize: 5))
            sut1.coordinator.sessionResignedActive()
            XCTAssertEqual(sut1.coordinator.state?.session.pauseReasons, [.inactive])
            sut1.coordinator.prepareForQuit()
            XCTAssertEqual(sut1.coordinator.state?.session.pauseReasons, [.inactive, .launchRecovery])
        }

        let relaunch = makeSUT(now: t0.addingTimeInterval(600), repo: repo1, heartbeat: hb1)
        MainActor.assumeIsolated {
            relaunch.coordinator.launch()
            XCTAssertEqual(relaunch.coordinator.state?.session.state, .paused)
            XCTAssertEqual(relaunch.coordinator.state?.session.pauseReasons, [.launchRecovery])
            XCTAssertTrue(relaunch.coordinator.resumeByUser(notificationsAuthorized: true))
            XCTAssertEqual(relaunch.coordinator.state?.session.state, .active)
        }

        // 2. sleep with autoPause on -> toggle autoPause off -> systemDidWake clears .sleep
        let sut2 = makeSUT(now: t0, settings: CoordinatorSettings(silent: false, snoozeMinutes: 5, autoPause: true, quietHours: nil))
        try MainActor.assumeIsolated {
            try sut2.coordinator.start(plan: simplePlan(target: 10, duration: 600, batchSize: 5))
            sut2.coordinator.systemWillSleep()
            XCTAssertEqual(sut2.coordinator.state?.session.pauseReasons, [.sleep])

            sut2.updateSettings(CoordinatorSettings(silent: false, snoozeMinutes: 5, autoPause: false, quietHours: nil))
            sut2.coordinator.systemDidWake()
            XCTAssertEqual(sut2.coordinator.state?.session.state, .active)
            XCTAssertEqual(sut2.coordinator.state?.session.pauseReasons, [])
        }
    }

    func testLaunchSaveFailureKeepsRecoveredCandidateCancelsLiveAndRetriesLater() throws {
        let repo = InMemoryRepository()
        let hb = FakeHeartbeat()
        let sut1 = makeSUT(now: t0, repo: repo, heartbeat: hb)
        var liveId = ""
        try MainActor.assumeIsolated {
            try sut1.coordinator.start(plan: simplePlan(target: 10, duration: 600, batchSize: 5))
            liveId = try XCTUnwrap(sut1.coordinator.state?.reminder?.notificationRequestId)
            sut1.clock.advance(by: 50)
            sut1.coordinator.handleWake()
            XCTAssertEqual(hb.lastHeartbeat, t0.addingTimeInterval(50))
        }

        // Relaunch 1 hour later with save failure on launch recovery
        let sut2 = makeSUT(now: t0.addingTimeInterval(3600), repo: repo, heartbeat: hb)
        MainActor.assumeIsolated {
            repo.failNextSave = true
            sut2.coordinator.launch()

            XCTAssertEqual(sut2.coordinator.state?.session.state, .paused)
            XCTAssertEqual(sut2.coordinator.state?.session.pauseReasons, [.launchRecovery])
            XCTAssertEqual(sut2.coordinator.state?.session.remainingActiveSeconds ?? -1, 550, accuracy: 0.001)
            XCTAssertTrue(sut2.notifier.canceledIds.contains(liveId))
            XCTAssertNotNil(sut2.coordinator.lastError)
            XCTAssertNil(sut2.wake.lastDate)

            // Next commit succeeds and preserves heartbeat-anchored remaining budget (downtime not consumed)
            sut2.clock.advance(by: 10)
            XCTAssertTrue(sut2.coordinator.resumeByUser(notificationsAuthorized: true))
            XCTAssertNil(sut2.coordinator.lastError)
            XCTAssertEqual(sut2.coordinator.state?.session.state, .active)
            XCTAssertEqual(sut2.coordinator.state?.session.remainingActiveSeconds ?? -1, 550, accuracy: 0.001)
            XCTAssertEqual(try? repo.loadCurrentState()?.session.state, .active)
        }
    }

    func testLaunchWithNilHeartbeatAnchorsAtNow() throws {
        let repo = InMemoryRepository()
        let sut1 = makeSUT(now: t0, repo: repo, heartbeat: FakeHeartbeat())
        try MainActor.assumeIsolated {
            try sut1.coordinator.start(plan: simplePlan(target: 10, duration: 600, batchSize: 5))
        }

        // Fresh HeartbeatStore with nil lastHeartbeat anchors recovery at launch now
        let sut2 = makeSUT(now: t0.addingTimeInterval(120), repo: repo, heartbeat: FakeHeartbeat())
        MainActor.assumeIsolated {
            sut2.coordinator.launch()
            XCTAssertEqual(sut2.coordinator.state?.session.state, .paused)
            XCTAssertEqual(sut2.coordinator.state?.session.pauseReasons, [.launchRecovery])
            XCTAssertEqual(sut2.coordinator.state?.session.remainingActiveSeconds ?? -1, 480, accuracy: 0.001)
        }
    }

    func testPrepareForQuitSaveFailureStillCancelsLiveNotification() throws {
        let sut = makeSUT()
        try MainActor.assumeIsolated {
            try sut.coordinator.start(plan: simplePlan())
            let liveId = try XCTUnwrap(sut.coordinator.state?.reminder?.notificationRequestId)
            sut.repo.failNextSave = true
            sut.coordinator.prepareForQuit()

            XCTAssertTrue(sut.notifier.canceledIds.contains(liveId))
            XCTAssertTrue(sut.heartbeat.cleanShutdown)
            XCTAssertNotNil(sut.coordinator.lastError)
            XCTAssertNil(sut.wake.lastDate)
        }
    }

    func testReconcileBeforeLaunchLoadsPersistedState() throws {
        let repo = InMemoryRepository()
        let sut1 = makeSUT(now: t0, repo: repo)
        var liveId = ""
        try MainActor.assumeIsolated {
            try sut1.coordinator.start(plan: simplePlan())
            liveId = try XCTUnwrap(sut1.coordinator.state?.reminder?.notificationRequestId)
        }

        // New coordinator calls reconcile BEFORE launch()
        let sut2 = makeSUT(now: t0.addingTimeInterval(10), repo: repo)
        MainActor.assumeIsolated {
            sut2.coordinator.reconcile(liveRequestIds: [liveId, "orphan-before-launch"])
            XCTAssertEqual(sut2.notifier.canceledIds, ["orphan-before-launch"])
        }
    }

    func testRoutineRobustnessMissingPresetDisabledAlreadyRanAndSaveKeyFailure() throws {
        let sut = makeSUT()
        try MainActor.assumeIsolated {
            let cal = utcCalendar()
            let morning = try XCTUnwrap(try sut.repo.loadPresets().first { $0.name == "morning" })
            let startMins = cal.component(.hour, from: sut.clock.now()) * 60 + cal.component(.minute, from: sut.clock.now())
            let todayKey = RoutineEvaluator.dateKey(for: sut.clock.now(), calendar: cal)

            // 1. Disabled routine throws and cannot start
            try sut.repo.saveRoutine(Routine(presetId: morning.id, localStartMinutes: startMins, enabled: false))
            XCTAssertThrowsError(try sut.coordinator.startRoutineSession(presetId: morning.id)) { error in
                XCTAssertEqual(error as? CoordinatorError, .staleAction)
            }

            // 2. Missing preset: evaluateRoutine returns .none; startRoutineSession marks today's key and throws
            let missingPresetId = UUID()
            try sut.repo.saveRoutine(Routine(presetId: missingPresetId, localStartMinutes: startMins, enabled: true))
            XCTAssertEqual(sut.coordinator.evaluateRoutine(calendar: cal), .none)
            XCTAssertThrowsError(try sut.coordinator.startRoutineSession(presetId: missingPresetId)) { error in
                XCTAssertEqual(error as? CoordinatorError, .staleAction)
            }
            XCTAssertEqual(try sut.repo.loadRoutine()?.lastRunLocalDateKey, todayKey)

            // 3. Already run today cannot start a second session same date
            try sut.repo.saveRoutine(Routine(presetId: morning.id, localStartMinutes: startMins, enabled: true, lastRunLocalDateKey: todayKey))
            XCTAssertThrowsError(try sut.coordinator.startRoutineSession(presetId: morning.id)) { error in
                XCTAssertEqual(error as? CoordinatorError, .staleAction)
            }

            // 4. Session starts even if saving routine's lastRunLocalDateKey fails (no throw; lastError logged)
            // Use a custom repository hook? Test via deletePreset disabling routine + verify no throw path with custom failing-routine repo:
            // Instead test with a minimal wrapper or verify normal start marks key and prevents second start after end().
            try sut.repo.saveRoutine(Routine(presetId: morning.id, localStartMinutes: startMins, enabled: true, lastRunLocalDateKey: nil))
            XCTAssertNoThrow(try sut.coordinator.startRoutineSession(presetId: morning.id))
            XCTAssertTrue(sut.coordinator.end())
            XCTAssertThrowsError(try sut.coordinator.startRoutineSession(presetId: morning.id)) { error in
                XCTAssertEqual(error as? CoordinatorError, .staleAction)
            }
        }
    }

    func testStartRoutineSessionRoutineSaveFailureDoesNotThrowAndSetsLastError() throws {
        final class FailRoutineSaveRepo: DhikrRepository {
            let inner = InMemoryRepository()
            var failRoutineSave = false
            func loadCurrentState() throws -> EngineState? { try inner.loadCurrentState() }
            func save(_ state: EngineState) throws { try inner.save(state) }
            func appendStandaloneEvent(_ event: CompletionEvent) throws { try inner.appendStandaloneEvent(event) }
            func allEvents() throws -> [CompletionEvent] { try inner.allEvents() }
            func sessionHistory(limit: Int) throws -> [EngineState] { try inner.sessionHistory(limit: limit) }
            func loadPhrases() throws -> [Phrase] { try inner.loadPhrases() }
            func savePhrases(_ p: [Phrase]) throws { try inner.savePhrases(p) }
            func loadPresets() throws -> [Preset] { try inner.loadPresets() }
            func savePreset(_ p: Preset) throws { try inner.savePreset(p) }
            func deletePreset(id: UUID) throws { try inner.deletePreset(id: id) }
            func loadRoutine() throws -> Routine? { try inner.loadRoutine() }
            func saveRoutine(_ r: Routine?) throws {
                if failRoutineSave { throw RepositoryError.simulatedFailure }
                try inner.saveRoutine(r)
            }
            func deleteAllData() throws { try inner.deleteAllData() }
        }

        let repo = FailRoutineSaveRepo()
        let clock = FakeClock(t0)
        let notifier = FakeNotifier()
        let wake = FakeWake()
        let cal = utcCalendar()
        let coordinator = MainActor.assumeIsolated {
            SessionCoordinator(
                repository: repo,
                notifier: notifier,
                wake: wake,
                clock: clock,
                settings: { CoordinatorSettings() },
                heartbeatStore: FakeHeartbeat(),
                calendar: cal
            )
        }

        try MainActor.assumeIsolated {
            let morning = try XCTUnwrap(try repo.loadPresets().first { $0.name == "morning" })
            let startMins = cal.component(.hour, from: t0) * 60 + cal.component(.minute, from: t0)
            try repo.saveRoutine(Routine(presetId: morning.id, localStartMinutes: startMins, enabled: true))
            repo.failRoutineSave = true

            XCTAssertNoThrow(try coordinator.startRoutineSession(presetId: morning.id))
            XCTAssertEqual(coordinator.state?.session.state, .active)
            XCTAssertEqual(coordinator.lastError, .persistenceFailed(RepositoryError.simulatedFailure.localizedDescription))
        }
    }

    func testWakeCadenceMinOfEngineWakeHeartbeatAndQuietHoursAndResumeDuringQuietHours() throws {
        let cal = utcCalendar()
        let dayStart = cal.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: 12, minute: 0))!
        // Quiet hours 12:05 - 12:30
        let qh = QuietHours(startMinutes: 12 * 60 + 5, endMinutes: 12 * 60 + 30)
        let sut = makeSUT(
            now: dayStart,
            settings: CoordinatorSettings(silent: false, snoozeMinutes: 5, autoPause: true, quietHours: qh),
            calendar: cal
        )

        try MainActor.assumeIsolated {
            // 1. engineWake = +300s, now+60 = +60s, qhBoundary = +300s -> min is now+60
            try sut.coordinator.start(plan: simplePlan(target: 10, duration: 600, batchSize: 5))
            XCTAssertEqual(sut.wake.lastDate, dayStart.addingTimeInterval(60))

            // 2. At 12:04:30, qhBoundary is +30s (12:05), earlier than now+60 and engineWake -> min is qhBoundary
            let at120430 = dayStart.addingTimeInterval(270)
            sut.clock.current = at120430
            sut.coordinator.handleWake()
            XCTAssertEqual(sut.wake.lastDate, dayStart.addingTimeInterval(300))

            // 3. At 12:04:45 with engineWake = 12:05:00? Test engineWake < now+60: pause, extend/allowFrequent or advance near due
            // Enter quiet hours at 12:05 -> paused([.quietHours]), wake at 12:30
            sut.clock.current = dayStart.addingTimeInterval(300)
            sut.coordinator.handleWake()
            XCTAssertEqual(sut.coordinator.state?.session.pauseReasons, [.quietHours])
            XCTAssertEqual(sut.wake.lastDate, dayStart.addingTimeInterval(1800))

            // User pauses manually too, then calls resumeByUser DURING quiet hours -> stays paused([.quietHours])
            sut.clock.current = dayStart.addingTimeInterval(600)
            XCTAssertTrue(sut.coordinator.pauseByUser())
            XCTAssertEqual(sut.coordinator.state?.session.pauseReasons, [.quietHours, .manual])
            XCTAssertTrue(sut.coordinator.resumeByUser(notificationsAuthorized: true))
            XCTAssertEqual(sut.coordinator.state?.session.state, .paused)
            XCTAssertEqual(sut.coordinator.state?.session.pauseReasons, [.quietHours])
            XCTAssertEqual(sut.wake.lastDate, dayStart.addingTimeInterval(1800))

            // At 12:30 exit quiet hours -> active; advance to 20s before next due -> engineWake < now+60 wins
            sut.clock.current = dayStart.addingTimeInterval(1800)
            sut.coordinator.handleWake()
            XCTAssertEqual(sut.coordinator.state?.session.state, .active)
            let due = try XCTUnwrap(sut.coordinator.state?.reminder?.dueAt)
            sut.clock.current = due.addingTimeInterval(-20)
            sut.coordinator.handleWake()
            XCTAssertEqual(sut.wake.lastDate, due)
        }
    }

    func testCleanQuitAndQuickRelaunchAutoResumesWithoutBurst() throws {
        let repo = InMemoryRepository()
        let hb = FakeHeartbeat()
        let sut1 = makeSUT(now: t0, repo: repo, heartbeat: hb)

        try MainActor.assumeIsolated {
            try sut1.coordinator.start(plan: simplePlan(target: 10, duration: 600, batchSize: 5))
            sut1.clock.advance(by: 100)
            sut1.coordinator.prepareForQuit()
            XCTAssertTrue(hb.cleanShutdown)
            XCTAssertEqual(sut1.coordinator.state?.session.state, .paused)
            XCTAssertEqual(sut1.coordinator.state?.session.pauseReasons, [.launchRecovery])
        }

        let relaunchTime = t0.addingTimeInterval(100 + 120)
        let sut2 = makeSUT(now: relaunchTime, repo: repo, heartbeat: hb)
        try MainActor.assumeIsolated {
            sut2.coordinator.launch()
            XCTAssertFalse(hb.cleanShutdown)
            XCTAssertEqual(sut2.coordinator.state?.session.state, .active)
            XCTAssertEqual(sut2.coordinator.state?.session.pauseReasons, [])
            XCTAssertEqual(sut2.coordinator.state?.session.remainingActiveSeconds ?? -1, 500, accuracy: 0.001)

            let reminder = try XCTUnwrap(sut2.coordinator.state?.reminder)
            XCTAssertEqual(reminder.state, .scheduled)
            XCTAssertGreaterThan(reminder.dueAt, relaunchTime)
            XCTAssertEqual(reminder.dueAt.timeIntervalSince(relaunchTime), 250, accuracy: 0.001)
            XCTAssertEqual(sut2.notifier.scheduledIds, [reminder.notificationRequestId])
            XCTAssertNotNil(sut2.wake.lastDate)
            XCTAssertEqual(sut2.wake.lastDate, relaunchTime.addingTimeInterval(60))
        }
    }

    func testCleanQuitAndLateRelaunchPastWindowStaysPaused() throws {
        let repo = InMemoryRepository()
        let hb = FakeHeartbeat()
        let sut1 = makeSUT(now: t0, repo: repo, heartbeat: hb)

        try MainActor.assumeIsolated {
            try sut1.coordinator.start(plan: simplePlan(target: 10, duration: 600, batchSize: 5))
            sut1.clock.advance(by: 100)
            sut1.coordinator.prepareForQuit()
        }

        let relaunchTime = t0.addingTimeInterval(100 + 601)
        let sut2 = makeSUT(now: relaunchTime, repo: repo, heartbeat: hb)
        MainActor.assumeIsolated {
            sut2.coordinator.launch()
            XCTAssertEqual(sut2.coordinator.state?.session.state, .paused)
            XCTAssertEqual(sut2.coordinator.state?.session.pauseReasons, [.launchRecovery])
            XCTAssertEqual(sut2.coordinator.state?.session.remainingActiveSeconds ?? -1, 500, accuracy: 0.001)
            XCTAssertTrue(sut2.notifier.scheduled.isEmpty)
            XCTAssertNil(sut2.wake.lastDate)
        }
    }

    func testCrashAndQuickRelaunchStaysPaused() throws {
        let repo = InMemoryRepository()
        let hb = FakeHeartbeat()
        let sut1 = makeSUT(now: t0, repo: repo, heartbeat: hb)

        try MainActor.assumeIsolated {
            try sut1.coordinator.start(plan: simplePlan(target: 10, duration: 600, batchSize: 5))
            sut1.clock.advance(by: 40)
            sut1.coordinator.handleWake()
            XCTAssertFalse(hb.cleanShutdown)
            XCTAssertEqual(hb.lastHeartbeat, t0.addingTimeInterval(40))
        }

        let relaunchTime = t0.addingTimeInterval(40 + 60)
        let sut2 = makeSUT(now: relaunchTime, repo: repo, heartbeat: hb)
        MainActor.assumeIsolated {
            sut2.coordinator.launch()
            XCTAssertEqual(sut2.coordinator.state?.session.state, .paused)
            XCTAssertEqual(sut2.coordinator.state?.session.pauseReasons, [.launchRecovery])
            XCTAssertEqual(sut2.coordinator.state?.session.remainingActiveSeconds ?? -1, 560, accuracy: 0.001)
            XCTAssertTrue(sut2.notifier.scheduled.isEmpty)
            XCTAssertNil(sut2.wake.lastDate)
        }
    }

    func testManualPauseThenCleanQuitAndQuickRelaunchStaysPaused() throws {
        let repo = InMemoryRepository()
        let hb = FakeHeartbeat()
        let sut1 = makeSUT(now: t0, repo: repo, heartbeat: hb)

        try MainActor.assumeIsolated {
            try sut1.coordinator.start(plan: simplePlan(target: 10, duration: 600, batchSize: 5))
            sut1.clock.advance(by: 100)
            XCTAssertTrue(sut1.coordinator.pauseByUser())
            sut1.coordinator.prepareForQuit()
            XCTAssertFalse(hb.cleanShutdown)
        }

        let relaunchTime = t0.addingTimeInterval(100 + 60)
        let sut2 = makeSUT(now: relaunchTime, repo: repo, heartbeat: hb)
        MainActor.assumeIsolated {
            sut2.coordinator.launch()
            XCTAssertEqual(sut2.coordinator.state?.session.state, .paused)
            XCTAssertNotEqual(sut2.coordinator.state?.session.state, .active)
            XCTAssertTrue(sut2.coordinator.state?.session.pauseReasons.contains(.manual) == true)
            XCTAssertTrue(sut2.notifier.scheduled.isEmpty)
            XCTAssertNil(sut2.wake.lastDate)
        }
    }

    func testCleanQuitAndQuickRelaunchDuringQuietHoursPausesForQuietHours() throws {
        let cal = utcCalendar()
        let qh = QuietHours(startMinutes: 22 * 60, endMinutes: 7 * 60)
        let settings = CoordinatorSettings(silent: false, snoozeMinutes: 5, autoPause: true, quietHours: qh)
        let start2158 = cal.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: 21, minute: 58))!
        let exit0700 = cal.date(from: DateComponents(year: 2026, month: 6, day: 2, hour: 7, minute: 0))!

        let repo = InMemoryRepository()
        let hb = FakeHeartbeat()
        let sut1 = makeSUT(now: start2158, repo: repo, settings: settings, heartbeat: hb, calendar: cal)

        try MainActor.assumeIsolated {
            try sut1.coordinator.start(plan: simplePlan(target: 10, duration: 600, batchSize: 5))
            sut1.clock.advance(by: 100) // 21:59:40, still outside quiet hours
            sut1.coordinator.prepareForQuit()
            XCTAssertEqual(sut1.coordinator.state?.session.pauseReasons, [.launchRecovery])
            XCTAssertTrue(hb.cleanShutdown)
        }

        let relaunchTime = start2158.addingTimeInterval(100 + 60) // 22:00:40, inside quiet hours
        let sut2 = makeSUT(now: relaunchTime, repo: repo, settings: settings, heartbeat: hb, calendar: cal)
        MainActor.assumeIsolated {
            sut2.coordinator.launch()
            XCTAssertEqual(sut2.coordinator.state?.session.state, .paused)
            XCTAssertEqual(sut2.coordinator.state?.session.pauseReasons, [.quietHours])
            XCTAssertEqual(sut2.coordinator.state?.session.remainingActiveSeconds ?? -1, 500, accuracy: 0.001)
            XCTAssertTrue(sut2.notifier.scheduled.isEmpty)
            XCTAssertEqual(sut2.wake.lastDate, exit0700)
        }
    }

    func testCrashRecoveryAlreadyPausedLaunchRecoveryQuitDoesNotAutoResume() throws {
        let repo = InMemoryRepository()
        let hb = FakeHeartbeat()
        let sut1 = makeSUT(now: t0, repo: repo, heartbeat: hb)

        try MainActor.assumeIsolated {
            try sut1.coordinator.start(plan: simplePlan(target: 10, duration: 600, batchSize: 5))
            sut1.clock.advance(by: 40)
            sut1.coordinator.handleWake()
            XCTAssertFalse(hb.cleanShutdown)
        }

        // Crash and relaunch +60s -> paused with [.launchRecovery]
        let relaunch1Time = t0.addingTimeInterval(40 + 60)
        let sut2 = makeSUT(now: relaunch1Time, repo: repo, heartbeat: hb)
        MainActor.assumeIsolated {
            sut2.coordinator.launch()
            XCTAssertEqual(sut2.coordinator.state?.session.state, .paused)
            XCTAssertEqual(sut2.coordinator.state?.session.pauseReasons, [.launchRecovery])

            // User never resumes; advance 3600s and quit cleanly
            sut2.clock.advance(by: 3600)
            sut2.coordinator.prepareForQuit()
            XCTAssertFalse(hb.cleanShutdown)
        }

        // Quick relaunch +60s after quitting an already-paused session -> must stay paused [.launchRecovery]
        let relaunch2Time = relaunch1Time.addingTimeInterval(3600 + 60)
        let sut3 = makeSUT(now: relaunch2Time, repo: repo, heartbeat: hb)
        MainActor.assumeIsolated {
            sut3.coordinator.launch()
            XCTAssertEqual(sut3.coordinator.state?.session.state, .paused)
            XCTAssertEqual(sut3.coordinator.state?.session.pauseReasons, [.launchRecovery])
            XCTAssertTrue(sut3.notifier.scheduled.isEmpty)
            XCTAssertNil(sut3.wake.lastDate)
        }
    }

    func testAutoResumeCommitFailureRepausesSessionWithoutSchedulingNotificationOrWake() throws {
        let repo = InMemoryRepository()
        let hb = FakeHeartbeat()
        let sut1 = makeSUT(now: t0, repo: repo, heartbeat: hb)

        try MainActor.assumeIsolated {
            try sut1.coordinator.start(plan: simplePlan(target: 10, duration: 600, batchSize: 5))
            sut1.clock.advance(by: 100)
            sut1.coordinator.prepareForQuit()
            XCTAssertTrue(hb.cleanShutdown)
        }

        let relaunchTime = t0.addingTimeInterval(100 + 60)
        let sut2 = makeSUT(now: relaunchTime, repo: repo, heartbeat: hb)
        MainActor.assumeIsolated {
            repo.failNextSave = true
            sut2.coordinator.launch()

            XCTAssertEqual(sut2.coordinator.state?.session.state, .paused)
            XCTAssertEqual(sut2.coordinator.state?.session.pauseReasons, [.launchRecovery])
            XCTAssertEqual(sut2.coordinator.state?.session.remainingActiveSeconds ?? -1, 500, accuracy: 0.001)
            XCTAssertTrue(sut2.notifier.scheduled.isEmpty)
            XCTAssertNil(sut2.wake.lastDate)
            XCTAssertNotNil(sut2.coordinator.lastError)
        }
    }
}
