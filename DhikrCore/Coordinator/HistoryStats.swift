import Foundation

/// Aggregated completion statistics computed solely from credited events.
public struct HistoryStats: Equatable, Sendable {
    public var today: Int
    public var last7: [(day: Date, total: Int)]
    public var week: Int
    public var lifetime: Int

    public init(today: Int, last7: [(day: Date, total: Int)], week: Int, lifetime: Int) {
        self.today = today
        self.last7 = last7
        self.week = week
        self.lifetime = lifetime
    }

    public static func == (lhs: HistoryStats, rhs: HistoryStats) -> Bool {
        guard lhs.today == rhs.today,
              lhs.week == rhs.week,
              lhs.lifetime == rhs.lifetime,
              lhs.last7.count == rhs.last7.count else {
            return false
        }
        return zip(lhs.last7, rhs.last7).allSatisfy { a, b in
            a.day == b.day && a.total == b.total
        }
    }

    /// Computes today, 7-day breakdown (oldest to today), 7-day sum, and lifetime total.
    public static func compute(
        events: [CompletionEvent],
        now: Date,
        calendar: Calendar = .current
    ) -> HistoryStats {
        let last7 = dailyTotals(events: events, calendar: calendar, days: 7, now: now)
        let today = last7.last?.total ?? 0
        let week = last7.reduce(0) { $0 + $1.total }
        let lifetime = events.reduce(0) { $0 + $1.count }
        return HistoryStats(today: today, last7: last7, week: week, lifetime: lifetime)
    }

    /// Computes per-day event totals for the trailing `days` calendar days ending on `now`'s day (oldest to newest).
    /// Each event is grouped by the local calendar date of `createdAt` in its own `timezoneId`.
    public static func dailyTotals(
        events: [CompletionEvent],
        calendar: Calendar = .current,
        days: Int = 7,
        now: Date
    ) -> [(day: Date, total: Int)] {
        guard days > 0 else { return [] }

        let todayStart = calendar.startOfDay(for: now)
        var bucketDates: [Date] = []
        var bucketKeys: [DayKey] = []
        bucketDates.reserveCapacity(days)
        bucketKeys.reserveCapacity(days)

        for offset in stride(from: days - 1, through: 0, by: -1) {
            let rawDay = calendar.date(byAdding: .day, value: -offset, to: todayStart) ?? todayStart
            let dayStart = calendar.startOfDay(for: rawDay)
            bucketDates.append(dayStart)
            bucketKeys.append(DayKey(date: dayStart, calendar: calendar))
        }

        var totalsByKey: [DayKey: Int] = [:]
        var tzCache: [String: TimeZone] = [:]

        for event in events {
            let tz: TimeZone
            if let cached = tzCache[event.timezoneId] {
                tz = cached
            } else {
                let resolved = TimeZone(identifier: event.timezoneId) ?? calendar.timeZone
                tzCache[event.timezoneId] = resolved
                tz = resolved
            }
            var eventCal = calendar
            eventCal.timeZone = tz
            let key = DayKey(date: event.createdAt, calendar: eventCal)
            totalsByKey[key, default: 0] += event.count
        }

        return zip(bucketDates, bucketKeys).map { day, key in
            (day: day, total: totalsByKey[key] ?? 0)
        }
    }

    /// Returns each session target paired with its confirmed recitation count in target order.
    public static func perTarget(state: EngineState) -> [(target: SessionTarget, confirmed: Int)] {
        state.session.targets.map { target in
            (target: target, confirmed: Scheduler.confirmed(target, events: state.events))
        }
    }

    private struct DayKey: Hashable {
        let year: Int
        let month: Int
        let day: Int

        init(date: Date, calendar: Calendar) {
            let comps = calendar.dateComponents([.year, .month, .day], from: date)
            self.year = comps.year ?? 0
            self.month = comps.month ?? 0
            self.day = comps.day ?? 0
        }
    }
}
