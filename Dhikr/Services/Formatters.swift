import Foundation

// OWNER: H3. Localized formatting helpers using L10n (Common table) with Arabic plural rules & Western digits.
enum Fmt {
    private static let posixLocale = Locale(identifier: "en_US_POSIX")
    private static let timeFormatterLock = NSLock()
    private static var timeFormatters: [AppLanguage: DateFormatter] = [:]

    private enum PluralForm: String {
        case one, two, few, other
    }

    private static func arabicPluralForm(_ n: Int) -> PluralForm {
        let count = abs(n)
        if count == 1 { return .one }
        if count == 2 { return .two }
        let mod100 = count % 100
        if mod100 >= 3 && mod100 <= 10 { return .few }
        return .other
    }

    private static func unit(_ name: String, _ value: Int) -> String {
        let form = arabicPluralForm(value)
        let key = "unit.\(name).\(form.rawValue)"
        switch form {
        case .one, .two:
            return L10n.t(key, "Common")
        case .few, .other:
            return L10n.t(key, "Common", value)
        }
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let totalSeconds = max(0, Int(seconds.rounded()))
        if totalSeconds > 0 && totalSeconds < 60 {
            return unit("second", totalSeconds)
        }
        let totalMinutes = totalSeconds / 60
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 && minutes > 0 {
            return L10n.t("duration.hm.format", "Common", unit("hour", hours), unit("minute", minutes))
        } else if hours > 0 {
            return unit("hour", hours)
        } else {
            return unit("minute", minutes)
        }
    }

    static func interval(_ seconds: TimeInterval) -> String {
        let totalSeconds = max(0, Int(seconds.rounded()))
        if totalSeconds < 60 {
            return unit("second", totalSeconds)
        }
        if totalSeconds >= 3600 && totalSeconds % 60 == 0 {
            return duration(TimeInterval(totalSeconds))
        }
        let minutes = totalSeconds / 60
        let remSeconds = totalSeconds % 60
        if remSeconds == 0 {
            return unit("minute", minutes)
        }
        return L10n.t("duration.hm.format", "Common", unit("minute", minutes), unit("second", remSeconds))
    }

    static func countdown(to date: Date, now: Date) -> String {
        let s = max(0, Int(date.timeIntervalSince(now)))
        if s >= 3600 {
            return String(format: "%d:%02d:%02d", locale: posixLocale, s / 3600, (s % 3600) / 60, s % 60)
        }
        return String(format: "%02d:%02d", locale: posixLocale, s / 60, s % 60)
    }

    static func menuBarCountdown(to date: Date, now: Date) -> String {
        let remaining = max(0, date.timeIntervalSince(now))
        let totalMinutes = remaining > 0 ? Int(ceil(remaining / 60.0)) : 0
        let hours = totalMinutes / 60
        let mins = totalMinutes % 60
        if hours > 0 {
            return L10n.t("menubar.countdown.hm", "Common", hours, mins)
        }
        return L10n.t("menubar.countdown.m", "Common", mins)
    }

    static func time(_ date: Date) -> String {
        let lang = L10n.language
        timeFormatterLock.lock()
        defer { timeFormatterLock.unlock() }

        let formatter: DateFormatter
        if let cached = timeFormatters[lang] {
            formatter = cached
        } else {
            let created = DateFormatter()
            created.locale = Locale(identifier: lang == .ar ? "ar-u-nu-latn" : "en_US")
            created.dateStyle = .none
            created.timeStyle = .short
            timeFormatters[lang] = created
            formatter = created
        }
        formatter.timeZone = .current
        return formatter.string(from: date)
    }

    static func timesPhrase(_ n: Int) -> String {
        let count = max(0, n)
        let form = arabicPluralForm(count)
        let key = "times.phrase.\(form.rawValue)"
        switch form {
        case .one, .two:
            return L10n.t(key, "Common")
        case .few, .other:
            return L10n.t(key, "Common", count)
        }
    }

    static func snoozeActionTitle(minutes: Int) -> String {
        let count = max(1, minutes)
        let form = arabicPluralForm(count)
        let key = "notification.action.snooze.\(form.rawValue)"
        switch form {
        case .one, .two:
            return L10n.t(key, "Common")
        case .few, .other:
            return L10n.t(key, "Common", count)
        }
    }
}
