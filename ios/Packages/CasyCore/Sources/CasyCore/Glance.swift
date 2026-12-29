// What the widget shows (#345). The app writes a `Glance` where the widget can
// read it, whenever the events change; the widget has no login and asks
// nobody. From then on it moves by itself: what its poster says (the next event, a
// question or the month) hangs only on the time.

import Foundation

/// An agreed event, as much of it as the widget has room for.
public struct GlanceEvent: Codable, Sendable, Equatable {
    public struct Person: Codable, Sendable, Equatable {
        public var name: String
        /// A small picture's file beside the glance, as a widget can't fetch one.
        public var picture: String?

        public init(name: String, picture: String? = nil) {
            self.name = name
            self.picture = picture
        }
    }

    public var id: String
    public var title: String
    /// Who it is with; nil in a glance written before it was kept.
    public var group: String?
    /// The group's own picture, shown in place of the people when it has one: a file like theirs.
    public var groupPicture: String?
    public var kind: EventKind
    public var start: Int64
    public var end: Int64
    public var place: String?
    /// The others who come.
    public var people: [Person]

    public init(
        id: String, title: String, group: String? = nil, groupPicture: String? = nil, kind: EventKind, start: Int64, end: Int64,
        place: String? = nil, people: [Person] = []
    ) {
        self.id = id
        self.title = title
        self.group = group
        self.groupPicture = groupPicture
        self.kind = kind
        self.start = start
        self.end = end
        self.place = place
        self.people = people
    }
}

/// A date you haven't answered, as the vote's card shows it.
public struct GlanceDate: Codable, Sendable, Equatable {
    public var start: Int64
    public var end: Int64
    /// Which of the vote's dates it is, from 1.
    public var number: Int
    /// The others who can.
    public var people: [GlanceEvent.Person]

    public init(start: Int64, end: Int64, number: Int = 1, people: [GlanceEvent.Person] = []) {
        self.start = start
        self.end = end
        self.number = number
        self.people = people
    }
}

/// Something in Aftaler that waits for your answer, as long as it can be given.
public struct GlanceAsk: Codable, Sendable, Equatable {
    public var title: String
    public var group: String
    public var groupPicture: String?
    public var kind: EventKind
    /// Where a tap leads in the app.
    public var path: String
    /// Those you haven't answered, soonest first; and how many there are in all.
    public var dates: [GlanceDate]
    public var total: Int

    public init(
        title: String, group: String, groupPicture: String? = nil, kind: EventKind = .single, path: String, dates: [GlanceDate],
        total: Int? = nil
    ) {
        self.title = title
        self.group = group
        self.groupPicture = groupPicture
        self.kind = kind
        self.path = path
        self.dates = dates.sorted { $0.start < $1.start }
        self.total = total ?? dates.count
    }

    /// Too late to answer from here on: the last date has begun.
    public var until: Int64 { dates.last?.start ?? 0 }

    /// The one to answer first.
    public func date(_ now: Int64) -> GlanceDate? { dates.first { $0.start > now } }
}

public struct Glance: Codable, Sendable, Equatable {
    /// How many events are kept: more than anyone passes before the app is opened again.
    public static let most = 10

    public var lang: Lang
    /// Soonest first.
    public var asks: [GlanceAsk]
    public var events: [GlanceEvent]
    /// The month's days, each by its midnight: only that something is there, never what.
    public var days: GlanceDays
    /// Every group's picture by the group's id, for when the app is woken without its groups.
    public var groupPictures: [String: String]

    public init(
        lang: Lang, asks: [GlanceAsk], events: [GlanceEvent], days: GlanceDays = GlanceDays(), groupPictures: [String: String] = [:]
    ) {
        self.lang = lang
        self.asks = asks.sorted { $0.until < $1.until }
        self.events = Array(events.sorted { ($0.start, $0.end) < ($1.start, $1.end) }.prefix(Self.most))
        self.days = days
        self.groupPictures = groupPictures
    }

    /// One written before the days were kept still reads: the app writes a new one when opened.
    public init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            lang: try box.decode(Lang.self, forKey: .lang), asks: try box.decode([GlanceAsk].self, forKey: .asks),
            events: try box.decode([GlanceEvent].self, forKey: .events),
            days: try box.decodeIfPresent(GlanceDays.self, forKey: .days) ?? GlanceDays(),
            groupPictures: try box.decodeIfPresent([String: String].self, forKey: .groupPictures) ?? [:])
    }
}

public struct GlanceDays: Codable, Sendable, Equatable {
    /// An agreed event, a date being voted on, something of your own.
    public var agreed: [Int64]
    public var votes: [Int64]
    public var busy: [Int64]

    public init(agreed: [Int64] = [], votes: [Int64] = [], busy: [Int64] = []) {
        self.agreed = agreed
        self.votes = votes
        self.busy = busy
    }
}

public enum GlanceFace: Sendable, Equatable {
    /// An event, today's or the next.
    case event(GlanceEvent)
    /// An answer you owe.
    case ask(GlanceAsk)
    /// Your month, chosen to be shown.
    case month
    /// The votes were chosen, and none waits.
    case answered
    /// Nothing planned: the month too, and a tap finds a day.
    case nothing
    case signedOut
}

/// What the person has chosen it to show, by holding it (Rediger widget).
public enum GlanceChoice: String, Sendable, CaseIterable {
    /// Whatever matters most just now.
    case automatic
    case event, vote, month
}

/// What it shows at `now`, by itself: an event today before an answer you owe, as someone on their way
/// needs that more; then the answer, then the next event. No glance is nobody signed in.
public func glanceFace(
    _ glance: Glance?, now: Int64, _ choice: GlanceChoice = .automatic, _ timeZone: String = appTimeZone
) -> GlanceFace {
    guard let glance else { return .signedOut }
    let next = glance.events.first { $0.end > now }
    let ask = glance.asks.first { $0.until > now }
    switch choice {
    case .month: return .month
    case .vote: return ask.map { .ask($0) } ?? .answered
    case .event: return next.map { .event($0) } ?? .nothing
    case .automatic:
        let tomorrow = addDays(startOfDay(now, timeZone), 1, timeZone)
        if let next, next.start < tomorrow { return .event(next) }
        return ask.map { .ask($0) } ?? next.map { .event($0) } ?? .nothing
    }
}

/// How far ahead it is drawn at a time; then the widget asks again.
private let glanceDays = 14

/// The moments it looks different from `now` on, `now` first: every midnight, as today moves
/// on, when an event begins and ends, and when a date is too late to answer.
public func glanceMoments(_ glance: Glance?, now: Int64, _ timeZone: String = appTimeZone) -> [Int64] {
    guard let glance else { return [now] }
    let today = startOfDay(now, timeZone)
    let midnights = (1...glanceDays).map { addDays(today, $0, timeZone) }
    let turns = glance.events.flatMap { [$0.start, $0.end] } + glance.asks.flatMap { $0.dates.map(\.start) }
    return [now] + Set(midnights + turns.filter { $0 > now && $0 < midnights[glanceDays - 1] }).sorted()
}

/// The coming agreed events you go to, a series as its next times, for the glance. `title`
/// gives the name a screen shows, `picture` the file kept of somebody.
public func glanceEvents(
    _ events: [SuggestedEvent], now: Int64, _ timeZone: String = appTimeZone,
    title: (SuggestedEvent) -> String = \.title, groupPictures: [String: String] = [:],
    picture: (EventInvitee) -> String? = { _ in nil }
) -> [GlanceEvent] {
    let coming = expandSeries(events.filter { $0.status == .scheduled }, now: now, timeZone).compactMap { event -> GlanceEvent? in
        guard let date = event.currentDate, let start = parseInstant(date.start), let end = parseInstant(date.end), end > now,
            event.invitees.allSatisfy({ !$0.isYou || isGoing($0, to: event) })
        else { return nil }
        let place = event.place.flatMap { $0.isEmpty ? nil : $0 }
        return GlanceEvent(
            id: event.id, title: title(event), group: event.group.name, groupPicture: groupPictures[event.group.id],
            kind: event.settings.kind, start: start, end: end, place: place,
            people: event.invitees.filter { !$0.isYou && isGoing($0, to: event) }.map { .init(name: $0.name, picture: picture($0)) })
    }
    return Array(coming.sorted { $0.start < $1.start }.prefix(Glance.most))
}

/// The votes waiting for your answer, each with its dates you haven't answered.
public func glanceVotes(
    _ events: [SuggestedEvent], now: Int64, title: (SuggestedEvent) -> String = \.title, groupPictures: [String: String] = [:],
    picture: (EventInvitee) -> String? = { _ in nil }
) -> [GlanceAsk] {
    events.filter { needsYourAnswer($0, now: now) }.compactMap { event in
        guard let you = event.invitees.first(where: \.isYou) else { return nil }
        // Numbered as its card is (`VoteDeck`): among those still to come.
        let coming = upcomingDates(event, now: now)
        let open = coming.enumerated().filter { $0.element.answers[you.profileId] == nil }.map { n, date in
            GlanceDate(
                start: instantOrZero(date.start), end: instantOrZero(date.end), number: n + 1,
                people: event.invitees.filter { !$0.isYou && date.answers[$0.profileId] == .accepted }
                    .map { .init(name: $0.name, picture: picture($0)) })
        }
        guard !open.isEmpty else { return nil }
        return GlanceAsk(
            title: title(event), group: event.group.name, groupPicture: groupPictures[event.group.id], kind: event.settings.kind,
            path: "/events/\(event.id)/dates", dates: open,
            total: coming.count)
    }
}

/// The days the month marks, for this month and the two after: ours, and those your own
/// `calendar` has something on. Nil `calendar` is one not read: the days `kept` stay.
public func glanceDays(
    calendar: [MonthItem]?, kept: GlanceDays?, events: [SuggestedEvent], now: Int64, _ timeZone: String = appTimeZone
) -> GlanceDays {
    let first = startOfMonth(now, timeZone)
    let end = startOfMonth(first, timeZone, 3)
    func days(_ items: [MonthItem]) -> [Int64] {
        var found: Set<Int64> = []
        for item in items where item.end > first && item.start < end {
            var day = startOfDay(max(item.start, first), timeZone)
            repeat {
                found.insert(day)
                day = addDays(day, 1, timeZone)
            } while day < min(item.end, end)
        }
        return found.sorted()
    }
    return GlanceDays(
        agreed: days(scheduledItems(expandSeries(events, now: now, timeZone), calendarItems: [], titleOf: \.title, now: now)),
        votes: days(pencilItems(waitingVotes(events, now: now), titleOf: \.title, now: now)),
        busy: calendar.map { days($0.filter { $0.calendarId != casyVoteCalendar }) } ?? kept?.busy ?? [])
}

/// Whether it goes on over several days, as a trip: past midnight is still that evening.
public func glanceSpans(_ event: GlanceEvent, _ timeZone: String = appTimeZone) -> Bool {
    // A vacation ends at the midnight after its last day.
    let last = event.kind == .vacation ? event.end - 1 : event.end
    return event.kind != .single && startOfDay(last, timeZone) > startOfDay(event.start, timeZone)
}
