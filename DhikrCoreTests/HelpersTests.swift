import XCTest
@testable import DhikrCore

final class HelpersTests: XCTestCase {
    private func makeCalendar(_ id: String) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: id)!
        return cal
    }

    private func date(_ cal: Calendar, _ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second))!
    }

    // MARK: - QuietHours

    func testQuietHoursSameDayAndDisabledWhenEqual() {
        let cal = makeCalendar("UTC")
        let disabled = QuietHours(startMinutes: 100, endMinutes: 100)
        XCTAssertFalse(disabled.isEnabled)
        XCTAssertFalse(disabled.contains(date(cal, 2026, 5, 1, 1, 40), calendar: cal))

        let daytime = QuietHours(startMinutes: 13 * 60, endMinutes: 15 * 60)
        XCTAssertTrue(daytime.isEnabled)
        XCTAssertFalse(daytime.contains(date(cal, 2026, 5, 1, 12, 59), calendar: cal))
        XCTAssertTrue(daytime.contains(date(cal, 2026, 5, 1, 13, 0), calendar: cal))
        XCTAssertTrue(daytime.contains(date(cal, 2026, 5, 1, 14, 59), calendar: cal))
        XCTAssertFalse(daytime.contains(date(cal, 2026, 5, 1, 15, 0), calendar: cal))
        XCTAssertEqual(daytime.nextBoundary(after: date(cal, 2026, 5, 1, 13, 0), calendar: cal), date(cal, 2026, 5, 1, 15, 0))
    }

    func testQuietHoursWrappingMidnight() {
        let cal = makeCalendar("UTC")
        let night = QuietHours(startMinutes: 22 * 60, endMinutes: 7 * 60)
        XCTAssertFalse(night.contains(date(cal, 2026, 5, 1, 21, 59), calendar: cal))
        XCTAssertTrue(night.contains(date(cal, 2026, 5, 1, 22, 0), calendar: cal))
        XCTAssertTrue(night.contains(date(cal, 2026, 5, 1, 23, 30), calendar: cal))
        XCTAssertTrue(night.contains(date(cal, 2026, 5, 2, 0, 15), calendar: cal))
        XCTAssertTrue(night.contains(date(cal, 2026, 5, 2, 6, 59), calendar: cal))
        XCTAssertFalse(night.contains(date(cal, 2026, 5, 2, 7, 0), calendar: cal))

        XCTAssertEqual(night.nextBoundary(after: date(cal, 2026, 5, 1, 21, 0), calendar: cal), date(cal, 2026, 5, 1, 22, 0))
        XCTAssertEqual(night.nextBoundary(after: date(cal, 2026, 5, 1, 22, 0), calendar: cal), date(cal, 2026, 5, 2, 7, 0))
        XCTAssertEqual(night.nextBoundary(after: date(cal, 2026, 5, 2, 7, 0), calendar: cal), date(cal, 2026, 5, 2, 22, 0))
    }

    func testQuietHoursAcrossDSTTransitions() {
        let nyCal = makeCalendar("America/New_York")
        let night = QuietHours(startMinutes: 22 * 60, endMinutes: 7 * 60)

        // Spring forward: 2026-03-08 (02:00 jumps to 03:00). Night starts 03-07 22:00 EST and ends 03-08 07:00 EDT.
        let beforeSpringEnd = date(nyCal, 2026, 3, 8, 6, 59)
        let springEnd = date(nyCal, 2026, 3, 8, 7, 0)
        XCTAssertTrue(night.contains(beforeSpringEnd, calendar: nyCal))
        XCTAssertFalse(night.contains(springEnd, calendar: nyCal))
        XCTAssertEqual(night.nextBoundary(after: date(nyCal, 2026, 3, 7, 22, 0), calendar: nyCal), springEnd)

        // Fall back: 2026-11-01 (02:00 repeats 01:00). Night starts 10-31 22:00 EDT and ends 11-01 07:00 EST.
        let beforeFallEnd = date(nyCal, 2026, 11, 1, 6, 59)
        let fallEnd = date(nyCal, 2026, 11, 1, 7, 0)
        XCTAssertTrue(night.contains(beforeFallEnd, calendar: nyCal))
        XCTAssertFalse(night.contains(fallEnd, calendar: nyCal))
        XCTAssertEqual(night.nextBoundary(after: date(nyCal, 2026, 10, 31, 22, 0), calendar: nyCal), fallEnd)
    }

    // MARK: - RoutineEvaluator

    func testRoutineEvaluatorBasicStatesAndOncePerLocalDate() {
        let cal = makeCalendar("UTC")
        let presetId = UUID()
        let disabled = Routine(presetId: presetId, localStartMinutes: 8 * 60, enabled: false)
        XCTAssertEqual(
            RoutineEvaluator.evaluate(routine: disabled, now: date(cal, 2026, 6, 1, 8, 0), calendar: cal, hasUnfinishedSession: false),
            .none
        )

        var routine = Routine(presetId: presetId, localStartMinutes: 8 * 60, enabled: true)
        // Before start
        XCTAssertEqual(
            RoutineEvaluator.evaluate(routine: routine, now: date(cal, 2026, 6, 1, 7, 59), calendar: cal, hasUnfinishedSession: false),
            .none
        )
        // Within startWindow (120s)
        XCTAssertEqual(
            RoutineEvaluator.evaluate(routine: routine, now: date(cal, 2026, 6, 1, 8, 1), calendar: cal, hasUnfinishedSession: false),
            .startNow(dateKey: "2026-06-01")
        )
        // Unfinished session -> offer (never replace)
        XCTAssertEqual(
            RoutineEvaluator.evaluate(routine: routine, now: date(cal, 2026, 6, 1, 8, 1), calendar: cal, hasUnfinishedSession: true),
            .offer(dateKey: "2026-06-01")
        )
        // Later same day -> offer
        XCTAssertEqual(
            RoutineEvaluator.evaluate(routine: routine, now: date(cal, 2026, 6, 1, 11, 0), calendar: cal, hasUnfinishedSession: false),
            .offer(dateKey: "2026-06-01")
        )
        // Already ran today -> none
        routine.lastRunLocalDateKey = "2026-06-01"
        XCTAssertEqual(
            RoutineEvaluator.evaluate(routine: routine, now: date(cal, 2026, 6, 1, 11, 0), calendar: cal, hasUnfinishedSession: false),
            .none
        )
    }

    func testRoutineEvaluatorDSTAndTimezoneChangeNoDuplicate() {
        let nyCal = makeCalendar("America/New_York")
        let presetId = UUID()
        var routine = Routine(presetId: presetId, localStartMinutes: 8 * 60, enabled: true)

        // 2026-03-08: Spring forward (02:00 -> 03:00). 08:00 wall clock is 7h after midnight, not 8h.
        let springBefore = date(nyCal, 2026, 3, 8, 7, 59)
        let springExact = date(nyCal, 2026, 3, 8, 8, 0)
        XCTAssertEqual(RoutineEvaluator.evaluate(routine: routine, now: springBefore, calendar: nyCal, hasUnfinishedSession: false), .none)
        XCTAssertEqual(RoutineEvaluator.evaluate(routine: routine, now: springExact, calendar: nyCal, hasUnfinishedSession: false), .startNow(dateKey: "2026-03-08"))

        // 2026-11-01: Fall back (02:00 -> 01:00). 08:00 wall clock is 9h after midnight, not 8h.
        let fallBefore = date(nyCal, 2026, 11, 1, 7, 59)
        let fallExact = date(nyCal, 2026, 11, 1, 8, 0)
        XCTAssertEqual(RoutineEvaluator.evaluate(routine: routine, now: fallBefore, calendar: nyCal, hasUnfinishedSession: false), .none)
        XCTAssertEqual(RoutineEvaluator.evaluate(routine: routine, now: fallExact, calendar: nyCal, hasUnfinishedSession: false), .startNow(dateKey: "2026-11-01"))

        // Timezone change same local date or travelling west across midnight does not duplicate
        routine.lastRunLocalDateKey = "2026-03-08"
        let londonCal = makeCalendar("Europe/London")
        let sameDayLondon = date(londonCal, 2026, 3, 8, 12, 0)
        XCTAssertEqual(RoutineEvaluator.evaluate(routine: routine, now: sameDayLondon, calendar: londonCal, hasUnfinishedSession: false), .none)

        // Travelling west from Tokyo 2026-03-09 back to NY where it is still 2026-03-08
        routine.lastRunLocalDateKey = "2026-03-09"
        XCTAssertEqual(RoutineEvaluator.evaluate(routine: routine, now: date(nyCal, 2026, 3, 8, 18, 0), calendar: nyCal, hasUnfinishedSession: false), .none)

        // DST gap: 02:30 does not exist on 2026-03-08 in NY (02:00 jumps to 03:00 EDT) -> resolves to 03:00
        let gapRoutine = Routine(presetId: presetId, localStartMinutes: 2 * 60 + 30, enabled: true)
        XCTAssertEqual(
            RoutineEvaluator.evaluate(routine: gapRoutine, now: date(nyCal, 2026, 3, 8, 1, 59), calendar: nyCal, hasUnfinishedSession: false),
            .none
        )
        XCTAssertEqual(
            RoutineEvaluator.evaluate(routine: gapRoutine, now: date(nyCal, 2026, 3, 8, 3, 0), calendar: nyCal, hasUnfinishedSession: false),
            .startNow(dateKey: "2026-03-08")
        )
    }

    // MARK: - HistoryStats

    func testHistoryStatsZeroDaysMidnightBoundaryAndEventTimezone() throws {
        let nyCal = makeCalendar("America/New_York")
        let tokyoCal = makeCalendar("Asia/Tokyo")
        let now = date(nyCal, 2026, 12, 14, 10, 0) // today in NY is 2026-12-14

        // Empty -> 7 zero days
        let empty = HistoryStats.compute(events: [], now: now, calendar: nyCal)
        XCTAssertEqual(empty.today, 0)
        XCTAssertEqual(empty.week, 0)
        XCTAssertEqual(empty.lifetime, 0)
        XCTAssertEqual(empty.last7.count, 7)
        XCTAssertEqual(empty.last7.map(\.total), [0, 0, 0, 0, 0, 0, 0])
        XCTAssertEqual(empty.last7.first?.day, date(nyCal, 2026, 12, 8, 0, 0))
        XCTAssertEqual(empty.last7.last?.day, date(nyCal, 2026, 12, 14, 0, 0))

        // Event just before local midnight (2026-12-13 23:59:59 NY) -> yesterday bucket
        let beforeMidnight = date(nyCal, 2026, 12, 13, 23, 59, 59)
        // Event just at local midnight (2026-12-14 00:00:00 NY) -> today bucket
        let atMidnight = date(nyCal, 2026, 12, 14, 0, 0, 0)
        // Event in Tokyo at 2026-12-14 11:00 JST (which is 2026-12-13 21:00 NY) -> grouped as 2026-12-14 in its own timezone
        let tokyoMorning = date(tokyoCal, 2026, 12, 14, 11, 0, 0)
        // Old event outside 7-day window -> counted in lifetime only
        let oldEventDate = date(nyCal, 2026, 11, 1, 12, 0, 0)

        let events = [
            CompletionEvent(sessionId: nil, targetId: nil, phraseId: nil, phraseSnapshot: "A", count: 20, source: .manual, createdAt: beforeMidnight, timezoneId: "America/New_York"),
            CompletionEvent(sessionId: nil, targetId: nil, phraseId: nil, phraseSnapshot: "A", count: 30, source: .manual, createdAt: atMidnight, timezoneId: "America/New_York"),
            CompletionEvent(sessionId: nil, targetId: nil, phraseId: nil, phraseSnapshot: "A", count: 15, source: .manual, createdAt: tokyoMorning, timezoneId: "Asia/Tokyo"),
            CompletionEvent(sessionId: nil, targetId: nil, phraseId: nil, phraseSnapshot: "A", count: 0, source: .manual, createdAt: atMidnight, timezoneId: "Invalid/Zone"),
            CompletionEvent(sessionId: nil, targetId: nil, phraseId: nil, phraseSnapshot: "A", count: 7, source: .manual, createdAt: atMidnight, timezoneId: "Invalid/Zone"),
            CompletionEvent(sessionId: nil, targetId: nil, phraseId: nil, phraseSnapshot: "A", count: -5, source: .manual, createdAt: atMidnight, timezoneId: "America/New_York"),
            CompletionEvent(sessionId: nil, targetId: nil, phraseId: nil, phraseSnapshot: "A", count: 100, source: .manual, createdAt: oldEventDate, timezoneId: "America/New_York"),
        ]

        let stats = HistoryStats.compute(events: events, now: now, calendar: nyCal)
        XCTAssertEqual(stats.today, 47)
        XCTAssertEqual(stats.last7.map(\.total), [0, 0, 0, 0, 0, 20, 47])
        XCTAssertEqual(stats.week, 67)
        XCTAssertEqual(stats.lifetime, 167)

        // dailyTotals with custom days
        let last3 = HistoryStats.dailyTotals(events: events, calendar: nyCal, days: 3, now: now)
        XCTAssertEqual(last3.map(\.total), [0, 20, 47])

        // perTarget
        let engine = SessionEngine()
        let plan = Plan(entries: [
            PlanEntry(phraseId: nil, phraseSnapshot: "A", target: 10),
            PlanEntry(phraseId: nil, phraseSnapshot: "B", target: 5),
        ], durationSeconds: 600, batchSize: 5, mode: .grouped)
        var (state, _) = try engine.start(plan: plan, now: now, timeZone: nyCal.timeZone)
        _ = engine.logManual(&state, targetId: state.session.targets[0].id, count: 4, now: now)
        let breakdown = HistoryStats.perTarget(state: state)
        XCTAssertEqual(breakdown.count, 2)
        XCTAssertEqual(breakdown[0].confirmed, 4)
        XCTAssertEqual(breakdown[1].confirmed, 0)
    }
}
