import Foundation
import Testing

@testable import CasyCore

/// What the widget shows and when it moves on (#345).
@Suite struct GlanceTests {
    private func at(_ iso: String) -> Int64 { parseInstant(iso)! }
    private func event(_ id: String, _ start: String, _ end: String, _ kind: EventKind = .single) -> GlanceEvent {
        GlanceEvent(id: id, title: id, kind: kind, start: at(start), end: at(end))
    }
    // Friday 15 January 2027, 19 to 22 in Denmark.
    private var dinner: GlanceEvent { event("dinner", "2027-01-15T18:00:00Z", "2027-01-15T21:00:00Z") }
    private var ask: GlanceAsk { GlanceAsk(title: "Biograf", path: "/events/b/dates", until: at("2027-01-20T18:00:00Z")) }

    @Test func anEventTodayComesBeforeAnAnswerAndAnAnswerBeforeALaterEvent() {
        let glance = Glance(lang: .da, asks: [ask], events: [dinner])
        #expect(glanceFace(glance, now: at("2027-01-14T22:59:59Z")) == .ask(ask, more: 0))
        // Midnight in Denmark, not in London or New York.
        #expect(glanceFace(glance, now: at("2027-01-14T23:00:00Z")) == .event(dinner))
        // Under way it stays, until it ends.
        #expect(glanceFace(glance, now: at("2027-01-15T20:59:00Z")) == .event(dinner))
        #expect(glanceFace(glance, now: at("2027-01-15T21:00:00Z")) == .ask(ask, more: 0))
        // Too late to answer.
        #expect(glanceFace(glance, now: ask.until) == .nothing)
    }

    @Test func withoutAnAnswerOwedItIsTheNextEventAndWithNothingItSaysSo() {
        #expect(glanceFace(Glance(lang: .da, asks: [], events: [dinner]), now: at("2027-01-02T10:00:00Z")) == .event(dinner))
        #expect(glanceFace(Glance(lang: .da, asks: [], events: []), now: 0) == .nothing)
        #expect(glanceFace(nil, now: 0) == .signedOut)
    }

    @Test func theSoonestAnswerIsNamedAndTheRestCounted() {
        let later = GlanceAsk(title: "Løbetur", path: "/x", until: ask.until + 1)
        #expect(glanceFace(Glance(lang: .da, asks: [later, ask], events: []), now: 0) == .ask(ask, more: 1))
    }

    @Test func itMovesOnByItselfAtEveryChangeAndNoOther() {
        let trip = event("trip", "2027-01-15T19:00:00Z", "2027-01-17T12:00:00Z", .trip)
        let now = at("2027-01-10T10:00:00Z")
        let glance = Glance(lang: .da, asks: [ask], events: [trip, dinner])
        #expect(
            glanceMoments(glance, now: now) == [
                now,
                at("2027-01-14T23:00:00Z"),  // the day of the dinner
                dinner.end,  // the trip that began meanwhile
                trip.end,  // the answer
                ask.until,  // nothing
            ])
        #expect(glanceMoments(nil, now: now) == [now])
        // Two events later on: the second is only there once the first is over.
        let two = Glance(lang: .da, asks: [], events: [dinner, event("run", "2027-01-20T18:00:00Z", "2027-01-20T19:00:00Z")])
        #expect(glanceMoments(two, now: now) == [now, dinner.end, at("2027-01-20T19:00:00Z")])
    }

    @Test func theDayBeginsAtItsOwnMidnightWhenTheClockChanges() {
        // The night to Sunday 28 March 2027 the clock goes forward: midnight is 23:00 UTC, and 22:00 the next.
        let sunday = event("s", "2027-03-28T10:00:00Z", "2027-03-28T11:00:00Z")
        let monday = event("m", "2027-03-29T10:00:00Z", "2027-03-29T11:00:00Z")
        let late = GlanceAsk(title: "x", path: "/x", until: at("2027-04-20T10:00:00Z"))
        let moments = glanceMoments(Glance(lang: .da, asks: [late], events: [sunday, monday]), now: at("2027-03-20T10:00:00Z"))
        #expect(moments.contains(at("2027-03-27T23:00:00Z")))
        #expect(moments.contains(at("2027-03-28T22:00:00Z")))
    }

    // MARK: From the events

    private let you = EventInvitee(profileId: "me", name: "Mia", isYou: true)
    private func suggested(_ id: String, _ status: EventStatus, start: String, end: String, mine: EventResponse? = nil) -> SuggestedEvent {
        var me = you
        me.response = status == .scheduled ? mine : nil
        var bo = EventInvitee(profileId: "bo", name: "Bo", isYou: false)
        bo.response = .accepted
        var ida = EventInvitee(profileId: "ida", name: "Ida", isYou: false)
        ida.response = .declined
        return SuggestedEvent(
            id: id, group: EventGroupRef(id: "g", name: "Holdet"), title: id, place: "", settings: EventSettings(kind: .single),
            status: status, mode: .vote, createdBy: EventCreator(id: "bo", name: "Bo", isYou: false), createdAt: start,
            updatedAt: start, currentDate: status == .scheduled ? EventDate(id: "d", start: start, end: end) : nil,
            candidates: status == .pending
                ? [CandidateDate(id: "d", start: start, end: end, answers: mine.map { ["me": $0] } ?? [:])] : [],
            invitees: [me, bo, ida])
    }

    @Test func onlyWhatYouGoToAndWhoComes() {
        let now = at("2027-01-10T10:00:00Z")
        let events = [
            suggested("later", .scheduled, start: "2027-01-22T18:00:00Z", end: "2027-01-22T20:00:00Z", mine: .accepted),
            suggested("next", .scheduled, start: "2027-01-15T18:00:00Z", end: "2027-01-15T20:00:00Z"),
            suggested("no", .scheduled, start: "2027-01-16T18:00:00Z", end: "2027-01-16T20:00:00Z", mine: .declined),
            suggested("over", .scheduled, start: "2027-01-09T18:00:00Z", end: "2027-01-09T20:00:00Z"),
            suggested("vote", .pending, start: "2027-01-17T18:00:00Z", end: "2027-01-17T20:00:00Z"),
            suggested("off", .cancelled, start: "2027-01-17T18:00:00Z", end: "2027-01-17T20:00:00Z"),
        ]
        let coming = glanceEvents(events, now: now)
        #expect(coming.map(\.id) == ["next", "later"])
        #expect(coming[0].people.map(\.name) == ["Bo"])
        #expect(coming[0].place == nil)
        #expect(
            glanceVotes(events, now: now) == [
                GlanceAsk(title: "vote", path: "/events/vote/dates", until: at("2027-01-17T18:00:00Z"))
            ])
    }

    @Test func aSeriesIsItsNextTimes() {
        var run = suggested("run", .scheduled, start: "2027-01-05T17:00:00Z", end: "2027-01-05T18:00:00Z")
        run.settings.repeat = RepeatSettings(clash: .meet)
        let coming = glanceEvents([run], now: at("2027-01-10T10:00:00Z"))
        #expect(coming.count > 1 && coming.count <= Glance.most)
        #expect(coming.first?.start == at("2027-01-12T17:00:00Z"))
    }

    @Test func itIsReadAsItWasWritten() throws {
        let glance = Glance(lang: .en, asks: [ask], events: [dinner])
        #expect(try JSONDecoder().decode(Glance.self, from: JSONEncoder().encode(glance)) == glance)
    }

    // MARK: The file, and the words

    @Test func theFileIsWrittenOnlyWhenItSaysSomethingNewAndEmptiedOnSigningOut() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(GlanceFile.read(in: folder) == nil)
        var withFace = dinner
        withFace.people = [.init(name: "Bo", picture: "bo.jpg")]
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in ["bo.jpg", "gone.jpg"] { try Data([1]).write(to: folder.appendingPathComponent(name)) }
        let glance = Glance(lang: .da, asks: [ask], events: [withFace])
        #expect(GlanceFile.write(glance, in: folder))
        #expect(!GlanceFile.write(glance, in: folder))
        #expect(GlanceFile.read(in: folder) == glance)
        // The picture of nobody in it any more is gone.
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["bo.jpg", "glance.json"])
        GlanceFile.clear(in: folder)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        // A build without an App Group: nothing, and no trouble.
        #expect(!GlanceFile.write(glance, in: nil))
    }

    @Test func whenItIsIsItsHourOrItsLastDay() {
        func when(_ e: GlanceEvent, _ lang: Lang = .da) -> String { glanceWhen(e, lang, wholeDay: "Hele dagen") { "Til \($0)" } }
        #expect(when(dinner) == "19:00")
        // Past midnight is still that evening.
        #expect(when(event("party", "2027-01-15T18:00:00Z", "2027-01-16T01:00:00Z")) == "19:00")
        #expect(when(event("trip", "2027-01-15T15:00:00Z", "2027-01-17T12:00:00Z", .trip)) == "Til 17. jan.")
        // Whole days end at the midnight after the last.
        #expect(when(event("ski", "2027-01-14T23:00:00Z", "2027-01-17T23:00:00Z", .vacation)) == "Til 17. jan.")
        #expect(when(event("day", "2027-01-14T23:00:00Z", "2027-01-15T23:00:00Z", .vacation)) == "Hele dagen")
    }

    @Test func aTapLeadsToAScreenTheAppHas() {
        for face in [GlanceFace.event(dinner), .ask(ask, more: 0), .nothing, .signedOut] {
            #expect(appRoute(glancePath(face)) != nil)
        }
        #expect(appRoute(glancePath(.ask(ask, more: 0))) == .vote("b"))
    }
}
