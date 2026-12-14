import Foundation

/// Daily quiet-hours window expressed as minutes since local midnight `[0, 1440)`.
public struct QuietHours: Codable, Equatable, Hashable, Sendable {
    public var startMinutes: Int
    public var endMinutes: Int

    public init(startMinutes: Int, endMinutes: Int) {
        self.startMinutes = startMinutes
        self.endMinutes = endMinutes
    }

    /// True when the window has a distinct start and end time.
    public var isEnabled: Bool {
        normalizedStart != normalizedEnd
    }

    private var normalizedStart: Int { Self.normalize(startMinutes) }
    private var normalizedEnd: Int { Self.normalize(endMinutes) }

    /// Returns `true` if `date` falls inside `[start, end)` in `calendar`.
    /// Wraps across midnight when `startMinutes > endMinutes`. Returns `false` when `start == end`.
    public func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        let start = normalizedStart
        let end = normalizedEnd
        guard start != end else { return false }

        let comps = calendar.dateComponents([.hour, .minute], from: date)
        let minuteOfDay = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)

        if start < end {
            return minuteOfDay >= start && minuteOfDay < end
        } else {
            return minuteOfDay >= start || minuteOfDay < end
        }
    }

    /// Returns the earliest start or end boundary strictly after `date` in `calendar`.
    /// Returns `Date.distantFuture` if `start == end` (disabled).
    public func nextBoundary(after date: Date, calendar: Calendar = .current) -> Date {
        let start = normalizedStart
        let end = normalizedEnd
        guard start != end else { return .distantFuture }

        let nextStart = nextOccurrence(ofMinuteOfDay: start, after: date, calendar: calendar)
        let nextEnd = nextOccurrence(ofMinuteOfDay: end, after: date, calendar: calendar)
        return min(nextStart, nextEnd)
    }

    private func nextOccurrence(ofMinuteOfDay minuteOfDay: Int, after date: Date, calendar: Calendar) -> Date {
        let components = DateComponents(hour: minuteOfDay / 60, minute: minuteOfDay % 60, second: 0)
        return calendar.nextDate(
            after: date,
            matching: components,
            matchingPolicy: .nextTime,
            repeatedTimePolicy: .first,
            direction: .forward
        ) ?? .distantFuture
    }

    private static func normalize(_ minutes: Int) -> Int {
        ((minutes % 1440) + 1440) % 1440
    }
}
