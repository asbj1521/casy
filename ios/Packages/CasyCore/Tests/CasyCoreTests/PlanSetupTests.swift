import Testing

@testable import CasyCore

// What your own rules fill in when a plan is begun (#299).

private let fresh = SchedulerSettings(
    multiDay: false, startHour: 18, durationMinutes: 180, dows: allDows, anyTime: true, startWindow: nil, days: 3,
    startDow: 5, period: nil)
private let football = SetupRule(any: [[.groups(["g1"])]], setup: PlanSetup(hour: 17, minutes: 120, place: "Banen"))
private let padel = SetupRule(any: [[.words(["padel"])]], setup: PlanSetup(days: [2], minutes: 90))

@Test func aRuleIsFoundByGroupOrByAWholeWordInTheName() {
    let rules = [football, padel]
    #expect(planSetup(rules, group: "g1", name: "") == football.setup)
    #expect(planSetup(rules, group: "g2", name: "Padel med Ida") == padel.setup)
    #expect(planSetup(rules, group: "g2", name: "Padelbane") == nil)
    #expect(planSetup(rules, group: nil, name: "") == nil)
    // The name goes before the group, and the group says the rest.
    #expect(
        planSetup(rules, group: "g1", name: "padel") == PlanSetup(days: [2], hour: 17, minutes: 90, place: "Banen"))
    let both = SetupRule(any: [[.groups(["g1"]), .words(["padel"])]], setup: PlanSetup(minutes: 60))
    #expect(planSetup([both], group: "g1", name: "") == nil)
}

@Test func onlyWhatNobodySetIsFilledInAndAllOfItIsTakenBack() {
    var (filling, s, place) = (PlanFilling(), fresh, "")
    filling.take([.lasts])
    filling.fit(football.setup, &s, place: &place)
    #expect(s.startHour == 17 && !s.anyTime && s.durationMinutes == 180 && place == "Banen")
    #expect(filling.filled == [.starts, .place])
    filling.undo(&s, place: &place)
    #expect(s == fresh && place == "" && filling.filled.isEmpty)
    // Not again for the same plan, but another rule still may.
    filling.fit(football.setup, &s, place: &place)
    #expect(s == fresh)
    filling.fit(padel.setup, &s, place: &place)
    #expect(s.dows == [2])
}

@Test func anotherGroupLeavesNothingOfTheLast() {
    var (filling, s, place) = (PlanFilling(), fresh, "")
    filling.fit(football.setup, &s, place: &place)
    filling.fit(padel.setup, &s, place: &place)
    #expect(s.startHour == 18 && s.anyTime && s.durationMinutes == 90 && s.dows == [2] && place == "")
    filling.fit(nil, &s, place: &place)
    #expect(s == fresh)
}

@Test func whatYouChangeAfterwardsStaysYours() {
    var (filling, s, place) = (PlanFilling(), fresh, "")
    filling.fit(football.setup, &s, place: &place)
    s.durationMinutes = 60
    filling.take([.lasts])
    filling.fit(nil, &s, place: &place)
    #expect(s.durationMinutes == 60 && s.startHour == 18)
}

@Test func aTripIsOnlyGivenItsPlace() {
    var (filling, s, place) = (PlanFilling(), fresh, "")
    s.multiDay = true
    filling.fit(football.setup, &s, place: &place)
    #expect(s.startHour == 18 && place == "Banen")
    var off = PlanFilling.off
    place = ""
    off.fit(football.setup, &s, place: &place)
    #expect(place == "")
}

@Test func whatTheAiOnlyGuessedARuleMaySet() {
    let read = PlanSettings(startHour: 19, durationMinutes: 180, weekdays: [5])
    #expect(partsSaid(read, assumed: ["durationMinutes"]) == [.starts, .days])
}

@Test func aDayARuleFoundIsPlannedUntilItIsHere() {
    let zone = "Europe/Copenhagen"
    let now = parseInstant("2026-10-07T08:00:00.000Z")!
    let plan = nudgeDayPlan("2026-10-10", now: now, zone, onto: fresh)
    #expect(plan?.period == Period(from: "2026-10-09T22:00:00.000Z", to: "2026-10-09T22:00:00.000Z", days: true))
    #expect(plan?.anyTime == true && plan?.startHour == 17)
    #expect(nudgeDayPlan("2026-10-07", now: now, zone, onto: fresh) == nil)
    #expect(nudgeDayPlan("2026-10", now: now, zone, onto: fresh) == nil)
    #expect(nudgeDayPlan("nogetandet", now: now, zone, onto: fresh) == nil)
}
