import Testing

@testable import CasyCore

// The message sent back to the group chat once a date is agreed (#274).
// Times are in Danish time: 18:00Z in March is 19:00 there.

@Test func anEveningOnTheHourReadsAsTheChatWouldSayIt() {
    #expect(
        seeYouMessage(.single, start: "2027-03-12T18:00:00.000Z", end: "2027-03-12T21:00:00.000Z", .da)
            == "Vi ses fredag 12. marts kl. 19")
    #expect(
        seeYouMessage(.single, start: "2027-03-12T18:00:00.000Z", end: "2027-03-12T21:00:00.000Z", .en)
            == "See you Friday 12 March at 19:00")
}

@Test func minutesAndMorningsKeepTheirShape() {
    #expect(
        seeYouMessage(.single, start: "2027-03-12T18:30:00.000Z", end: "2027-03-12T21:00:00.000Z", .da)
            == "Vi ses fredag 12. marts kl. 19.30")
    #expect(
        seeYouMessage(.single, start: "2027-03-13T08:00:00.000Z", end: "2027-03-13T10:00:00.000Z", .da)
            == "Vi ses lørdag 13. marts kl. 9")
}

@Test func aTripIsItsDays() {
    #expect(
        seeYouMessage(.trip, start: "2026-10-08T22:00:00.000Z", end: "2026-10-11T22:00:00.000Z", .da)
            == "Vi ses fredag 9. oktober til søndag 11. oktober")
}

@Test func aWeeklyMeetingIsItsWeekday() {
    #expect(
        seeYouMessage(.single, start: "2027-03-09T17:00:00.000Z", end: "2027-03-09T19:00:00.000Z", .da, repeating: .weekly)
            == "Vi ses hver tirsdag kl. 18")
    #expect(
        seeYouMessage(.single, start: "2027-03-09T17:00:00.000Z", end: "2027-03-09T19:00:00.000Z", .en, repeating: .weekly)
            == "See you every Tuesday at 18:00")
}

@Test func anyRepeatSaysHowItComesBack() {
    let s = "2027-03-05T17:00:00.000Z"  // the first Friday of March, 18:00
    let e = "2027-03-05T19:00:00.000Z"
    #expect(seeYouMessage(.single, start: s, end: e, .da, repeating: RepeatRule(.week, interval: 2)) == "Vi ses hver anden fredag kl. 18")
    #expect(seeYouMessage(.single, start: s, end: e, .da, repeating: RepeatRule(.month)) == "Vi ses første fredag i måneden kl. 18")
    #expect(seeYouMessage(.single, start: s, end: e, .da, repeating: RepeatRule(.month, monthBy: .date)) == "Vi ses den 5. hver måned kl. 18")
    #expect(seeYouMessage(.single, start: s, end: e, .da, repeating: RepeatRule(.year)) == "Vi ses hvert år 5. marts kl. 18")
    #expect(seeYouMessage(.single, start: s, end: e, .da, repeating: RepeatRule(.day, days: [1, 2, 3, 4, 5])) == "Vi ses hverdage kl. 18")
    #expect(seeYouMessage(.single, start: s, end: e, .en, repeating: RepeatRule(.month, interval: 2)) == "See you first Friday every other month at 18:00")
}

@Test func aRuleWithoutADateIsItsUnit() {
    #expect(describeRepeat(RepeatRule(.week, interval: 2), .da) == "Hver anden uge")
    #expect(describeRepeat(RepeatRule(.year, interval: 2), .da) == "Hvert andet år")
    #expect(describeRepeat(RepeatRule(.day, interval: 5), .da) == "Hver 5. dag")
    #expect(describeRepeat(RepeatRule(.month, interval: 3), .en) == "Every 3 months")
}
