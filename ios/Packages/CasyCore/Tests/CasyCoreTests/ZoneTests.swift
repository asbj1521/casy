import Foundation
import Testing

@testable import CasyCore

// What the generated cases don't say by themselves.

private let copenhagen = "Europe/Copenhagen"

private func instant(_ text: String) throws -> Int64 {
    try #require(parseInstant(text))
}

@Test func theTestsRunInNewYorkSoAReadOfTheDevicesZoneFails() {
    #expect(TimeZone.current.identifier == "America/New_York")
}

@Test func aSpringForwardDayIs23Hours() throws {
    let day = try instant("2026-03-29T12:00:00Z")
    let start = startOfDay(day, copenhagen)
    #expect(addDays(day, 1, copenhagen) - start == 23 * 3_600_000)
}

@Test func aFallBackDayIs25Hours() throws {
    let day = try instant("2026-10-25T12:00:00Z")
    let start = startOfDay(day, copenhagen)
    #expect(addDays(day, 1, copenhagen) - start == 25 * 3_600_000)
}

@Test func aTimeInTheSpringGapMovesForward() throws {
    #expect(wallTime(2026, 2, 29, 2.5, copenhagen) == (try instant("2026-03-29T01:30:00Z")))
}

@Test func hoursPastMidnightAreTheNextDay() throws {
    #expect(wallTime(2026, 5, 19, 26, copenhagen) == (try instant("2026-06-20T00:00:00Z")))
}

@Test func instantsBefore1970FloorDown() throws {
    let d = localDate(-1, "UTC")
    #expect(d == LocalDate(year: 1969, month: 11, day: 31, dow: 3))
}

@Test func anInstantIsWrittenAsTheBrowserDoes() throws {
    #expect(isoString(try instant("2026-06-20T14:00:00+02:00")) == "2026-06-20T12:00:00.000Z")
}

@Test func whatPostgresSendsIsRead() throws {
    #expect(
        try instant("2026-06-20T12:00:00.123456+00:00")
            == (try instant("2026-06-20T12:00:00.123Z")))
}

@Test(arguments: ["", "tomorrow", "2026-06-20", "2026-06-20T12:00", "2026-13-01T12:00:00Z"])
func whatIsNoInstantIsRefused(text: String) {
    #expect(parseInstant(text) == nil)
    #expect(dayOf(text, copenhagen) == nil)
}

@Test func aBusyIntervalReadsTheServersJSON() throws {
    let json = Data(
        #"{"start":"2026-06-20T14:00:00.000Z","end":"2026-06-20T15:00:00.000Z","category":"work","priority":"never"}"#
            .utf8)
    let busy = try JSONDecoder().decode(BusyInterval.self, from: json)
    #expect(busy.category == .work)
    #expect(busy.priority == .never)
    #expect(busy.title == nil)
}

/// Read digit by digit (#315): what the regular expression it replaced took, and nothing else.
@Test(arguments: [
    ("2026-06-20T14:00Z", 0), ("2026-06-20T14:00:07Z", 7000), ("2026-06-20T14:00:00.5Z", 500),
    ("2026-06-20T14:00:00.123456+00:00", 123), ("2026-06-20T16:00:00+02:00", 0), ("2026-06-20T08:30:00-05:30", 0),
])
func everyWayOfWritingAnInstantIsRead(_ text: String, _ after: Int64) throws {
    #expect(try instant(text) == instant("2026-06-20T14:00:00.000Z") + after)
}

@Test(arguments: [
    "2026-06-20T14:00", "2026-06-20T14:00:00", "2026-06-20T14:00:00.Z", "2026-06-20T14:00:00Zz", "2026-06-20 14:00:00Z",
    "2026-06-20T24:00:00Z", "2026-06-20T14:60:00Z", "2026-06-20T14:00:60Z", "2026-06-20T14:00:00+0200",
    "2026-06-20T14:00:00+02:0", "2026-06-20T14:00:00+02:000", "2026-06-2OT14:00:00Z", "٢٠٢٦-06-20T14:00:00Z", "2026-06-20T14:0",
])
func whatIsNearlyAnInstantIsNone(_ text: String) { #expect(parseInstant(text) == nil) }

@Test func aDayIsReadByItsNameAlone() {
    #expect(parseDay("2026-06-20").map { [$0.year, $0.month, $0.day] } == [2026, 6, 20])
    for text in ["", "2026-6-20", "2026-06-20T", "2026/06/20", "2026-06-2x"] { #expect(parseDay(text) == nil) }
}
