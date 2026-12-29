// The widget's calendar (#345): what is left of today and what comes after it, and the weeks
// from this one on. The past is left out: on the 29th a month is mostly that.

import Foundation

/// Something on it, yours or ours.
public struct GlanceLine: Sendable, Equatable {
    public var title: String
    /// Its calendar's, "r, g, b"; nil for an agreed event.
    public var color: String?
    /// "14:00-16:00", "Hele dagen", "I morgen 19:00".
    public var detail: String
    /// As short as it can be said beside the title: "14:00", "fre". Nil for all of today.
    public var short: String?
    public var isToday: Bool
}

public struct GlanceDay: Sendable, Equatable {
    public enum Mark: Sendable, Equatable { case none, agreed, vote }

    public var date: Int64
    public var number: Int
    public var isToday: Bool
    public var isPast: Bool
    public var mark: Mark
    /// The calendars with something that day, each once.
    public var colors: [String]
}

/// Your calendar's own copy of an agreed event is that event.
private func ownItems(_ glance: Glance) -> [GlanceItem] {
    glance.days.items.filter { item in !glance.events.contains { $0.start == item.start && $0.end == item.end } }
}

/// Today's that isn't over, by the clock and what lasts all day after it; then the days to come.
public func glanceAgenda(
    _ glance: Glance, now: Int64, _ words: GlanceWords, _ timeZone: String = appTimeZone
) -> [GlanceLine] {
    let today = startOfDay(now, timeZone)
    let tomorrow = addDays(today, 1, timeZone)
    let all =
        glance.events.map { (title: $0.title, start: $0.start, end: $0.end, color: String?.none) }
        + ownItems(glance).map { (title: $0.title, start: $0.start, end: $0.end, color: String?.some($0.color)) }
    let lines = all.filter { $0.end > now }.map { item in
        let isToday = item.start < tomorrow
        // All of the day it is shown under: whole days, and the middle of something longer.
        let whole =
            isToday
            ? item.start <= today && item.end >= tomorrow
            : item.start == startOfDay(item.start, timeZone) && item.end >= addDays(item.start, 1, timeZone)
        let from = formatTime(isoString(item.start), timeZone)
        let to = formatTime(isoString(item.end), timeZone)
        let detail: String
        let short: String?
        if isToday {
            detail = whole ? words.wholeDay : item.start < today ? words.until(to) : item.end == item.start ? from : "\(from)-\(to)"
            short = whole ? nil : item.start < today ? to : from
        } else {
            let day = glanceDayName(item.start, now: now, glance.lang, words)
            detail = whole ? day.long : "\(day.long) \(from)"
            short = day.short
        }
        return (
            key: (isToday ? (whole ? 1 : 0) : 2, item.start, item.color == nil ? 0 : 1),
            line: GlanceLine(title: item.title, color: item.color, detail: detail, short: short, isToday: isToday)
        )
    }
    return lines.sorted { ($0.key.0, $0.key.1, $0.key.2, $0.line.title) < ($1.key.0, $1.key.1, $1.key.2, $1.line.title) }.map(\.line)
}

/// The weeks from this one on, each from its Monday.
public func glanceWeeks(_ glance: Glance?, now: Int64, count: Int, _ timeZone: String = appTimeZone) -> [[GlanceDay]] {
    let today = startOfDay(now, timeZone)
    let first = addDays(today, -((localDate(today, timeZone).dow + 6) % 7), timeZone)
    let end = addDays(first, 7 * count, timeZone)
    var colors: [Int64: [String]] = [:]
    for item in glance.map(ownItems) ?? [] {
        for day in glanceDaysOf(item.start, item.end, from: first, to: end, timeZone) where colors[day]?.contains(item.color) != true {
            colors[day, default: []].append(item.color)
        }
    }
    let agreed = Set(glance?.days.agreed ?? [])
    let votes = Set(glance?.days.votes ?? [])
    return (0..<count).map { week in
        (0..<7).map { n in
            let day = addDays(first, week * 7 + n, timeZone)
            return GlanceDay(
                date: day, number: localDate(day, timeZone).day, isToday: day == today, isPast: day < today,
                mark: agreed.contains(day) ? .agreed : votes.contains(day) ? .vote : .none, colors: colors[day] ?? [])
        }
    }
}
