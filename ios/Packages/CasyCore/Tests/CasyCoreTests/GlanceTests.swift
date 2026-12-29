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
        #expect(glanceFace(glance, now: ask.until) == .calendar)
    }

    @Test func withoutAnAnswerOwedItIsTheNextEventThisWeekElseYourCalendar() {
        #expect(glanceFace(Glance(lang: .da, asks: [], events: [dinner]), now: at("2027-01-09T10:00:00Z")) == .event(dinner))
        // A week away or more it says nothing about today.
        #expect(glanceFace(Glance(lang: .da, asks: [], events: [dinner]), now: at("2027-01-08T10:00:00Z")) == .calendar)
        #expect(glanceFace(Glance(lang: .da, asks: [], events: []), now: 0) == .calendar)
        #expect(glanceFace(nil, now: 0) == .signedOut)
    }

    @Test func aChosenOneStaysAtWhatWasChosen() {
        let now = at("2027-01-15T10:00:00Z")
        let glance = Glance(lang: .da, asks: [ask], events: [dinner])
        #expect(glanceFace(glance, now: now, .vote) == .ask(ask))
        #expect(glanceFace(glance, now: at("2027-01-10T10:00:00Z"), .event) == .event(dinner))
        #expect(glanceFace(glance, now: now, .calendar) == .calendar)
        // None to show: said, or the calendar.
        #expect(glanceFace(glance, now: ask.until, .vote) == .answered)
        #expect(glanceFace(glance, now: ask.until, .event) == .calendar)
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
        // Fourteen midnights, the dinner's beginning and end, and the two dates before the last of them.
        #expect(moments.count == 1 + 14 + 4)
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
        let coming = glanceEvents(events, now: now, groupPictures: [events[0].group.id: "holdet.jpg"])
        #expect(coming.map(\.id) == ["next", "later"])
        #expect(coming[0].groupPicture == "holdet.jpg")
        #expect(coming[0].people.map(\.name) == ["Bo"])
        #expect(coming[0].group == "Holdet")
        #expect(coming[0].place == nil)
        #expect(
            glanceVotes(events, now: now) == [
                GlanceAsk(
                    title: "vote", group: "Holdet", path: "/events/vote/dates", id: "vote", asks: .vote,
                    dates: [GlanceDate(id: "d", start: at("2027-01-17T18:00:00Z"), end: at("2027-01-17T20:00:00Z"))])
            ])
    }

    // MARK: Answered on the widget

    @Test func aQuestionCarriesWhatANotificationWouldAndIsGoneWhenAnswered() throws {
        let vote = GlanceAsk(
            title: "Biograf", group: "Holdet", path: "/x", id: "b", asks: .vote,
            dates: [GlanceDate(id: "d1", start: 1_000, end: 2_000), GlanceDate(id: "d2", start: 5_000, end: 6_000, number: 2)])
        let asked = GlanceAsk(title: "Løb", group: "Holdet", path: "/y", id: "l", asks: .ask, dates: [GlanceDate(start: 9_000, end: 9_500)])
        #expect(vote.carried(0, who: "me") == ["kind": "vote", "who": "me", "event": "b", "date": "d1"])
        // The first is too late: the button is about the one shown.
        #expect(vote.carried(1_000, who: "me")?["date"] == "d2")
        #expect(asked.carried(0, who: "me") == ["kind": "ask", "who": "me", "event": "l"])
        // Nobody known, or a copy from before the ids were kept: no buttons, a tap opens the app.
        #expect(vote.carried(0, who: nil) == nil)
        #expect(ask.carried(0, who: "me") == nil)

        let glance = Glance(lang: .da, who: "me", asks: [vote, asked], events: [])
        func answer(_ kind: String, _ event: String, _ dates: [String]? = nil) throws -> PushAnswer {
            try #require(PushAnswer(button: "yes", carried: ["kind": kind, "who": "me", "event": event, "dates": dates as Any]))
        }
        let next = glance.answered(try answer("vote", "b", ["d1"]))
        #expect(next.asks.first?.dates.map(\.id) == ["d2"])
        #expect(next.answered(try answer("vote", "b", ["d2"])).asks == [asked])
        #expect(glance.answered(try answer("ask", "l")).asks == [vote])
        #expect(glance.answered(try answer("vote", "another", ["d1"])) == glance)

        // Pressed on the widget: known for a moment, only where the question was.
        let press = glance.pressed(try answer("vote", "b", ["d1"]), button: "yes", at: 1000)
        #expect(press.asks == next.asks && press.isJustPressed(1200) && !press.isJustPressed(9000))
        #expect(press.justPressed(1200, .vote) == .yes)
        #expect(press.justPressed(1200, .calendar) == nil)

        // One that never arrived is asked again; another answered since is not.
        let first = try answer("vote", "b", ["d1"])
        #expect(next.askedAgain(first, before: glance) == glance)
        let both = next.answered(try answer("vote", "b", ["d2"]))
        #expect(both.askedAgain(first, before: glance).asks.first { $0.id == "b" }?.dates.map(\.id) == ["d1"])
        #expect(both.askedAgain(try answer("vote", "b", ["d2"]), before: next).asks.first { $0.id == "b" }?.dates.map(\.id) == ["d2"])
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

    private func own(_ title: String, _ start: String, _ end: String, _ color: String = "1, 2, 3") -> GlanceItem {
        GlanceItem(title: title, start: at(start), end: at(end), color: color)
    }

    @Test func theCalendarKeepsEightWeeksOfYoursAndTheDaysOfOurs() throws {
        let now = at("2027-01-13T10:00:00Z")
        func item(_ label: String, _ start: String, _ end: String, _ calendar: String = "mine") -> MonthItem {
            MonthItem(calendarId: calendar, start: at(start), end: at(end), label: label)
        }
        let events = [
            suggested("dinner", .scheduled, start: "2027-01-15T18:00:00Z", end: "2027-01-15T21:00:00Z"),
            suggested("vote", .pending, start: "2027-01-20T18:00:00Z", end: "2027-01-20T21:00:00Z"),
            suggested("party", .scheduled, start: "2027-06-18T18:00:00Z", end: "2027-06-18T21:00:00Z"),
        ]
        let calendar = [
            item("Hytte", "2027-01-22T23:00:00Z", "2027-01-24T23:00:00Z"), item("Marts", "2027-03-08T08:00:00Z", "2027-03-08T15:00:00Z"),
            item("Tandlæge", "2027-01-11T08:00:00Z", "2027-01-11T09:00:00Z"), item("Før", "2027-01-10T08:00:00Z", "2027-01-10T15:00:00Z"),
        ]
        let days = glanceDays(calendar: calendar, colors: ["mine": "1, 2, 3"], kept: nil, events: events, now: now)
        #expect(days.agreed == [at("2027-01-14T23:00:00Z")])
        #expect(days.votes == [at("2027-01-19T23:00:00Z")])
        // From this week's Monday, soonest first.
        #expect(days.items.map(\.title) == ["Tandlæge", "Hytte"] && days.items[0].color == "1, 2, 3")
        // Not read: what was known stays.
        #expect(glanceDays(calendar: nil, kept: days, events: [], now: now) == GlanceDays(items: days.items))
        #expect(glanceDays(calendar: [], kept: days, events: [], now: now) == GlanceDays())
    }

    @Test func whatIsLeftOfTodayComesFirstThenTheDaysToCome() {
        let glance = Glance(
            lang: .da, asks: [], events: [dinner],
            days: GlanceDays(items: [
                own("Ferie", "2027-01-12T23:00:00Z", "2027-01-16T23:00:00Z"), own("Morgenmøde", "2027-01-15T07:00:00Z", "2027-01-15T08:00:00Z"),
                own("Nattevagt", "2027-01-14T21:00:00Z", "2027-01-15T13:00:00Z"),
                // The dinner's own copy in your calendar.
                own("Middag med Holdet", "2027-01-15T18:00:00Z", "2027-01-15T21:00:00Z"),
                own("Løbetur", "2027-01-16T09:00:00Z", "2027-01-16T10:00:00Z"), own("Hytte", "2027-01-17T23:00:00Z", "2027-01-19T23:00:00Z"),
                own("Tandlæge", "2027-01-29T09:00:00Z", "2027-01-29T10:00:00Z"),
            ]))
        let lines = glanceAgenda(glance, now: at("2027-01-15T10:00:00Z"), words(.da))
        #expect(lines.map(\.title) == ["Nattevagt", "dinner", "Ferie", "Løbetur", "Hytte", "Tandlæge"])
        #expect(lines.map(\.detail) == ["Til 14:00", "19:00-22:00", "Hele dagen", "I morgen 10:00", "Mandag", "Fre 29. jan 10:00"])
        #expect(lines.map(\.short) == ["14:00", "19:00", nil, "lør", "man", "29. jan"])
        #expect(lines.map(\.isToday) == [true, true, true, false, false, false])
        #expect(lines[1].color == nil && lines[0].color == "1, 2, 3")
        // Over: gone, at one of the moments it is drawn anew.
        #expect(glanceMoments(glance, now: at("2027-01-15T10:00:00Z")).contains(at("2027-01-15T13:00:00Z")))
        #expect(glanceAgenda(glance, now: at("2027-01-15T13:00:00Z"), words(.da)).first?.title == "dinner")
    }

    @Test func theWeeksBeginWithThisOneAndEachDayHasItsCalendarsOnce() {
        let glance = Glance(
            lang: .da, asks: [], events: [dinner],
            days: GlanceDays(
                agreed: [at("2027-01-14T23:00:00Z")], votes: [at("2027-01-19T23:00:00Z")],
                items: [
                    own("a", "2027-01-16T08:00:00Z", "2027-01-16T09:00:00Z"), own("b", "2027-01-16T10:00:00Z", "2027-01-16T11:00:00Z"),
                    own("c", "2027-01-15T23:00:00Z", "2027-01-17T23:00:00Z", "9, 9, 9"),
                    own("copy", "2027-01-15T18:00:00Z", "2027-01-15T21:00:00Z"),
                ]))
        let weeks = glanceWeeks(glance, now: at("2027-01-13T10:00:00Z"), count: 5)
        #expect(weeks.count == 5 && weeks.allSatisfy { $0.count == 7 })
        #expect(weeks[0].map(\.number) == [11, 12, 13, 14, 15, 16, 17])
        #expect(weeks[0].map(\.isPast) == [true, true, false, false, false, false, false] && weeks[0][2].isToday)
        #expect(weeks[0][4].mark == .agreed && weeks[0][4].colors.isEmpty && weeks[1][2].mark == .vote)
        #expect(weeks[0][5].colors == ["1, 2, 3", "9, 9, 9"] && weeks[0][6].colors == ["9, 9, 9"] && weeks[1][0].colors.isEmpty)
        #expect(glanceToday(at("2027-01-13T10:00:00Z"), .da).wide == "ons 13")
    }

    @Test func aTripSpansDaysAndAnEveningDoesNot() {
        #expect(!glanceSpans(dinner))
        #expect(glanceSpans(event("trip", "2027-01-15T15:00:00Z", "2027-01-17T12:00:00Z", .trip)))
        #expect(!glanceSpans(event("day", "2027-01-14T23:00:00Z", "2027-01-15T23:00:00Z", .vacation)))
    }

    @Test func oneWrittenBeforeTheDaysWereKeptStillReads() throws {
        for old in [
            #"{"lang":"da","asks":[],"events":[],"items":[],"colors":{}}"#,
            #"{"lang":"da","asks":[],"events":[],"days":{"agreed":[],"votes":[],"busy":[1]},"groupPictures":{}}"#,
        ] {
            #expect(try JSONDecoder().decode(Glance.self, from: Data(old.utf8)) == Glance(lang: .da, asks: [], events: []))
        }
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
        withFace.groupPicture = "holdet.jpg"
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in ["bo.jpg", "gone.jpg", "holdet.jpg"] { try Data([1]).write(to: folder.appendingPathComponent(name)) }
        let glance = Glance(lang: .da, asks: [ask], events: [withFace])
        #expect(GlanceFile.write(glance, in: folder))
        #expect(!GlanceFile.write(glance, in: folder))
        #expect(GlanceFile.read(in: folder) == glance)
        // The picture of nobody in it any more is gone.
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["bo.jpg", "glance.json", "holdet.jpg"])
        GlanceFile.clear(in: folder)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        // A build without an App Group: nothing, and no trouble.
        #expect(!GlanceFile.write(glance, in: nil))
    }

    private func words(_ lang: Lang) -> GlanceWords {
        lang == .da
            ? GlanceWords(today: "I dag", tomorrow: "I morgen", ongoing: "Lige nu", wholeDay: "Hele dagen", canYou: "Kan du") { "Til \($0)" }
            : GlanceWords(today: "Today", tomorrow: "Tomorrow", ongoing: "Right now", wholeDay: "All day", canYou: "Can you") { "Until \($0)" }
    }

    @Test func thePosterSaysTheDayAsShortlyAsItCanBeTold() {
        func says(_ e: GlanceEvent, _ now: String, _ lang: Lang = .da) -> [String] {
            let line = glanceHeadline(e, now: at(now), lang, words(lang))
            return [line.first, line.second, line.wide]
        }
        #expect(says(dinner, "2027-01-15T10:00:00Z") == ["I dag", "19:00", "I dag 19:00"])
        #expect(says(dinner, "2027-01-15T18:00:00Z") == ["Lige nu", "Til 22:00", "Lige nu Til 22:00"])
        #expect(says(dinner, "2027-01-14T10:00:00Z") == ["I morgen", "19:00", "I morgen 19:00"])
        #expect(says(dinner, "2027-01-09T10:00:00Z") == ["fredag", "19:00", "fredag 19:00"])
        // The same weekday a week before: its name would say today.
        #expect(says(dinner, "2027-01-08T10:00:00Z") == ["15. jan", "19:00", "fre 15. jan"])
        #expect(says(dinner, "2027-01-08T10:00:00Z", .en) == ["15 Jan", "19:00", "Fri 15 Jan"])
        #expect(glanceHeadline(dinner, now: at("2027-01-08T10:00:00Z"), .da, words(.da)).time == "19:00")
        let trip = event("trip", "2027-01-15T15:00:00Z", "2027-01-17T12:00:00Z", .trip)
        #expect(says(trip, "2027-01-10T10:00:00Z") == ["15.-17.", "jan", "15.-17. jan"])
        #expect(says(trip, "2027-01-16T10:00:00Z") == ["Lige nu", "Til 17. jan", "Lige nu Til 17. jan"])
        // Whole days end at the midnight after the last.
        let ski = event("ski", "2027-01-29T23:00:00Z", "2027-02-02T23:00:00Z", .vacation)
        #expect(says(ski, "2027-01-10T10:00:00Z") == ["30. jan", "2. feb", "30. jan-2. feb"])
        #expect(says(event("day", "2027-01-14T23:00:00Z", "2027-01-15T23:00:00Z", .vacation), "2027-01-11T10:00:00Z")[1] == "Hele dagen")
    }

    @Test func aVoteAsksWhetherYouCan() {
        func asks(_ now: String, _ kind: EventKind = .single, _ start: String = "2027-01-20T17:30:00Z", _ end: String = "2027-01-20T21:00:00Z") -> String {
            glanceQuestion(GlanceDate(start: at(start), end: at(end)), kind: kind, now: at(now), .da, words(.da)).wide
        }
        #expect(asks("2027-01-10T10:00:00Z") == "Kan du ons 20?")
        #expect(asks("2027-01-19T10:00:00Z") == "Kan du I morgen?")
        #expect(asks("2026-12-20T10:00:00Z") == "Kan du 20. jan?")
        #expect(asks("2027-01-10T10:00:00Z", .trip, "2027-01-22T17:00:00Z", "2027-01-24T12:00:00Z") == "Kan du 22.-24. jan?")
    }

    @Test func aFewWordsShareTheTwoLines() {
        #expect(GlanceHeadline(words: "Alt er besvaret") == GlanceHeadline("Alt er", "besvaret"))
        #expect(GlanceHeadline(words: "Log ind").wide == "Log ind")
    }

    @Test func aTapLeadsToAScreenTheAppHas() {
        for face in [GlanceFace.event(dinner), .ask(ask), .calendar, .answered, .signedOut] {
            #expect(appRoute(glancePath(face)) != nil)
        }
        #expect(appRoute(glancePath(.ask(ask))) == .vote("b"))
    }
}
