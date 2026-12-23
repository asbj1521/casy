import Testing
@testable import CasyCore

struct EventOccurrencesTests {
    private let phone = OverviewBlock(
        calendarId: "work", start: "2026-12-14T08:00:00Z", end: "2026-12-14T10:00:00Z",
        details: EventDetails(title: "Work", location: "", notes: "", ref: "phone:one"))
    private var segment: DaySegment {
        DaySegment(calendarId: "work", start: parseInstant(phone.start)!, end: parseInstant(phone.end)!,
                   allDay: false, continuesBefore: false, continuesAfter: false, details: phone.details)
    }

    @Test func phoneChoiceSurvivesSavingRefreshingAndResetting() throws {
        var index = EventOccurrences(displayed: [phone])
        index.set("free", for: phone)
        let saved = try #require(index.occurrence(segment))
        #expect(saved.eventPriority == "free")
        var remote = saved
        remote.details = nil
        index = EventOccurrences(displayed: [phone], synced: [remote])
        #expect(index.occurrence(segment) == saved)
        index.set("skip", for: saved)
        #expect(index.occurrence(segment)?.eventPriority == "skip")
        index.set(nil, for: saved)
        #expect(index.occurrence(segment) == phone)
    }

    @Test func genuineOverlapIsStillProtected() {
        var other = phone
        other.start = "2026-12-14T09:00:00Z"
        #expect(EventOccurrences(displayed: [phone, other]).occurrence(segment) == nil)
        #expect(EventOccurrences(displayed: [phone, phone]).occurrence(segment) == nil)
        other.calendarId = "family"
        #expect(EventOccurrences(displayed: [phone, other]).occurrence(segment) == phone)
    }

    /// An all-day event the AI has guessed about is a block of its own on the server (#310): it
    /// can be opened whatever else is on its days, and hides nothing of theirs.
    @Test func aGuessedDayIsFoundUnderOthers() throws {
        let days = OverviewBlock(
            calendarId: "work", start: "2026-12-13T23:00:00Z", end: "2026-12-16T23:00:00Z",
            details: EventDetails(title: "Sommerhus", location: "", notes: "", ref: "phone:days"))
        var longer = days
        longer.end = "2026-12-18T23:00:00Z"
        longer.details?.ref = "phone:longer"
        func onItsDay(_ block: OverviewBlock) -> DaySegment {
            DaySegment(
                calendarId: "work", start: parseInstant("2026-12-14T23:00:00Z")!,
                end: parseInstant("2026-12-15T23:00:00Z")!, allDay: true, continuesBefore: true,
                continuesAfter: true, details: block.details)
        }
        #expect(EventOccurrences(displayed: [phone, days]).occurrence(segment) == nil)

        var synced = [days, longer].map { block in
            var block = block
            block.details = nil
            return block
        }
        synced[0].guess = "maybe"
        synced[1].guess = "day"
        synced[1].eventPriority = "free"
        let index = EventOccurrences(displayed: [phone, days, longer], synced: synced)
        #expect(index.occurrence(segment) == phone)
        #expect(try #require(index.occurrence(onItsDay(days))).guess == "maybe")
        let other = try #require(index.occurrence(onItsDay(longer)))
        #expect(other.guess == "day" && other.eventPriority == "free")
        #expect(index.occurrence(onItsDay(days))?.eventPriority == nil)
        // Two on exactly the same days are one to the server, and can't be told apart there.
        #expect(EventOccurrences(displayed: [days, days], synced: synced).occurrence(onItsDay(days)) == nil)
    }

    @Test func theLevelThatCounts() {
        #expect(eventLevel(own: "normal", guess: "free", calendar: "normal") == "normal")
        #expect(eventLevel(own: nil, guess: "day", calendar: "normal") == "day")
        #expect(eventLevel(own: nil, guess: nil, calendar: "normal") == "normal")
        #expect(eventLevel(own: nil, guess: "free", calendar: "never") == "never")
        #expect(eventLevel(own: nil, guess: "maybe", calendar: "skip") == "skip")
        #expect(eventLevel(own: nil, guess: "free", calendar: "skip") == "free")
    }

    /// Eight to five on each day, also over the night the clock changes (25 October 2026).
    @Test func theWorkingHoursOfEachDay() {
        let days = daytime(parseInstant("2026-10-23T22:00:00Z")!, parseInstant("2026-10-26T23:00:00Z")!)
        #expect(
            days.map { "\(isoString($0.start)) \(isoString($0.end))" } == [
                "2026-10-24T06:00:00.000Z 2026-10-24T15:00:00.000Z",
                "2026-10-25T07:00:00.000Z 2026-10-25T16:00:00.000Z",
                "2026-10-26T07:00:00.000Z 2026-10-26T16:00:00.000Z",
            ])
    }
}
