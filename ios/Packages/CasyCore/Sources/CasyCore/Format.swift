// Dates and names as text: src/lib/format.ts, kept equal to it by
// Parity/format.json. The names are written out rather than asked of the
// system, whose wording ("Sep", "Sept") changes between iOS versions: the web's
// text is the reference. Every date shown is Danish time unless a zone is given.

public enum Lang: String, Codable, Sendable, CaseIterable {
    case da, en
}

/// How an event is shaped, which decides how its date is written.
public enum EventKind: String, Codable, Sendable, CaseIterable {
    case single, trip, vacation
}

private struct Names {
    let weekdays: [String]
    let weekdaysShort: [String]
    let months: [String]
    let monthsShort: [String]
}

private let danish = Names(
    weekdays: ["søndag", "mandag", "tirsdag", "onsdag", "torsdag", "fredag", "lørdag"],
    weekdaysShort: ["søn.", "man.", "tirs.", "ons.", "tors.", "fre.", "lør."],
    months: [
        "januar", "februar", "marts", "april", "maj", "juni", "juli", "august", "september",
        "oktober", "november", "december",
    ],
    monthsShort: [
        "jan.", "feb.", "mar.", "apr.", "maj", "jun.", "jul.", "aug.", "sep.", "okt.", "nov.",
        "dec.",
    ]
)

private let english = Names(
    weekdays: ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"],
    weekdaysShort: ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"],
    months: [
        "January", "February", "March", "April", "May", "June", "July", "August", "September",
        "October", "November", "December",
    ],
    monthsShort: [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sept", "Oct", "Nov", "Dec",
    ]
)

private func names(_ lang: Lang) -> Names { lang == .da ? danish : english }

private func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }

private func to(_ lang: Lang) -> String { lang == .da ? "til" : "to" }

/// "juni 2026" -> "Juni 2026".
public func capitalize(_ text: String) -> String {
    text.prefix(1).uppercased() + text.dropFirst()
}

/// A day in full, in Danish time: "tirsdag 3. november" / "Tuesday 3 November".
public func dayLabel(_ ms: Int64, _ lang: Lang) -> String {
    let d = localDate(ms, appTimeZone)
    let n = names(lang)
    return lang == .da
        ? "\(n.weekdays[d.dow]) \(d.day). \(n.months[d.month])"
        : "\(n.weekdays[d.dow]) \(d.day) \(n.months[d.month])"
}

/// "november", in lower case in Danish.
public func monthName(_ ms: Int64, _ lang: Lang) -> String {
    names(lang).months[localDate(ms, appTimeZone).month]
}

/// "nov." / "Nov".
public func monthShortName(_ ms: Int64, _ lang: Lang) -> String {
    names(lang).monthsShort[localDate(ms, appTimeZone).month]
}

/// "Oktober", and "Januar 2027" while it is still 2026: a calendar's title names the year only
/// when it isn't the one we are in.
public func monthTitle(_ ms: Int64, now: Int64, _ lang: Lang) -> String {
    capitalize(monthName(ms, lang)) + otherYear(ms, now: now)
}

/// " 2027" for a day of another year than now, else nothing: what a date in a title ends with.
public func otherYear(_ ms: Int64, now: Int64) -> String {
    let year = localDate(ms, appTimeZone).year
    return year == localDate(now, appTimeZone).year ? "" : " \(year)"
}

/// "sep. 2026" / "Sep 2026": how long a group has existed (`formatMonthYear`).
public func monthYear(_ ms: Int64, _ lang: Lang) -> String {
    let d = localDate(ms, appTimeZone)
    return "\(names(lang).monthsShort[d.month]) \(d.year)"
}

/// "1. sep. 2026" / "1 Sept 2026", in Danish time: when something was kept (Dine data).
public func formatDayMonthYear(_ iso: String, _ lang: Lang) -> String {
    guard let ms = parseInstant(iso) else { return "" }
    let d = localDate(ms, appTimeZone)
    let month = names(lang).monthsShort[d.month]
    return lang == .da ? "\(d.day). \(month) \(d.year)" : "\(d.day) \(month) \(d.year)"
}

/// "1. sep." / "1 Sept", in Danish time: when a report or correction came (admin).
public func formatDayMonth(_ iso: String, _ lang: Lang) -> String {
    guard let ms = parseInstant(iso) else { return "" }
    let d = localDate(ms, appTimeZone)
    let month = names(lang).monthsShort[d.month]
    return lang == .da ? "\(d.day). \(month)" : "\(d.day) \(month)"
}

/// "1. september 2026" / "1 September 2026", in Danish time.
public func formatDayLongMonthYear(_ iso: String, _ lang: Lang) -> String {
    guard let ms = parseInstant(iso) else { return "" }
    let d = localDate(ms, appTimeZone)
    let month = names(lang).months[d.month]
    return lang == .da ? "\(d.day). \(month) \(d.year)" : "\(d.day) \(month) \(d.year)"
}

/// "tirs." / "Tue".
public func weekdayShortName(_ ms: Int64, _ lang: Lang) -> String {
    names(lang).weekdaysShort[localDate(ms, appTimeZone).dow]
}

/// "tirsdag" / "Tuesday".
public func weekdayName(_ ms: Int64, _ lang: Lang) -> String {
    names(lang).weekdays[localDate(ms, appTimeZone).dow]
}

/// "Tue 23 Jun", or "tirs. 23. jun."; empty if `iso` is no instant.
public func formatDate(_ iso: String, _ lang: Lang, _ timeZone: String = appTimeZone) -> String {
    guard let ms = parseInstant(iso) else { return "" }
    let d = localDate(ms, timeZone)
    let n = names(lang)
    return lang == .da
        ? "\(n.weekdaysShort[d.dow]) \(d.day). \(n.monthsShort[d.month])"
        : "\(n.weekdaysShort[d.dow]) \(d.day) \(n.monthsShort[d.month])"
}

/// "16:00", in both languages; empty if `iso` is no instant.
public func formatTime(_ iso: String, _ timeZone: String = appTimeZone) -> String {
    guard let ms = parseInstant(iso) else { return "" }
    let local = ms + offsetAt(ms, timeZone)
    let minutes = Int(((local % 86_400_000) + 86_400_000) % 86_400_000 / 60_000)
    return "\(two(minutes / 60)):\(two(minutes % 60))"
}

/// Time left as a ticking clock: "2d 04:12:33", or "04:12:33" under a day; never below zero.
public func formatCountdown(_ ms: Int64) -> String {
    let total = max(0, ms < 0 ? 0 : Int(ms / 1000))
    let days = total / 86_400
    let clock = "\(two(total % 86_400 / 3600)):\(two(total % 3600 / 60)):\(two(total % 60))"
    return days > 0 ? "\(days)d \(clock)" : clock
}

/// Minutes after midnight as a clock time, "18:30"; past midnight wraps round.
public func formatClockMinutes(_ minutes: Int) -> String {
    let m = ((minutes % 1440) + 1440) % 1440
    return "\(two(m / 60)):\(two(m % 60))"
}

private func justBefore(_ iso: String) -> String {
    parseInstant(iso).map { isoString($0 - 1) } ?? ""
}

/// "Mon 5 Oct to Sun 11 Oct": `end` is the exclusive midnight after the span.
public func formatDaySpan(_ start: String, _ end: String, _ lang: Lang) -> String {
    "\(formatDate(start, lang)) \(to(lang)) \(formatDate(justBefore(end), lang))"
}

/// "Fredag 9. oktober" / "Friday 9 October"; empty if `iso` is no instant.
public func formatLongDate(_ iso: String, _ lang: Lang) -> String {
    guard let ms = parseInstant(iso) else { return "" }
    return capitalize(dayLabel(ms, lang))
}

/// A whole-day span's two ends, one a line, or a single line for one day.
public func formatLongSpanLines(_ start: String, _ end: String, _ lang: Lang) -> [String] {
    let first = formatLongDate(start, lang)
    let second = formatLongDate(justBefore(end), lang)
    if first == second { return [first] }
    let tail = lang == .da ? second.prefix(1).lowercased() + second.dropFirst() : second
    return ["\(first) \(to(lang))", tail]
}

/// "Fredag 9. oktober til søndag 11. oktober", or one day.
public func formatLongSpan(_ start: String, _ end: String, _ lang: Lang) -> String {
    formatLongSpanLines(start, end, lang).joined(separator: " ")
}

/// "Sep 2026": how long someone has had an account, or a group has existed.
public func formatMonthYear(_ iso: String, _ lang: Lang) -> String {
    guard let ms = parseInstant(iso) else { return "" }
    let d = localDate(ms, appTimeZone)
    return "\(names(lang).monthsShort[d.month]) \(d.year)"
}

/// A date as one line, in the words its kind uses.
public func formatEventDate(_ kind: EventKind, start: String, end: String, _ lang: Lang) -> String {
    switch kind {
    case .vacation:
        return formatDaySpan(start, end, lang)
    case .trip:
        return
            "\(formatDate(start, lang)) \(formatTime(start)) \(to(lang)) \(formatDate(end, lang)) \(formatTime(end))"
    case .single:
        return "\(formatDate(start, lang)) · \(formatTime(start))-\(formatTime(end))"
    }
}

/// The words a headline needs, from the String Catalog.
public struct HeadlineWords: Sendable {
    public var timeRange: @Sendable (String, String) -> String
    public var tripTimes: @Sendable (String, String) -> String
    public var days: @Sendable (Int) -> String

    public init(
        timeRange: @escaping @Sendable (String, String) -> String,
        tripTimes: @escaping @Sendable (String, String) -> String,
        days: @escaping @Sendable (Int) -> String
    ) {
        self.timeRange = timeRange
        self.tripTimes = tripTimes
        self.days = days
    }
}

public struct Headline: Codable, Sendable, Equatable {
    public var lines: [String]
    public var time: String
}

/// A date as the big answer shows it. `vacationDays` is read for a holiday only.
public func formatHeadline(
    _ kind: EventKind,
    vacationDays: Int,
    start: String,
    end: String,
    _ lang: Lang,
    _ words: HeadlineWords
) -> Headline {
    switch kind {
    case .vacation:
        return Headline(
            lines: formatLongSpanLines(start, end, lang),
            time: words.days(vacationDays)
        )
    case .trip:
        return Headline(
            lines: formatLongSpanLines(start, end, lang),
            time: words.tripTimes(formatTime(start), formatTime(end))
        )
    case .single:
        return Headline(
            lines: [formatLongDate(start, lang)],
            time: words.timeRange(formatTime(start), formatTime(end))
        )
    }
}

/// "Emilie", "Emilie and Tessa", or "Emilie, Tessa and 2 more".
public func nameList(_ people: [String], _ lang: Lang) -> String {
    let and = lang == .da ? "og" : "and"
    // An empty name is someone who isn't your friend (Unnamed.swift): counted, not named.
    let names = people.filter { !$0.isEmpty }
    let unnamed = people.count - names.count
    if unnamed > 0 {
        let more = unnamed + max(0, names.count - 2)
        let others = lang == .da ? (more == 1 ? "1 anden" : "\(more) andre") : (more == 1 ? "1 other" : "\(more) others")
        return names.isEmpty ? others : "\(names.prefix(2).joined(separator: ", ")) \(and) \(others)"
    }
    if names.count <= 1 { return names.first ?? "" }
    if names.count == 2 { return "\(names[0]) \(and) \(names[1])" }
    let more = lang == .da ? "\(names.count - 2) andre" : "\(names.count - 2) more"
    return "\(names[0]), \(names[1]) \(and) \(more)"
}

/// A day and month only, "5. november" / "5. nov." / "5 Nov".
func dayAndMonth(_ ms: Int64, _ lang: Lang, short: Bool) -> String {
    let d = localDate(ms, appTimeZone)
    let month = short ? names(lang).monthsShort[d.month] : names(lang).months[d.month]
    return lang == .da ? "\(d.day). \(month)" : "\(d.day) \(month)"
}

/// What goes back to the group chat once a date is agreed (#274): "Vi ses
/// fredag 14. marts kl. 19", "See you Friday 14 March at 19:30", or a trip's
/// or holiday's days, "Vi ses fredag 9. oktober til søndag 11. oktober".
/// A weekly meeting (#94) is its weekday: "Vi ses hver tirsdag kl. 18".
public func seeYouMessage(
    _ kind: EventKind, start: String, end: String, _ lang: Lang, repeating rule: RepeatRule? = nil
) -> String {
    let when: String
    switch kind {
    case .vacation, .trip:
        when = formatLongSpan(start, end, lang)
    case .single:
        // Danish says "kl. 19" or "kl. 19.30", without a leading zero.
        let time = formatTime(start)
        let hour = Int(time.prefix(2)) ?? 0
        let minutes = time.suffix(2)
        let clock = lang == .da ? (minutes == "00" ? "kl. \(hour)" : "kl. \(hour).\(minutes)") : "at \(time)"
        if let rule, let ms = parseInstant(start) {
            let every = describeRepeat(rule, at: ms, lang)
            when = "\(every.prefix(1).lowercased() + every.dropFirst()) \(clock)"
        } else {
            when = "\(formatLongDate(start, lang)) \(clock)"
        }
    }
    let day = lang == .da ? when.prefix(1).lowercased() + when.dropFirst() : when
    return lang == .da ? "Vi ses \(day)" : "See you \(day)"
}

// MARK: How a series repeats (#94)

/// "anden", "tredje", "fjerde", else "5."; neuter ("år") says "andet".
private func danishEvery(_ n: Int, neuter: Bool = false) -> String {
    switch n {
    case 2: neuter ? "andet" : "anden"
    case 3: "tredje"
    case 4: "fjerde"
    default: "\(n)."
    }
}

private func ordinalDa(_ n: Int) -> String {
    ["første", "anden", "tredje", "fjerde"][min(max(n, 1), 4) - 1]
}

private func ordinalEn(_ n: Int) -> String {
    ["first", "second", "third", "fourth"][min(max(n, 1), 4) - 1]
}

/// How a rule repeats with no date yet (Planlæg's Gentag row): "Hver uge",
/// "Hver anden uge", "Hver 5. dag", "Hvert år"; "Every other week".
public func describeRepeat(_ rule: RepeatRule, _ lang: Lang) -> String {
    let n = rule.interval
    if lang == .en {
        let unit = rule.every.rawValue
        if n == 1 { return "Every \(unit)" }
        return n == 2 ? "Every other \(unit)" : "Every \(n) \(unit)s"
    }
    let neuter = rule.every == .year
    let unit = ["day": "dag", "week": "uge", "month": "måned", "year": "år"][rule.every.rawValue]!
    let each = neuter ? "Hvert" : "Hver"
    return n == 1 ? "\(each) \(unit)" : "\(each) \(danishEvery(n, neuter: neuter)) \(unit)"
}

/// How an agreed series repeats, from its first time `ms` (in Danish time):
/// "Hver fredag", "Hver anden fredag", "Hverdage", "Første fredag i
/// måneden", "Den 12. hver måned", "Hvert år 24. december".
public func describeRepeat(_ rule: RepeatRule, at ms: Int64, _ lang: Lang, _ timeZone: String = appTimeZone) -> String {
    let d = localDate(ms, timeZone)
    let n = names(lang)
    let day = n.weekdays[d.dow]
    let interval = rule.interval
    switch rule.every {
    case .day:
        if let days = rule.days {
            if days == [1, 2, 3, 4, 5] { return lang == .da ? "Hverdage" : "Weekdays" }
            if days == [0, 6] { return lang == .da ? "Weekender" : "Weekends" }
            let list = days.sorted { ($0 + 6) % 7 < ($1 + 6) % 7 }.map { n.weekdaysShort[$0] }
            let joined = list.dropLast().joined(separator: ", ") + (lang == .da ? " og " : " and ") + list.last!
            return lang == .da ? "Hver \(joined)" : "Every \(joined)"
        }
        return describeRepeat(rule, lang)
    case .week:
        if lang == .en {
            return interval == 1 ? "Every \(day)" : interval == 2 ? "Every other \(day)" : "Every \(interval) weeks on \(day)"
        }
        return interval == 1 ? "Hver \(day)" : "Hver \(danishEvery(interval)) \(day)"
    case .month:
        let months = interval == 1
            ? (lang == .da ? "i måneden" : "of the month")
            : (lang == .da ? "hver \(danishEvery(interval)) måned" : interval == 2 ? "every other month" : "every \(interval) months")
        if rule.monthBy == .date {
            if lang == .en {
                return interval == 1 ? "Day \(d.day) of every month" : "Day \(d.day), \(months)"
            }
            return interval == 1 ? "Den \(d.day). hver måned" : "Den \(d.day). \(months)"
        }
        let nth = (d.day - 1) / 7 + 1
        if lang == .en {
            let place = nth >= 5 ? "Last" : ordinalEn(nth).prefix(1).uppercased() + ordinalEn(nth).dropFirst()
            return "\(place) \(day) \(months)"
        }
        let place = nth >= 5 ? "Sidste" : ordinalDa(nth).prefix(1).uppercased() + ordinalDa(nth).dropFirst()
        return "\(place) \(day) \(months)"
    case .year:
        let date = lang == .da ? "\(d.day). \(n.months[d.month])" : "\(d.day) \(n.months[d.month])"
        if lang == .en {
            return interval == 1 ? "Every year on \(date)" : interval == 2 ? "Every other year on \(date)" : "Every \(interval) years on \(date)"
        }
        return interval == 1 ? "Hvert år \(date)" : "Hvert \(danishEvery(interval, neuter: true)) år \(date)"
    }
}
