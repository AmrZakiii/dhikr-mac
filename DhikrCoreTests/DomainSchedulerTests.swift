import XCTest
@testable import DhikrCore

final class DomainSchedulerTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeSession(
        mode: ReminderMode,
        batchSize: Int,
        targets: [(UUID, String, Int)],
        cursor: Int = 0
    ) -> Session {
        let sessionTargets = targets.enumerated().map { idx, item in
            SessionTarget(
                id: item.0,
                phraseId: nil,
                phraseSnapshot: item.1,
                targetCount: item.2,
                sortOrder: idx
            )
        }
        return Session(
            id: UUID(),
            presetId: nil,
            startedAt: baseDate,
            state: .active,
            totalDurationSeconds: 3600,
            remainingActiveSeconds: 3600,
            lastActiveAt: baseDate,
            rotationCursor: cursor,
            timezoneId: "UTC",
            mode: mode,
            batchSize: batchSize,
            allowFrequent: false,
            targets: sessionTargets
        )
    }

    func testGroupedOrder12And7Batch5() {
        let idA = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let idB = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let session = makeSession(mode: .grouped, batchSize: 5, targets: [
            (idA, SeedPhrases.all[0].ar, 12),
            (idB, SeedPhrases.all[1].ar, 7),
        ])

        var events: [CompletionEvent] = []
        var picked: [(Int, Int)] = []

        while let next = Scheduler.nextBatch(session: session, events: events) {
            picked.append((next.targetIndex, next.count))
            let target = session.targets[next.targetIndex]
            events.append(CompletionEvent(
                sessionId: session.id,
                targetId: target.id,
                phraseId: nil,
                phraseSnapshot: target.phraseSnapshot,
                count: next.count,
                source: .notification,
                createdAt: baseDate,
                timezoneId: "UTC"
            ))
        }

        XCTAssertEqual(picked.map(\.0), [0, 0, 0, 1, 1])
        XCTAssertEqual(picked.map(\.1), [5, 5, 2, 5, 2])
        XCTAssertEqual(picked.map(\.1).reduce(0, +), 19)
        XCTAssertEqual(Scheduler.remainingBatches(session: session, events: events), 0)
    }

    func testSmartMixRoundRobinAndSkipsExhaustedTargets() {
        let idA = UUID(uuidString: "00000000-0000-0000-0000-000000000011")!
        let idB = UUID(uuidString: "00000000-0000-0000-0000-000000000012")!
        let idC = UUID(uuidString: "00000000-0000-0000-0000-000000000013")!
        var session = makeSession(mode: .smartMix, batchSize: 5, targets: [
            (idA, SeedPhrases.all[0].ar, 10),
            (idB, SeedPhrases.all[1].ar, 3),
            (idC, SeedPhrases.all[2].ar, 7),
        ])

        var events: [CompletionEvent] = []
        var sequence: [(Int, Int)] = []

        while let next = Scheduler.nextBatch(session: session, events: events) {
            sequence.append((next.targetIndex, next.count))
            let target = session.targets[next.targetIndex]
            events.append(CompletionEvent(
                sessionId: session.id,
                targetId: target.id,
                phraseId: nil,
                phraseSnapshot: target.phraseSnapshot,
                count: next.count,
                source: .notification,
                createdAt: baseDate,
                timezoneId: "UTC"
            ))
            session.rotationCursor = Scheduler.rotatedCursor(
                after: next.targetIndex,
                targetCount: session.targets.count
            )
        }

        // Order: A(5), B(3), C(5), A(5), C(2) -> no starvation, exhausted B skipped
        XCTAssertEqual(sequence.map(\.0), [0, 1, 2, 0, 2])
        XCTAssertEqual(sequence.map(\.1), [5, 3, 5, 5, 2])
        XCTAssertEqual(sequence.map(\.1).reduce(0, +), 20)
    }

    func testSingleModeForcesBatchSize1EvenWhenBatchSizeLarge() {
        let idA = UUID(uuidString: "00000000-0000-0000-0000-000000000021")!
        let idB = UUID(uuidString: "00000000-0000-0000-0000-000000000022")!
        var session = makeSession(mode: .single, batchSize: 20, targets: [
            (idA, SeedPhrases.all[0].ar, 2),
            (idB, SeedPhrases.all[1].ar, 2),
        ])

        XCTAssertEqual(Scheduler.remainingBatches(session: session, events: []), 4)

        var events: [CompletionEvent] = []
        var sequence: [(Int, Int)] = []
        while let next = Scheduler.nextBatch(session: session, events: events) {
            sequence.append((next.targetIndex, next.count))
            let target = session.targets[next.targetIndex]
            events.append(CompletionEvent(
                sessionId: session.id,
                targetId: target.id,
                phraseId: nil,
                phraseSnapshot: target.phraseSnapshot,
                count: next.count,
                source: .notification,
                createdAt: baseDate,
                timezoneId: "UTC"
            ))
            session.rotationCursor = Scheduler.rotatedCursor(
                after: next.targetIndex,
                targetCount: session.targets.count
            )
        }

        XCTAssertEqual(sequence.map(\.0), [0, 1, 0, 1])
        XCTAssertEqual(sequence.map(\.1), [1, 1, 1, 1])
    }

    func testConfirmedAndRemainingCalculations() {
        let idA = UUID(uuidString: "00000000-0000-0000-0000-000000000031")!
        let idOther = UUID(uuidString: "00000000-0000-0000-0000-000000000032")!
        let target = SessionTarget(id: idA, phraseId: nil, phraseSnapshot: "x", targetCount: 10, sortOrder: 0)
        let events = [
            CompletionEvent(sessionId: nil, targetId: idA, phraseId: nil, phraseSnapshot: "x", count: 4, source: .notification, createdAt: baseDate, timezoneId: "UTC"),
            CompletionEvent(sessionId: nil, targetId: idOther, phraseId: nil, phraseSnapshot: "y", count: 99, source: .manual, createdAt: baseDate, timezoneId: "UTC"),
            CompletionEvent(sessionId: nil, targetId: idA, phraseId: nil, phraseSnapshot: "x", count: 8, source: .manual, createdAt: baseDate, timezoneId: "UTC"),
        ]

        XCTAssertEqual(Scheduler.confirmed(target, events: events), 12)
        XCTAssertEqual(Scheduler.remaining(target, events: events), 0)
        XCTAssertEqual(Scheduler.rotatedCursor(after: 2, targetCount: 3), 0)
        XCTAssertEqual(Scheduler.rotatedCursor(after: 0, targetCount: 0), 0)
    }

    func testRemainingBatchesIntMaxDoesNotTrap() {
        let idA = UUID(uuidString: "00000000-0000-0000-0000-000000000041")!
        let maxBoth = makeSession(mode: .grouped, batchSize: Int.max, targets: [
            (idA, "A", Int.max),
        ])
        XCTAssertEqual(Scheduler.remainingBatches(session: maxBoth, events: []), 1)
        XCTAssertEqual(Scheduler.nextBatch(session: maxBoth, events: [])?.count, Int.max)

        let batchOne = makeSession(mode: .grouped, batchSize: 1, targets: [
            (idA, "A", Int.max),
        ])
        XCTAssertEqual(Scheduler.remainingBatches(session: batchOne, events: []), Int.max)
    }
}
