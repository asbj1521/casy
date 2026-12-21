import Foundation

// Named things in your calendar, for your own rules (#301): "not the day after
// a night shift". The server says what to look for (`asksOf`,
// supabase/functions/_shared/namedTime.ts), and this finds it among the
// phone's own events, by their labels or by a word in the title. Only the
// matching times are ever sent, never what anything is or is called.

/// One thing a rule asks about, as the server asks it.
public struct RuleAsk: Codable, Sendable, Equatable {
    public var key: String
    /// Labels ("shift", "exam"); one of them is enough.
    public var kinds: [String]
    /// Words in small letters; one of them, whole, in the title is enough.
    public var words: [String]
    /// Only what lasts through the night.
    public var night: Bool

    public init(key: String, kinds: [String], words: [String], night: Bool) {
        self.key = key
        self.kinds = kinds
        self.words = words
        self.night = night
    }
}

/// When the things asked for under `key` are.
public struct RuleTimes: Codable, Sendable, Equatable {
    public struct Span: Codable, Sendable, Equatable {
        public var start: Int64
        public var end: Int64
    }
    public var key: String
    public var spans: [Span]
}

/// The most times the server takes for one thing.
public let maxRuleTimes = 400
/// How far back is looked: a rule can be about the fourteen days after something.
public let ruleTimesLookBackMs: Int64 = 16 * 86_400_000

/// Whether `word` stands in `title` by itself: "kor" in "Kor kl. 19", not in "Korrektur".
public func hasWord(_ word: String, in title: String) -> Bool {
    let title = Array(title.precomposedStringWithCanonicalMapping.lowercased())
    let word = Array(word.precomposedStringWithCanonicalMapping.lowercased())
    guard !word.isEmpty, title.count >= word.count else { return false }
    let part = { (c: Character) in c.isLetter || c.isNumber }
    return (0...(title.count - word.count)).contains { i in
        let end = i + word.count
        return title[i..<end].elementsEqual(word)
            && (i == 0 || !part(title[i - 1]))
            && (end == title.count || !part(title[end]))
    }
}

/// Whether something lasts through the night: it is on at three. An all-day
/// entry has no hours, so its title must say so.
func lastsTheNight(_ span: InstantSpan, allDay: Bool, title: String) -> Bool {
    if allDay {
        let title = title.lowercased()
        return ["nat", "night"].contains { title.hasPrefix($0) || title.contains(" " + $0) }
    }
    let toThree = (180 - clockMinute(span.start) + 1440) % 1440
    let minutes = Int((span.end - span.start) / 60_000)
    return (toThree == 0 ? 1440 : toThree) < minutes && minutes < 20 * 60
}

/// The times of what is asked for, among this phone's events in the counted
/// calendars (`calendars`, their ids). Something asked for by label alone is
/// left out while nothing is labelled: that we don't know, which is not none.
public func ruleTimes(
    _ asks: [RuleAsk], _ events: [PhoneEventWithDetails], _ book: LabelBook, calendars: Set<String>, now: Int64
) -> [RuleTimes] {
    struct Thing {
        let title: String
        let kind: String?
        let span: InstantSpan
        let night: Bool
    }
    let things: [Thing] = events.compactMap { e in
        guard calendars.contains(e.calendarId), !isCasyTripEntry(e),
            let title = e.title?.trimmingCharacters(in: jsWhitespace), !title.isEmpty
        else { return nil }
        // Marked as free it is still there: choir that doesn't block the evening is still choir.
        var event = e.event
        event.free = false
        guard let span = busySpan(event), span.end >= now - ruleTimesLookBackMs else { return nil }
        return Thing(
            title: title, kind: book[labelKey(e.calendarId, title)]?.label.kind, span: span,
            night: lastsTheNight(span, allDay: event.allDay, title: title))
    }
    return asks.compactMap { ask in
        if ask.words.isEmpty && book.isEmpty { return nil }
        // A night shift is as often labelled as work.
        let kinds = Set(ask.kinds + (ask.night && ask.kinds.contains("shift") ? ["work"] : []))
        let found = things.filter { thing in
            (!ask.night || thing.night)
                && (thing.kind.map(kinds.contains) == true || ask.words.contains { hasWord($0, in: thing.title) })
        }
        var seen: Set<String> = []
        let spans = found.map(\.span)
            .sorted { ($0.start, $0.end) < ($1.start, $1.end) }
            .filter { seen.insert("\($0.start)-\($0.end)").inserted }
            .prefix(maxRuleTimes)
            .map { RuleTimes.Span(start: $0.start, end: $0.end) }
        return RuleTimes(key: ask.key, spans: Array(spans))
    }
}
