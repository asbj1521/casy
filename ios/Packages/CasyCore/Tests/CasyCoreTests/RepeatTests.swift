import Foundation
import Testing

@testable import CasyCore

// Weekly meetings (#94), in Danish time. 17:00Z on 20 Oct 2026 is 19:00
// (summer time); the clocks go back on 25 Oct, so a week later 19:00 is 18:00Z.

private let cph = "Europe/Copenhagen"
private func ms(_ iso: String) -> Int64 { parseInstant(iso)! }

@Test func aWeeklyTimeStaysTheSameAcrossSummerTime() {
    let start = ms("2026-10-20T17:00:00.000Z")
    #expect(repeatAt(start, 1, .weekly, cph) == ms("2026-10-27T18:00:00.000Z"))
    #expect(repeatAt(start, 0, .weekly, cph) == start)
}

@Test func eachWeekSaysWhoCantMakeIt() {
    let maja = Participant(
        profileId: "m", name: "Maja",
        busy: [BusyInterval(start: "2026-10-27T17:30:00.000Z", end: "2026-10-27T19:00:00.000Z")])
    let bo = Participant(
        profileId: "b", name: "Bo",
        busy: [BusyInterval(start: "2026-11-03T18:00:00.000Z", end: "2026-11-03T19:00:00.000Z", priority: .skip)])
    let weeks = repeatWeeks(
        start: ms("2026-10-20T17:00:00.000Z"), end: ms("2026-10-20T19:00:00.000Z"), [maja, bo], weeks: 3, cph)
    #expect(weeks.map(\.cant) == [[], ["Maja"], []], "a block Bo skips anyway doesn't count")
}

@Test func slotsAreRankedByTheWeeksThatWork() {
    // Tuesdays clash every other week for Maja; Wednesdays never.
    let busy = (0..<4).map { k in
        BusyInterval(
            start: isoString(repeatAt(ms("2026-11-03T17:00:00.000Z"), 2 * k, .weekly, cph)),
            end: isoString(repeatAt(ms("2026-11-03T19:00:00.000Z"), 2 * k, .weekly, cph)))
    }
    let maja = Participant(profileId: "m", name: "Maja", busy: busy)
    let tuesday = FoundDate(slot: TimeSlot(start: "2026-11-10T17:00:00.000Z", end: "2026-11-10T19:00:00.000Z"), conflicts: [])
    let wednesday = FoundDate(slot: TimeSlot(start: "2026-11-11T17:00:00.000Z", end: "2026-11-11T19:00:00.000Z"), conflicts: [])
    let tuesdayAgain = FoundDate(slot: TimeSlot(start: "2026-11-17T17:00:00.000Z", end: "2026-11-17T19:00:00.000Z"), conflicts: [])
    let ranked = rankWeekly(
        [tuesday, wednesday, tuesdayAgain], [maja], EventSettings(kind: .single, durationMinutes: 120, startHour: 18), cph)
    #expect(ranked.map(\.date) == [wednesday, tuesday], "one per weekday and time, the best first")
    #expect(ranked.map(\.fits) == [8, 5])
}

@Test func aSeriesKeepsTheNextFourWeeksNotYetOver() {
    let weeks = seriesWeeks(
        start: ms("2026-10-20T17:00:00.000Z"), end: ms("2026-10-20T19:00:00.000Z"),
        now: ms("2026-11-03T18:00:00.000Z"), cph)
    #expect(weeks.map { isoString($0.start) } == [
        "2026-11-03T18:00:00.000Z", "2026-11-10T18:00:00.000Z", "2026-11-17T18:00:00.000Z", "2026-11-24T18:00:00.000Z",
    ])
}

private func agreed(_ start: String, _ end: String, repeats: Bool) -> SuggestedEvent {
    var settings = EventSettings(kind: .single, durationMinutes: 120, startHour: 19)
    if repeats { settings.repeat = RepeatSettings(clash: .meet) }
    return SuggestedEvent(
        id: "e", group: EventGroupRef(id: "g", name: "Fodbold"), title: "Træning", settings: settings,
        status: .scheduled, mode: .vote, createdBy: EventCreator(id: "me", name: "Mia", isYou: true),
        createdAt: start, updatedAt: start, currentDate: EventDate(id: "d", start: start, end: end), candidates: [],
        invitees: [])
}

@Test func aSeriesIsDrawnWeekByWeekAndKeptAtItsNextWeek() {
    let now = ms("2026-11-03T20:00:00.000Z")
    let series = agreed("2026-10-20T17:00:00.000Z", "2026-10-20T19:00:00.000Z", repeats: true)
    let once = agreed("2026-10-21T17:00:00.000Z", "2026-10-21T19:00:00.000Z", repeats: false)
    let weeks = expandSeries([series, once], now: now, cph).map { $0.currentDate!.start }
    #expect(weeks == [
        "2026-11-10T18:00:00.000Z", "2026-11-17T18:00:00.000Z", "2026-11-24T18:00:00.000Z",
        "2026-12-01T18:00:00.000Z", "2026-10-21T17:00:00.000Z",
    ], "3 Nov's is over at 20:00Z; a one-off passes through")
    #expect(nextOfSeries([series], now: now, cph).first?.currentDate?.start == "2026-11-10T18:00:00.000Z")
    let skipped = expandSeries([series], now: now, skipped: ["e": [ms("2026-11-17T18:00:00.000Z")]], cph)
    #expect(skipped.count == 3, "a skipped week is left out")
}

@Test func aWeekCalledOffIsNotDrawn() {
    var series = agreed("2026-10-20T17:00:00.000Z", "2026-10-20T19:00:00.000Z", repeats: true)
    series.seriesWeeks = [
        SeriesWeek(start: "2026-11-17T18:00:00.000Z", end: "2026-11-17T20:00:00.000Z", cant: ["Maja"], cancelled: true)
    ]
    let starts = expandSeries([series], now: ms("2026-11-03T20:00:00.000Z"), cph).map { $0.currentDate!.start }
    #expect(!starts.contains("2026-11-17T18:00:00.000Z"))
    #expect(starts.count == 3)
}

// Any repeat (#94): the same cases as the server's series_test.ts.
private func iso(_ ms: Int64) -> String { isoString(ms) }
private func at(_ s: String) -> Int64 { parseInstant(s)! }
private func times(_ start: String, _ end: String, _ now: String, _ rule: RepeatRule) -> [String] {
    seriesWeeks(start: at(start), end: at(end), now: at(now), "Europe/Copenhagen", rule: rule).map { iso($0.start) }
}

@Test func everyOtherWeekSkipsAWeek() {
    #expect(iso(repeatAt(at("2026-10-20T17:00:00.000Z"), 1, RepeatRule(.week, interval: 2), "Europe/Copenhagen"))
        == "2026-11-03T18:00:00.000Z")
}

@Test func aMonthlyWeekdayIsItsPlaceInTheMonthTheFifthTheLast() {
    let third = RepeatRule(.month)
    #expect(iso(repeatAt(at("2026-10-20T17:00:00.000Z"), 1, third, "Europe/Copenhagen")) == "2026-11-17T18:00:00.000Z")
    #expect(iso(repeatAt(at("2026-10-20T17:00:00.000Z"), 2, third, "Europe/Copenhagen")) == "2026-12-15T18:00:00.000Z")
    #expect(iso(repeatAt(at("2026-10-30T17:00:00.000Z"), 1, third, "Europe/Copenhagen")) == "2026-11-27T17:00:00.000Z")
}

@Test func aMonthlyDateSkipsAMonthWithoutIt() {
    #expect(
        times("2027-01-31T17:00:00.000Z", "2027-01-31T19:00:00.000Z", "2027-01-01T00:00:00.000Z", RepeatRule(.month, monthBy: .date))
            == ["2027-01-31T17:00:00.000Z", "2027-03-31T16:00:00.000Z", "2027-05-31T16:00:00.000Z", "2027-07-31T16:00:00.000Z"])
}

@Test func aDailySeriesOnWeekdaysKeepsFourWeeksAhead() {
    let days = times(
        "2026-11-02T07:00:00.000Z", "2026-11-02T08:00:00.000Z", "2026-11-02T06:00:00.000Z",
        RepeatRule(.day, days: [1, 2, 3, 4, 5]))
    #expect(days.count == 20)
    #expect(days[5] == "2026-11-09T07:00:00.000Z")
}

@Test func aYearlySeriesKeepsOnlyItsNextTime() {
    #expect(
        times("2026-12-24T17:00:00.000Z", "2026-12-24T22:00:00.000Z", "2027-01-05T00:00:00.000Z", RepeatRule(.year))
            == ["2027-12-24T17:00:00.000Z"])
}

@Test func anUnknownUnitReadsAsWeekly() throws {
    let json = #"{"every":"fortnight","clash":"meet"}"#
    let settings = try JSONDecoder().decode(RepeatSettings.self, from: Data(json.utf8))
    #expect(settings.rule == .weekly)
}
