import Foundation
import Testing

@testable import CasyCore

/// An event done again as a genvej, and the old ones found (#341).
@Suite struct DoAgainTests {
    private let base = SchedulerSettings(
        multiDay: false, startHour: 12, durationMinutes: 60, dows: [0, 1, 2, 3, 4, 5, 6], anyTime: false,
        startWindow: nil, days: 3, startDow: 5, period: nil)
    private let now = parseInstant("2026-10-07T08:00:00.000Z")!

    private func event(
        _ settings: EventSettings, id: String = "e", title: String = "Middag", start: String, end: String,
        status: EventStatus = .scheduled, dates: Int = 0
    ) -> SuggestedEvent {
        SuggestedEvent(
            id: id, group: EventGroupRef(id: "g", name: "Holdet"), title: title, place: "Hos Freja", note: "Tag vin med",
            settings: settings, status: status, mode: .vote, createdBy: EventCreator(id: "p", name: "Freja", isYou: false),
            createdAt: start, updatedAt: start, currentDate: EventDate(id: "d", start: start, end: end),
            candidates: (0..<dates).map { CandidateDate(id: "\($0)", start: start, end: end, answers: [:]) })
    }

    @Test func itsNameTimesAndDaysAreFilledIn() {
        var settings = EventSettings(kind: .single, durationMinutes: 150, startHour: 19)
        settings.allowedDays = [5, 6]
        let start = shortcutStart(
            event(settings, start: "2026-10-09T17:00:00.000Z", end: "2026-10-09T19:30:00.000Z", dates: 3), onto: base)
        #expect(start.name == "Middag")
        #expect(start.settings.startHour == 19)
        #expect(start.settings.durationMinutes == 150)
        #expect(start.settings.dows == [5, 6])
        #expect(start.extras.dateCount == 3)
        // About that one time.
        #expect(start.extras.place.isEmpty && start.extras.note.isEmpty)
    }

    @Test func whatItsSettingsLeaveOutIsReadOffItsDate() {
        let start = shortcutStart(
            event(EventSettings(kind: .single), start: "2026-10-09T15:30:00.000Z", end: "2026-10-09T18:30:00.000Z"),
            onto: base)
        #expect(start.settings.startHour == 17.5)
        #expect(start.settings.durationMinutes == 180)
    }

    @Test func aTripKeepsItsLengthAndALongNameIsCut() {
        let start = shortcutStart(
            event(
                EventSettings(kind: .vacation, days: 5), title: String(repeating: "a", count: 60),
                start: "2026-10-09T22:00:00.000Z", end: "2026-10-14T22:00:00.000Z"), onto: base)
        #expect(start.settings.multiDay && start.settings.days == 5 && start.settings.startDow == nil)
        #expect(start.name.count == maxShortcutName)
    }

    @Test func onlyAgreedEventsOlderThanAWeekAreOld() {
        let one = EventSettings(kind: .single)
        let list = [
            event(one, id: "older", start: "2026-08-01T17:00:00.000Z", end: "2026-08-01T19:00:00.000Z"),
            event(one, id: "old", start: "2026-09-29T17:00:00.000Z", end: "2026-09-29T19:00:00.000Z"),
            event(one, id: "lastWeek", start: "2026-10-03T17:00:00.000Z", end: "2026-10-03T19:00:00.000Z"),
            event(one, id: "ranOut", start: "2026-08-01T17:00:00.000Z", end: "2026-08-01T19:00:00.000Z", status: .noDate),
            event(one, id: "coming", start: "2026-10-09T17:00:00.000Z", end: "2026-10-09T19:00:00.000Z"),
        ]
        #expect(olderEvents(list, now: now).map(\.id) == ["old", "older"])
        #expect(list.filter { isOver($0, now: now) }.map(\.id) == ["older", "old", "lastWeek"])
    }
}
