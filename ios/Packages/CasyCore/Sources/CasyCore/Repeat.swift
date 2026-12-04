// A meeting that repeats (#94): every day, week, month or year, or every
// few. The times a repeating slot works, the slots ranked by how many, and
// the coming times of an agreed series. ("Week" in names is one time.)
// The app's own (no web twin): the website only keeps showing such events.

import Foundation

private let dayMsR: Int64 = 86_400_000
private let hourMsR = 3_600_000.0

/// How often a series repeats (#94), as the server's `_shared/series.ts`
/// says it: every `interval` days, weeks, months or years from its agreed
/// date. A monthly one falls on the same weekday of the month ("første
/// fredag", the fifth meaning the last) or the same date ("den 12."; a month
/// without it is skipped, as calendars do). A daily one may keep to some
/// weekdays (`days`, 0 is Sunday): "hverdage".
public struct RepeatRule: Codable, Sendable, Equatable, Hashable {
    public enum Unit: String, Codable, Sendable, CaseIterable {
        case day, week, month, year
        /// Anything newer than this app reads as weekly, never a failed load.
        public init(from decoder: Decoder) throws {
            self = Unit(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .week
        }
    }
    public enum MonthBy: String, Codable, Sendable {
        case weekday, date
        public init(from decoder: Decoder) throws {
            self = MonthBy(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .weekday
        }
    }
    public var every: Unit
    public var interval: Int
    public var monthBy: MonthBy
    /// Daily, on these weekdays only; nil = every day.
    public var days: [Int]?

    public init(_ every: Unit, interval: Int = 1, monthBy: MonthBy = .weekday, days: [Int]? = nil) {
        self.every = every
        self.interval = max(1, interval)
        self.monthBy = monthBy
        // Days only for every single day, as calendars can say it.
        let kept = Array(Set(days ?? [])).sorted()
        self.days = every == .day && self.interval == 1 && !kept.isEmpty && kept.count < 7 ? kept : nil
    }

    public static let weekly = RepeatRule(.week)
}

/// How many times a repeating slot is checked when it is searched: the
/// weeks or days of two months, the months of half a year; a yearly one
/// is just its date.
public func repeatSearched(_ rule: RepeatRule) -> Int {
    switch rule.every {
    case .day, .week: 8
    case .month: 6
    case .year: 1
    }
}

/// At least this many times of a series are kept at once, and all in the next four weeks.
public let repeatWeeksAhead = 4
private let aheadMs: Int64 = 28 * dayMsR
private let mostAheadMs: Int64 = 366 * dayMsR

private func daysIn(_ year: Int, _ month: Int) -> Int {
    localDate(wallTime(year, month + 1, 0, 12, "UTC"), "UTC").day
}

/// The `k`th time of a series on from its first, at the same local time in
/// its zone: 18:00 stays 18:00 across summer time. Skips nothing (a missing
/// date comes out as the month's last day): `repeatKeeps` says which count.
public func repeatAt(_ start: Int64, _ k: Int, _ rule: RepeatRule, _ timeZone: String) -> Int64 {
    let d = localDate(start, timeZone)
    let hours = Double(positiveModulo(start + offsetAt(start, timeZone), dayMsR)) / hourMsR
    let step = k * rule.interval
    func at(_ y: Int, _ m: Int, _ day: Int) -> Int64 { wallTime(y, m, day, hours, timeZone) }
    switch rule.every {
    case .day: return at(d.year, d.month, d.day + step)
    case .week: return at(d.year, d.month, d.day + 7 * step)
    case .year: return at(d.year + step, d.month, min(d.day, daysIn(d.year + step, d.month)))
    case .month:
        let months = d.year * 12 + d.month + step
        let y = months / 12
        let m = months % 12
        if rule.monthBy == .date { return at(y, m, min(d.day, daysIn(y, m))) }
        // The nth weekday of the month: the first Friday, ..., the fifth = the last.
        let nth = (d.day - 1) / 7
        let firstDow = localDate(wallTime(y, m, 1, 12, "UTC"), "UTC").dow
        var day = 1 + (d.dow - firstDow + 7) % 7 + 7 * min(nth, 3)
        if nth >= 4 { while day + 7 <= daysIn(y, m) { day += 7 } }
        return at(y, m, day)
    }
}

/// The same local time `weeks` weeks on (a weekly series' `repeatAt`).
public func weekLater(_ ms: Int64, _ weeks: Int, _ timeZone: String) -> Int64 {
    repeatAt(ms, weeks, .weekly, timeZone)
}

/// Whether `repeatAt`'s time counts: a daily series keeps to its days, and a
/// month or year without the first time's date is skipped.
public func repeatKeeps(_ start: Int64, _ ms: Int64, _ rule: RepeatRule, _ timeZone: String) -> Bool {
    switch rule.every {
    case .day: return rule.days.map { $0.contains(localDate(ms, timeZone).dow) } ?? true
    case .year: return localDate(ms, timeZone).day == localDate(start, timeZone).day
    case .month where rule.monthBy == .date: return localDate(ms, timeZone).day == localDate(start, timeZone).day
    default: return true
    }
}

private func longestStep(_ rule: RepeatRule) -> Int64 {
    let unit: Int64 = switch rule.every {
    case .day: 1
    case .week: 7
    case .month: 31
    case .year: 366
    }
    return unit * dayMsR * Int64(rule.interval)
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

/// The first `count` times of a repeating slot from `start`: each one's time,
/// and who of `participants` has something then. A block they skip for
/// anything doesn't count; work and school do (a repeating meeting doesn't
/// ask for time off).
public func repeatWeeks(
    start: Int64, end: Int64, _ participants: [Participant], weeks count: Int, _ timeZone: String,
    rule: RepeatRule = .weekly
) -> [RepeatWeek] {
    var out: [RepeatWeek] = []
    var k = 0
    while out.count < count, k < 2000 {
        defer { k += 1 }
        let s = repeatAt(start, k, rule, timeZone)
        guard repeatKeeps(start, s, rule, timeZone) else { continue }
        let e = s + (end - start)
        let cant = participants.filter { p in
            p.busy.contains { !isSkippable($0) && blockOverlaps($0, s, e) }
        }.map(\.name)
        out.append(RepeatWeek(start: s, end: e, cant: cant))
    }
    return out
}

/// A repeating slot's score: the times of `repeatSearched` everyone searched can make.
public struct WeeklyFit: Sendable, Equatable {
    public var date: FoundDate
    public var fits: Int
    public var weeks: [RepeatWeek]
}

/// The pool's dates as repeating slots, best first: most times that work,
/// then soonest. One per slot the rule repeats on (weekday and time for a
/// weekly one, the time for a daily one, "første fredag" or "den 12." and
/// the time for a monthly one), the earliest of each, so a vote never offers
/// "Tuesdays at 18" twice.
public func rankWeekly(
    _ pool: [FoundDate], _ participants: [Participant], _ settings: EventSettings, _ timeZone: String
) -> [WeeklyFit] {
    let searched = peopleForSearch(participants, settings.people).searched
    let rule = settings.repeat?.rule ?? .weekly
    var seen = Set<String>()
    var fits: [WeeklyFit] = []
    let sorted = pool.sorted { (parseInstant($0.slot.start) ?? 0) < (parseInstant($1.slot.start) ?? 0) }
    for date in sorted {
        guard let start = parseInstant(date.slot.start), let end = parseInstant(date.slot.end) else { continue }
        let d = localDate(start, timeZone)
        let clock = "\(positiveModulo(start + offsetAt(start, timeZone), dayMsR))-\(end - start)"
        let slot: String = switch rule.every {
        case .day: ""
        case .week: "\(d.dow)"
        case .month: rule.monthBy == .date ? "d\(d.day)" : "\(min((d.day - 1) / 7, 4))-\(d.dow)"
        case .year: "\(d.year)-\(d.month)-\(d.day)"
        }
        guard seen.insert("\(slot)/\(clock)").inserted else { continue }
        let weeks = repeatWeeks(start: start, end: end, searched, weeks: repeatSearched(rule), timeZone, rule: rule)
        fits.append(WeeklyFit(date: date, fits: weeks.filter { $0.cant.isEmpty }.count, weeks: weeks))
    }
    return fits.enumerated().sorted { a, b in
        a.element.fits != b.element.fits ? a.element.fits > b.element.fits : a.offset < b.offset
    }.map(\.element)
}

/// The coming times of an agreed series not yet over at `now`: at least
/// `repeatWeeksAhead`, and all in the next four weeks, never more than a
/// year off (a yearly series: the next one). As the server's seriesTimes.
public func seriesWeeks(
    start: Int64, end: Int64, now: Int64, _ timeZone: String, rule: RepeatRule = .weekly
) -> [(start: Int64, end: Int64)] {
    // Straight to about now, then on to the first time not over.
    var k = now > end ? max(0, Int((now - end) / longestStep(rule)) - 1) : 0
    var out: [(start: Int64, end: Int64)] = []
    for _ in 0..<2000 {
        defer { k += 1 }
        let s = repeatAt(start, k, rule, timeZone)
        let e = s + (end - start)
        if e <= now || !repeatKeeps(start, s, rule, timeZone) { continue }
        let enough = out.count >= repeatWeeksAhead && s >= now + aheadMs
        if !out.isEmpty, enough || s > now + mostAheadMs { break }
        out.append((s, e))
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
        let rule = event.settings.repeat?.rule ?? .weekly
        return seriesWeeks(start: start, end: end, now: now, timeZone, rule: rule).filter { !skip.contains($0.start) }.map { week in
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
