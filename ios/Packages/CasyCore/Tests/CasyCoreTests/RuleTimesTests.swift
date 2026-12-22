import Foundation
import Testing

@testable import CasyCore

// Named things in the phone's calendar for your own rules (#301), Danish summer time.

private let now = parseInstant("2027-04-05T08:00:00.000Z")!

private func event(_ title: String, _ start: String, _ end: String, free: Bool = false, calendar: String = "c") -> PhoneEventWithDetails {
    PhoneEventWithDetails(
        event: PhoneEvent(
            calendarId: calendar, allDay: false, free: free, cancelled: false, declined: false,
            start: parseInstant(start), end: parseInstant(end), startDay: nil, endDay: nil),
        title: title, location: nil, notes: nil)
}

private func label(_ kind: String) -> StoredLabel {
    let json = """
        {"kind":"\(kind)","importance":"normal","prepDays":0,"avoidBefore":[],"recoveryDays":0,
         "strain":"light","confidence":"high","reason":"x"}
        """
    return StoredLabel(label: try! JSONDecoder().decode(EventLabel.self, from: Data(json.utf8)), count: 1)
}

private func starts(_ ask: RuleAsk, _ events: [PhoneEventWithDetails], _ book: LabelBook = [:]) -> [String]? {
    ruleTimes([ask], events, book, calendars: ["c"], now: now).first?.spans.map { isoString($0.start) }
}

@Test func aWordIsFoundWholeWhateverItsCapitals() {
    #expect(hasWord("kor", in: "KOR kl. 19"))
    #expect(hasWord("kor", in: "Øver (kor)"))
    #expect(!hasWord("kor", in: "Korrektur"))
    #expect(!hasWord("kor", in: "Børnekor"))
    #expect(hasWord("bestyrelsesmøde i klubben", in: "Bestyrelsesmøde i klubben, forår"))
    #expect(!hasWord("", in: "Kor"))
}

@Test func wordsAreLookedForInCountedCalendarsAlsoWhenMarkedFree() {
    let choir = RuleAsk(key: "k", kinds: [], words: ["kor"], night: false)
    let events = [
        event("Kor", "2027-04-07T17:00:00.000Z", "2027-04-07T19:00:00.000Z", free: true),
        event("Kor", "2027-04-08T17:00:00.000Z", "2027-04-08T19:00:00.000Z", calendar: "off"),
        event("Kor", "2027-02-01T17:00:00.000Z", "2027-02-01T19:00:00.000Z"),
        event("Tandlæge", "2027-04-09T07:00:00.000Z", "2027-04-09T08:00:00.000Z"),
    ]
    #expect(starts(choir, events) == ["2027-04-07T17:00:00.000Z"])
    #expect(starts(choir, []) == [], "none found is an answer")
}

@Test func aNightShiftIsAShiftThatIsOnAtThree() {
    let night = RuleAsk(key: "k", kinds: ["shift"], words: [], night: true)
    let events = [
        event("Vagt", "2027-04-07T21:00:00.000Z", "2027-04-08T05:00:00.000Z"),
        event("Vagt", "2027-04-09T06:00:00.000Z", "2027-04-09T14:00:00.000Z"),
        event("Hospitalet", "2027-04-10T20:00:00.000Z", "2027-04-11T05:00:00.000Z"),
        event("Fest", "2027-04-12T18:00:00.000Z", "2027-04-13T03:00:00.000Z"),
    ]
    let book = [
        labelKey("c", "Vagt"): label("shift"), labelKey("c", "Hospitalet"): label("work"), labelKey("c", "Fest"): label("party"),
    ]
    #expect(starts(night, events, book) == ["2027-04-07T21:00:00.000Z", "2027-04-10T20:00:00.000Z"])
    #expect(starts(night, events) == nil, "nothing labelled yet: we don't know")
}

@Test func anAllDayNightShiftSaysSoInItsTitle() {
    let span = InstantSpan(start: now, end: now + 86_400_000)
    #expect(lastsTheNight(span, allDay: true, title: "Nattevagt"))
    #expect(!lastsTheNight(span, allDay: true, title: "Vagt"))
    #expect(!lastsTheNight(span, allDay: true, title: "Senatet"))
}

@Test func whatMayBeFreedIsTheThingsOwnTimeAlone() {
    let events = [
        event("Fitness", "2027-04-07T15:00:00.000Z", "2027-04-07T17:00:00.000Z"),
        event("Tandlæge", "2027-04-07T15:30:00.000Z", "2027-04-07T16:00:00.000Z"),
        // Marked as free, or in a calendar that doesn't count, it blocks nothing.
        event("Husk mælk", "2027-04-07T16:30:00.000Z", "2027-04-07T16:45:00.000Z", free: true),
        event("Fitness", "2027-04-08T15:00:00.000Z", "2027-04-08T16:00:00.000Z"),
        event("Møde", "2027-04-08T14:00:00.000Z", "2027-04-08T17:00:00.000Z"),
    ]
    let whole = RuleAsk(key: "k", kinds: [], words: ["fitness"], night: false)
    var alone = whole
    alone.alone = true
    #expect(starts(whole, events) == ["2027-04-07T15:00:00.000Z", "2027-04-08T15:00:00.000Z"])
    #expect(starts(alone, events) == ["2027-04-07T15:00:00.000Z", "2027-04-07T16:00:00.000Z"])
}
