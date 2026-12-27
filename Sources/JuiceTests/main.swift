import Foundation
import JuiceCore

// ---------------------------------------------------------------------------
// TEST-12: prove the harness can fail before trusting any green it reports.
// A test runner that always passes is worse than no runner at all.
// ---------------------------------------------------------------------------
T.group("harness-self-test") {
    T.check(false, "deliberate failure — the harness must notice this")
    guard T.failures.count == 1 else {
        print("❌ FATAL: harness did not record a deliberate failure. Green would be a lie.")
        exit(2)
    }
    // Injected failure detected; clear it and run the real suite.
    T.failures.removeAll()
    T.checks = 0
    print("✓ harness self-test: a failing check is detected and reported")
}

// ---------------------------------------------------------------------------
// Anthropic utilisation headers
// ---------------------------------------------------------------------------
T.group("anthropic-utilization") {
    T.eq(Parsing.utilizationPercent("38"), 38, "integer percent header")
    T.eq(Parsing.utilizationPercent("0"), 0, "zero")
    T.eq(Parsing.utilizationPercent("100"), 100, "full")
    T.near(Parsing.utilizationPercent("0.38"), 38, 0.001, "fraction is scaled to percent")
    T.near(Parsing.utilizationPercent("1.0"), 100, 0.001, "1.0 as a decimal means 100%")
    T.eq(Parsing.utilizationPercent("1"), 100, "bare 1 means a fully used Claude window")
    T.eq(Parsing.utilizationPercent("0.01"), 1, "small fraction becomes one percent")
    T.eq(Parsing.utilizationPercent("1.000"), 100, "full fraction with trailing zeroes")
    T.isNil(Parsing.utilizationPercent("1e-1"), "scientific notation has ambiguous scale")
    T.near(Parsing.utilizationPercent("38.5"), 38.5, 0.001, "decimal above 1.0 is already a percent")
    T.eq(Parsing.utilizationPercent("140"), 140, "over-limit utilisation survives")
    T.eq(Parsing.utilizationPercent("  42 "), 42, "whitespace tolerated")

    // Returning 0 for garbage would render a reassuring, wrong "0% used". (EDGE-03)
    for bad in ["", "   ", "n/a", "38%", "-5", "inf", "NaN", "1e999"] {
        T.isNil(Parsing.utilizationPercent(bad), "garbage \"\(bad)\" must be nil, never 0")
    }
    T.isNil(Parsing.utilizationPercent(nil), "missing header is nil")
}

// ---------------------------------------------------------------------------
// Reset timestamps
// ---------------------------------------------------------------------------
T.group("reset-dates") {
    T.eq(Parsing.resetDate("1786883229")?.timeIntervalSince1970, 1786883229, "epoch seconds")
    for bad in ["0", "1", "99999999999", "-1786883229", "", "soon"] {
        T.isNil(Parsing.resetDate(bad), "absurd epoch \"\(bad)\" rejected — no \"resets in 1970\"")
    }
    T.isNil(Parsing.resetDate(nil), "missing reset header is nil")
    T.notNil(Parsing.resetDate("2026-08-09T18:00:00Z"), "ISO-8601")
    T.notNil(Parsing.resetDate("2026-08-09T18:00:00.123Z"), "ISO-8601 with fractional seconds")
}

// ---------------------------------------------------------------------------
// Claude windows
// ---------------------------------------------------------------------------
T.group("anthropic-windows") {
    let windows = Parsing.anthropicWindows(headers: [
        "Anthropic-RateLimit-Unified-5h-Utilization": "38",
        "anthropic-ratelimit-unified-5h-reset": "1786883229",
        "ANTHROPIC-RATELIMIT-UNIFIED-7D-UTILIZATION": "21",
        "anthropic-ratelimit-unified-7d-reset": "1787883229",
    ])
    T.eq(windows.count, 2, "both windows parsed")
    T.eq(windows.first?.label, "Session", "session labelled")
    T.eq(windows.first?.usedPercent, 38, "session usage")
    T.eq(windows.first?.remainingPercent, 62, "session remaining")
    T.eq(windows.first?.duration, 18_000, "session has a five-hour period")
    T.eq(windows.last?.label, "Weekly", "weekly labelled")
    T.eq(windows.last?.duration, 604_800, "weekly has a seven-day period")
    T.notNil(windows.first?.resetsAt, "session reset parsed")

    let partial = Parsing.anthropicWindows(headers: ["anthropic-ratelimit-unified-5h-utilization": "10"])
    T.eq(partial.count, 1, "window survives a missing reset header")
    T.isNil(partial.first?.resetsAt, "missing reset is nil, window still shown")

    T.eq(Parsing.anthropicWindows(headers: [:]).count, 0, "no headers -> no windows")
    T.eq(Parsing.anthropicWindows(headers: ["content-type": "application/json"]).count, 0,
         "irrelevant headers -> no windows")
    T.eq(Parsing.anthropicWindows(headers: ["anthropic-ratelimit-unified-7d-opus-utilization": "12"])
        .map(\.label), ["Weekly Opus"], "Opus weekly cap shown when present")

    let nearlyFull = Parsing.anthropicWindows(headers: [
        "anthropic-ratelimit-unified-5h-utilization": "0.995",
    ])
    T.near(nearlyFull.first?.usedPercent, 99.5, 0.001, "0.995 means 99.5% used")
    T.eq(Format.percent(nearlyFull.first?.usedPercent ?? -1), "100%", "display rounds 99.5% to 100%")

    T.eq(Parsing.anthropicWindows(headers: [
        "Anthropic-RateLimit-Unified-5h-Utilization": "0.38",
        "anthropic-ratelimit-unified-5h-utilization": "1.0",
    ]).count, 0, "conflicting case-duplicate headers are not chosen at random")
}

// ---------------------------------------------------------------------------
// ChatGPT payload — modelled on the real response captured 2026-08-09
// ---------------------------------------------------------------------------
func chatGPTPayload(_ rateLimit: [String: Any]? = nil) -> [String: Any] {
    [
        "plan_type": "plus",
        "rate_limit": rateLimit ?? [
            "allowed": true,
            "limit_reached": false,
            "primary_window": [
                "used_percent": 5,
                "limit_window_seconds": 604800,
                "reset_after_seconds": 603821,
                "reset_at": 1786883229,
            ],
            "secondary_window": NSNull(),
        ],
    ]
}

T.group("chatgpt-usage") {
    let usage = Parsing.openAIUsage(json: chatGPTPayload())
    T.eq(usage?.planLabel, "Plus", "plan label")
    T.eq(usage?.windows.count, 1, "null secondary_window must not create a phantom row")
    T.eq(usage?.windows.first?.label, "Weekly", "weekly window labelled by real duration")
    T.eq(usage?.windows.first?.usedPercent, 5, "usage percent")
    T.eq(usage?.windows.first?.remainingPercent, 95, "remaining percent")
    T.eq(usage?.windows.first?.duration, 604_800, "reported weekly period retained")
    T.eq(usage?.windows.first?.resetsAt?.timeIntervalSince1970, 1786883229, "reset_at preferred")
    T.eq(usage?.rateLimited, false, "not rate limited")

    let hit = Parsing.openAIUsage(json: chatGPTPayload([
        "limit_reached": true,
        "primary_window": ["used_percent": 100, "limit_window_seconds": 604800],
    ]))
    T.eq(hit?.rateLimited, true, "limit_reached surfaces")
    T.eq(hit?.windows.first?.remainingPercent, 0, "nothing left")

    let fallback = Parsing.openAIUsage(json: chatGPTPayload([
        "primary_window": ["used_percent": 5, "reset_after_seconds": 3600],
    ]))
    T.near(fallback?.windows.first?.resetsAt?.timeIntervalSinceNow, 3600, 5,
           "falls back to reset_after_seconds when reset_at is absent")

    let strings = Parsing.openAIUsage(json: chatGPTPayload([
        "primary_window": ["used_percent": "7", "limit_window_seconds": "604800"],
    ]))
    T.eq(strings?.windows.first?.usedPercent, 7, "string-encoded numbers accepted")

    T.isNil(Parsing.openAIUsage(json: [] as [Any]), "array payload rejected")
    T.isNil(Parsing.openAIUsage(json: [:] as [String: Any]), "empty payload rejected")
    T.isNil(Parsing.openAIUsage(json: ["rate_limit": [:] as [String: Any]]), "empty rate_limit rejected")
    T.isNil(Parsing.openAIUsage(json: ["rate_limit": ["primary_window": ["reset_at": 1786883229]]]),
            "a window with no used_percent is not a window")

    T.eq(Format.durationLabel(604800), "7d", "7 day window")
    T.eq(Format.durationLabel(18000), "5h", "5 hour window")
    T.eq(Format.durationLabel(3600), "1h", "1 hour window")
}

// ---------------------------------------------------------------------------
// ChatGPT label/duration consistency, including adversarial provider inputs
// ---------------------------------------------------------------------------
T.group("chatgpt-window-labels") {
    // API slot names are not quota meanings. Check the whole label, including units,
    // then follow it through the same menu and tooltip renderers the app uses.
    for (first, second, expected) in [
        (18_000, 604_800, ["Session", "Weekly"]),
        (604_800, 18_000, ["Weekly", "Session"]),
        (18_000, 18_000, ["Session", "Session"]),
    ] {
        let usage = Parsing.openAIUsage(json: chatGPTPayload([
            "primary_window": ["used_percent": 12, "limit_window_seconds": first],
            "secondary_window": ["used_percent": 34, "limit_window_seconds": second],
        ]))
        T.eq(usage?.windows.map(\.label), expected, "names follow durations even when slots swap")
        T.eq(usage?.windows.map(\.usedPercent), [12, 34], "labels keep their original usage values")
        let snapshot = ProviderSnapshot(name: "ChatGPT", state: .ok(
            planLabel: nil, windows: usage?.windows ?? [], rateLimited: false), fetchedAt: nil)
        let rows = MenuText.section(for: snapshot).rows
        T.eq(rows.count, 2, "both real windows reach the menu")
        for (index, label) in expected.enumerated() {
            T.check(rows.indices.contains(index) && rows[index].primary.contains(label),
                    "menu renders the complete label \(label)")
            T.check(MenuText.tooltip([snapshot]).contains("ChatGPT \(label):"),
                    "tooltip renders the same complete label \(label)")
        }
    }
    for key in ["primary_window", "secondary_window"] {
        let usage = Parsing.openAIUsage(json: chatGPTPayload([
            key: ["used_percent": 8, "limit_window_seconds": "18000"],
        ]))
        T.eq(usage?.windows.map(\.label), ["Session"], "either slot alone can report a session")
    }

    let invalid: [Any] = [NSNull(), "", "garbage", 0, -1, true, [18_000],
        Double.nan, Double.infinity, -Double.infinity, "NaN", "inf", "1e999",
        Double.greatestFiniteMagnitude, Double(Int.max), "1e100", 0.1,
        17_999.6, 18_000.4, 604_799.6, 604_800.4]
    for seconds in [0, -1, Double.nan, .infinity, -.infinity, .greatestFiniteMagnitude,
                    Double(Int.max), 0.1, 17_999.6, 18_000.4, 604_799.6, 604_800.4] {
        T.isNil(Format.durationLabel(seconds), "invalid duration cannot be formatted or trap")
        T.eq(Format.windowLabel(duration: seconds), "Usage (period unknown)",
             "invalid duration cannot invent a semantic label")
    }
    for key in ["primary_window", "secondary_window"] {
        for raw in [nil] + invalid.map({ Optional<Any>($0) }) {
            var row: [String: Any] = ["used_percent": 37]
            if let raw { row["limit_window_seconds"] = raw }
            let usage = Parsing.openAIUsage(json: chatGPTPayload([key: row]))
            T.eq(usage?.windows.count, 1, "invalid/missing duration keeps real usage visible")
            T.eq(usage?.windows.first?.usedPercent, 37, "invalid/missing duration preserves usage")
            T.isNil(usage?.windows.first?.duration, "invalid/missing duration stays unknown")
            T.eq(usage?.windows.first?.label, "Usage (period unknown)", "no invented period meaning")
        }
    }
    for (seconds, period) in [(1, "1s"), (59, "59s"), (60, "1m"), (61, "61s"),
        (3_600, "1h"), (3_601, "3601s"), (18_001, "18001s"),
        (604_799, "604799s"), (604_801, "604801s"), (172_800, "2d")] {
        T.eq(Format.durationLabel(Double(seconds)), period, "duration does not lose remainder units")
        let usage = Parsing.openAIUsage(json: chatGPTPayload([
            "primary_window": ["used_percent": 1, "limit_window_seconds": seconds],
        ]))
        T.eq(usage?.windows.first?.label, "Usage (\(period))", "unfamiliar period gets an accurate neutral heading")
        T.eq(usage?.windows.first?.duration, Double(seconds), "unfamiliar period retained exactly")
    }
}

// ---------------------------------------------------------------------------
// Formatting
// ---------------------------------------------------------------------------
T.group("format") {
    T.eq(Format.percent(0), "0%", "zero percent")
    T.eq(Format.percent(38.4), "38%", "rounds down")
    T.eq(Format.percent(38.6), "39%", "rounds up")
    T.eq(Format.percent(140), "140%", "over 100 survives")
    T.eq(Format.usageLabel(usedPercent: 38), "38% used", "normal usage shows used quota")
    T.eq(Format.usageLabel(usedPercent: 100), "100% used", "exhausted usage is direct")

    T.eq(Format.bar(usedPercent: 0), "░░░░░░░░░░", "empty bar")
    T.eq(Format.bar(usedPercent: 100), "▓▓▓▓▓▓▓▓▓▓", "full bar")
    T.eq(Format.bar(usedPercent: 50), "▓▓▓▓▓░░░░░", "half bar")
    T.eq(Format.bar(usedPercent: 0.4), "▓░░░░░░░░░", "tiny usage still shows one cell")
    T.eq(Format.bar(usedPercent: 140), "▓▓▓▓▓▓▓▓▓▓", "over-limit clamps full")
    T.eq(Format.bar(usedPercent: -20), "░░░░░░░░░░", "negative clamps empty")
    T.eq(Format.bar(usedPercent: 50, cells: 0), "", "zero-width bar doesn't crash")
    var widthOK = true
    for p in stride(from: -10.0, through: 130.0, by: 3.7) where Format.bar(usedPercent: p).count != 10 {
        widthOK = false
    }
    T.check(widthOK, "bar is always exactly 10 cells wide, so menu rows stay aligned")

    let now = Date(timeIntervalSince1970: 1_700_000_000)
    T.eq(Format.countdown(to: now.addingTimeInterval(6120), now: now), "in 1h 42m", "hours and minutes")
    T.eq(Format.countdown(to: now.addingTimeInterval(356_400), now: now), "in 4d 3h", "days and hours")
    T.eq(Format.countdown(to: now.addingTimeInterval(300), now: now), "in 5m", "minutes only")
    T.eq(Format.countdown(to: now.addingTimeInterval(30), now: now), "in under a minute", "sub-minute")
    T.eq(Format.countdown(to: now.addingTimeInterval(-500), now: now), "any moment now",
         "a past reset never renders as negative time")
    T.eq(Format.countdown(to: now, now: now), "any moment now", "exactly now")

    T.eq(Format.relativeAge(nil, now: now), "never", "never fetched")
    T.eq(Format.relativeAge(now.addingTimeInterval(-12), now: now), "12s ago", "seconds")
    T.eq(Format.relativeAge(now.addingTimeInterval(-180), now: now), "3m ago", "minutes")
    T.eq(Format.relativeAge(now.addingTimeInterval(-7200), now: now), "2h ago", "hours")
    T.eq(Format.relativeAge(now.addingTimeInterval(4), now: now), "0s ago", "clock skew never shows negative age")
    T.eq(Format.refreshedStatus(nil, now: now), "Not refreshed yet", "empty refresh state is explicit")
    T.eq(Format.refreshedStatus(now.addingTimeInterval(-12), now: now), "Refreshed 12s ago",
         "header refresh age is human-readable")

    for duration: Double in [18_000, 604_800] {
        func marker(_ seconds: Double) -> Double? {
            Format.timeLeftPercent(Window(label: "Quota", usedPercent: 39,
                resetsAt: now.addingTimeInterval(seconds), duration: duration), now: now)
        }
        T.eq(marker(duration), 100, "the time marker starts at the right")
        T.eq(marker(duration / 4), 25, "one quarter of the period remains independent of quota")
        T.isNil(marker(0), "past the deadline, hide the marker until refresh")
        T.isNil(marker(duration + 1), "impossible reset hides the marker")
    }
    let fiveHours: TimeInterval = 18_000
    T.eq(Format.elapsedPeriodPercent(resetsAt: now.addingTimeInterval(fiveHours), duration: fiveHours, now: now),
         0, "a newly opened period is zero percent elapsed")
    T.eq(Format.elapsedPeriodPercent(resetsAt: now, duration: fiveHours, now: now),
         100, "an exactly expired period is fully elapsed")
    T.near(Format.elapsedPeriodPercent(resetsAt: now.addingTimeInterval(300), duration: fiveHours, now: now),
           100 - (300 / fiveHours * 100), 0.0001, "normal elapsed period is precise")
    T.eq(Format.elapsedPeriodPercent(resetsAt: now.addingTimeInterval(fiveHours + 1), duration: fiveHours, now: now),
         0, "provider clock ahead clamps to an empty time track")
    T.eq(Format.elapsedPeriodPercent(resetsAt: now.addingTimeInterval(-1), duration: fiveHours, now: now),
         100, "a past reset clamps to a full time track")
    T.isNil(Format.elapsedPeriodPercent(resetsAt: nil, duration: fiveHours, now: now),
            "no reset means no misleading time track")
    for badDuration in [TimeInterval?.none, 0, -1, .nan, .infinity] {
        T.isNil(Format.elapsedPeriodPercent(resetsAt: now, duration: badDuration, now: now),
                "invalid period length has no time track")
    }
    T.check(Format.bar(usedPercent: 80).hasPrefix("▓▓▓▓▓▓▓▓"), "time track uses elapsed percent")
}

T.group("reset-phrases") {
    let iso = ISO8601DateFormatter()
    let now = iso.date(from: "2026-12-10T10:00:00Z")!
    let india = TimeZone(identifier: "Asia/Kolkata")!
    let locale = Locale(identifier: "en_US")
    let calendar = Calendar(identifier: .gregorian)
    func phrase(_ date: Date?, at time: Date, zone: TimeZone) -> String {
        Format.resetPhrase(date, now: time, calendar: calendar, locale: locale, timeZone: zone)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    let session = now.addingTimeInterval(16_200)
    let weekly = now.addingTimeInterval(352_800)
    T.eq(phrase(session, at: now, zone: india), "Resets in 4h 30m [today at 8:00 PM]",
         "same-day reset leads with the countdown and brackets the local clock time")
    T.eq(phrase(weekly, at: now, zone: india), "Resets in 4d 2h [Mon, Dec 14 at 5:30 PM]",
         "long reset leads with days and hours and brackets the calendar date")
    T.eq(phrase(session, at: now.addingTimeInterval(60), zone: india), "Resets in 4h 29m [today at 8:00 PM]",
         "a later render updates only the time remaining for the same reset")
    T.eq(phrase(now, at: now, zone: india), "Reset due today at 3:30 PM (awaiting update)",
         "the elapsed reset is described without a stale positive countdown")
    T.eq(phrase(nil, at: now, zone: india), "Reset time not reported", "missing reset is stated")
    for seconds in [Double.nan, .infinity, .greatestFiniteMagnitude] {
        T.eq(phrase(Date(timeIntervalSince1970: seconds), at: now, zone: india),
             "Reset time not reported", "malformed dates cannot crash the menu or invent a reset")
    }
    T.eq(Format.countdown(to: now.addingTimeInterval(59.75), now: now), "in under a minute",
         "fractions do not advance the minute threshold early")
    T.eq(Format.countdown(to: now.addingTimeInterval(86_399.75), now: now), "in 23h 59m",
         "fractions do not advance the day threshold early")
    T.eq(Format.countdown(to: now.addingTimeInterval(86_400), now: now), "in 1d",
         "an exact day does not display a trailing zero-hour component")

    let beforeMidnight = iso.date(from: "2026-12-10T18:25:00Z")!
    T.eq(phrase(beforeMidnight.addingTimeInterval(600), at: beforeMidnight, zone: india),
         "Resets in 10m [Fri, Dec 11 at 12:05 AM]", "local midnight rolls the calendar date forward")
    let beforeDST = iso.date(from: "2026-03-08T06:55:00Z")!
    T.eq(phrase(beforeDST.addingTimeInterval(600), at: beforeDST, zone: TimeZone(identifier: "America/New_York")!),
         "Resets in 10m [today at 3:05 AM]", "clock changes do not distort elapsed time")

    // Whole elapsed hours, never rounded up or replaced by weekly usage.
    let weeklyCases: [(Double, String)] = [
        (0.25, "in under 1h"), (59.75, "in under 1h"),
        (3599.75, "in under 1h"), (3600, "in 1h"), (3600.25, "in 1h"),
        (7199.75, "in 1h"), (86_399.75, "in 23h"),
        (86_400, "in 1d 0h"), (89_999.75, "in 1d 0h"),
        (90_000, "in 1d 1h"), (604_800, "in 7d 0h"),
    ]
    for (seconds, expected) in weeklyCases {
        let date = now.addingTimeInterval(seconds)
        let window = Window(label: "Weekly", usedPercent: 42, resetsAt: date, duration: 604_800)
        let actual = Format.resetPhrase(for: window, now: now)
        T.eq(actual, "Resets \(expected) [\(Format.expiry(date, now: now))]",
             "weekly countdown boundary \(seconds) seconds omits minutes")
        T.eq(MenuText.row(for: window, now: now).secondary, "        \(actual)",
             "weekly menu row preserves the complete reset phrase")
    }
    for seconds in [0.0, -0.25, -3600] {
        let window = Window(label: "Weekly", usedPercent: 42,
                            resetsAt: now.addingTimeInterval(seconds), duration: 604_800)
        let actual = Format.resetPhrase(for: window, now: now)
        T.check(actual.hasPrefix("Reset due ") && actual.hasSuffix("(awaiting update)")
                && !actual.contains("Resets in"), "expired weekly window cannot promise a future reset")
    }
    for date in [Date?.none, Date(timeIntervalSince1970: .nan),
                 Date(timeIntervalSince1970: .infinity), Date(timeIntervalSince1970: -.infinity),
                 Date(timeIntervalSince1970: .greatestFiniteMagnitude)] {
        let window = Window(label: "Weekly", usedPercent: 42, resetsAt: date, duration: 604_800)
        T.eq(Format.resetPhrase(for: window, now: now), "Reset time not reported",
             "missing or invalid weekly resets stay explicit")
    }
    let misleadingSession = Window(label: "Weekly", usedPercent: 42,
                                  resetsAt: now.addingTimeInterval(5400), duration: 18_000)
    T.eq(Format.resetPhrase(for: misleadingSession, now: now), "Resets in 1h 30m",
         "duration selects session precision even with a misleading label")
    let misleadingWeekly = Window(label: "Session", usedPercent: 42,
                                 resetsAt: now.addingTimeInterval(5400), duration: 604_800)
    T.check(Format.resetPhrase(for: misleadingWeekly, now: now).hasPrefix("Resets in 1h ["),
            "duration selects weekly precision even with a misleading label")

    func weeklyPhrase(from start: String, to end: String, zone: String,
                      language: String = "en_US", label: String = "Weekly") -> String {
        let window = Window(label: label, usedPercent: 42, resetsAt: iso.date(from: end)!, duration: 604_800)
        return Format.resetPhrase(for: window, now: iso.date(from: start)!, calendar: calendar,
                                  locale: Locale(identifier: language), timeZone: TimeZone(identifier: zone)!)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    T.eq(weeklyPhrase(from: "2026-12-10T10:00:00Z", to: "2026-12-14T12:00:00Z", zone: "Asia/Kolkata"),
         "Resets in 4d 2h [Mon, Dec 14 at 5:30 PM]", "weekly keeps the local date in brackets")
    T.eq(weeklyPhrase(from: "2026-12-10T10:00:00Z", to: "2026-12-14T12:00:00Z", zone: "Asia/Kolkata", language: "en_GB"),
         "Resets in 4d 2h [Mon 14 Dec at 17:30]", "weekly respects the local clock and date style")
    T.eq(weeklyPhrase(from: "2026-03-07T17:00:00Z", to: "2026-03-08T16:00:00Z", zone: "America/New_York"),
         "Resets in 23h [Sun, Mar 8 at 12:00 PM]", "spring clock shift is 23 elapsed hours")
    T.eq(weeklyPhrase(from: "2026-10-31T16:00:00Z", to: "2026-11-01T17:00:00Z", zone: "America/New_York"),
         "Resets in 1d 1h [Sun, Nov 1 at 12:00 PM]", "autumn clock shift is 25 elapsed hours")
    T.eq(weeklyPhrase(from: "2026-12-31T18:25:00Z", to: "2026-12-31T18:35:00Z", zone: "Asia/Kolkata"),
         "Resets in under 1h [Fri, Jan 1, 2027 at 12:05 AM]", "weekly calendar includes the next year")
    T.eq(weeklyPhrase(from: "2026-12-10T10:00:00Z", to: "2026-12-10T11:30:00Z", zone: "Asia/Kolkata", label: "Weekly Opus"),
         "Resets in 1h [today at 5:00 PM]", "weekly Opus uses the same countdown precision")

    let invalidReset = Parsing.openAIUsage(json: chatGPTPayload([
        "primary_window": ["used_percent": 7, "reset_after_seconds": "inf"],
    ]))
    T.isNil(invalidReset?.windows.first?.resetsAt, "a nonfinite relative reset is rejected by the parser")
    T.eq(invalidReset?.windows.first?.usedPercent, 7, "a bad reset does not hide real usage")
}

// ---------------------------------------------------------------------------
// Severity + snapshot roll-up
// ---------------------------------------------------------------------------
T.group("severity") {
    T.eq(Severity.forUsed(0), .calm, "idle is calm")
    T.eq(Severity.forUsed(79.9), .calm, "just below warning")
    T.eq(Severity.forUsed(80), .warning, "warning boundary is inclusive")
    T.eq(Severity.forUsed(94.9), .warning, "just below critical")
    T.eq(Severity.forUsed(95), .critical, "critical boundary is inclusive")
    T.eq(Severity.forUsed(140), .critical, "over limit is critical")

    let snapshot = ProviderSnapshot(name: "Claude", state: .ok(planLabel: nil, windows: [
        Window(label: "Session", usedPercent: 38, resetsAt: nil),
        Window(label: "Weekly", usedPercent: 71, resetsAt: nil),
    ], rateLimited: false), fetchedAt: Date())
    T.eq(snapshot.worstUsedPercent, 71, "menu bar shows the most urgent window")

    let limitedClaude = ProviderSnapshot(name: "Claude", state: .ok(planLabel: nil, windows: [
        Window(label: "Session", usedPercent: 1, resetsAt: nil),
        Window(label: "Weekly", usedPercent: 40, resetsAt: nil),
    ], rateLimited: true), fetchedAt: Date())
    T.eq(limitedClaude.displayedWindows?.first?.usedPercent, 100,
         "a Claude 429 overrides a contradictory session header")
    T.eq(limitedClaude.displayedWindows?.last?.usedPercent, 40,
         "a Claude 429 preserves the separate weekly window")
    let limitedSection = MenuText.section(for: limitedClaude)
    T.eq(limitedSection.rows.count, 2, "limit state does not add a redundant warning row")
    T.check(limitedSection.rows.first?.primary.hasSuffix("░░░░░░░░░░  0% left") == true,
            "limit state renders an empty session")

    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let datedWindow = Window(label: "Session", usedPercent: 7, resetsAt: now.addingTimeInterval(960),
                             duration: 18_000)
    let datedRow = MenuText.row(for: datedWindow, now: now)
    T.check(datedRow.primary.contains("Session") && datedRow.primary.hasSuffix("93% left · 5% of the window remaining"),
            "the formatted countdown preserves the quota label and value")
    T.eq(datedRow.secondary, "        Resets in 16m", "session shows only the countdown")
    func resetLine(_ seconds: Double?, duration: Double = 18_000) -> String? {
        let window = Window(label: Format.windowLabel(duration: duration), usedPercent: 7,
                            resetsAt: seconds.map { now.addingTimeInterval($0) }, duration: duration)
        return MenuText.row(for: window, now: now).secondary?.trimmingCharacters(in: .whitespaces)
    }
    T.eq(resetLine(5_400), "Resets in 1h 30m", "session can cross midnight")
    T.eq(resetLine(20), "Resets in under a minute", "short session countdown")
    T.eq(resetLine(0), "Reset due (awaiting update)", "no fabricated countdown at reset")
    T.eq(resetLine(nil), "Reset time not reported", "missing session reset remains explicit")
    let weeklyDate = Format.expiry(now.addingTimeInterval(5_400), now: now)
    T.eq(resetLine(5_400, duration: 604_800), "Resets in 1h [\(weeklyDate)]",
         "weekly leads with whole hours and keeps its calendar time")

    T.isNil(ProviderSnapshot(name: "Claude", state: .notConnected("x"), fetchedAt: nil).worstUsedPercent,
            "disconnected provider contributes no number")
    T.isNil(ProviderSnapshot(name: "Claude", state: .failed("x"), fetchedAt: nil).worstUsedPercent,
            "failed provider contributes no number")
    T.isNil(ProviderSnapshot(name: "Claude", state: .ok(planLabel: nil, windows: [], rateLimited: false),
                             fetchedAt: nil).worstUsedPercent,
            "ok-but-empty contributes no number")
}

// ---------------------------------------------------------------------------
// Menu bar tooltip — the no-click peek at all three windows
// ---------------------------------------------------------------------------
T.group("tooltip") {
    let claude = ProviderSnapshot(name: "Claude", state: .ok(planLabel: nil, windows: [
        Window(label: "Session", usedPercent: 38, resetsAt: nil),
        Window(label: "Weekly", usedPercent: 21, resetsAt: nil),
    ], rateLimited: false), fetchedAt: Date())
    let chatgpt = ProviderSnapshot(name: "ChatGPT", state: .ok(planLabel: "Plus", windows: [
        Window(label: "Weekly", usedPercent: 7, resetsAt: nil),
    ], rateLimited: false), fetchedAt: Date())

    let tip = MenuText.tooltip([claude, chatgpt])
    T.eq(tip.split(separator: "\n").count, 3, "all three windows appear in the tooltip")
    T.check(tip.contains("Claude Session: 62% left"), "claude session line")
    T.check(tip.contains("Claude Weekly: 79% left"), "claude weekly line")
    T.check(tip.contains("ChatGPT Weekly: 93% left"), "chatgpt weekly line")
    T.eq(MenuText.section(for: chatgpt).header, "ChatGPT", "the menu identifies the quota source")

    let disconnected = ProviderSnapshot(name: "Claude", state: .notConnected("x"), fetchedAt: nil)
    T.check(MenuText.tooltip([disconnected]).contains("not connected"),
            "disconnected provider says so rather than vanishing")
    T.check(MenuText.tooltip([ProviderSnapshot(name: "Claude", state: .failed("x"), fetchedAt: nil)])
        .contains("couldn't check"), "failed provider says so")
    T.eq(MenuText.tooltip([]), "Juice", "empty tooltip falls back to the app name")
}

// Five-hour carton fill: unavailable is different from an exhausted allowance.
T.group("session-juice") {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let reset = now.addingTimeInterval(3600)
    func w(_ used: Double, duration: TimeInterval? = 18_000, resetAt: Date? = nil) -> Window {
        Window(label: "Session", usedPercent: used, resetsAt: resetAt ?? reset, duration: duration)
    }
    func s(_ name: String, _ windows: [Window], at: Date? = nil, limited: Bool = false) -> ProviderSnapshot {
        ProviderSnapshot(name: name, state: .ok(planLabel: nil, windows: windows, rateLimited: limited), fetchedAt: at ?? now)
    }
    func value(_ snapshots: [ProviderSnapshot], at: Date? = nil) -> Double? {
        SessionJuice.summarize(snapshots, now: at ?? now).remainingPercent
    }
    T.isNil(value([]), "missing data is unknown, never empty")
    T.isNil(value([s("Claude", [])]), "no windows means unknown")
    T.eq(value([s("Claude", [w(0)])]), 100, "unused session fills the carton")
    T.eq(value([s("Claude", [w(100)])]), 0, "exhausted session empties it")
    for used in [140.0, Double.greatestFiniteMagnitude] {
        T.eq(value([s("Claude", [w(used)])]), 0, "over-limit remains empty without overflow")
    }
    for used in [-0.001, Double.nan, .infinity, -.infinity] {
        T.isNil(value([s("Claude", [w(used)])]), "invalid usage is unavailable")
    }
    for duration in [TimeInterval?.none, 604_800, 17_999, 18_001, .nan, .infinity] {
        T.isNil(value([s("Claude", [w(0, duration: duration)])]), "only exact five-hour durations qualify")
    }
    let claude = s("Claude", [w(20)])
    let codex = s("ChatGPT", [w(80), w(100, duration: 604_800)])
    T.eq(value([claude, codex]), 50, "average remaining ignores weekly allowance")
    T.eq(value([codex, claude]), 50, "provider order cannot change fill")
    T.eq(value([s("Claude", [w(20), w(80)]), codex]), 20, "most constrained session counts once per provider")
    T.eq(value(Array(repeating: claude, count: 10_000) + [codex]), 50, "duplicates do not overweight one provider")
    T.eq(value([s("Claude", [w(1)], limited: true)]), 0, "Claude 429 overrides contradictory headers")
    let renamedSession = Window(label: "Usage (5h)", usedPercent: 1, resetsAt: reset, duration: 18_000)
    let limited = s("Claude", [renamedSession], limited: true)
    T.eq(value([limited]), 0, "rate-limited session is identified by duration")
    T.eq(limited.displayedWindows?.first?.usedPercent, 100, "menu row agrees with carton for differently labelled session")
    for date in [now, now.addingTimeInterval(-1), Date(timeIntervalSince1970: .nan)] {
        T.isNil(value([s("Claude", [w(0, resetAt: date)])]), "invalid or expired reset becomes unknown")
    }
    let noReset = Window(label: "Session", usedPercent: 40, resetsAt: nil, duration: 18_000)
    T.eq(value([s("Claude", [noReset])]), 60, "fresh measured allowance survives missing reset")
    T.eq(value([s("Claude", [noReset], at: now.addingTimeInterval(-600))]), 60, "freshness boundary is inclusive")
    T.isNil(value([s("Claude", [noReset], at: now.addingTimeInterval(-601))]), "stale allowance is unknown")
    T.isNil(value([s("Claude", [noReset], at: now.addingTimeInterval(6))]), "future-dated snapshot is unknown")
    T.isNil(value([ProviderSnapshot(name: "Claude", state: claude.state, fetchedAt: nil)]), "undated data is unknown")
    T.isNil(value([s("Other", [w(0)])]), "unrequested provider cannot influence summary")
    let failed = ProviderSnapshot(name: "Claude", state: .failed("offline"), fetchedAt: now.addingTimeInterval(1))
    T.isNil(value([claude, failed]), "new failure supersedes an old success")
    T.isNil(value([failed, claude]), "failure precedence is independent of order")
    let tied = ProviderSnapshot(name: "Claude", state: .failed("offline"), fetchedAt: now)
    T.isNil(value([tied, claude]), "same-time contradiction is unknown")
    T.isNil(value([claude, tied]), "same-time contradiction is order independent")
    T.eq(value([s("Claude", [w(30)], at: now.addingTimeInterval(-1)), claude]), 80, "latest reading wins")
    T.isNil(value([claude], at: reset), "icon becomes unknown at reset without a new fetch")
    for maxAge in [0.0, -1, Double.nan, .infinity] {
        T.isNil(SessionJuice.summarize([claude], now: now, maxAge: maxAge).remainingPercent, "bad freshness configuration is unavailable")
    }
    let both = SessionJuice.summarize([claude, codex], now: now)
    T.check(both.tooltip.contains("50% average remaining"), "tooltip names the average")
    T.check(both.tooltip.contains("ChatGPT: 20% remaining") && both.tooltip.contains("Claude: 80% remaining"), "tooltip explains each contribution")
    let partial = SessionJuice.summarize([codex], now: now)
    T.check(partial.tooltip.contains("one provider") && partial.tooltip.contains("Claude: session unavailable"), "partial data names missing provider")
    let unknown = SessionJuice.summarize([], now: now)
    T.check(unknown.tooltip.contains("unavailable") && !unknown.tooltip.contains("0%"), "unknown never masquerades as zero")
}

T.group("session-average-expiry-with-fresh-data") {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func snapshot(_ name: String, used: Double, resetIn: Double) -> ProviderSnapshot {
        ProviderSnapshot(name: name, state: .ok(planLabel: nil, windows: [
            Window(label: "Session", usedPercent: used,
                   resetsAt: now.addingTimeInterval(resetIn), duration: 18_000),
            Window(label: "Weekly", usedPercent: 100,
                   resetsAt: now.addingTimeInterval(86_400), duration: 604_800)
        ], rateLimited: false), fetchedAt: now)
    }
    let snapshots = [snapshot("Claude", used: 20, resetIn: 1), snapshot("ChatGPT", used: 80, resetIn: 3600)]
    T.eq(SessionJuice.summarize(snapshots, now: now).remainingPercent, 50, "both fresh sessions average their remainder")
    T.eq(SessionJuice.summarize(snapshots, now: now.addingTimeInterval(1)).remainingPercent,
         20, "reset excludes an expired provider while both snapshots remain fresh")
}

T.report()
