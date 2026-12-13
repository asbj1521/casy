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
}
