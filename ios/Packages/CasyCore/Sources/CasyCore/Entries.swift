// What you told Casy that is in no calendar (#116, Tilføj til kalender):
// src/lib/casyEntries.ts's entries and how their time reads.

/// An entry as the page shows and sends it: instants in UTC.
public struct CasyEntry: Codable, Sendable, Equatable, Hashable {
    /// "busy": time you can't meet. "away": somewhere else for a stretch (trips too).
    public var kind: String
    /// Short and plain, as the person sees it in their list.
    public var label: String
    /// ISO 8601 UTC, inclusive.
    public var start: String
    /// ISO 8601 UTC, exclusive.
    public var end: String
    /// Whole Danish days (local midnight to local midnight).
    public var allDay: Bool
    /// Its category (#283), as a calendar's: work, school, personal or other; nil for none.
    public var purpose: String?
    /// skip, normal or never (#283); nil for its kind's (away never, busy normal).
    public var priority: String?
    /// How it repeats from its first time (#348); nil for once.
    public var `repeat`: RepeatRule?
    /// The last day it may fall on, "YYYY-MM-DD"; nil for no end.
    public var repeatUntil: String?
    public var place: String?
    /// Minutes before the start; nil for no reminder.
    public var reminder: Int?
    /// The calendar said for it, in the person's own words.
    public var calendar: String?
    /// Which remembered thing it is, from 1 in the list sent with the description.
    public var habit: Int?

    public init(
        kind: String, label: String, start: String, end: String, allDay: Bool, purpose: String? = nil,
        priority: String? = nil
    ) {
        self.kind = kind
        self.label = label
        self.start = start
        self.end = end
        self.allDay = allDay
        self.purpose = purpose
        self.priority = priority
    }

    /// The priority it counts with: its own, or its kind's.
    public var effectivePriority: String { priority ?? (kind == "away" ? "never" : "normal") }
}

/// When an entry is, in Danish time: "man. 12. okt. til man. 19. okt." for whole
/// days, a single day as just that day, "fre. 16. okt. · 18:00-22:00" for hours,
/// and across midnight both ends in full.
public func entryWhen(_ entry: CasyEntry, _ lang: Lang) -> String {
    let start = parseInstant(entry.start) ?? 0
    let last = (parseInstant(entry.end) ?? 0) - 1
    let oneDay = startOfDay(start, appTimeZone) == startOfDay(last, appTimeZone)
    if entry.allDay {
        return oneDay ? formatDate(entry.start, lang) : formatDaySpan(entry.start, entry.end, lang)
    }
    if oneDay {
        return "\(formatDate(entry.start, lang)) · \(formatTime(entry.start))-\(formatTime(entry.end))"
    }
    let to = lang == .da ? "til" : "to"
    return "\(formatDate(entry.start, lang)) \(formatTime(entry.start)) \(to) \(formatDate(entry.end, lang)) \(formatTime(entry.end))"
}
