// What the widget shows (#345). The app writes a `Glance` where the widget can
// read it, whenever the events change; the widget has no login and asks
// nobody. From then on it moves by itself: which of its five faces it has
// hangs only on the time.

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
    public var kind: EventKind
    public var start: Int64
    public var end: Int64
    public var place: String?
    /// The others who come.
    public var people: [Person]

    public init(
        id: String, title: String, kind: EventKind, start: Int64, end: Int64, place: String? = nil, people: [Person] = []
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        self.start = start
        self.end = end
        self.place = place
        self.people = people
    }
}

/// Something in Aftaler that waits for your answer, as long as it can be given.
public struct GlanceAsk: Codable, Sendable, Equatable {
    public var title: String
    /// Where a tap leads in the app.
    public var path: String
    public var until: Int64

    public init(title: String, path: String, until: Int64) {
        self.title = title
        self.path = path
        self.until = until
    }
}

public struct Glance: Codable, Sendable, Equatable {
    /// How many events are kept: more than anyone passes before the app is opened again.
    public static let most = 10

    public var lang: Lang
    /// Soonest first.
    public var asks: [GlanceAsk]
    public var events: [GlanceEvent]

    public init(lang: Lang, asks: [GlanceAsk], events: [GlanceEvent]) {
        self.lang = lang
        self.asks = asks.sorted { $0.until < $1.until }
        self.events = Array(events.sorted { ($0.start, $0.end) < ($1.start, $1.end) }.prefix(Self.most))
    }
}

public enum GlanceFace: Sendable, Equatable {
    /// An event, today's or the next.
    case event(GlanceEvent)
    /// An answer you owe, and how many more.
    case ask(GlanceAsk, more: Int)
    case nothing
    case signedOut
}

/// What it shows at `now`: an event today before an answer you owe, as someone on their way
/// needs that more; then the answer, then the next event. No glance is nobody signed in.
public func glanceFace(_ glance: Glance?, now: Int64, _ timeZone: String = appTimeZone) -> GlanceFace {
    guard let glance else { return .signedOut }
    let next = glance.events.first { $0.end > now }
    let tomorrow = addDays(startOfDay(now, timeZone), 1, timeZone)
    if let next, next.start < tomorrow { return .event(next) }
    let asks = glance.asks.filter { $0.until > now }
    if let first = asks.first { return .ask(first, more: asks.count - 1) }
    return next.map { .event($0) } ?? .nothing
}

/// The moments its face changes from `now` on, `now` first: when an event ends, an answer is
/// too late, or a day begins that has one.
public func glanceMoments(_ glance: Glance?, now: Int64, _ timeZone: String = appTimeZone) -> [Int64] {
    guard let glance else { return [now] }
    let turns = glance.events.flatMap { [startOfDay($0.start, timeZone), $0.end] } + glance.asks.map(\.until)
    var moments = [now]
    var face = glanceFace(glance, now: now, timeZone)
    for turn in Set(turns).sorted() where turn > now {
        let next = glanceFace(glance, now: turn, timeZone)
        if next != face { moments.append(turn) }
        face = next
    }
    return moments
}

/// The coming agreed events you go to, a series as its next times, for the glance. `title`
/// gives the name a screen shows, `picture` the file kept of somebody.
public func glanceEvents(
    _ events: [SuggestedEvent], now: Int64, _ timeZone: String = appTimeZone,
    title: (SuggestedEvent) -> String = \.title, picture: (EventInvitee) -> String? = { _ in nil }
) -> [GlanceEvent] {
    let coming = expandSeries(events.filter { $0.status == .scheduled }, now: now, timeZone).compactMap { event -> GlanceEvent? in
        guard let date = event.currentDate, let start = parseInstant(date.start), let end = parseInstant(date.end), end > now,
            event.invitees.allSatisfy({ !$0.isYou || isGoing($0, to: event) })
        else { return nil }
        let place = event.place.flatMap { $0.isEmpty ? nil : $0 }
        return GlanceEvent(
            id: event.id, title: title(event), kind: event.settings.kind, start: start, end: end, place: place,
            people: event.invitees.filter { !$0.isYou && isGoing($0, to: event) }.map { .init(name: $0.name, picture: picture($0)) })
    }
    return Array(coming.sorted { $0.start < $1.start }.prefix(Glance.most))
}

/// The votes waiting for your answer, each until its last date you haven't answered begins.
public func glanceVotes(
    _ events: [SuggestedEvent], now: Int64, title: (SuggestedEvent) -> String = \.title
) -> [GlanceAsk] {
    events.filter { needsYourAnswer($0, now: now) }.compactMap { event in
        guard let you = event.invitees.first(where: \.isYou) else { return nil }
        let open = event.candidates.filter { $0.answers[you.profileId] == nil }.map { instantOrZero($0.start) }
        return open.max().map { GlanceAsk(title: title(event), path: "/events/\(event.id)/dates", until: $0) }
    }
}
