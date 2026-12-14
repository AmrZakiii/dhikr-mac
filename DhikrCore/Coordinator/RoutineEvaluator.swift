import Foundation

/// Outcome of evaluating a daily routine against the current local calendar day.
public enum RoutineDecision: Equatable, Hashable, Sendable {
    case none
    case startNow(dateKey: String)
    case offer(dateKey: String)
}

/// Pure, calendar-aware evaluator for optional daily routines.
public enum RoutineEvaluator {
    /// Formats `date` as `"yyyy-MM-dd"` in `calendar`'s timezone.
    public static func dateKey(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let year = comps.year ?? 0
        let month = comps.month ?? 0
        let day = comps.day ?? 0
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// Evaluates whether a routine should start now, be offered, or do nothing.
    public static func evaluate(
        routine: Routine?,
        now: Date,
        calendar: Calendar = .current,
        hasUnfinishedSession: Bool,
        startWindow: TimeInterval = 120
    ) -> RoutineDecision {
        guard let routine, routine.enabled else { return .none }

        let todayKey = dateKey(for: now, calendar: calendar)
        // Guard >= rather than == so travelling west across midnight never duplicates a routine already run.
        if let lastKey = routine.lastRunLocalDateKey, lastKey >= todayKey {
            return .none
        }

        guard let todayStart = scheduledStart(onDayOf: now, minutes: routine.localStartMinutes, calendar: calendar) else {
            return .none
        }

        guard now >= todayStart else {
            return .none
        }

        if hasUnfinishedSession {
            return .offer(dateKey: todayKey)
        }

        if now.timeIntervalSince(todayStart) <= max(0, startWindow) {
            return .startNow(dateKey: todayKey)
        }

        return .offer(dateKey: todayKey)
    }

    private static func scheduledStart(onDayOf date: Date, minutes: Int, calendar: Calendar) -> Date? {
        let clamped = max(0, min(1439, minutes))
        let startOfDay = calendar.startOfDay(for: date)
        let comps = DateComponents(hour: clamped / 60, minute: clamped % 60, second: 0)
        // Search from 1s before startOfDay with .nextTime so 00:00 resolves to startOfDay and DST gaps resolve safely.
        return calendar.nextDate(
            after: startOfDay.addingTimeInterval(-1),
            matching: comps,
            matchingPolicy: .nextTime,
            repeatedTimePolicy: .first,
            direction: .forward
        )
    }
}
