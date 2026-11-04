import Foundation

/// One rate-limit window, e.g. the 5-hour session or the 7-day week.
struct UsageWindow: Codable, Equatable {
    /// Percentage used, 0–100.
    var utilization: Double
    /// When the window resets. `nil` when no window is active yet.
    var resetsAt: Date?

    static let sessionLength: TimeInterval = 5 * 3600
    static let weekLength: TimeInterval = 7 * 24 * 3600

    /// Linear projection of when usage hits 100%, if that happens before the reset.
    func projectedRunOut(windowLength: TimeInterval, now: Date = .now) -> Date? {
        guard let reset = resetsAt, utilization > 0, utilization < 100 else { return nil }
        let remaining = reset.timeIntervalSince(now)
        let elapsed = windowLength - remaining
        // Too early in the window for the projection to mean anything.
        guard remaining > 0, elapsed > windowLength * 0.05 else { return nil }
        let rate = utilization / elapsed
        let runOut = now.addingTimeInterval((100 - utilization) / rate)
        return runOut < reset ? runOut : nil
    }
}

struct UsageSnapshot: Codable, Equatable {
    var planName: String
    var session: UsageWindow?
    var weekly: UsageWindow?
    var weeklyOpus: UsageWindow?
    var weeklySonnet: UsageWindow?
    var fetchedAt: Date
}

enum UsageParser {
    static func snapshot(usage: [String: Any], planName: String) -> UsageSnapshot {
        UsageSnapshot(
            planName: planName,
            session: window(usage["five_hour"]),
            weekly: window(usage["seven_day"]),
            weeklyOpus: window(usage["seven_day_opus"]),
            weeklySonnet: window(usage["seven_day_sonnet"]),
            fetchedAt: .now
        )
    }

    static func window(_ value: Any?) -> UsageWindow? {
        guard let dict = value as? [String: Any],
              let utilization = (dict["utilization"] as? NSNumber)?.doubleValue
        else { return nil }
        return UsageWindow(utilization: max(0, utilization), resetsAt: date(dict["resets_at"]))
    }

    static func date(_ value: Any?) -> Date? {
        guard var string = value as? String else { return nil }
        // Strip fractional seconds; ISO8601DateFormatter is picky about their precision.
        if let range = string.range(of: #"\.\d+"#, options: .regularExpression) {
            string.removeSubrange(range)
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: string)
    }

    static func planName(for org: [String: Any]) -> String {
        let capabilities = org["capabilities"] as? [String] ?? []
        let tier = (org["rate_limit_tier"] as? String ?? "").lowercased()
        if capabilities.contains("claude_max") || tier.contains("max") {
            if tier.contains("20x") { return "Max 20x" }
            if tier.contains("5x") { return "Max 5x" }
            return "Max"
        }
        if capabilities.contains("claude_pro") || tier.contains("pro") { return "Pro" }
        if capabilities.contains("raven") || tier.contains("team") { return "Team" }
        if tier.contains("enterprise") { return "Enterprise" }
        return "Free"
    }
}

enum UsageFormat {
    static func percentLabel(_ utilization: Double, remaining: Bool) -> String {
        let used = Int(min(100, utilization).rounded())
        return "\(remaining ? 100 - used : used)%"
    }

    static func resetText(_ date: Date?, now: Date = .now) -> String {
        guard let date else { return "Starts with your next message" }
        if date <= now { return "Resetting…" }
        let calendar = Calendar.current
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDateInToday(date) { return "Resets at \(time)" }
        if calendar.isDateInTomorrow(date) { return "Resets tomorrow \(time)" }
        if date.timeIntervalSince(now) < 6 * 24 * 3600 {
            return "Resets \(date.formatted(.dateTime.weekday(.wide))) \(time)"
        }
        return "Resets \(date.formatted(.dateTime.month(.abbreviated).day())) \(time)"
    }

    static func countdown(_ date: Date?, now: Date = .now) -> String {
        guard let date, date > now else { return resetText(date, now: now) }
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.allowedUnits = [.day, .hour, .minute]
        formatter.maximumUnitCount = 2
        let interval = max(60, date.timeIntervalSince(now))
        return "Resets in \(formatter.string(from: interval) ?? "")"
    }

    /// An unambiguous moment: "today at 21:39", "tomorrow at 09:00" or "Sat, 7 Nov at 15:00".
    static func exactTime(_ date: Date, now: Date = .now) -> String {
        let calendar = Calendar.current
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) { return "today at \(time)" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(date, inSameDayAs: tomorrow) { return "tomorrow at \(time)" }
        let day = date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        return "\(day) at \(time)"
    }

    /// Mirrors the "Heads up" note on claude.ai when the weekly pace is too fast.
    static func paceWarning(for snapshot: UsageSnapshot, now: Date = .now) -> String? {
        if let session = snapshot.session,
           let runOut = session.projectedRunOut(windowLength: UsageWindow.sessionLength, now: now),
           session.utilization >= 50 {
            return "At this pace you'll hit the session limit around \(runOut.formatted(date: .omitted, time: .shortened))."
        }
        guard let weekly = snapshot.weekly,
              let reset = weekly.resetsAt,
              let runOut = weekly.projectedRunOut(windowLength: UsageWindow.weekLength, now: now)
        else { return nil }
        return "At this pace you'll run out around \(exactTime(runOut, now: now)), before your weekly reset on \(exactTime(reset, now: now))."
    }
}
