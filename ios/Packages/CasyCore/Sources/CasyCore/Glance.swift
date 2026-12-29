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
    /// The vote's own name for it, to answer it by; nil in a glance written before it was kept.
    public var id: String?
    public var start: Int64
    public var end: Int64
    /// Which of the vote's dates it is, from 1.
    public var number: Int
    /// The others who can.
    public var people: [GlanceEvent.Person]

    public init(id: String? = nil, start: Int64, end: Int64, number: Int = 1, people: [GlanceEvent.Person] = []) {
        self.id = id
        self.start = start
        self.end = end
        self.number = number
        self.people = people
    }
}

/// Something in Aftaler that waits for your answer, as long as it can be given.
public struct GlanceAsk: Codable, Sendable, Equatable {
    public enum Asks: String, Codable, Sendable { case vote, ask, blind }

    public var title: String
    public var group: String
    public var groupPicture: String?
    public var kind: EventKind
    /// Where a tap leads in the app.
    public var path: String
    /// What an answer is given to: the event's id, or the blind date's. Nil as in `GlanceDate`.
    public var id: String?
    /// Which buttons it can be answered with.
    public var asks: Asks?
    /// Those you haven't answered, soonest first; and how many there are in all.
    public var dates: [GlanceDate]
    public var total: Int

    public init(
        title: String, group: String, groupPicture: String? = nil, kind: EventKind = .single, path: String, id: String? = nil,
        asks: Asks? = nil, dates: [GlanceDate], total: Int? = nil
    ) {
        self.title = title
        self.group = group
        self.groupPicture = groupPicture
        self.kind = kind
        self.path = path
        self.id = id
        self.asks = asks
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
    /// Whose it is: nobody else signed in since may answer from it.
    public var who: String?
    /// Soonest first.
    public var asks: [GlanceAsk]
    public var events: [GlanceEvent]
    /// What the calendar draws.
    public var days: GlanceDays
    /// Every group's picture by the group's id, for when the app is woken without its groups.
    public var groupPictures: [String: String]
    /// The last answer given on the widget itself.
    public var pressed: GlancePress?

    public init(
        lang: Lang, who: String? = nil, asks: [GlanceAsk], events: [GlanceEvent], days: GlanceDays = GlanceDays(), groupPictures: [String: String] = [:]
    ) {
        self.lang = lang
        self.who = who
        self.asks = asks.sorted { $0.until < $1.until }
        self.events = Array(events.sorted { ($0.start, $0.end) < ($1.start, $1.end) }.prefix(Self.most))
        self.days = days
        self.groupPictures = groupPictures
    }

    /// One written before the days were kept still reads: the app writes a new one when opened.
    public init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            lang: try box.decode(Lang.self, forKey: .lang), who: try box.decodeIfPresent(String.self, forKey: .who),
            asks: try box.decode([GlanceAsk].self, forKey: .asks),
            events: try box.decode([GlanceEvent].self, forKey: .events),
            days: try box.decodeIfPresent(GlanceDays.self, forKey: .days) ?? GlanceDays(),
            groupPictures: try box.decodeIfPresent([String: String].self, forKey: .groupPictures) ?? [:])
        pressed = try box.decodeIfPresent(GlancePress.self, forKey: .pressed)
    }
}

/// A button pressed on the widget.
public struct GlancePress: Codable, Sendable, Equatable {
    public var at: Int64
    /// `PushButton`'s, and what it answered.
    public var button: String
    public var id: String?
    /// All that waited before it.
    public var asks: [GlanceAsk]
}

public struct GlanceDays: Codable, Sendable, Equatable {
    /// The days with an agreed event, and those being voted on.
    public var agreed: [Int64]
    public var votes: [Int64]
    /// Your own calendar, soonest first.
    public var items: [GlanceItem]

    public init(agreed: [Int64] = [], votes: [Int64] = [], items: [GlanceItem] = []) {
        self.agreed = agreed
        self.votes = votes
        self.items = items
    }

    /// One that only knew which days had something still reads.
    public init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            agreed: try box.decode([Int64].self, forKey: .agreed), votes: try box.decode([Int64].self, forKey: .votes),
            items: try box.decodeIfPresent([GlanceItem].self, forKey: .items) ?? [])
    }
}

/// Something in your own calendar.
public struct GlanceItem: Codable, Sendable, Equatable {
    public var title: String
    public var start: Int64
    public var end: Int64
    /// Its calendar's, "r, g, b".
    public var color: String

    public init(title: String, start: Int64, end: Int64, color: String) {
        self.title = title
        self.start = start
        self.end = end
        self.color = color
    }
}

public enum GlanceFace: Sendable, Equatable {
    /// An event, today's or the next.
    case event(GlanceEvent)
    /// An answer you owe.
    case ask(GlanceAsk)
    /// Your calendar: today, what is coming, and the weeks.
    case calendar
    /// The votes were chosen, and none waits.
    case answered
    case signedOut
}

/// What the person has chosen it to show, by holding it (Rediger widget).
public enum GlanceChoice: String, Sendable, CaseIterable {
    /// Whatever matters most just now.
    case automatic
    case event, vote
    case calendar = "month"
}

/// What it shows at `now`, by itself: an event today before an answer you owe, as someone on their way
/// needs that more; then the answer, then an event within the week. Else your calendar, as one
/// two months away says nothing about today. No glance is nobody signed in.
public func glanceFace(
    _ glance: Glance?, now: Int64, _ choice: GlanceChoice = .automatic, _ timeZone: String = appTimeZone
) -> GlanceFace {
    guard let glance else { return .signedOut }
    let next = glance.events.first { $0.end > now }
    let ask = glance.asks.first { $0.until > now }
    switch choice {
    case .calendar: return .calendar
    case .vote: return ask.map { .ask($0) } ?? .answered
    case .event: return next.map { .event($0) } ?? .calendar
    case .automatic:
        let today = startOfDay(now, timeZone)
        if let next, next.start < addDays(today, 1, timeZone) { return .event(next) }
        if let ask { return .ask(ask) }
        if let next, next.start < addDays(today, 7, timeZone) { return .event(next) }
        return .calendar
    }
}

/// How far ahead it is drawn at a time; then the widget asks again.
private let glanceDays = 14

/// The most drawn at a time, for a full calendar.
private let glanceMost = 60

/// The moments it looks different from `now` on, `now` first: every midnight, as today moves
/// on, when an event begins and ends, when something in your calendar is over, and when a date
/// is too late to answer.
public func glanceMoments(_ glance: Glance?, now: Int64, _ timeZone: String = appTimeZone) -> [Int64] {
    guard let glance else { return [now] }
    let today = startOfDay(now, timeZone)
    let midnights = (1...glanceDays).map { addDays(today, $0, timeZone) }
    let turns = glance.events.flatMap { [$0.start, $0.end] } + glance.asks.flatMap { $0.dates.map(\.start) }
        + glance.days.items.map(\.end)
    return Array(([now] + Set(midnights + turns.filter { $0 > now && $0 < midnights[glanceDays - 1] }).sorted()).prefix(glanceMost))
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
                id: date.id, start: instantOrZero(date.start), end: instantOrZero(date.end), number: n + 1,
                people: event.invitees.filter { !$0.isYou && date.answers[$0.profileId] == .accepted }
                    .map { .init(name: $0.name, picture: picture($0)) })
        }
        guard !open.isEmpty else { return nil }
        return GlanceAsk(
            title: title(event), group: event.group.name, groupPicture: groupPictures[event.group.id], kind: event.settings.kind,
            path: "/events/\(event.id)/dates", id: event.id, asks: .vote, dates: open, total: coming.count)
    }
}

/// How many weeks of the calendar are kept: more than are drawn, as they move on by themselves.
private let glanceWeeksKept = 8

private func monday(_ ms: Int64, _ timeZone: String) -> Int64 {
    let today = startOfDay(ms, timeZone)
    return addDays(today, -((localDate(today, timeZone).dow + 6) % 7), timeZone)
}

/// The calendar for the weeks from this one on: the days with something of ours, and what is in
/// your own `calendar`, in its `colors`. Nil `calendar` is one not read: what was `kept` stays.
public func glanceDays(
    calendar: [MonthItem]?, colors: [String: String] = [:], kept: GlanceDays?, events: [SuggestedEvent], now: Int64,
    _ timeZone: String = appTimeZone
) -> GlanceDays {
    let first = monday(now, timeZone)
    let end = addDays(first, 7 * glanceWeeksKept, timeZone)
    func days(_ items: [MonthItem]) -> [Int64] {
        Set(items.flatMap { glanceDaysOf($0.start, $0.end, from: first, to: end, timeZone) }).sorted()
    }
    let own = calendar?.filter { $0.calendarId != casyVoteCalendar && $0.end > first && $0.start < end }.map {
        GlanceItem(title: $0.label, start: $0.start, end: $0.end, color: colors[$0.calendarId] ?? "")
    }
    return GlanceDays(
        agreed: days(scheduledItems(expandSeries(events, now: now, timeZone), calendarItems: [], titleOf: \.title, now: now)),
        votes: days(pencilItems(waitingVotes(events, now: now), titleOf: \.title, now: now)),
        items: own?.sorted { ($0.start, $0.end, $0.title) < ($1.start, $1.end, $1.title) } ?? kept?.items ?? [])
}

/// The midnights of the days it is on. A whole day ends at a midnight that is not one of them.
func glanceDaysOf(_ start: Int64, _ end: Int64, from: Int64, to: Int64, _ timeZone: String) -> [Int64] {
    guard max(end, start + 1) > from, start < to else { return [] }
    var found: [Int64] = []
    var day = startOfDay(max(start, from), timeZone)
    repeat {
        found.append(day)
        day = addDays(day, 1, timeZone)
    } while day < min(end, to)
    return found
}

/// Whether it goes on over several days, as a trip: past midnight is still that evening.
public func glanceSpans(_ event: GlanceEvent, _ timeZone: String = appTimeZone) -> Bool {
    // A vacation ends at the midnight after its last day.
    let last = event.kind == .vacation ? event.end - 1 : event.end
    return event.kind != .single && startOfDay(last, timeZone) > startOfDay(event.start, timeZone)
}

extension Glance {
    /// Answered: gone from what waits, so the next question shows without waiting for the server.
    public func answered(_ answer: PushAnswer) -> Glance {
        var left = self
        left.asks = asks.compactMap { ask in
            var ask = ask
            switch (answer.what, ask.asks) {
            case (.dates(let event, let dates, _), .vote) where event == ask.id:
                ask.dates.removeAll { date in date.id.map(dates.contains) == true }
            case (.blind(let id, _), .blind) where id == ask.id, (.ask(let id, _), .ask) where id == ask.id: return nil
            default: break
            }
            return ask.dates.isEmpty ? nil : ask
        }
        return left
    }

    /// An answer that never arrived: what it was about is asked again, as it was `before`, and
    /// what has been answered since stays answered.
    public func askedAgain(_ answer: PushAnswer, before: Glance) -> Glance {
        let rest = before.answered(answer)
        var again = self
        for ask in before.asks where !rest.asks.contains(ask) {
            var ask = ask
            let gone = rest.asks.first { $0.id == ask.id }?.dates ?? []
            let left = asks.first { $0.id == ask.id }?.dates ?? []
            ask.dates.removeAll { gone.contains($0) && !left.contains($0) }
            again.asks.removeAll { $0.id == ask.id }
            again.asks.append(ask)
        }
        again.asks.sort { $0.until < $1.until }
        return again
    }

    /// The same, given on the widget itself.
    public func pressed(_ answer: PushAnswer, button: String, at now: Int64) -> Glance {
        var next = answered(answer)
        next.pressed = GlancePress(at: now, button: button, id: asks.first { !next.asks.contains($0) }?.id, asks: asks)
        return next
    }

    /// Answered on the widget a moment ago: only what it shows now is drawn, so the next question
    /// is there at once. Two weeks take iOS over half a second, and are drawn after.
    public func isJustPressed(_ now: Int64) -> Bool { pressed.map { now - $0.at < 2500 && now >= $0.at } ?? false }

    /// The button just pressed, where the widget showed its question.
    public func justPressed(_ now: Int64, _ choice: GlanceChoice = .automatic) -> PushButton? {
        guard isJustPressed(now), let pressed, let button = PushButton(rawValue: pressed.button) else { return nil }
        var before = self
        before.asks = pressed.asks
        guard case .ask(let ask) = glanceFace(before, now: now, choice), ask.id == pressed.id else { return nil }
        return button
    }
}

extension GlanceAsk {
    /// What a notification's button would carry (`PushAnswer`), so both answer alike. Nil when
    /// it can't be answered from the widget.
    public func carried(_ now: Int64, who: String?) -> [String: String]? {
        guard let asks, let id, let who, let date = date(now) else { return nil }
        var carried = ["kind": asks.rawValue, "who": who, (asks == .blind ? "blind" : "event"): id]
        if asks == .vote {
            guard let day = date.id else { return nil }
            carried["date"] = day
        }
        return carried
    }
}
