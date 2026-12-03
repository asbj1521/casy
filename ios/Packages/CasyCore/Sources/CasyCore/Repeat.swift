// A meeting that repeats every week (#94): the weeks a weekly slot works,
// the slots ranked by how many, and the coming weeks of an agreed series.
// The app's own (no web twin): the website only keeps showing such events.

import Foundation

private let dayMsR: Int64 = 86_400_000
private let hourMsR = 3_600_000.0

/// How many weeks are looked at when finding a weekly slot.
public let repeatWeeksSearched = 8
/// How many weeks of an agreed series are in calendars and watched at once.
public let repeatWeeksAhead = 4

/// The same local time `weeks` weeks on: a weekly event at 18:00 stays 18:00
/// across summer time, in its zone.
public func weekLater(_ ms: Int64, _ weeks: Int, _ timeZone: String) -> Int64 {
    let d = localDate(ms, timeZone)
    let sinceMidnight = positiveModulo(ms + offsetAt(ms, timeZone), dayMsR)
    return wallTime(d.year, d.month, d.day + 7 * weeks, Double(sinceMidnight) / hourMsR, timeZone)
}

/// One week of a weekly slot: when, and who can't (by name, in the order given).
public struct RepeatWeek: Codable, Sendable, Equatable {
    public var start: Int64
    public var end: Int64
    public var cant: [String]

    public init(start: Int64, end: Int64, cant: [String]) {
        self.start = start
        self.end = end
        self.cant = cant
    }
}

/// The weeks of a weekly slot from `start`: each week's time, and who of
/// `participants` has something then. A block they skip for anything doesn't
/// count; work and school do (a weekly meeting doesn't ask for time off).
public func repeatWeeks(
    start: Int64, end: Int64, _ participants: [Participant], weeks: Int, _ timeZone: String
) -> [RepeatWeek] {
    (0..<weeks).map { k in
        let s = weekLater(start, k, timeZone)
        let e = s + (end - start)
        let cant = participants.filter { p in
            p.busy.contains { !isSkippable($0) && blockOverlaps($0, s, e) }
        }.map(\.name)
        return RepeatWeek(start: s, end: e, cant: cant)
    }
}

/// A weekly slot's score: the weeks of `repeatWeeksSearched` everyone searched can make.
public struct WeeklyFit: Sendable, Equatable {
    public var date: FoundDate
    public var fits: Int
    public var weeks: [RepeatWeek]
}

/// The pool's dates as weekly slots, best first: most weeks that work, then
/// soonest. One per weekday and time, the earliest of each, so a vote never
/// offers "Tuesdays at 18" twice.
public func rankWeekly(
    _ pool: [FoundDate], _ participants: [Participant], _ settings: EventSettings, _ timeZone: String
) -> [WeeklyFit] {
    let searched = peopleForSearch(participants, settings.people).searched
    var seen = Set<String>()
    var fits: [WeeklyFit] = []
    let sorted = pool.sorted { (parseInstant($0.slot.start) ?? 0) < (parseInstant($1.slot.start) ?? 0) }
    for date in sorted {
        guard let start = parseInstant(date.slot.start), let end = parseInstant(date.slot.end) else { continue }
        let d = localDate(start, timeZone)
        let key = "\(d.dow)-\(positiveModulo(start + offsetAt(start, timeZone), dayMsR))-\(end - start)"
        guard seen.insert(key).inserted else { continue }
        let weeks = repeatWeeks(start: start, end: end, searched, weeks: repeatWeeksSearched, timeZone)
        fits.append(WeeklyFit(date: date, fits: weeks.filter { $0.cant.isEmpty }.count, weeks: weeks))
    }
    return fits.enumerated().sorted { a, b in
        a.element.fits != b.element.fits ? a.element.fits > b.element.fits : a.offset < b.offset
    }.map(\.element)
}

/// The coming weeks of an agreed series from its first date, from the week
/// holding `now` on: the next `repeatWeeksAhead` not yet over.
public func seriesWeeks(start: Int64, end: Int64, now: Int64, _ timeZone: String) -> [(start: Int64, end: Int64)] {
    var k = 0
    // Straight to about now, then on to the first week not over.
    if now > end { k = max(0, Int((now - end) / (7 * dayMsR)) - 1) }
    var out: [(start: Int64, end: Int64)] = []
    while out.count < repeatWeeksAhead {
        let s = weekLater(start, k, timeZone)
        let e = s + (end - start)
        if e > now { out.append((s, e)) }
        k += 1
    }
    return out
}

/// Agreed weekly events as their coming weeks (#94): each series becomes a
/// copy per week of the next `repeatWeeksAhead` not yet over, so the month
/// and the day view draw every week as they draw any agreed date. A week
/// the series skips (`skipped`, by its start) is left out. Everything else
/// passes through as it is.
public func expandSeries(
    _ events: [SuggestedEvent], now: Int64, skipped: [String: Set<Int64>] = [:], _ timeZone: String
) -> [SuggestedEvent] {
    events.flatMap { event -> [SuggestedEvent] in
        guard event.settings.repeat != nil, event.status == .scheduled, let date = event.currentDate,
            let start = parseInstant(date.start), let end = parseInstant(date.end)
        else { return [event] }
        // Weeks called off (#94, the server's word) and any asked to be left out.
        let off = Set((event.seriesWeeks ?? []).filter(\.cancelled).compactMap { parseInstant($0.start) })
        let skip = (skipped[event.id] ?? []).union(off)
        return seriesWeeks(start: start, end: end, now: now, timeZone).filter { !skip.contains($0.start) }.map { week in
            var copy = event
            copy.currentDate?.start = isoString(week.start)
            copy.currentDate?.end = isoString(week.end)
            return copy
        }
    }
}

/// Agreed weekly events by their next week not yet over (#94), so Aftaler
/// keeps a series among the coming ones, shown at the week it comes to next.
public func nextOfSeries(_ events: [SuggestedEvent], now: Int64, _ timeZone: String) -> [SuggestedEvent] {
    events.map { event in
        guard event.settings.repeat != nil else { return event }
        return expandSeries([event], now: now, timeZone).first ?? event
    }
}
