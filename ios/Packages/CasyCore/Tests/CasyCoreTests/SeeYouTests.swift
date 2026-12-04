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
        seeYouMessage(.single, start: "2027-03-09T17:00:00.000Z", end: "2027-03-09T19:00:00.000Z", .da, weekly: true)
            == "Vi ses hver tirsdag kl. 18")
    #expect(
        seeYouMessage(.single, start: "2027-03-09T17:00:00.000Z", end: "2027-03-09T19:00:00.000Z", .en, weekly: true)
            == "See you every Tuesday at 18:00")
}
