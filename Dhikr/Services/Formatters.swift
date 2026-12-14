import Foundation

// OWNER: H3. Scaffold by lead — must localize via L10n (Common table) and handle Arabic plurals.
enum Fmt {
    static func duration(_ seconds: TimeInterval) -> String { "\(Int(seconds) / 60) min" }
    static func interval(_ seconds: TimeInterval) -> String { "\(Int(seconds) / 60) min" }
    static func countdown(to date: Date, now: Date) -> String {
        let s = max(0, Int(date.timeIntervalSince(now)))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
    static func timesPhrase(_ n: Int) -> String { "\(n)" }
}
