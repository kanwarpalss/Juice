import Foundation

/// A percentage summary of independent five-hour allowances, never a token total.
public struct SessionJuice: Equatable {
    public struct Reading: Equatable {
        public let provider: String
        public let remainingPercent: Double
    }
    public let readings: [Reading]
    public let unavailableProviders: [String]

    public var remainingPercent: Double? {
        guard !readings.isEmpty else { return nil }
        return readings.reduce(0) { $0 + $1.remainingPercent / Double(readings.count) }
    }

    public var tooltip: String {
        var lines = ["Juice — 5h session allowance"]
        if let remainingPercent {
            let scope = readings.count > 1 ? "average remaining" : "remaining (one provider)"
            lines.append("\(Format.percent(remainingPercent)) \(scope)")
        } else {
            lines.append("Session juice unavailable")
        }
        lines += readings.map { "\(Self.displayName($0.provider)): \(Format.percent($0.remainingPercent)) remaining" }
        lines += unavailableProviders.map { "\(Self.displayName($0)): 5h session unavailable" }
        return lines.joined(separator: "\n")
    }

    private static func displayName(_ name: String) -> String { name == "ChatGPT" ? "Codex" : name }

    /// Ten minutes permits a missed five-minute poll; expired resets remain unknown.
    public static func summarize(_ snapshots: [ProviderSnapshot], now: Date = Date(),
                                 maxAge: TimeInterval = 600) -> SessionJuice {
        let providers = ["ChatGPT", "Claude"]
        var readings: [Reading] = []
        var unavailable: [String] = []
        for provider in providers {
            let matching = snapshots.filter { $0.name == provider }
            let newest = matching.compactMap { snapshot -> Double? in
                guard let time = snapshot.fetchedAt?.timeIntervalSince1970, time.isFinite else { return nil }
                return time
            }.max()
            let latest = matching.filter { $0.fetchedAt?.timeIntervalSince1970 == newest }
            let values = latest.map { remaining(in: $0, now: now, maxAge: maxAge) }
            // Equal-time contradictions resolve conservatively, independent of order.
            if newest != nil, !values.isEmpty, values.allSatisfy({ $0 != nil }),
               let value = values.compactMap({ $0 }).min() {
                readings.append(Reading(provider: provider, remainingPercent: value))
            } else {
                unavailable.append(provider)
            }
        }
        return SessionJuice(readings: readings, unavailableProviders: unavailable)
    }

    private static func remaining(in snapshot: ProviderSnapshot, now: Date, maxAge: TimeInterval) -> Double? {
        guard now.timeIntervalSince1970.isFinite, maxAge.isFinite, maxAge > 0,
              let fetchedAt = snapshot.fetchedAt, fetchedAt.timeIntervalSince1970.isFinite else { return nil }
        let age = now.timeIntervalSince(fetchedAt)
        guard age >= -5, age <= maxAge, let windows = snapshot.displayedWindows else { return nil }
        let sessions = windows.filter { $0.duration == 18_000 }
        guard !sessions.isEmpty else { return nil }
        var remaining: [Double] = []
        for window in sessions {
            guard window.usedPercent.isFinite, window.usedPercent >= 0 else { return nil }
            if let reset = window.resetsAt {
                guard reset.timeIntervalSince1970.isFinite, reset > now else { return nil }
            }
            remaining.append(100 - min(window.usedPercent, 100))
        }
        return remaining.min()
    }
}
