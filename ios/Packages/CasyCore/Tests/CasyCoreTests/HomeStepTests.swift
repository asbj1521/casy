import Testing

@testable import CasyCore

@Suite struct HomeStepTests {
    private let alone = [NudgeGroup(id: "g1", name: "Holdet", members: 1, invited: 0)]
    private let together = [NudgeGroup(id: "g1", name: "Holdet", members: 3, invited: 0)]

    private func step(
        calendar: Bool = false, seen: Bool = false, _ groups: [NudgeGroup]?, invitations: Int = 0, sent: Set<String> = []
    ) -> HomeStep? {
        homeStep(hasCalendar: calendar, calendarSeen: seen, groups: groups, invitations: invitations, sent: sent)
    }

    @Test func somebodyNewIsLedOnOneStepAtATime() {
        #expect(step([]) == .calendar)
        #expect(step(calendar: true, []) == .newGroup)
        #expect(step(calendar: true, alone) == .invite(id: "g1", name: "Holdet"))
        #expect(step(calendar: true, alone, sent: ["g1"]) == nil)
        #expect(step(calendar: true, together) == nil)
    }

    @Test func aCalendarLeftForLaterNeverHoldsUpTheGroup() {
        #expect(step(seen: true, []) == .newGroup)
        #expect(step(seen: true, together) == .calendar)
        #expect(step(seen: true, [], invitations: 1) == .calendar)
    }

    @Test func nothingAboutGroupsBeforeTheyAreRead() {
        #expect(step(calendar: true, nil) == nil)
    }
}
