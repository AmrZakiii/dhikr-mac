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
            entries: [PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 20)],
            durationSeconds: 1200,
            batchSize: 10,
            mode: .grouped
        )
        var (state, _) = try engine.start(plan: plan, now: t0, timeZone: .current, allowFrequent: false)

        let earlier = t0.addingTimeInterval(-500)
        XCTAssertEqual(engine.remainingActive(in: state, now: earlier), 1200, accuracy: 0.001)

        _ = engine.advance(&state, now: earlier)
        XCTAssertEqual(state.session.state, .active)
        XCTAssertEqual(state.session.remainingActiveSeconds, 1200, accuracy: 0.001)

        _ = engine.pause(&state, reason: .manual, now: earlier)
        XCTAssertEqual(state.session.remainingActiveSeconds, 1200, accuracy: 0.001)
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
        // Simple deterministic LCG (no Foundation random)
        var lcg: UInt64 = 0x5DEECE66D
        func nextRand(_ bound: UInt64) -> Int {
            lcg = lcg &* 6364136223846793005 &+ 1442695040888963407
            return Int((lcg >> 32) % bound)
        }

        for run in 0..<10 {
            let engine = makeEngine()
            let mode: ReminderMode = [.grouped, .smartMix, .single][run % 3]
            let plan = Plan(
                entries: [
                    PlanEntry(phraseId: nil, phraseSnapshot: SeedPhrases.all[0].ar, target: 25),
                    PlanEntry(phraseId: nil, phraseSnapshot: SeedPhrases.all[1].ar, target: 17),
                    PlanEntry(phraseId: nil, phraseSnapshot: SeedPhrases.all[2].ar, target: 12),
                ],
                durationSeconds: 14_400,
                batchSize: 5,
                mode: mode
            )
            var now = t0
            var (state, initialFx) = try engine.start(plan: plan, now: now, timeZone: .current, allowFrequent: false)
            var osNotifications: Set<String> = []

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
                XCTAssertLessThanOrEqual(osNotifications.count, 1, "run \(run) step \(step): >1 live notification")
                if let r = state.reminder, r.state.isLive {
                    XCTAssertEqual(osNotifications, [r.notificationRequestId], "run \(run) step \(step)")
                    XCTAssertEqual(state.session.state, .active, "run \(run) step \(step)")
                } else {
                    XCTAssertTrue(osNotifications.isEmpty, "run \(run) step \(step)")
                }
                if state.session.state == .active {
                    XCTAssertNotNil(state.session.lastActiveAt, "run \(run) step \(step)")
                } else {
                    XCTAssertNil(state.session.lastActiveAt, "run \(run) step \(step)")
                }
                for target in state.session.targets {
                    XCTAssertLessThanOrEqual(engine.confirmed(for: target, in: state), target.targetCount)
                }
                let reminderEvents = state.events.compactMap(\.reminderId)
                XCTAssertEqual(Set(reminderEvents).count, reminderEvents.count, "duplicate reminder event")
                XCTAssertGreaterThanOrEqual(state.session.remainingActiveSeconds, 0)
                XCTAssertGreaterThanOrEqual(engine.remainingActive(in: state, now: now), 0)
            }

            applyEffects(initialFx)
            assertInvariants(step: 0)

            for step in 1...400 {
                if state.session.state == .completed || state.session.state == .ended {
                    break
                }
                let dt = TimeInterval(nextRand(240) + 1)
                now = now.addingTimeInterval(dt)

                let action = nextRand(10)
                switch action {
                case 0, 1, 2:
                    applyEffects(engine.advance(&state, now: now))
                case 3, 4:
                    if let r = state.reminder {
                        let gen = nextRand(5) == 0 ? max(0, r.generation - 1) : r.generation
                        applyEffects(engine.confirm(&state, reminderId: r.id, generation: gen, now: now))
                    }
                case 5:
                    if let r = state.reminder {
                        applyEffects(engine.snooze(&state, reminderId: r.id, generation: r.generation, minutes: 5, now: now))
                    }
                case 6:
                    if let r = state.reminder {
                        applyEffects(engine.skip(&state, reminderId: r.id, generation: r.generation, now: now))
                    }
                case 7:
                    let idx = nextRand(UInt64(state.session.targets.count))
                    let target = state.session.targets[idx]
                    let res = engine.logManual(&state, targetId: target.id, count: nextRand(5) + 1, now: now)
                    applyEffects(res.effects)
                case 8:
                    if state.session.state == .active {
                        applyEffects(engine.pause(&state, reason: nextRand(2) == 0 ? .manual : .sleep, now: now))
                    } else if state.session.state == .paused {
                        applyEffects(engine.resume(&state, reasons: [.manual, .sleep], now: now))
                    } else if state.session.state == .timeExpired {
                        applyEffects(engine.extend(&state, by: 600, now: now))
                    }
                default:
                    if state.session.state == .active || state.session.state == .paused {
                        let edits = state.session.targets.map { t in
                            let conf = engine.confirmed(for: t, in: state)
                            return TargetEdit(targetId: t.id, phraseSnapshot: t.phraseSnapshot, targetCount: max(conf, t.targetCount))
                        }
                        if let fx = try? engine.editPlan(&state, edits: edits, now: now) {
                            applyEffects(fx)
                        }
                    }
                }

                assertInvariants(step: step)
            }
        }
    }
}
