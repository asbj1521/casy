import Foundation
import Testing

@testable import CasyCore

// Tilføj til kalender does what was said (#348). Made-up calendars.

private let projects = CalendarChoice(id: "1", name: "Arbejde og projekter", account: "iCloud", purpose: "work")
private let family = CalendarChoice(id: "2", name: "Familie", account: "iCloud", purpose: "personal")
private let plain = CalendarChoice(id: "3", name: "Kalender", account: "iCloud")
private let shifts = CalendarChoice(id: "4", name: "Skema", account: "anna@gmail.com", purpose: "work")
private let all = [projects, family, plain, shifts]

private func meant(_ said: String, _ among: [CalendarChoice] = all) -> [String] {
    calendarsMeant(said, among: among).map(\.id)
}

@Test func theCalendarSaidIsFound() {
    #expect(meant("arbejde, iCloud") == ["1"])
    #expect(meant("arbejde") == ["1"], "a name wins over another calendar's category")
    #expect(meant("min kalender for arbejde i iCloud") == ["1"])
    #expect(meant("familien") == ["2"])
    #expect(meant("Familie-kalenderen") == ["2"])
    #expect(meant("work, Google") == ["4"], "its category, in the account named")
    #expect(meant("Gmail") == ["4"])
}

@Test func aCalendarCalledWhatWasSaidWinsOverPartOfOne() {
    let work = CalendarChoice(id: "5", name: "Arbejde", account: "iCloud")
    #expect(meant("arbejde", all + [work]) == ["5"])
    #expect(meant("kalender") == ["3"], "named in full, even by a word that says nothing")
}

@Test func whatCouldBeSeveralGivesThemAll() {
    #expect(meant("iCloud") == ["1", "2", "3"])
    #expect(meant("work", [projects, shifts]) == ["1", "4"])
    let twice = [family, CalendarChoice(id: "6", name: "Familie", account: "Gmail")]
    #expect(meant("familie", twice) == ["2", "6"])
    #expect(meant("familie, gmail", twice) == ["6"])
}

@Test func whatFitsNothingGivesNone() {
    #expect(meant("håndbold").isEmpty)
    #expect(meant("min kalender").isEmpty)
    #expect(meant("").isEmpty)
    #expect(meant("arbejde, Outlook") == ["1"], "an account the phone hasn't is passed over")
    #expect(meansTheApp("kun i appen") && !meansTheApp("arbejde"))
}

/// Thursday 22 October 2026, 18:00 to 20:00 in Denmark; the clocks go back on the 25th.
private func shift() -> CasyEntry {
    CasyEntry(
        kind: "busy", label: "Vagt", start: "2026-10-22T16:00:00.000Z", end: "2026-10-22T18:00:00.000Z",
        allDay: false)
}

@Test func movedItIsAsLongAsBefore() {
    var e = shift()
    e.setStart(parseInstant("2026-10-26T09:00:00.000Z")!)
    #expect(e.end == "2026-10-26T11:00:00.000Z")
    var days = shift()
    days.setAllDay(true)
    #expect(days.start == "2026-10-21T22:00:00.000Z" && days.end == "2026-10-22T22:00:00.000Z")
    days.setEnd(parseInstant("2026-10-26T10:00:00.000Z")!)
    #expect(days.end == "2026-10-26T23:00:00.000Z", "the last day is whole, over the change of the clocks")
    days.setStart(parseInstant("2026-10-23T10:00:00.000Z")!)
    #expect(days.start == "2026-10-22T22:00:00.000Z" && days.end == "2026-10-27T23:00:00.000Z", "five days still")
    #expect(dayKey(days.lastMoment, appTimeZone) == "2026-10-27")
}

@Test func anEndBeforeTheStartIsTheNextDay() {
    var e = shift()
    e.setEnd(parseInstant("2026-10-22T00:00:00.000Z")!)
    #expect(e.end == "2026-10-23T00:00:00.000Z", "02:00, the night after")
    e.setEnd(parseInstant("2026-10-20T19:00:00.000Z")!)
    #expect(e.end == "2026-10-22T19:00:00.000Z", "21:00 the same day")
}

@Test func backToHoursItIsTheMorning() {
    var e = shift()
    e.setAllDay(true)
    e.setAllDay(false)
    #expect(e.start == "2026-10-22T07:00:00.000Z" && e.end == "2026-10-22T08:00:00.000Z")
}

@Test func aRepeatFollowsItsNewDay() {
    var e = shift()
    e.repeat = RepeatRule(.day, days: [2, 4])
    e.repeatUntil = "2026-11-30"
    e.setStart(parseInstant("2026-10-27T17:00:00.000Z")!)
    #expect(e.repeat?.days == [2, 4], "a Tuesday is one of its days")
    e.setStart(parseInstant("2026-12-04T17:00:00.000Z")!)
    #expect(e.repeat == .weekly && e.repeatUntil == nil)
}

@Test func aRepeatingEntrySaysHow() {
    var e = shift()
    #expect(entryWhenRepeating(e, .da) == entryWhen(e, .da))
    e.repeat = .weekly
    e.repeatUntil = "2026-11-30"
    #expect(entryWhenRepeating(e, .da).hasPrefix("Hver torsdag · 18:00-20:00 · fra "))
    #expect(entryWhenRepeating(e, .da).contains("til og med"))
    #expect([0, 30, 60, 120, 1440, 20160].map { reminderWords($0, .da) }
        == ["Når det starter", "30 min. før", "1 time før", "2 timer før", "1 dag før", "2 uger før"])
}

/// As the server writes it, every field of the repeat there.
@Test func anEntryOfTheServersIsRead() throws {
    let json = #"{"kind":"busy","label":"Kor","start":"2026-10-13T17:00:00.000Z","end":"2026-10-13T19:00:00.000Z","allDay":false,"repeat":{"every":"week","interval":2,"monthBy":"date"},"place":"Salen","reminder":60,"calendar":"privat","habit":1}"#
    let e = try JSONDecoder().decode(CasyEntry.self, from: Data(json.utf8))
    #expect(e.repeat?.interval == 2 && e.place == "Salen" && e.reminder == 60 && e.habit == 1)
}
