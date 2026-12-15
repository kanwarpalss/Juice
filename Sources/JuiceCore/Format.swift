import Foundation

/// Single source of truth for every string Juice renders. (ARCH-04)
/// If a percentage or a reset time is formatted anywhere else, it will drift.
public enum Format {

    /// Name standard windows by duration. Keep exact units for unfamiliar periods.
    public static func windowLabel(duration: TimeInterval?) -> String {
        guard let duration, let period = durationLabel(duration) else {
            return "Usage (period unknown)"
        }
        switch duration {
        case 18_000: return "Session"
        case 604_800: return "Weekly"
        default: return "Usage (\(period))"
        }
    }

    /// Exact units only: never round a different period into a five-hour/seven-day one.
    /// Providers report whole seconds. Invalid or unrepresentable periods stay unknown.
    public static func durationLabel(_ seconds: Double) -> String? {
        guard let s = Int(exactly: seconds), s > 0 else { return nil }
        if s % 86400 == 0 { return "\(s / 86400)d" }
        if s % 3600 == 0 { return "\(s / 3600)h" }
        if s % 60 == 0 { return "\(s / 60)m" }
        return "\(s)s"
    }

    /// "38%" — always rounded, never "38.0000001%".
    public static func percent(_ value: Double) -> String {
        "\(Int(value.rounded()))%"
    }

    public static func leftLabel(_ window: Window) -> String {
        "\(percent(window.remainingPercent)) left"
    }

    /// Both fill and marker count down. A reset beyond the period is inconsistent.
    public static func timeLeftPercent(_ window: Window, now: Date) -> Double? {
        guard let reset = window.resetsAt, let duration = window.duration,
              reset > now, reset.timeIntervalSince(now) <= duration,
              durationLabel(duration) != nil, reset <= Date.distantFuture,
              let elapsed = elapsedPeriodPercent(resetsAt: reset, duration: duration, now: now)
        else { return nil }
        return 100 - elapsed
    }

    /// Explicit usage for secondary details only.
    public static func usageLabel(usedPercent: Double) -> String {
        "\(percent(max(0, usedPercent))) used"
    }

    /// A 10-cell text bar: "▓▓▓▓░░░░░░". Clamped, so 140% still draws a full bar.
    public static func bar(usedPercent: Double, cells: Int = 10) -> String {
        guard cells > 0 else { return "" }
        let clamped = min(max(usedPercent, 0), 100)
        // Anything above zero shows at least one cell, so "1%" isn't an empty bar.
        var filled = Int((clamped / 100 * Double(cells)).rounded())
        if clamped > 0 && filled == 0 { filled = 1 }
        if clamped >= 100 { filled = cells }
        return String(repeating: "▓", count: filled) + String(repeating: "░", count: cells - filled)
    }

    /// "in 1h 42m" / "in 4d 3h", using whole minutes or hours remaining.
    public static func countdown(to date: Date, now: Date = Date()) -> String {
        let remaining = date.timeIntervalSince(now)
        guard let seconds = Int(exactly: remaining.rounded(.down)) else { return "time remaining unavailable" }
        if remaining <= 0 { return "any moment now" }
        let days = seconds / 86400
        let hours = (seconds % 86400) / 3600
        let minutes = (seconds % 3600) / 60
        if days > 0 { return hours == 0 ? "in \(days)d" : "in \(days)d \(hours)h" }
        if hours > 0 { return minutes == 0 ? "in \(hours)h" : "in \(hours)h \(minutes)m" }
        if minutes > 0 { return "in \(minutes)m" }
        return "in under a minute"
    }

    public static func clockTime(_ date: Date, locale: Locale = .current,
                                 timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.setLocalizedDateFormatFromTemplate("jmm")
        return formatter.string(from: date)
    }

    /// Wall-clock expiry in the same time zone as the calendar date comparison.
    public static func expiry(_ date: Date, now: Date = Date(), calendar: Calendar = .current,
                              locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        var cal = calendar
        cal.timeZone = timeZone
        let time = clockTime(date, locale: locale, timeZone: timeZone)
        if cal.isDate(date, inSameDayAs: now) {
            return "today at \(time)"
        }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = cal
        formatter.timeZone = timeZone
        formatter.setLocalizedDateFormatFromTemplate(cal.isDate(date, equalTo: now, toGranularity: .year)
                                                     ? "EEEMMMd" : "EEEyMMMd")
        return "\(formatter.string(from: date)) at \(time)"
    }

    public static func resetPhrase(for window: Window, now: Date) -> String {
        guard window.duration == 18_000, let date = window.resetsAt,
              (Date.distantPast...Date.distantFuture).contains(date) else {
            return resetPhrase(window.resetsAt, now: now)
        }
        return date > now ? "Resets \(countdown(to: date, now: now))" : "Reset due (awaiting update)"
    }

    /// "Resets today at 2:14 PM (in 1h 42m)".
    public static func resetPhrase(_ date: Date?, now: Date = Date(), calendar: Calendar = .current,
                                   locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        guard let date, date.timeIntervalSinceReferenceDate.isFinite,
              (Date.distantPast...Date.distantFuture).contains(date) else {
            return "Reset time not reported"
        }
        let wallClock = expiry(date, now: now, calendar: calendar, locale: locale, timeZone: timeZone)
        if date <= now { return "Reset due \(wallClock) (awaiting update)" }
        return "Resets \(wallClock) (\(countdown(to: date, now: now)))"
    }

    /// "12s ago" / "3m ago" / "never".
    public static func relativeAge(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return "never" }
        let seconds = Int(max(0, now.timeIntervalSince(date)).rounded())
        if seconds < 60 { return "\(seconds)s ago" }
        if seconds < 3600 { return "\(seconds / 60)m ago" }
        return "\(seconds / 3600)h ago"
    }

    /// Header text for the menu's most recent completed refresh.
    public static func refreshedStatus(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return "Not refreshed yet" }
        return "Refreshed \(relativeAge(date, now: now))"
    }

    /// The portion of a rolling window that has passed, clamped so a clock shift never
    /// draws beyond either end of the small time-progress bar.
    public static func elapsedPeriodPercent(resetsAt: Date?, duration: TimeInterval?,
                                            now: Date = Date()) -> Double? {
        guard let resetsAt, let duration, duration.isFinite, duration > 0 else { return nil }
        let startedAt = resetsAt.addingTimeInterval(-duration)
        let elapsed = now.timeIntervalSince(startedAt)
        guard elapsed.isFinite else { return nil }
        return min(max(elapsed / duration * 100, 0), 100)
    }

}
