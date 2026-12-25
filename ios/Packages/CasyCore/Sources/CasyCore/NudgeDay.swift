// Planlæg begun from a day one of your rules found (#299).

/// The hours "any time" may place a meeting within (`ANY_TIME_EARLIEST_HOUR`, `_LATEST_`).
public let anyTimeEarliestHour = 10.0
public let anyTimeLatestHour = 22.0

/// Planlæg on the day a rule found ("2026-11-14"): that day only, any time in it for three
/// hours, five o'clock kept for a time picked by hand; laid over `base`, the plan as it was.
/// Nil when it is no day, or not one to come.
public func nudgeDayPlan(
    _ day: String, now: Int64, _ timeZone: String, onto base: SchedulerSettings
) -> SchedulerSettings? {
    let parts = day.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
    let midnight = wallTime(parts[0], parts[1] - 1, parts[2], 0, timeZone)
    guard midnight > now else { return nil }
    var s = base
    s.multiDay = false
    s.anyTime = true
    s.startWindow = nil
    s.startHour = 17
    s.durationMinutes = 3 * 60
    s.dows = [1, 2, 3, 4, 5, 6, 0]
    s.period = Period(from: isoString(midnight), to: isoString(midnight), days: true)
    return s
}
