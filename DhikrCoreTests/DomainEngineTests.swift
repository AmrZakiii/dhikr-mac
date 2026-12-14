import XCTest
@testable import DhikrCore

private final class IDGenerator: @unchecked Sendable {
    private var counter: UInt64 = 0
    func next() -> UUID {
        counter += 1
        let hex = String(format: "%012llx", counter)
        return UUID(uuidString: "00000000-0000-0000-0000-\(hex)")!
    }
}

final class DomainEngineTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeEngine(minInterval: TimeInterval = 120, frequentFloor: TimeInterval = 15, finalGrace: TimeInterval = 300) -> SessionEngine {
        let ids = IDGenerator()
        return SessionEngine(config: EngineConfig(
            minInterval: minInterval,
            frequentFloor: frequentFloor,
            finalGrace: finalGrace,
            makeID: { ids.next() }
        ))
    }

    private func seedPlan() -> Plan {
        let entries = SeedPhrases.all.map {
            PlanEntry(phraseId: nil, phraseSnapshot: $0.ar, target: $0.defaultTarget)
        }
        return Plan(entries: entries, durationSeconds: 480 * 60, batchSize: 10, mode: .grouped)
    }

    private func driveToCompletion(engine: SessionEngine, state: inout EngineState, startTime: Date) -> [String] {
        var phrasesConfirmed: [String] = []
        var now = startTime
        var safety = 0
        while state.session.state == .active {
            safety += 1
            if safety > 2000 {
                XCTFail("Simulation exceeded safety step limit")
                break
            }
            if let r = state.reminder, r.state == .scheduled {
                now = r.dueAt
                _ = engine.advance(&state, now: now)
            }
            if let r = state.reminder, r.state == .pending {
                phrasesConfirmed.append(r.phraseSnapshot)
                _ = engine.confirm(&state, reminderId: r.id, generation: r.generation, now: now)
            } else if state.session.state == .active {
                XCTFail("Unexpected active state without pending reminder")
                break
            }
        }
        return phrasesConfirmed
    }

    func testStartSeedPlan600AndFirstDueAndZeroTargetsExcluded() throws {
        let engine = makeEngine()
        var entries = SeedPhrases.all.map {
            PlanEntry(phraseId: nil, phraseSnapshot: $0.ar, target: $0.defaultTarget)
        }
        entries.insert(PlanEntry(phraseId: nil, phraseSnapshot: SeedPhrases.testimony, target: 0), at: 0)
        let plan = Plan(entries: entries, durationSeconds: 480 * 60, batchSize: 10, mode: .grouped)

        let (state, effects) = try engine.start(plan: plan, presetId: nil, now: t0, timeZone: TimeZone(identifier: "UTC")!, allowFrequent: false)

        XCTAssertEqual(state.session.targets.count, 7)
        XCTAssertEqual(engine.totalTarget(in: state), 600)
        XCTAssertEqual(engine.remainingBatches(in: state), 60)
        XCTAssertEqual(state.session.state, .active)
        XCTAssertEqual(state.session.lastActiveAt, t0)

        let reminder = try XCTUnwrap(state.reminder)
        XCTAssertEqual(reminder.state, .scheduled)
        XCTAssertEqual(reminder.count, 10)
        XCTAssertEqual(reminder.dueAt.timeIntervalSince(t0), 480, accuracy: 0.001)
        XCTAssertEqual(effects, [.scheduleNotification(reminder)])
        XCTAssertEqual(engine.nextWakeDate(state), reminder.dueAt)
    }

    func testSingleGroupedSmartMixConfirmToCompletionNoStarvation() throws {
        // Grouped: [12, 7] B5 -> 5,5,2,5,2 total 19
        do {
            let engine = makeEngine()
            let plan = Plan(
                entries: [
                    PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 12),
                    PlanEntry(phraseId: nil, phraseSnapshot: "B", target: 7),
                ],
                durationSeconds: 3600,
                batchSize: 5,
                mode: .grouped
            )
            var (state, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
            let order = driveToCompletion(engine: engine, state: &state, startTime: t0)
            XCTAssertEqual(order, ["A", "A", "A", "B", "B"])
            XCTAssertEqual(state.session.state, .completed)
            XCTAssertEqual(engine.totalCompleted(in: state), 19)
            XCTAssertEqual(state.events.map(\.count), [5, 5, 2, 5, 2])
            XCTAssertNil(engine.nextWakeDate(state))
        }

        // SmartMix: alternates phrases without starvation
        do {
            let engine = makeEngine()
            let plan = Plan(
                entries: [
                    PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 10),
                    PlanEntry(phraseId: nil, phraseSnapshot: "B", target: 5),
                    PlanEntry(phraseId: nil, phraseSnapshot: "C", target: 10),
                ],
                durationSeconds: 3600,
                batchSize: 5,
                mode: .smartMix
            )
            var (state, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
            let order = driveToCompletion(engine: engine, state: &state, startTime: t0)
            XCTAssertEqual(order, ["A", "B", "C", "A", "C"])
            XCTAssertEqual(state.session.state, .completed)
            XCTAssertEqual(engine.totalCompleted(in: state), 25)
        }

        // Single: 1 per reminder alternating
        do {
            let engine = makeEngine()
            let plan = Plan(
                entries: [
                    PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 3),
                    PlanEntry(phraseId: nil, phraseSnapshot: "B", target: 2),
                ],
                durationSeconds: 1800,
                batchSize: 10,
                mode: .single
            )
            var (state, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
            let order = driveToCompletion(engine: engine, state: &state, startTime: t0)
            XCTAssertEqual(order, ["A", "B", "A", "B", "A"])
            XCTAssertEqual(state.session.state, .completed)
            XCTAssertEqual(engine.totalCompleted(in: state), 5)
        }
    }

    func testDuplicateConfirmIsNoOp() throws {
        let engine = makeEngine()
        let plan = Plan(
            entries: [PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 20)],
            durationSeconds: 1200,
            batchSize: 10,
            mode: .grouped
        )
        var (state, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
        let r1 = try XCTUnwrap(state.reminder)
        _ = engine.advance(&state, now: r1.dueAt)

        let fx1 = engine.confirm(&state, reminderId: r1.id, generation: r1.generation, now: r1.dueAt)
        XCTAssertEqual(fx1.count, 2) // cancel old + schedule next
        XCTAssertEqual(engine.totalCompleted(in: state), 10)

        let snapshot = state
        let fxDup = engine.confirm(&state, reminderId: r1.id, generation: r1.generation, now: r1.dueAt)
        XCTAssertTrue(fxDup.isEmpty)
        XCTAssertEqual(state, snapshot)
    }

    func testSnoozeMultipleTimesAndStaleGenerationRejected() throws {
        let engine = makeEngine()
        let plan = Plan(
            entries: [
                PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 10),
                PlanEntry(phraseId: nil, phraseSnapshot: "B", target: 10),
            ],
            durationSeconds: 3600,
            batchSize: 10,
            mode: .smartMix
        )
        var (state, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
        let r0 = try XCTUnwrap(state.reminder)
        // Confirming while still .scheduled is rejected
        XCTAssertTrue(engine.confirm(&state, reminderId: r0.id, generation: 0, now: t0.addingTimeInterval(10)).isEmpty)

        _ = engine.advance(&state, now: r0.dueAt)
        let t1 = r0.dueAt.addingTimeInterval(5)
        let s1 = engine.snooze(&state, reminderId: r0.id, generation: 0, minutes: 5, now: t1)
        XCTAssertEqual(s1.count, 2)
        let r1 = try XCTUnwrap(state.reminder)
        XCTAssertEqual(r1.id, r0.id)
        XCTAssertEqual(r1.generation, 1)
        XCTAssertEqual(r1.state, .snoozed)
        XCTAssertEqual(r1.snoozedUntil, t1.addingTimeInterval(300))
        XCTAssertEqual(state.session.rotationCursor, 0) // snooze does not rotate

        // Stale generation 0 rejected
        let beforeStale = state
        XCTAssertTrue(engine.confirm(&state, reminderId: r0.id, generation: 0, now: t1.addingTimeInterval(10)).isEmpty)
        XCTAssertTrue(engine.snooze(&state, reminderId: r0.id, generation: 0, minutes: 5, now: t1.addingTimeInterval(10)).isEmpty)
        XCTAssertEqual(state, beforeStale)

        // Second snooze while still .snoozed
        let t2 = t1.addingTimeInterval(60)
        let s2 = engine.snooze(&state, reminderId: r1.id, generation: 1, minutes: 10, now: t2)
        XCTAssertEqual(s2.count, 2)
        let r2 = try XCTUnwrap(state.reminder)
        XCTAssertEqual(r2.generation, 2)
        XCTAssertEqual(r2.snoozedUntil, t2.addingTimeInterval(600))

        // Confirm directly while .snoozed with latest generation succeeds
        let fxConfirm = engine.confirm(&state, reminderId: r2.id, generation: 2, now: t2.addingTimeInterval(30))
        XCTAssertFalse(fxConfirm.isEmpty)
        XCTAssertEqual(engine.totalCompleted(in: state), 10)
        XCTAssertEqual(state.session.rotationCursor, 1)
    }

    func testSkipAndExpiryKeepRemainingAndRotateWithoutBurst() throws {
        let engine = makeEngine()
        let plan = Plan(
            entries: [
                PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 20),
                PlanEntry(phraseId: nil, phraseSnapshot: "B", target: 20),
            ],
            durationSeconds: 7200,
            batchSize: 10,
            mode: .smartMix
        )
        var (state, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
        let rA = try XCTUnwrap(state.reminder)
        XCTAssertEqual(rA.phraseSnapshot, "A")

        // Skip while scheduled -> rotates to B, remaining stays 40, next due >= now + 120
        let skipTime = t0.addingTimeInterval(100)
        let skipFx = engine.skip(&state, reminderId: rA.id, generation: 0, now: skipTime)
        XCTAssertEqual(skipFx.count, 2)
        XCTAssertEqual(engine.totalCompleted(in: state), 0)
        XCTAssertEqual(engine.remainingBatches(in: state), 4)
        XCTAssertEqual(state.session.rotationCursor, 1)

        let rB = try XCTUnwrap(state.reminder)
        XCTAssertEqual(rB.phraseSnapshot, "B")
        XCTAssertGreaterThanOrEqual(rB.dueAt.timeIntervalSince(skipTime), 120)

        // Miss reminder B completely -> jump well past its expiresAt (due + interval) while budget remains
        let lateTime = rB.dueAt.addingTimeInterval(rB.plannedInterval + 50)
        let advFx = engine.advance(&state, now: lateTime)
        XCTAssertEqual(engine.totalCompleted(in: state), 0)
        XCTAssertEqual(engine.remainingBatches(in: state), 4)
        XCTAssertEqual(state.session.rotationCursor, 0) // rotated past B back to A

        let nextR = try XCTUnwrap(state.reminder)
        XCTAssertEqual(nextR.phraseSnapshot, "A")
        XCTAssertEqual(nextR.state, .scheduled)
        // Never a catch-up burst: only one live reminder and dueAt >= now + minInterval
        XCTAssertGreaterThanOrEqual(nextR.dueAt.timeIntervalSince(lateTime), 120)
        XCTAssertTrue(advFx.contains(.cancelNotification(requestId: rB.notificationRequestId)))
        XCTAssertTrue(advFx.contains(.scheduleNotification(nextR)))
    }

    func testPauseReasonsSetAndBudgetFreezeAndResumeScheduling() throws {
        let engine = makeEngine()
        let plan = seedPlan() // 600, 480min, B10 -> interval 480s
        var (state, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
        let r0 = try XCTUnwrap(state.reminder)

        let pauseTime = t0.addingTimeInterval(600)
        let p1 = engine.pause(&state, reason: .manual, now: pauseTime)
        XCTAssertEqual(p1, [.cancelNotification(requestId: r0.notificationRequestId)])
        XCTAssertEqual(state.session.state, .paused)
        XCTAssertNil(state.session.lastActiveAt)
        XCTAssertEqual(state.session.remainingActiveSeconds, 480 * 60 - 600, accuracy: 0.001)
        XCTAssertEqual(state.session.pauseReasons, [.manual])
        XCTAssertEqual(state.reminder?.state, .canceled)
        XCTAssertNil(engine.nextWakeDate(state))

        // Add sleep pause reason while paused
        let p2 = engine.pause(&state, reason: .sleep, now: pauseTime.addingTimeInterval(3600))
        XCTAssertTrue(p2.isEmpty)
        XCTAssertEqual(state.session.pauseReasons, [.manual, .sleep])
        // Budget stayed frozen across the 3600s pause
        XCTAssertEqual(engine.remainingActive(in: state, now: pauseTime.addingTimeInterval(3600)), 480 * 60 - 600, accuracy: 0.001)

        // Resuming .sleep keeps session paused because .manual remains
        let res1 = engine.resume(&state, reasons: [.sleep], now: pauseTime.addingTimeInterval(3600))
        XCTAssertTrue(res1.isEmpty)
        XCTAssertEqual(state.session.state, .paused)
        XCTAssertEqual(state.session.pauseReasons, [.manual])

        // Resuming .manual activates and schedules now + interval (no instant burst)
        let resumeTime = pauseTime.addingTimeInterval(3600)
        let res2 = engine.resume(&state, reasons: [.manual], now: resumeTime)
        XCTAssertEqual(state.session.state, .active)
        XCTAssertEqual(state.session.lastActiveAt, resumeTime)
        XCTAssertTrue(state.session.pauseReasons.isEmpty)
        let newR = try XCTUnwrap(state.reminder)
        XCTAssertEqual(res2, [.scheduleNotification(newR)])
        XCTAssertGreaterThanOrEqual(newR.dueAt.timeIntervalSince(resumeTime), 120)
        let expectedInterval = (480.0 * 60.0 - 600.0) / 60.0
        XCTAssertEqual(newR.dueAt.timeIntervalSince(resumeTime), expectedInterval, accuracy: 0.001)
    }

    func testClockRollbackNeverYieldsNegativeElapsedOrExtraBudget() throws {
        let engine = makeEngine()
        let plan = Plan(
            entries: [PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 30)],
            durationSeconds: 1200,
            batchSize: 10,
            mode: .grouped
        )
        var (state, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
        let r1 = try XCTUnwrap(state.reminder) // due t0 + 400

        let earlier = t0.addingTimeInterval(-500)
        XCTAssertEqual(engine.remainingActive(in: state, now: earlier), 1200, accuracy: 0.001)

        // Rollback during advance
        _ = engine.advance(&state, now: earlier)
        XCTAssertEqual(state.session.state, .active)
        XCTAssertEqual(state.session.remainingActiveSeconds, 1200, accuracy: 0.001)

        // Advance normally to dueAt (t0 + 400), then rollback before confirm -> scheduleNext at rolled-back clock
        _ = engine.advance(&state, now: r1.dueAt)
        XCTAssertEqual(state.reminder?.state, .pending)

        // Rollback during confirm (now < lastActiveAt t0): remainingActive stays 1200 (no extra budget),
        // scheduleNext uses now + interval without negative elapsed.
        let confirmEffects = engine.confirm(&state, reminderId: r1.id, generation: 0, now: earlier)
        XCTAssertEqual(engine.totalCompleted(in: state), 10)
        XCTAssertEqual(state.session.remainingActiveSeconds, 1200, accuracy: 0.001)
        let r2 = try XCTUnwrap(state.reminder)
        XCTAssertEqual(r2.state, .scheduled)
        XCTAssertEqual(confirmEffects, [
            .cancelNotification(requestId: r1.notificationRequestId),
            .scheduleNotification(r2),
        ])

        // Advance to t0 + 200 and extend with rollback before lastActiveAt
        let tLater = t0.addingTimeInterval(200)
        _ = engine.pause(&state, reason: .manual, now: tLater) // remainingActive = 1000
        _ = engine.resume(&state, reasons: [.manual], now: tLater) // lastActiveAt = t0 + 200
        let rollbackBeforeResume = tLater.addingTimeInterval(-100)
        _ = engine.extend(&state, by: 300, now: rollbackBeforeResume)
        // Must NOT add +100 from negative elapsed; remainingActiveSeconds = 1000 + 300 = 1300
        XCTAssertEqual(state.session.remainingActiveSeconds, 1300, accuracy: 0.001)
        XCTAssertEqual(state.session.lastActiveAt, rollbackBeforeResume)

        // Rollback during pause
        _ = engine.pause(&state, reason: .manual, now: rollbackBeforeResume.addingTimeInterval(-200))
        XCTAssertEqual(state.session.remainingActiveSeconds, 1300, accuracy: 0.001)
    }

    func testBudgetExpiryFinalBatchGraceAndAfterGraceTimeExpired() throws {
        // Test 1: confirm during 5-minute grace window succeeds and completes session
        do {
            let engine = makeEngine()
            let plan = Plan(
                entries: [PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 10)],
                durationSeconds: 600,
                batchSize: 10,
                mode: .grouped
            )
            var (state, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
            let r = try XCTUnwrap(state.reminder)
            let deadline = t0.addingTimeInterval(600)
            XCTAssertEqual(r.dueAt, deadline)

            // At deadline, reminder transitions to pending with 300s grace
            _ = engine.advance(&state, now: deadline)
            XCTAssertEqual(state.session.state, .active)
            XCTAssertEqual(state.reminder?.state, .pending)
            XCTAssertEqual(state.reminder?.expiresAt, deadline.addingTimeInterval(300))
            XCTAssertEqual(engine.nextWakeDate(state), deadline.addingTimeInterval(300))

            // 299s after deadline: still confirmable
            let graceConfirmTime = deadline.addingTimeInterval(299)
            let fx = engine.confirm(&state, reminderId: r.id, generation: 0, now: graceConfirmTime)
            XCTAssertEqual(fx, [.cancelNotification(requestId: r.notificationRequestId)])
            XCTAssertEqual(state.session.state, .completed)
            XCTAssertEqual(engine.totalCompleted(in: state), 10)
        }

        // Test 2: after grace expires -> timeExpired with actual counts
        do {
            let engine = makeEngine()
            let plan = Plan(
                entries: [PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 20)],
                durationSeconds: 600,
                batchSize: 10,
                mode: .grouped
            )
            var (state, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
            let r1 = try XCTUnwrap(state.reminder) // due +300
            _ = engine.advance(&state, now: r1.dueAt)
            _ = engine.confirm(&state, reminderId: r1.id, generation: 0, now: r1.dueAt)

            let r2 = try XCTUnwrap(state.reminder) // due +600 (deadline)
            let deadline = t0.addingTimeInterval(600)
            _ = engine.advance(&state, now: deadline)
            XCTAssertEqual(state.reminder?.state, .pending)

            // Confirm attempted at deadline + 300 (after grace) is rejected
            XCTAssertTrue(engine.confirm(&state, reminderId: r2.id, generation: 0, now: deadline.addingTimeInterval(300)).isEmpty)

            // Advance at deadline + 300 -> timeExpired with actual count 10
            let expFx = engine.advance(&state, now: deadline.addingTimeInterval(300))
            XCTAssertEqual(expFx, [.cancelNotification(requestId: r2.notificationRequestId)])
            XCTAssertEqual(state.session.state, .timeExpired)
            XCTAssertEqual(state.reminder?.state, .expired)
            XCTAssertEqual(engine.totalCompleted(in: state), 10)
            XCTAssertNil(engine.nextWakeDate(state))
        }
    }

    func testExtendRevivesTimeExpiredSession() throws {
        let engine = makeEngine()
        let plan = Plan(
            entries: [PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 20)],
            durationSeconds: 600,
            batchSize: 10,
            mode: .grouped
        )
        var (state, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
        // Jump far past deadline + grace -> timeExpired
        let expiredAt = t0.addingTimeInterval(1500)
        _ = engine.advance(&state, now: expiredAt)
        XCTAssertEqual(state.session.state, .timeExpired)

        let reviveAt = expiredAt.addingTimeInterval(100)
        let fx = engine.extend(&state, by: 600, now: reviveAt)
        XCTAssertEqual(state.session.state, .active)
        XCTAssertNil(state.session.endedAt)
        XCTAssertEqual(state.session.lastActiveAt, reviveAt)
        XCTAssertEqual(state.session.totalDurationSeconds, 1200, accuracy: 0.001)
        XCTAssertEqual(state.session.remainingActiveSeconds, 600, accuracy: 0.001)

        let newR = try XCTUnwrap(state.reminder)
        XCTAssertEqual(newR.state, .scheduled)
        XCTAssertEqual(fx, [.scheduleNotification(newR)])
    }

    func testManualLogCapsReissuesCancelsAndRejectsOldGeneration() throws {
        let engine = makeEngine()
        let plan = Plan(
            entries: [
                PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 10),
                PlanEntry(phraseId: nil, phraseSnapshot: "B", target: 10),
            ],
            durationSeconds: 3600,
            batchSize: 10,
            mode: .grouped
        )
        var (state, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
        let idA = state.session.targets[0].id
        let idB = state.session.targets[1].id

        let r0 = try XCTUnwrap(state.reminder) // target A, count 10, gen 0
        _ = engine.advance(&state, now: r0.dueAt) // pending

        // Log 6 manually for A -> remaining A = 4 < 10 -> reissue pending reminder with gen 1, count 4, dueAt = now
        let logTime1 = r0.dueAt.addingTimeInterval(10)
        let res1 = engine.logManual(&state, targetId: idA, count: 6, now: logTime1)
        XCTAssertEqual(res1.credited, 6)
        let r1 = try XCTUnwrap(state.reminder)
        XCTAssertEqual(r1.id, r0.id)
        XCTAssertEqual(r1.generation, 1)
        XCTAssertEqual(r1.count, 4)
        XCTAssertEqual(r1.state, .pending)
        XCTAssertEqual(r1.dueAt, logTime1)
        XCTAssertEqual(res1.effects, [
            .cancelNotification(requestId: r0.notificationRequestId),
            .scheduleNotification(r1),
        ])

        // Old generation 0 is rejected
        XCTAssertTrue(engine.confirm(&state, reminderId: r0.id, generation: 0, now: logTime1).isEmpty)

        // Log 100 manually for A -> capped to 4, cancels A reminder, schedules next phrase B
        let logTime2 = logTime1.addingTimeInterval(5)
        let res2 = engine.logManual(&state, targetId: idA, count: 100, now: logTime2)
        XCTAssertEqual(res2.credited, 4)
        let rB = try XCTUnwrap(state.reminder)
        XCTAssertEqual(rB.targetId, idB)
        XCTAssertEqual(res2.effects, [
            .cancelNotification(requestId: r1.notificationRequestId),
            .scheduleNotification(rB),
        ])

        // Log 10 manually for B -> completes session immediately
        let logTime3 = logTime2.addingTimeInterval(5)
        let res3 = engine.logManual(&state, targetId: idB, count: 10, now: logTime3)
        XCTAssertEqual(res3.credited, 10)
        XCTAssertEqual(state.session.state, .completed)
        XCTAssertEqual(state.reminder?.state, .canceled)
        XCTAssertEqual(res3.effects, [.cancelNotification(requestId: rB.notificationRequestId)])
        XCTAssertEqual(engine.totalCompleted(in: state), 20)
    }

    func testEndKeepsCountsAndCancelsLiveReminder() throws {
        let engine = makeEngine()
        let plan = Plan(
            entries: [PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 20)],
            durationSeconds: 1200,
            batchSize: 10,
            mode: .grouped
        )
        var (state, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
        let r1 = try XCTUnwrap(state.reminder)
        _ = engine.advance(&state, now: r1.dueAt)
        _ = engine.confirm(&state, reminderId: r1.id, generation: 0, now: r1.dueAt)

        let r2 = try XCTUnwrap(state.reminder)
        let endTime = r1.dueAt.addingTimeInterval(50)
        let fx = engine.end(&state, now: endTime)

        XCTAssertEqual(state.session.state, .ended)
        XCTAssertEqual(state.session.endedAt, endTime)
        XCTAssertNil(state.session.lastActiveAt)
        XCTAssertEqual(state.reminder?.state, .canceled)
        XCTAssertEqual(fx, [.cancelNotification(requestId: r2.notificationRequestId)])
        XCTAssertEqual(engine.totalCompleted(in: state), 10)
        XCTAssertNil(engine.nextWakeDate(state))
    }

    func testEditPlanRulesPreservationAndRevisionBump() throws {
        let engine = makeEngine()
        let plan = Plan(
            entries: [
                PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 20),
                PlanEntry(phraseId: nil, phraseSnapshot: "B", target: 20),
                PlanEntry(phraseId: nil, phraseSnapshot: "C", target: 20),
            ],
            durationSeconds: 3600,
            batchSize: 10,
            mode: .grouped
        )
        var (state, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
        let idA = state.session.targets[0].id
        let idB = state.session.targets[1].id

        // Confirm 10 of A
        let r1 = try XCTUnwrap(state.reminder)
        _ = engine.advance(&state, now: r1.dueAt)
        _ = engine.confirm(&state, reminderId: r1.id, generation: 0, now: r1.dueAt)

        // Reject target below confirmed (10)
        XCTAssertThrowsError(try engine.editPlan(
            &state,
            edits: [TargetEdit(targetId: idA, phraseSnapshot: "A", targetCount: 9)],
            now: r1.dueAt
        )) { err in
            XCTAssertEqual(err as? PlanError, .targetBelowConfirmed(idA))
        }

        // Reject noPositiveTarget
        XCTAssertThrowsError(try engine.editPlan(
            &state,
            edits: [TargetEdit(targetId: idB, phraseSnapshot: "B", targetCount: 0)],
            now: r1.dueAt
        )) { err in
            XCTAssertEqual(err as? PlanError, .noPositiveTarget)
        }

        // Valid edit: remove A (confirmed=10 > 0 -> kept at end with targetCount=10), omit C (confirmed=0 -> dropped),
        // keep B with new snapshot ignored & new target 15, add D=10, change duration 7200, batchSize 5, mode .smartMix
        let editTime = r1.dueAt.addingTimeInterval(100)
        let liveBeforeEdit = try XCTUnwrap(state.reminder)
        let fx = try engine.editPlan(
            &state,
            edits: [
                TargetEdit(targetId: idB, phraseSnapshot: "MUTATED_IGNORED", targetCount: 15),
                TargetEdit(targetId: nil, phraseSnapshot: "D", targetCount: 10),
            ],
            durationSeconds: 7200,
            batchSize: 5,
            mode: .smartMix,
            now: editTime
        )

        XCTAssertEqual(state.session.planRevision, 1)
        XCTAssertEqual(state.session.rotationCursor, 0)
        XCTAssertEqual(state.session.mode, .smartMix)
        XCTAssertEqual(state.session.batchSize, 5)
        XCTAssertEqual(state.session.totalDurationSeconds, 7200, accuracy: 0.001)
        // activeUsed was editTime - t0 = 700 -> remainingActive = 7200 - 700 = 6500
        XCTAssertEqual(state.session.remainingActiveSeconds, 7200 - editTime.timeIntervalSince(t0), accuracy: 0.001)

        // Targets: [B (15, "B"), D (10, "D"), A (10, "A")]
        XCTAssertEqual(state.session.targets.map(\.phraseSnapshot), ["B", "D", "A"])
        XCTAssertEqual(state.session.targets.map(\.targetCount), [15, 10, 10])
        XCTAssertEqual(engine.totalCompleted(in: state), 10)
        XCTAssertEqual(engine.confirmed(for: state.session.targets[2], in: state), 10)

        let scheduledAfterEdit = try XCTUnwrap(state.reminder)
        XCTAssertEqual(scheduledAfterEdit.targetId, idB)
        XCTAssertEqual(fx, [
            .cancelNotification(requestId: liveBeforeEdit.notificationRequestId),
            .scheduleNotification(scheduledAfterEdit),
        ])
    }

    func testLateWakePastDeadlinePromotesToPendingAndConfirmsOrExpiresAfterGrace() throws {
        // 1 batch left, pause/resume so due lands after deadline -> late wake promotes to pending
        do {
            let engine = makeEngine(minInterval: 120, frequentFloor: 15, finalGrace: 300)
            let plan = Plan(
                entries: [PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 10)],
                durationSeconds: 300,
                batchSize: 10,
                mode: .grouped
            )
            var (state, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)

            // Pause at +240 -> 60s active budget left
            let pauseAt = t0.addingTimeInterval(240)
            _ = engine.pause(&state, reason: .manual, now: pauseAt)
            XCTAssertEqual(state.session.remainingActiveSeconds, 60, accuracy: 0.001)

            // Resume at +300 -> deadline is +360, floor is 120 so dueAt is +420 (> deadline!)
            let resumeAt = t0.addingTimeInterval(300)
            _ = engine.resume(&state, reasons: [.manual], now: resumeAt)
            let deadline = resumeAt.addingTimeInterval(60)
            let r = try XCTUnwrap(state.reminder)
            XCTAssertEqual(r.state, .scheduled)
            XCTAssertEqual(r.dueAt, resumeAt.addingTimeInterval(120))
            XCTAssertGreaterThan(r.dueAt, deadline)
            XCTAssertEqual(engine.nextWakeDate(state), deadline)

            // Advance late at dueAt + 10 (+430, past both deadline and dueAt) -> promoted to .pending
            let lateWake = r.dueAt.addingTimeInterval(10)
            let advFx = engine.advance(&state, now: lateWake)
            XCTAssertTrue(advFx.isEmpty)
            XCTAssertEqual(state.session.state, .active)
            let pending = try XCTUnwrap(state.reminder)
            XCTAssertEqual(pending.state, .pending)
            // expiresAt = min(t + w, max(t, deadline) + finalGrace) = min(420 + 120, 420 + 300) = +540
            let expectedExpiry = r.dueAt.addingTimeInterval(120)
            XCTAssertEqual(pending.expiresAt, expectedExpiry)
            XCTAssertEqual(engine.nextWakeDate(state), expectedExpiry)

            // Branch 1: confirm within grace succeeds
            var confirmState = state
            let cfx = engine.confirm(&confirmState, reminderId: pending.id, generation: pending.generation, now: expectedExpiry.addingTimeInterval(-1))
            XCTAssertEqual(cfx, [.cancelNotification(requestId: pending.notificationRequestId)])
            XCTAssertEqual(confirmState.session.state, .completed)
            XCTAssertEqual(engine.totalCompleted(in: confirmState), 10)

            // Branch 2: advance after grace -> timeExpired
            let expFx = engine.advance(&state, now: expectedExpiry)
            XCTAssertEqual(expFx, [.cancelNotification(requestId: pending.notificationRequestId)])
            XCTAssertEqual(state.session.state, .timeExpired)
            XCTAssertEqual(state.reminder?.state, .expired)
            XCTAssertNil(engine.nextWakeDate(state))
        }

        // Snoozed past deadline + late wake -> promotes to .pending with capped grace expiry
        do {
            let engine = makeEngine(minInterval: 120, frequentFloor: 15, finalGrace: 300)
            let plan = Plan(
                entries: [PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 10)],
                durationSeconds: 600,
                batchSize: 10,
                mode: .grouped
            )
            var (state, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
            let r0 = try XCTUnwrap(state.reminder) // due t0 + 600, plannedInterval 600
            // Simulate pending before deadline via edit/snooze: start with 2 batches so first is due at +300
            let plan2 = Plan(
                entries: [PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 20)],
                durationSeconds: 600,
                batchSize: 10,
                mode: .grouped
            )
            (state, _) = try engine.start(plan: plan2, now: t0, timeZone: .current, allowFrequent: false)
            let first = try XCTUnwrap(state.reminder) // due +300, planned 300
            _ = engine.advance(&state, now: first.dueAt)
            _ = engine.snooze(&state, reminderId: first.id, generation: 0, minutes: 10, now: first.dueAt) // snoozedUntil = t0 + 900 (> deadline +600)
            let deadline = t0.addingTimeInterval(600)
            XCTAssertEqual(engine.nextWakeDate(state), deadline)

            // Late wake at snoozedUntil + 10 -> promotes to pending with expiresAt = min(900+300, 900+300) = +1200
            let late = t0.addingTimeInterval(910)
            _ = engine.advance(&state, now: late)
            XCTAssertEqual(state.session.state, .active)
            XCTAssertEqual(state.reminder?.state, .pending)
            XCTAssertEqual(state.reminder?.expiresAt, t0.addingTimeInterval(1200))
            XCTAssertEqual(engine.nextWakeDate(state), t0.addingTimeInterval(1200))
            _ = r0 // silence unused warning
        }
    }

    func testStartThrowsIntervalTooShortWithAndWithoutAllowFrequent() throws {
        let engine = makeEngine(minInterval: 120, frequentFloor: 15, finalGrace: 300)

        // 10 batches in 600s -> 60s (< 120s)
        let frequentPlan = Plan(
            entries: [PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 10)],
            durationSeconds: 600,
            batchSize: 1,
            mode: .grouped
        )
        XCTAssertThrowsError(try engine.start(plan: frequentPlan, now: t0, timeZone: .current, allowFrequent: false)) { err in
            XCTAssertEqual(err as? PlanError, .intervalTooShort)
        }
        XCTAssertNoThrow(try engine.start(plan: frequentPlan, now: t0, timeZone: .current, allowFrequent: true))

        // Exact boundary 120s succeeds with allowFrequent: false
        let boundary120 = Plan(
            entries: [PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 5)],
            durationSeconds: 600,
            batchSize: 1,
            mode: .grouped
        )
        XCTAssertNoThrow(try engine.start(plan: boundary120, now: t0, timeZone: .current, allowFrequent: false))

        // 21 batches in 300s -> ~14.28s (< 15s) throws even with allowFrequent: true
        let tooFast = Plan(
            entries: [PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 21)],
            durationSeconds: 300,
            batchSize: 1,
            mode: .grouped
        )
        XCTAssertThrowsError(try engine.start(plan: tooFast, now: t0, timeZone: .current, allowFrequent: true)) { err in
            XCTAssertEqual(err as? PlanError, .intervalTooShort)
        }

        // Exact boundary 15s (20 batches in 300s) succeeds with allowFrequent: true
        let boundary15 = Plan(
            entries: [PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 20)],
            durationSeconds: 300,
            batchSize: 1,
            mode: .grouped
        )
        XCTAssertNoThrow(try engine.start(plan: boundary15, now: t0, timeZone: .current, allowFrequent: true))
    }

    func testEventTimeZoneAtConfirmAndLogManualAndStartInAsiaRiyadh() throws {
        let engine = makeEngine()
        let riyadh = TimeZone(identifier: "Asia/Riyadh")!
        let newYork = TimeZone(identifier: "America/New_York")!
        let london = TimeZone(identifier: "Europe/London")!

        let plan = Plan(
            entries: [PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 30)],
            durationSeconds: 3600,
            batchSize: 10,
            mode: .grouped
        )
        var (state, _) = try engine.start(plan: plan, now: t0, timeZone: riyadh, allowFrequent: false)
        XCTAssertEqual(state.session.timezoneId, "Asia/Riyadh")

        // confirm with timeZone == nil -> inherits session.timezoneId ("Asia/Riyadh")
        let r1 = try XCTUnwrap(state.reminder)
        _ = engine.advance(&state, now: r1.dueAt)
        _ = engine.confirm(&state, reminderId: r1.id, generation: 0, now: r1.dueAt)
        XCTAssertEqual(state.events.last?.timezoneId, "Asia/Riyadh")

        // confirm with explicit timeZone -> uses event-time timeZone
        let r2 = try XCTUnwrap(state.reminder)
        _ = engine.advance(&state, now: r2.dueAt)
        _ = engine.confirm(&state, reminderId: r2.id, generation: 0, now: r2.dueAt, timeZone: newYork)
        XCTAssertEqual(state.events.last?.timezoneId, "America/New_York")

        // logManual with timeZone == nil -> inherits "Asia/Riyadh"
        let idA = state.session.targets[0].id
        _ = engine.logManual(&state, targetId: idA, count: 3, now: r2.dueAt.addingTimeInterval(10))
        XCTAssertEqual(state.events.last?.timezoneId, "Asia/Riyadh")

        // logManual with explicit timeZone -> uses event-time timeZone
        _ = engine.logManual(&state, targetId: idA, count: 3, now: r2.dueAt.addingTimeInterval(20), timeZone: london)
        XCTAssertEqual(state.events.last?.timezoneId, "Europe/London")

        // Invalid session.timezoneId with timeZone == nil falls back to .current
        state.session.timezoneId = "Invalid/Timezone"
        _ = engine.logManual(&state, targetId: idA, count: 1, now: r2.dueAt.addingTimeInterval(30))
        XCTAssertEqual(state.events.last?.timezoneId, TimeZone.current.identifier)
    }

    func testConfirmWithZeroCreditedConsumesReminderWithoutZeroCountEvent() throws {
        let engine = makeEngine()
        let plan = Plan(
            entries: [
                PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 10),
                PlanEntry(phraseId: nil, phraseSnapshot: "B", target: 10),
            ],
            durationSeconds: 3600,
            batchSize: 10,
            mode: .smartMix
        )
        var (state, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
        let idA = state.session.targets[0].id
        let idB = state.session.targets[1].id
        let rA = try XCTUnwrap(state.reminder)
        _ = engine.advance(&state, now: rA.dueAt)

        // Inject a pre-existing manual completion for A (simulating target already fulfilled while reminder stayed pending)
        state.events.append(CompletionEvent(
            sessionId: state.session.id,
            targetId: idA,
            phraseId: nil,
            phraseSnapshot: "A",
            count: 10,
            source: .manual,
            createdAt: rA.dueAt,
            timezoneId: "UTC"
        ))
        let eventsBefore = state.events.count

        let fx = engine.confirm(&state, reminderId: rA.id, generation: 0, now: rA.dueAt.addingTimeInterval(5))
        // No zero-count event appended
        XCTAssertEqual(state.events.count, eventsBefore)
        XCTAssertFalse(state.events.contains { $0.count == 0 })
        // Rotation moved past A to B, and B was scheduled
        XCTAssertEqual(state.session.rotationCursor, 1)
        let rB = try XCTUnwrap(state.reminder)
        XCTAssertEqual(rB.targetId, idB)
        XCTAssertEqual(fx, [
            .cancelNotification(requestId: rA.notificationRequestId),
            .scheduleNotification(rB),
        ])

        // Duplicate confirm on rA is a no-op (reminder state is no longer live)
        let snapshot = state
        let dupFx = engine.confirm(&state, reminderId: rA.id, generation: 0, now: rA.dueAt.addingTimeInterval(6))
        XCTAssertTrue(dupFx.isEmpty)
        XCTAssertEqual(state, snapshot)
    }

    func testLogManualReissuePendingSetsDueAndExpiresAtAndEmitsMinimalEffects() throws {
        let engine = makeEngine(minInterval: 120, frequentFloor: 15, finalGrace: 300)
        let plan = Plan(
            entries: [PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 10)],
            durationSeconds: 600,
            batchSize: 10,
            mode: .grouped
        )
        var (state, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
        let idA = state.session.targets[0].id
        let r0 = try XCTUnwrap(state.reminder) // due t0 + 600 (== deadline), plannedInterval = 600
        let deadline = t0.addingTimeInterval(600)
        _ = engine.advance(&state, now: deadline) // pending, expiresAt = deadline + 300 = t0 + 900

        // Call logManual during final grace (even past old expiresAt if advance hasn't fired yet)
        let logTime = deadline.addingTimeInterval(350) // past old expiresAt (+900)!
        let res = engine.logManual(&state, targetId: idA, count: 4, now: logTime)
        XCTAssertEqual(res.credited, 4)

        let r1 = try XCTUnwrap(state.reminder)
        XCTAssertEqual(r1.state, .pending)
        XCTAssertEqual(r1.generation, 1)
        XCTAssertEqual(r1.count, 6)
        XCTAssertEqual(r1.dueAt, logTime)
        // pendingExpiry(logTime): min(logTime + 600, max(logTime, deadline) + 300) = logTime + 300
        let expectedExpires = logTime.addingTimeInterval(300)
        XCTAssertEqual(r1.expiresAt, expectedExpires)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(r1.expiresAt), r1.dueAt)
        // Final effect list must be minimal & exact: cancel old, schedule new, nothing else
        XCTAssertEqual(res.effects, [
            .cancelNotification(requestId: r0.notificationRequestId),
            .scheduleNotification(r1),
        ])

        // Also check scheduled reminder past deadline during logManual: no schedule+cancel pair for same new requestId
        var (state2, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
        let idA2 = state2.session.targets[0].id
        _ = engine.pause(&state2, reason: .manual, now: t0.addingTimeInterval(540)) // 60s left
        _ = engine.resume(&state2, reasons: [.manual], now: t0.addingTimeInterval(550)) // deadline +610, due +670
        let schedR = try XCTUnwrap(state2.reminder)
        // Call logManual at deadline + 5 (+615, before due +670) -> advance expires scheduled reminder
        let res2 = engine.logManual(&state2, targetId: idA2, count: 4, now: t0.addingTimeInterval(615))
        XCTAssertEqual(res2.credited, 4)
        XCTAssertEqual(state2.session.state, .timeExpired)
        // Must ONLY cancel schedR, never emit schedule(new) + cancel(new)
        XCTAssertEqual(res2.effects, [.cancelNotification(requestId: schedR.notificationRequestId)])
    }

    func testExtendCapsAtSevenDaysAndRejectsNonPositiveAndChecksActivePausedDone() throws {
        let engine = makeEngine()
        let plan = Plan(
            entries: [PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 20)],
            durationSeconds: 86_400, // 1 day
            batchSize: 10,
            mode: .grouped
        )
        var (state, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)

        // Non-positive and non-finite extensions are no-ops
        for bad in [0.0, -60.0, .nan, .infinity] {
            let before = state
            let fx = engine.extend(&state, by: bad, now: t0.addingTimeInterval(10))
            XCTAssertTrue(fx.isEmpty)
            XCTAssertEqual(state, before)
        }

        // Extend active: re-anchors lastActiveAt and adds seconds
        let t1 = t0.addingTimeInterval(1000)
        _ = engine.extend(&state, by: 600, now: t1)
        XCTAssertEqual(state.session.lastActiveAt, t1)
        XCTAssertEqual(state.session.totalDurationSeconds, 86_400 + 600, accuracy: 0.001)
        XCTAssertEqual(state.session.remainingActiveSeconds, 86_400 - 1000 + 600, accuracy: 0.001)

        // Extend paused: keeps lastActiveAt nil, adds seconds, empty effects
        _ = engine.pause(&state, reason: .manual, now: t1.addingTimeInterval(500))
        let pausedRem = state.session.remainingActiveSeconds
        let pausedTotal = state.session.totalDurationSeconds
        let pauseExtendFx = engine.extend(&state, by: 300, now: t1.addingTimeInterval(600))
        XCTAssertTrue(pauseExtendFx.isEmpty)
        XCTAssertNil(state.session.lastActiveAt)
        XCTAssertEqual(state.session.remainingActiveSeconds, pausedRem + 300, accuracy: 0.001)
        XCTAssertEqual(state.session.totalDurationSeconds, pausedTotal + 300, accuracy: 0.001)

        // Cap at 7 days (604_800 s)
        let sevenDays = 7.0 * 86_400.0
        let remainingHeadroom = sevenDays - state.session.totalDurationSeconds
        _ = engine.extend(&state, by: sevenDays, now: t1.addingTimeInterval(700))
        XCTAssertEqual(state.session.totalDurationSeconds, sevenDays, accuracy: 0.001)
        XCTAssertEqual(state.session.remainingActiveSeconds, pausedRem + 300 + remainingHeadroom, accuracy: 0.001)

        // Further extend at 7-day cap is a no-op
        let atCapSnapshot = state
        XCTAssertTrue(engine.extend(&state, by: 600, now: t1.addingTimeInterval(800)).isEmpty)
        XCTAssertEqual(state, atCapSnapshot)

        // Extend at 7-day cap on timeExpired does NOT revive
        _ = engine.resume(&state, reasons: [.manual], now: t1.addingTimeInterval(800))
        _ = engine.advance(&state, now: t1.addingTimeInterval(800 + sevenDays))
        XCTAssertEqual(state.session.state, .timeExpired)
        let expiredAtCap = state
        XCTAssertTrue(engine.extend(&state, by: 600, now: t1.addingTimeInterval(800 + sevenDays + 10)).isEmpty)
        XCTAssertEqual(state, expiredAtCap)

        // Extend rejected when remainingBatches == 0 (completed) and on ended
        var (doneState, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
        let idA = doneState.session.targets[0].id
        _ = engine.logManual(&doneState, targetId: idA, count: 20, now: t0.addingTimeInterval(10))
        XCTAssertEqual(doneState.session.state, .completed)
        let doneBefore = doneState
        XCTAssertTrue(engine.extend(&doneState, by: 600, now: t0.addingTimeInterval(20)).isEmpty)
        XCTAssertEqual(doneState, doneBefore)

        var (endedState, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
        _ = engine.end(&endedState, now: t0.addingTimeInterval(10))
        let endedBefore = endedState
        XCTAssertTrue(engine.extend(&endedState, by: 600, now: t0.addingTimeInterval(20)).isEmpty)
        XCTAssertEqual(endedState, endedBefore)

        // Extend rejected when remainingBatches == 0 even if state is still active (before advance)
        var (zeroBatchActive, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
        let zeroBatchTargetId = zeroBatchActive.session.targets[0].id
        zeroBatchActive.events.append(CompletionEvent(
            sessionId: zeroBatchActive.session.id,
            targetId: zeroBatchTargetId,
            phraseId: nil,
            phraseSnapshot: "A",
            count: 20,
            source: .manual,
            createdAt: t0,
            timezoneId: "UTC"
        ))
        let zeroBatchBefore = zeroBatchActive
        XCTAssertTrue(engine.extend(&zeroBatchActive, by: 600, now: t0.addingTimeInterval(10)).isEmpty)
        XCTAssertEqual(zeroBatchActive, zeroBatchBefore)
    }

    func testEditPlanDuplicateIdsErrorsDurationFormulaAndSingleMode() throws {
        let engine = makeEngine()
        let plan = Plan(
            entries: [
                PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 20),
                PlanEntry(phraseId: nil, phraseSnapshot: "B", target: 20),
            ],
            durationSeconds: 3600,
            batchSize: 10,
            mode: .grouped
        )
        var (state, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
        let idA = state.session.targets[0].id
        let idB = state.session.targets[1].id

        // Errors do not mutate state
        let beforeErrors = state
        XCTAssertThrowsError(try engine.editPlan(
            &state,
            edits: [TargetEdit(targetId: nil, phraseSnapshot: "   \n ", targetCount: 5)],
            now: t0
        )) { XCTAssertEqual($0 as? PlanError, .emptyPhrase) }
        XCTAssertEqual(state, beforeErrors)

        XCTAssertThrowsError(try engine.editPlan(
            &state,
            edits: [TargetEdit(targetId: idA, phraseSnapshot: "A", targetCount: -1)],
            now: t0
        )) { XCTAssertEqual($0 as? PlanError, .negativeTarget) }
        XCTAssertEqual(state, beforeErrors)

        XCTAssertThrowsError(try engine.editPlan(
            &state,
            edits: [TargetEdit(targetId: idA, phraseSnapshot: "A", targetCount: 100_001)],
            now: t0
        )) { XCTAssertEqual($0 as? PlanError, .negativeTarget) }
        XCTAssertEqual(state, beforeErrors)

        XCTAssertThrowsError(try engine.editPlan(
            &state,
            edits: [TargetEdit(targetId: idA, phraseSnapshot: "A", targetCount: Int.max)],
            now: t0
        )) { XCTAssertEqual($0 as? PlanError, .negativeTarget) }
        XCTAssertEqual(state, beforeErrors)

        for badDur in [299.0, 86_401.0, .nan] {
            XCTAssertThrowsError(try engine.editPlan(
                &state,
                edits: [TargetEdit(targetId: idA, phraseSnapshot: "A", targetCount: 10)],
                durationSeconds: badDur,
                now: t0
            )) { XCTAssertEqual($0 as? PlanError, .invalidDuration) }
            XCTAssertEqual(state, beforeErrors)
        }

        for badBatch in [0, -5, 10_001, Int.max] {
            XCTAssertThrowsError(try engine.editPlan(
                &state,
                edits: [TargetEdit(targetId: idA, phraseSnapshot: "A", targetCount: 10)],
                batchSize: badBatch,
                now: t0
            )) { XCTAssertEqual($0 as? PlanError, .invalidBatchSize) }
            XCTAssertEqual(state, beforeErrors)
        }

        // Duplicate non-nil targetId: first has 0, second has 10 -> keeps only first (0) -> throws .noPositiveTarget
        XCTAssertThrowsError(try engine.editPlan(
            &state,
            edits: [
                TargetEdit(targetId: idA, phraseSnapshot: "A", targetCount: 0),
                TargetEdit(targetId: idA, phraseSnapshot: "A", targetCount: 10),
            ],
            now: t0
        )) { XCTAssertEqual($0 as? PlanError, .noPositiveTarget) }
        XCTAssertEqual(state, beforeErrors)

        // Duplicate non-nil targetId (both existing and new): keeps only the FIRST edit
        let newExplicitId = UUID(uuidString: "00000000-0000-0000-0000-999999999999")!
        _ = try engine.editPlan(
            &state,
            edits: [
                TargetEdit(targetId: idA, phraseSnapshot: "A", targetCount: 15),
                TargetEdit(targetId: idA, phraseSnapshot: "A", targetCount: 25),
                TargetEdit(targetId: newExplicitId, phraseSnapshot: "First", targetCount: 5),
                TargetEdit(targetId: newExplicitId, phraseSnapshot: "Second", targetCount: 99),
            ],
            now: t0.addingTimeInterval(100)
        )
        XCTAssertEqual(state.session.targets.map(\.id), [idA, newExplicitId])
        XCTAssertEqual(state.session.targets.map(\.targetCount), [15, 5])
        XCTAssertEqual(state.session.targets.map(\.phraseSnapshot), ["A", "First"])

        // Mode change to .single forces batch count 1, and duration shrink clamps remainingActive to max(0, newDur - used)
        // Used so far: 100 + 500 = 600s. Change duration to 300s -> remainingActive = max(0, 300 - 600) = 0 -> timeExpired
        _ = try engine.editPlan(
            &state,
            edits: [
                TargetEdit(targetId: idA, phraseSnapshot: "A", targetCount: 15),
                TargetEdit(targetId: idB, phraseSnapshot: "B", targetCount: 5),
            ],
            durationSeconds: 1800,
            batchSize: 10,
            mode: .single,
            now: t0.addingTimeInterval(600)
        )
        XCTAssertEqual(state.session.mode, .single)
        XCTAssertEqual(state.session.effectiveBatchSize, 1)
        XCTAssertEqual(state.reminder?.count, 1)
        // oldTotal = 3600, currentRemaining = 3600 - 600 = 3000 -> activeUsed = 600 -> newRemaining = 1800 - 600 = 1200
        XCTAssertEqual(state.session.remainingActiveSeconds, 1200, accuracy: 0.001)

        // Shrink below activeUsed (600 + 200 = 800 used; newDuration = 500 -> remaining = 0 -> timeExpired)
        _ = try engine.editPlan(
            &state,
            edits: [TargetEdit(targetId: idA, phraseSnapshot: "A", targetCount: 15)],
            durationSeconds: 500,
            now: t0.addingTimeInterval(800)
        )
        XCTAssertEqual(state.session.remainingActiveSeconds, 0, accuracy: 0.001)
        XCTAssertEqual(state.session.state, .timeExpired)
    }

    func testNoMutationOnRejectForInvalidIdsGenerationsMinutesAndFinishedStates() throws {
        let engine = makeEngine()
        let plan = Plan(
            entries: [PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 20)],
            durationSeconds: 1200,
            batchSize: 10,
            mode: .grouped
        )
        var (state, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
        let r = try XCTUnwrap(state.reminder)
        _ = engine.advance(&state, now: r.dueAt) // pending
        let wrongId = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!

        // Wrong ID & stale generation
        let before = state
        XCTAssertTrue(engine.confirm(&state, reminderId: wrongId, generation: 0, now: r.dueAt).isEmpty)
        XCTAssertEqual(state, before)
        XCTAssertTrue(engine.confirm(&state, reminderId: r.id, generation: 99, now: r.dueAt).isEmpty)
        XCTAssertEqual(state, before)
        XCTAssertTrue(engine.snooze(&state, reminderId: wrongId, generation: 0, minutes: 5, now: r.dueAt).isEmpty)
        XCTAssertEqual(state, before)
        XCTAssertTrue(engine.snooze(&state, reminderId: r.id, generation: 99, minutes: 5, now: r.dueAt).isEmpty)
        XCTAssertEqual(state, before)
        XCTAssertTrue(engine.snooze(&state, reminderId: r.id, generation: 0, minutes: 0, now: r.dueAt).isEmpty)
        XCTAssertEqual(state, before)
        XCTAssertTrue(engine.snooze(&state, reminderId: r.id, generation: 0, minutes: -5, now: r.dueAt).isEmpty)
        XCTAssertEqual(state, before)
        XCTAssertTrue(engine.skip(&state, reminderId: wrongId, generation: 0, now: r.dueAt).isEmpty)
        XCTAssertEqual(state, before)
        XCTAssertTrue(engine.skip(&state, reminderId: r.id, generation: 99, now: r.dueAt).isEmpty)
        XCTAssertEqual(state, before)
        let badLog = engine.logManual(&state, targetId: wrongId, count: 5, now: r.dueAt)
        XCTAssertEqual(badLog.credited, 0)
        XCTAssertTrue(badLog.effects.isEmpty)
        XCTAssertEqual(state, before)

        // Pause/end on finished states (.ended, .timeExpired, .completed) are no-ops
        var endedState = state
        _ = engine.end(&endedState, now: r.dueAt)
        let endedBefore = endedState
        XCTAssertTrue(engine.pause(&endedState, reason: .manual, now: r.dueAt.addingTimeInterval(10)).isEmpty)
        XCTAssertEqual(endedState, endedBefore)
        XCTAssertTrue(engine.end(&endedState, now: r.dueAt.addingTimeInterval(10)).isEmpty)
        XCTAssertEqual(endedState, endedBefore)
        XCTAssertTrue(engine.confirm(&endedState, reminderId: r.id, generation: 0, now: r.dueAt.addingTimeInterval(10)).isEmpty)
        XCTAssertEqual(endedState, endedBefore)
        XCTAssertTrue(engine.snooze(&endedState, reminderId: r.id, generation: 0, minutes: 5, now: r.dueAt.addingTimeInterval(10)).isEmpty)
        XCTAssertEqual(endedState, endedBefore)
        XCTAssertTrue(engine.skip(&endedState, reminderId: r.id, generation: 0, now: r.dueAt.addingTimeInterval(10)).isEmpty)
        XCTAssertEqual(endedState, endedBefore)

        var expiredState = state
        _ = engine.advance(&expiredState, now: t0.addingTimeInterval(2000))
        XCTAssertEqual(expiredState.session.state, .timeExpired)
        let expiredBefore = expiredState
        XCTAssertTrue(engine.pause(&expiredState, reason: .manual, now: t0.addingTimeInterval(2010)).isEmpty)
        XCTAssertEqual(expiredState, expiredBefore)
        XCTAssertTrue(engine.end(&expiredState, now: t0.addingTimeInterval(2010)).isEmpty)
        XCTAssertEqual(expiredState, expiredBefore)
        let expLog = engine.logManual(&expiredState, targetId: state.session.targets[0].id, count: 5, now: t0.addingTimeInterval(2010))
        XCTAssertEqual(expLog.credited, 0)
        XCTAssertTrue(expLog.effects.isEmpty)
        XCTAssertEqual(expiredState, expiredBefore)
    }

    func testSnoozeDuringDeadlineSkipScheduledPauseInGraceAndLogManualPausedOrSnoozed() throws {
        // 1. Snooze during/after deadline rejected; pause during final grace then resume -> timeExpired
        do {
            let engine = makeEngine(minInterval: 120, frequentFloor: 15, finalGrace: 300)
            let plan = Plan(
                entries: [PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 10)],
                durationSeconds: 600,
                batchSize: 10,
                mode: .grouped
            )
            var (state, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
            let deadline = t0.addingTimeInterval(600)
            let r = try XCTUnwrap(state.reminder)
            _ = engine.advance(&state, now: deadline)
            XCTAssertEqual(state.reminder?.state, .pending)

            // Snooze at deadline and after deadline rejected
            let before = state
            XCTAssertTrue(engine.snooze(&state, reminderId: r.id, generation: 0, minutes: 5, now: deadline).isEmpty)
            XCTAssertEqual(state, before)
            XCTAssertTrue(engine.snooze(&state, reminderId: r.id, generation: 0, minutes: 5, now: deadline.addingTimeInterval(60)).isEmpty)
            XCTAssertEqual(state, before)

            // Pause during final grace -> cancels reminder, remainingActiveSeconds == 0
            let pauseFx = engine.pause(&state, reason: .manual, now: deadline.addingTimeInterval(60))
            XCTAssertEqual(pauseFx, [.cancelNotification(requestId: r.notificationRequestId)])
            XCTAssertEqual(state.session.state, .paused)
            XCTAssertEqual(state.session.remainingActiveSeconds, 0, accuracy: 0.001)
            XCTAssertEqual(state.reminder?.state, .canceled)

            // Resume -> remainingActive == 0 -> immediately timeExpired
            let resumeTime = deadline.addingTimeInterval(120)
            let resFx = engine.resume(&state, reasons: [.manual], now: resumeTime)
            XCTAssertTrue(resFx.isEmpty)
            XCTAssertEqual(state.session.state, .timeExpired)
            XCTAssertEqual(state.session.endedAt, resumeTime)
        }

        // 2. Skip on .scheduled, confirm on .snoozed before snoozedUntil, logManual on .snoozed & while .paused
        do {
            let engine = makeEngine()
            let plan = Plan(
                entries: [
                    PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 10),
                    PlanEntry(phraseId: nil, phraseSnapshot: "B", target: 10),
                ],
                durationSeconds: 3600,
                batchSize: 10,
                mode: .smartMix
            )
            var (state, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
            let idA = state.session.targets[0].id
            let idB = state.session.targets[1].id
            let rA = try XCTUnwrap(state.reminder)
            XCTAssertEqual(rA.state, .scheduled)

            // Skip while .scheduled
            let skipFx = engine.skip(&state, reminderId: rA.id, generation: 0, now: t0.addingTimeInterval(60))
            let rB = try XCTUnwrap(state.reminder)
            XCTAssertEqual(rB.targetId, idB)
            XCTAssertEqual(state.session.rotationCursor, 1)
            XCTAssertEqual(skipFx, [
                .cancelNotification(requestId: rA.notificationRequestId),
                .scheduleNotification(rB),
            ])

            // Advance B to pending, snooze it, then logManual reducing remaining -> keeps snoozedUntil
            _ = engine.advance(&state, now: rB.dueAt)
            let snoozeAt = rB.dueAt.addingTimeInterval(5)
            _ = engine.snooze(&state, reminderId: rB.id, generation: 0, minutes: 10, now: snoozeAt)
            let snoozedR = try XCTUnwrap(state.reminder)
            XCTAssertEqual(snoozedR.state, .snoozed)
            let expectedSnoozedUntil = snoozeAt.addingTimeInterval(600)

            let logSnoozed = engine.logManual(&state, targetId: idB, count: 4, now: snoozeAt.addingTimeInterval(30))
            XCTAssertEqual(logSnoozed.credited, 4)
            let reissuedSnoozed = try XCTUnwrap(state.reminder)
            XCTAssertEqual(reissuedSnoozed.state, .snoozed)
            XCTAssertEqual(reissuedSnoozed.generation, 2)
            XCTAssertEqual(reissuedSnoozed.count, 6)
            XCTAssertEqual(reissuedSnoozed.snoozedUntil, expectedSnoozedUntil)
            XCTAssertEqual(logSnoozed.effects, [
                .cancelNotification(requestId: snoozedR.notificationRequestId),
                .scheduleNotification(reissuedSnoozed),
            ])

            // Confirm on .snoozed before snoozedUntil succeeds
            let confirmBeforeDue = engine.confirm(&state, reminderId: reissuedSnoozed.id, generation: 2, now: snoozeAt.addingTimeInterval(60))
            XCTAssertEqual(engine.confirmed(for: state.session.targets[1], in: state), 10)
            XCTAssertFalse(confirmBeforeDue.isEmpty)

            // Pause, then logManual while paused, then complete while paused
            _ = engine.pause(&state, reason: .manual, now: snoozeAt.addingTimeInterval(70))
            let pausedLog1 = engine.logManual(&state, targetId: idA, count: 4, now: snoozeAt.addingTimeInterval(80))
            XCTAssertEqual(pausedLog1.credited, 4)
            XCTAssertTrue(pausedLog1.effects.isEmpty)
            XCTAssertEqual(state.session.state, .paused)

            let pausedLog2 = engine.logManual(&state, targetId: idA, count: 6, now: snoozeAt.addingTimeInterval(90))
            XCTAssertEqual(pausedLog2.credited, 6)
            XCTAssertTrue(pausedLog2.effects.isEmpty)
            XCTAssertEqual(state.session.state, .completed)
            XCTAssertEqual(state.session.endedAt, snoozeAt.addingTimeInterval(90))
            XCTAssertNil(state.session.lastActiveAt)
        }
    }

    func testNextWakeDateAndDerivedHelpersAndManualOutsideSession() throws {
        let engine = makeEngine()
        let plan = Plan(
            entries: [PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 20)],
            durationSeconds: 600,
            batchSize: 10,
            mode: .grouped
        )
        var (state, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)
        let r1 = try XCTUnwrap(state.reminder)

        XCTAssertEqual(engine.nextWakeDate(state), r1.dueAt) // +300 < deadline +600
        XCTAssertEqual(engine.projectedEnd(in: state, now: t0.addingTimeInterval(100)), t0.addingTimeInterval(600))
        XCTAssertTrue(engine.isOnTrack(in: state, now: t0))

        // Advance to pending -> wake is expiresAt (+600)
        _ = engine.advance(&state, now: r1.dueAt)
        XCTAssertEqual(engine.nextWakeDate(state), t0.addingTimeInterval(600))

        // Snooze past deadline -> nextWakeDate is deadline (600), not snoozedUntil
        _ = engine.snooze(&state, reminderId: r1.id, generation: 0, minutes: 10, now: r1.dueAt)
        XCTAssertEqual(engine.nextWakeDate(state), t0.addingTimeInterval(600))

        // Outside session manual event
        let phrase = Phrase(textAr: SeedPhrases.testimony, isCustom: true, sortOrder: 0, createdAt: t0)
        let outside = SessionEngine.manualEventOutsideSession(
            phrase: phrase,
            count: 33,
            now: t0,
            timeZone: TimeZone(identifier: "Asia/Riyadh")!
        )
        XCTAssertNil(outside.sessionId)
        XCTAssertNil(outside.targetId)
        XCTAssertEqual(outside.phraseId, phrase.id)
        XCTAssertEqual(outside.phraseSnapshot, SeedPhrases.testimony)
        XCTAssertEqual(outside.count, 33)
        XCTAssertEqual(outside.source, .manual)
        XCTAssertEqual(outside.timezoneId, "Asia/Riyadh")
    }

    func testRandomizedLCGSimulationInvariantsNeverTwoLiveReminders() throws {
        // 50 seeded runs with allowFrequent, up to 3h jumps, occasional -5 min rollbacks,
        // and random actions checking all engine invariants after every step.
        for seed in 0..<50 {
            var lcg: UInt64 = 0x5DEECE66D &+ UInt64(seed &+ 1) &* 0x9E3779B97F4A7C15
            func nextRand(_ bound: UInt64) -> Int {
                lcg = lcg &* 6364136223846793005 &+ 1442695040888963407
                return Int((lcg >> 32) % bound)
            }

            let engine = makeEngine()
            let allowFrequent = (seed % 2 == 1)
            let mode: ReminderMode = [.grouped, .smartMix, .single][seed % 3]
            let duration: TimeInterval = allowFrequent ? 1800 : 14_400
            let plan = Plan(
                entries: [
                    PlanEntry(phraseId: nil, phraseSnapshot: SeedPhrases.all[0].ar, target: 25),
                    PlanEntry(phraseId: nil, phraseSnapshot: SeedPhrases.all[1].ar, target: 17),
                    PlanEntry(phraseId: nil, phraseSnapshot: SeedPhrases.all[2].ar, target: 12),
                ],
                durationSeconds: duration,
                batchSize: 5,
                mode: mode
            )
            var now = t0
            var (state, initialFx) = try engine.start(
                plan: plan,
                now: now,
                timeZone: TimeZone(identifier: "Asia/Riyadh")!,
                allowFrequent: allowFrequent
            )
            var osNotifications: Set<String> = []
            var totalCredits = 0

            func applyEffects(_ effects: [EngineEffect]) {
                for effect in effects {
                    switch effect {
                    case .scheduleNotification(let r):
                        osNotifications.insert(r.notificationRequestId)
                    case .cancelNotification(let reqId):
                        osNotifications.remove(reqId)
                    }
                }
            }

            func assertInvariants(step: Int) {
                XCTAssertLessThanOrEqual(osNotifications.count, 1, "seed \(seed) step \(step): >1 live notification")
                if let r = state.reminder, r.state.isLive {
                    XCTAssertEqual(osNotifications, [r.notificationRequestId], "seed \(seed) step \(step)")
                    XCTAssertEqual(state.session.state, .active, "seed \(seed) step \(step)")
                } else {
                    XCTAssertTrue(osNotifications.isEmpty, "seed \(seed) step \(step)")
                }
                if state.session.state != .active {
                    XCTAssertFalse(state.reminder?.state.isLive == true, "seed \(seed) step \(step): live reminder when not active")
                    XCTAssertNil(state.session.lastActiveAt, "seed \(seed) step \(step)")
                } else {
                    XCTAssertNotNil(state.session.lastActiveAt, "seed \(seed) step \(step)")
                }
                for target in state.session.targets {
                    XCTAssertLessThanOrEqual(engine.confirmed(for: target, in: state), target.targetCount, "seed \(seed) step \(step)")
                }
                XCTAssertEqual(engine.totalCompleted(in: state), totalCredits, "seed \(seed) step \(step): total events != sum of credits")
                XCTAssertTrue(state.events.allSatisfy { $0.count > 0 }, "seed \(seed) step \(step): zero-count event")
                let reminderEvents = state.events.compactMap(\.reminderId)
                XCTAssertEqual(Set(reminderEvents).count, reminderEvents.count, "seed \(seed) step \(step): duplicate reminder event")
                if !state.session.targets.isEmpty {
                    XCTAssertGreaterThanOrEqual(state.session.rotationCursor, 0, "seed \(seed) step \(step)")
                    XCTAssertLessThan(state.session.rotationCursor, state.session.targets.count, "seed \(seed) step \(step)")
                }
                XCTAssertGreaterThanOrEqual(state.session.remainingActiveSeconds, 0, "seed \(seed) step \(step)")
                XCTAssertGreaterThanOrEqual(engine.remainingActive(in: state, now: now), 0, "seed \(seed) step \(step)")
            }

            applyEffects(initialFx)
            assertInvariants(step: 0)

            for step in 1...200 {
                if state.session.state == .completed || state.session.state == .ended {
                    break
                }

                // Occasional clock rollback (-5 min), large jump (up to 3h), or normal step (1..300s)
                let timeRoll = nextRand(20)
                let dt: TimeInterval
                if timeRoll == 0 {
                    dt = -300
                } else if timeRoll == 1 {
                    dt = TimeInterval(nextRand(10_800) + 1)
                } else {
                    dt = TimeInterval(nextRand(300) + 1)
                }
                now = now.addingTimeInterval(dt)

                let action = nextRand(12)
                switch action {
                case 0, 1, 2:
                    applyEffects(engine.advance(&state, now: now))
                case 3, 4:
                    if let r = state.reminder {
                        let gen = nextRand(5) == 0 ? max(0, r.generation - 1) : r.generation
                        let eventsBefore = state.events.count
                        applyEffects(engine.confirm(&state, reminderId: r.id, generation: gen, now: now))
                        if state.events.count > eventsBefore {
                            totalCredits += state.events.last?.count ?? 0
                        }
                    }
                case 5:
                    if let r = state.reminder {
                        let mins = nextRand(5) == 0 ? 0 : (nextRand(10) + 1)
                        applyEffects(engine.snooze(&state, reminderId: r.id, generation: r.generation, minutes: mins, now: now))
                    }
                case 6:
                    if let r = state.reminder {
                        applyEffects(engine.skip(&state, reminderId: r.id, generation: r.generation, now: now))
                    }
                case 7:
                    if !state.session.targets.isEmpty {
                        let idx = nextRand(UInt64(state.session.targets.count))
                        let target = state.session.targets[idx]
                        let res = engine.logManual(&state, targetId: target.id, count: nextRand(5) + 1, now: now)
                        totalCredits += res.credited
                        applyEffects(res.effects)
                    }
                case 8:
                    if state.session.state == .active {
                        let reasons: [PauseReason] = [.manual, .sleep, .quietHours]
                        applyEffects(engine.pause(&state, reason: reasons[nextRand(UInt64(reasons.count))], now: now))
                    } else if state.session.state == .paused {
                        applyEffects(engine.resume(&state, reasons: Set(PauseReason.allCases), now: now))
                    }
                case 9:
                    applyEffects(engine.extend(&state, by: TimeInterval(nextRand(1800) + 60), now: now))
                case 10:
                    if state.session.state == .active || state.session.state == .paused {
                        var edits = state.session.targets.map { t in
                            let conf = engine.confirmed(for: t, in: state)
                            return TargetEdit(targetId: t.id, phraseSnapshot: t.phraseSnapshot, targetCount: max(conf, t.targetCount + nextRand(3)))
                        }
                        if nextRand(3) == 0 {
                            edits.append(TargetEdit(targetId: nil, phraseSnapshot: SeedPhrases.testimony, targetCount: 5))
                        }
                        let newMode: ReminderMode? = nextRand(3) == 0 ? [.grouped, .smartMix, .single][nextRand(3)] : nil
                        let newBatch: Int? = nextRand(3) == 0 ? (nextRand(6) + 1) : nil
                        let newDur: TimeInterval? = nextRand(3) == 0 ? TimeInterval((nextRand(10) + 1) * 600) : nil
                        if let fx = try? engine.editPlan(&state, edits: edits, durationSeconds: newDur, batchSize: newBatch, mode: newMode, now: now) {
                            applyEffects(fx)
                        }
                    }
                default:
                    applyEffects(engine.advance(&state, now: now))
                }

                assertInvariants(step: step)
            }
        }
    }
}
