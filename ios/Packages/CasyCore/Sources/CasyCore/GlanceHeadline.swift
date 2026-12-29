// What the widget's poster says in its big letters (#345): two short lines in the square, one
// in the rectangle. As few words as tell the day apart from every other.

import Foundation

public struct GlanceHeadline: Sendable, Equatable {
    public var first: String
    public var second: String
    /// The rectangle's one line.
    public var wide: String
    /// The hour, where the rectangle's line has no room for it.
    public var time: String?

    public init(_ first: String, _ second: String, wide: String? = nil, time: String? = nil) {
        self.first = first
        self.second = second
        self.wide = wide ?? "\(first) \(second)"
        self.time = time
    }

    /// A few words shared over the two lines, the last one alone.
    public init(words: String) {
        let all = words.split(separator: " ").map(String.init)
        self.init(all.dropLast().joined(separator: " "), all.last ?? "", wide: words)
    }
}

/// The words around the dates, from the app's own strings.
public struct GlanceWords: Sendable {
    public var today: String
    public var tomorrow: String
    /// Under way.
    public var ongoing: String
    public var wholeDay: String
    public var canYou: String
    public var until: @Sendable (String) -> String

    public init(
        today: String, tomorrow: String, ongoing: String, wholeDay: String, canYou: String, until: @escaping @Sendable (String) -> String
    ) {
        self.today = today
        self.tomorrow = tomorrow
        self.ongoing = ongoing
        self.wholeDay = wholeDay
        self.canYou = canYou
        self.until = until
    }
}

/// "FREDAG 19:00" within the week, "FRE 22. JAN" after it, "I DAG" and "LIGE NU".
public func glanceHeadline(_ event: GlanceEvent, now: Int64, _ lang: Lang, _ words: GlanceWords) -> GlanceHeadline {
    let begun = event.start <= now
    if glanceSpans(event) {
        let last = event.kind == .vacation ? event.end - 1 : event.end
        if begun { return GlanceHeadline(words.ongoing, words.until(dayAndMonth(last, lang))) }
        return span(event.start, last, lang)
    }
    if event.kind == .vacation {
        return GlanceHeadline(near(event.start, now, lang, words) ?? dayAndMonth(event.start, lang), words.wholeDay)
    }
    if begun { return GlanceHeadline(words.ongoing, words.until(formatTime(isoString(event.end)))) }
    let time = formatTime(isoString(event.start))
    if let day = near(event.start, now, lang, words) { return GlanceHeadline(day, time) }
    let day = dayAndMonth(event.start, lang)
    return GlanceHeadline(day, time, wide: "\(shortDay(event.start, lang)) \(day)", time: time)
}

/// "KAN DU ONS 20?". A date a month away needs its month to be told apart.
public func glanceQuestion(_ date: GlanceDate, kind: EventKind, now: Int64, _ lang: Lang, _ words: GlanceWords) -> GlanceHeadline {
    let event = GlanceEvent(id: "", title: "", kind: kind, start: date.start, end: date.end)
    if glanceSpans(event) {
        return GlanceHeadline(words.canYou, "\(span(date.start, kind == .vacation ? date.end - 1 : date.end, lang).wide)?")
    }
    let time = kind == .vacation ? words.wholeDay : formatTime(isoString(date.start))
    let away = daysAway(date.start, now)
    let day =
        away < 2
        ? near(date.start, now, lang, words) ?? ""
        : away < 28
            ? "\(shortDay(date.start, lang)) \(localDate(date.start, appTimeZone).day)"
            : dayAndMonth(date.start, lang)
    return GlanceHeadline(words.canYou, "\(day)?", time: time)
}

private func daysAway(_ ms: Int64, _ now: Int64) -> Int {
    // A day the clock changes is an hour off.
    Int((Double(startOfDay(ms, appTimeZone) - startOfDay(now, appTimeZone)) / 86_400_000).rounded())
}

/// Its name alone, for the days until the same weekday comes again.
private func near(_ ms: Int64, _ now: Int64, _ lang: Lang, _ words: GlanceWords) -> String? {
    switch daysAway(ms, now) {
    case 0: words.today
    case 1: words.tomorrow
    case 2..<7: weekdayName(ms, lang)
    default: nil
    }
}

/// The day as a line in the calendar has room for: "fredag" and "fre", past a week "fre 22. jan" and "22. jan".
func glanceDayName(_ ms: Int64, now: Int64, _ lang: Lang, _ words: GlanceWords) -> (long: String, short: String) {
    if let near = near(ms, now, lang, words) { return (capitalize(near), shortDay(ms, lang)) }
    return (capitalize("\(shortDay(ms, lang)) \(dayAndMonth(ms, lang))"), dayAndMonth(ms, lang))
}

/// "TIRS" and "29": today, over the calendar.
public func glanceToday(_ now: Int64, _ lang: Lang) -> GlanceHeadline {
    GlanceHeadline(shortDay(now, lang), "\(localDate(now, appTimeZone).day)")
}

private func bare(_ short: String) -> String { short.replacingOccurrences(of: ".", with: "") }
private func shortDay(_ ms: Int64, _ lang: Lang) -> String { bare(weekdayShortName(ms, lang)) }

/// "22. jan" / "22 Jan": without the last full stop, which big letters have no use for.
private func dayAndMonth(_ ms: Int64, _ lang: Lang) -> String {
    "\(localDate(ms, appTimeZone).day)\(lang == .da ? "." : "") \(bare(monthShortName(ms, lang)))"
}

/// "19.-22." over "jan", or "30. jan" over "2. feb".
private func span(_ start: Int64, _ last: Int64, _ lang: Lang) -> GlanceHeadline {
    let from = localDate(start, appTimeZone)
    let to = localDate(last, appTimeZone)
    let dot = lang == .da ? "." : ""
    guard from.month == to.month, from.year == to.year else {
        let days = (dayAndMonth(start, lang), dayAndMonth(last, lang))
        return GlanceHeadline(days.0, days.1, wide: "\(days.0)-\(days.1)")
    }
    return GlanceHeadline("\(from.day)\(dot)-\(to.day)\(dot)", bare(monthShortName(start, lang)))
}
