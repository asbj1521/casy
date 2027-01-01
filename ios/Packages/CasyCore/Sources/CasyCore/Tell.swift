// Tilføj til kalender does what was said (#348): which of the phone's calendars
// the person meant, and an entry changed by hand. The app's own (no web twin).

import Foundation

/// Something to remember, as the AI read it: what it is when said, what to call
/// it, and its calendar in the person's own words ("" for what wasn't said).
public struct TellHabit: Codable, Sendable, Equatable, Hashable {
    public var when: String
    public var label: String
    public var calendar: String

    public init(when: String, label: String, calendar: String) {
        self.when = when
        self.label = label
        self.calendar = calendar
    }
}

/// A calendar on the phone, as `calendarsMeant` looks at it.
public struct CalendarChoice: Sendable, Equatable, Hashable, Identifiable {
    public var id: String
    public var name: String
    /// Its account, as iOS names it: "iCloud", "Gmail".
    public var account: String
    /// Its category in the app: "work", "school", "personal"; nil for none.
    public var purpose: String?

    public init(id: String, name: String, account: String, purpose: String? = nil) {
        self.id = id
        self.name = name
        self.account = account
        self.purpose = purpose
    }
}

/// Lower case, split into words.
private func wordsOf(_ text: String) -> [String] {
    text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
}

/// Words around a calendar's name that say nothing of which one it is.
private let emptyWords: Set<String> = [
    "min", "mit", "mine", "den", "det", "der", "i", "på", "for", "til", "og", "kalender", "kalenderen",
    "kalendere", "konto", "my", "the", "in", "on", "of", "to", "and", "calendar", "calendars", "account",
]

/// What people say for an account, and a part of the name iOS gives it.
private let accountWords: [String: [String]] = [
    "icloud": ["icloud"], "apple": ["icloud"],
    "google": ["google", "gmail"], "gmail": ["google", "gmail"],
    "outlook": ["outlook", "exchange", "hotmail", "microsoft"],
    "microsoft": ["outlook", "exchange", "hotmail", "microsoft"],
    "exchange": ["exchange", "outlook"], "hotmail": ["hotmail", "outlook"],
]

private let purposeWords: [String: String] = [
    "arbejde": "work", "arbejds": "work", "arbejdet": "work", "job": "work", "work": "work", "vagter": "work",
    "skole": "school", "skolen": "school", "studie": "school", "studiet": "school", "uni": "school",
    "universitet": "school", "school": "school", "university": "school",
    "privat": "personal", "private": "personal", "personlig": "personal", "personlige": "personal",
    "personal": "personal", "hjemme": "personal", "home": "personal",
]

/// Whether two words are one in different forms: "arbejds" and "arbejde", "familie" and "familien".
private func sameWord(_ a: String, _ b: String) -> Bool {
    if a == b { return true }
    let shared = zip(a, b).prefix { $0 == $1 }.count
    return shared >= 4 && shared >= max(a.count, b.count) - 2
}

/// The calendars somebody may have meant by `said` ("arbejde, iCloud"): one when
/// it is clear, several when it could be more than one, none when nothing fits.
/// A name wins over a category, and a calendar named whole over one named in part.
public func calendarsMeant(_ said: String, among calendars: [CalendarChoice]) -> [CalendarChoice] {
    let words = wordsOf(said)
    // Its name in full, whatever the name is.
    let whole = calendars.filter { !$0.name.isEmpty && wordsOf($0.name) == words }
    if whole.count == 1 { return whole }

    // An account named narrows it down; one the phone hasn't is passed over.
    var among = whole.isEmpty ? calendars : whole
    var rest = words.filter { !emptyWords.contains($0) }
    var accountNamed = false
    for word in rest {
        let here = among.filter { c in
            let account = c.account.lowercased()
            return accountWords[word]?.contains { account.contains($0) } == true || wordsOf(c.account).contains(word)
        }
        // A calendar called "Google" is its name, not its account.
        guard !here.isEmpty, !calendars.contains(where: { wordsOf($0.name).contains(word) }) else { continue }
        among = here
        accountNamed = true
        rest.removeAll { $0 == word }
    }
    rest.removeAll { word in
        accountWords[word] != nil && !calendars.contains { wordsOf($0.name).contains(word) }
    }
    if !whole.isEmpty { return among }
    if rest.isEmpty { return accountNamed ? among : [] }

    let scored = among.map { c -> (CalendarChoice, Double) in
        let name = wordsOf(c.name).filter { !emptyWords.contains($0) }
        let hits = rest.filter { w in name.contains { sameWord($0, w) } }.count
        if hits > 0 {
            // More of its name said is a better fit: "Arbejde" over "Arbejde og projekter".
            return (c, 10 * Double(hits) + Double(hits) / Double(max(name.count, 1)))
        }
        return (c, rest.contains { purposeWords[$0] != nil && purposeWords[$0] == c.purpose } ? 1 : 0)
    }
    let best = scored.map(\.1).max() ?? 0
    return best > 0 ? scored.filter { $0.1 == best }.map(\.0) : []
}

/// Whether they meant the app itself: "kun i appen", "only in the app".
public func meansTheApp(_ said: String) -> Bool {
    wordsOf(said).contains { ["app", "appen", "appens"].contains($0) }
}

// MARK: An entry changed by hand

extension CasyEntry {
    private var startMs: Int64 { parseInstant(start) ?? 0 }
    private var endMs: Int64 { parseInstant(end) ?? 0 }

    /// The last day it covers, as a picker shows it: whole days end at the midnight after.
    public var lastMoment: Int64 { allDay ? addDays(endMs, -1, appTimeZone) : endMs }

    /// Moved to start then, as long as before (whole days counted as days).
    public mutating func setStart(_ ms: Int64) {
        if allDay {
            let days = Int((Double(endMs - startMs) / 86_400_000).rounded())
            let first = startOfDay(ms, appTimeZone)
            start = isoString(first)
            end = isoString(addDays(first, max(1, days), appTimeZone))
        } else {
            let length = endMs - startMs
            start = isoString(ms)
            end = isoString(ms + length)
        }
        keepRepeat()
    }

    /// Ending then. An end before the start: the next day for a clock time
    /// ("22 to 02"), or the start's own day for whole days.
    public mutating func setEnd(_ ms: Int64) {
        if allDay {
            end = isoString(max(addDays(ms, 1, appTimeZone), addDays(startMs, 1, appTimeZone)))
            return
        }
        var to = ms
        if to <= startMs {
            let clock = Double(ms - startOfDay(ms, appTimeZone)) / 3_600_000
            to = atHour(startMs, clock, appTimeZone)
            if to <= startMs { to = atHour(startMs, clock + 24, appTimeZone) }
        }
        end = isoString(to)
    }

    /// Whole days, or hours from 9 to 10 on its first day until others are picked.
    public mutating func setAllDay(_ on: Bool) {
        guard on != allDay else { return }
        if on {
            let last = startOfDay(max(startMs, endMs - 1), appTimeZone)
            start = isoString(startOfDay(startMs, appTimeZone))
            end = isoString(addDays(last, 1, appTimeZone))
        } else {
            let day = startMs
            start = isoString(atHour(day, 9, appTimeZone))
            end = isoString(atHour(day, 10, appTimeZone))
        }
        allDay = on
        keepRepeat()
    }

    /// Repeating on some weekdays and moved to another one: every week on that day instead.
    private mutating func keepRepeat() {
        if let days = `repeat`?.days, !days.contains(dayOfWeek(startMs, appTimeZone)) { `repeat` = .weekly }
        if let until = repeatUntil, until < dayKey(startMs, appTimeZone) { repeatUntil = nil }
    }
}

/// When a repeating entry is, in Danish time: "Hver torsdag · 18:00-20:00 · til og med
/// 30. nov."; anything else as `entryWhen` says it.
public func entryWhenRepeating(_ entry: CasyEntry, _ lang: Lang) -> String {
    guard let rule = entry.repeat, let start = parseInstant(entry.start) else { return entryWhen(entry, lang) }
    var parts = [describeRepeat(rule, at: start, lang)]
    if !entry.allDay { parts.append("\(formatTime(entry.start))-\(formatTime(entry.end))") }
    parts.append("\(lang == .da ? "fra" : "from") \(formatDate(entry.start, lang))")
    if let until = entry.repeatUntil {
        parts.append("\(lang == .da ? "til og med" : "until") \(formatDate(until + "T12:00:00.000Z", lang))")
    }
    return parts.joined(separator: " · ")
}

/// "1 time før", "30 min. før", "1 dag før"; on its start for 0.
public func reminderWords(_ minutes: Int, _ lang: Lang) -> String {
    let da = lang == .da
    if minutes == 0 { return da ? "Når det starter" : "When it starts" }
    func words(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many) \(da ? "før" : "before")" }
    if minutes % 10_080 == 0 { return words(minutes / 10_080, da ? "uge" : "week", da ? "uger" : "weeks") }
    if minutes % 1440 == 0 { return words(minutes / 1440, da ? "dag" : "day", da ? "dage" : "days") }
    if minutes % 60 == 0 { return words(minutes / 60, da ? "time" : "hour", da ? "timer" : "hours") }
    return words(minutes, "min.", "min.")
}
