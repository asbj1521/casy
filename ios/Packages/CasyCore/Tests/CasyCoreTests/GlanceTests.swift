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
    private var ask: GlanceAsk { asked("Biograf", "/events/b/dates", at("2027-01-20T18:00:00Z")) }
    private func asked(_ title: String, _ path: String, _ start: Int64...) -> GlanceAsk {
        GlanceAsk(title: title, group: "Holdet", path: path, dates: start.map { GlanceDate(start: $0, end: $0 + 7_200_000) })
    }

    @Test func anEventTodayComesBeforeAnAnswerAndAnAnswerBeforeALaterEvent() {
        let glance = Glance(lang: .da, asks: [ask], events: [dinner])
        #expect(glanceFace(glance, now: at("2027-01-14T22:59:59Z")) == .ask(ask))
        // Midnight in Denmark, not in London or New York.
        #expect(glanceFace(glance, now: at("2027-01-14T23:00:00Z")) == .event(dinner))
        // Under way it stays, until it ends.
        #expect(glanceFace(glance, now: at("2027-01-15T20:59:00Z")) == .event(dinner))
        #expect(glanceFace(glance, now: at("2027-01-15T21:00:00Z")) == .ask(ask))
        // Too late to answer.
        #expect(glanceFace(glance, now: ask.until) == .nothing)
    }

    @Test func withoutAnAnswerOwedItIsTheNextEventAndWithNothingItSaysSo() {
        #expect(glanceFace(Glance(lang: .da, asks: [], events: [dinner]), now: at("2027-01-02T10:00:00Z")) == .event(dinner))
        #expect(glanceFace(Glance(lang: .da, asks: [], events: []), now: 0) == .nothing)
        #expect(glanceFace(nil, now: 0) == .signedOut)
    }

    @Test func aChosenOneStaysAtWhatWasChosen() {
        let now = at("2027-01-15T10:00:00Z")
        let glance = Glance(lang: .da, asks: [ask], events: [dinner])
        #expect(glanceFace(glance, now: now, .vote) == .ask(ask))
        #expect(glanceFace(glance, now: at("2027-01-10T10:00:00Z"), .event) == .event(dinner))
        #expect(glanceFace(glance, now: now, .month) == .month)
        // None to show: said, or the month with a way to one.
        #expect(glanceFace(glance, now: ask.until, .vote) == .answered)
        #expect(glanceFace(glance, now: ask.until, .event) == .nothing)
        #expect(GlanceChoice.allCases.allSatisfy { glanceFace(nil, now: now, $0) == .signedOut })
    }

    @Test func theSoonestAnswerIsTheOneShown() {
        let later = asked("Løbetur", "/x", ask.until + 1)
        #expect(glanceFace(Glance(lang: .da, asks: [later, ask], events: []), now: 0) == .ask(ask))
    }

    @Test func itIsDrawnAnewAtEveryMidnightAndWheneverSomethingEnds() {
        let now = at("2027-01-10T10:00:00Z")
        let vote = asked("x", "/x", at("2027-01-12T17:00:00Z"), at("2027-01-20T18:00:00Z"), at("2027-03-01T18:00:00Z"))
        let moments = glanceMoments(Glance(lang: .da, asks: [vote], events: [dinner]), now: now)
        #expect(moments.first == now && moments == moments.sorted())
        // Fourteen midnights, the dinner's end and the two dates before the last of them.
        #expect(moments.count == 1 + 14 + 3)
        #expect(moments.contains(at("2027-01-14T23:00:00Z")) && moments.contains(dinner.end))
        #expect(vote.date(now)?.start == at("2027-01-12T17:00:00Z"))
        #expect(vote.date(at("2027-01-12T17:00:00Z"))?.start == at("2027-01-20T18:00:00Z"))
        #expect(glanceMoments(nil, now: now) == [now])
    }

    @Test func theDayBeginsAtItsOwnMidnightWhenTheClockChanges() {
        // The night to Sunday 28 March 2027 the clock goes forward: midnight is 23:00 UTC, and 22:00 the next.
        let sunday = event("s", "2027-03-28T10:00:00Z", "2027-03-28T11:00:00Z")
        let monday = event("m", "2027-03-29T10:00:00Z", "2027-03-29T11:00:00Z")
        let late = asked("x", "/x", at("2027-04-20T10:00:00Z"))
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
        #expect(coming[0].group == "Holdet")
        #expect(coming[0].place == nil)
        #expect(
            glanceVotes(events, now: now) == [
                GlanceAsk(
                    title: "vote", group: "Holdet", path: "/events/vote/dates",
                    dates: [GlanceDate(start: at("2027-01-17T18:00:00Z"), end: at("2027-01-17T20:00:00Z"))])
            ])
    }

    @Test func aSeriesIsItsNextTimes() {
        var run = suggested("run", .scheduled, start: "2027-01-05T17:00:00Z", end: "2027-01-05T18:00:00Z")
        run.settings.repeat = RepeatSettings(clash: .meet)
        let coming = glanceEvents([run], now: at("2027-01-10T10:00:00Z"))
        #expect(coming.count > 1 && coming.count <= Glance.most)
        #expect(coming.first?.start == at("2027-01-12T17:00:00Z"))
    }

    @Test func aVoteHasTheDatesYouHaveNotAnsweredWithTheirNumberAndWhoCan() {
        var vote = suggested("vote", .pending, start: "2027-01-17T18:00:00Z", end: "2027-01-17T20:00:00Z", mine: .accepted)
        vote.candidates.append(
            CandidateDate(id: "e", start: "2027-01-18T18:00:00Z", end: "2027-01-18T20:00:00Z", answers: ["bo": .accepted, "ida": .declined]))
        let ask = glanceVotes([vote], now: at("2027-01-10T10:00:00Z")).first
        #expect(ask?.total == 2 && ask?.dates.count == 1)
        #expect(ask?.dates.first?.number == 2)
        #expect(ask?.dates.first?.people.map(\.name) == ["Bo"])
    }

    @Test func theCalendarIsThreeMonthsAndTheWeeksOfWhatComesLaterWithoutItsCopies() {
        let now = at("2027-01-10T10:00:00Z")
        func own(_ label: String, _ start: String, _ end: String) -> MonthItem {
            MonthItem(calendarId: "mine", start: at(start), end: at(end), label: label)
        }
        let events = [
            suggested("dinner", .scheduled, start: "2027-01-15T18:00:00Z", end: "2027-01-15T21:00:00Z"),
            suggested("party", .scheduled, start: "2027-06-18T18:00:00Z", end: "2027-06-18T21:00:00Z"),
        ]
        let calendar = [
            own("copy", "2027-01-15T18:00:00Z", "2027-01-15T21:00:00Z"), own("work", "2027-01-15T08:00:00Z", "2027-01-15T15:00:00Z"),
            own("spring", "2027-04-02T08:00:00Z", "2027-04-02T15:00:00Z"), own("that week", "2027-06-14T08:00:00Z", "2027-06-14T15:00:00Z"),
            // Ours from the last time, the event since cancelled.
            MonthItem(calendarId: casyVoteCalendar, start: at("2027-01-20T18:00:00Z"), end: at("2027-01-20T20:00:00Z"), label: "gone"),
        ]
        let items = glanceItems(calendar: calendar, events: events, coming: glanceEvents(events, now: now), now: now)
        #expect(Set(items.map(\.label)) == ["dinner", "party", "work", "that week"])
        #expect(Glance(lang: .da, asks: [], events: [], items: items, colors: ["mine": "1, 2, 3", "other": "4, 5, 6"]).colors == ["mine": "1, 2, 3"])
    }

    @Test func aWeekBeginsOnItsMondayAndATripSpansDays() {
        #expect(glanceWeek(dinner.start) == at("2027-01-10T23:00:00Z"))
        #expect(glanceWeek(at("2027-01-10T22:59:00Z")) == at("2027-01-03T23:00:00Z"))
        #expect(!glanceSpans(dinner))
        #expect(glanceSpans(event("trip", "2027-01-15T15:00:00Z", "2027-01-17T12:00:00Z", .trip)))
        #expect(!glanceSpans(event("day", "2027-01-14T23:00:00Z", "2027-01-15T23:00:00Z", .vacation)))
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
        for face in [GlanceFace.event(dinner), .ask(ask), .month, .answered, .nothing, .signedOut] {
            #expect(appRoute(glancePath(face)) != nil)
        }
        #expect(appRoute(glancePath(.ask(ask))) == .vote("b"))
    }
}
