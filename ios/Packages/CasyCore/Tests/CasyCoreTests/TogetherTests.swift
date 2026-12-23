import Foundation
import Testing

@testable import CasyCore

// Everyone's calendars on top of yours (#288). Danish time: Wednesday 14 October 2026 (summer time).

private let zone = "Europe/Copenhagen"
private let wednesday = parseInstant("2026-10-13T22:00:00.000Z")!

private func ms(_ iso: String) -> Int64 { parseInstant(iso)! }
private func block(_ from: Double, _ to: Double) -> TogetherBlock { TogetherBlock(from: from, to: to) }
private func free(_ from: Double, _ to: Double, _ missing: String..., near: Bool = false) -> TogetherFree {
    TogetherFree(from: from, to: to, missing: missing, near: near)
}

@Test func aPersonsDaysAreCutToTheHoursShown() {
    let days = togetherBlocks(
        [
            // 08:30 to 16:00, the hour before work, and an overlapping meeting: one block.
            (ms("2026-10-14T06:30:00.000Z"), ms("2026-10-14T14:00:00.000Z")),
            (ms("2026-10-14T05:00:00.000Z"), ms("2026-10-14T06:45:00.000Z")),
            (ms("2026-10-14T12:00:00.000Z"), ms("2026-10-14T15:00:00.000Z")),
            // A late night: only up to 23:00 today, nothing of it left at 08:00 tomorrow.
            (ms("2026-10-14T19:00:00.000Z"), ms("2026-10-15T00:30:00.000Z")),
            // Nothing long is a block at all.
            (ms("2026-10-16T10:00:00.000Z"), ms("2026-10-16T10:00:00.000Z")),
        ], from: wednesday, days: 4, zone)
    #expect(days == [wednesday: [block(8, 17), block(21, 23)]])
}

@Test func aTripTakesEveryDayItReaches() {
    let days = togetherBlocks(
        [(ms("2026-10-14T16:00:00.000Z"), ms("2026-10-17T10:00:00.000Z"))], from: wednesday, days: 5, zone)
    #expect(days[wednesday] == [block(18, 23)])
    #expect(days[addDays(wednesday, 1, zone)] == [block(8, 23)])
    #expect(days[addDays(wednesday, 2, zone)] == [block(8, 23)])
    #expect(days[addDays(wednesday, 3, zone)] == [block(8, 12)])
    #expect(days[addDays(wednesday, 4, zone)] == nil)
}

/// Clocks go back on Sunday 25 October: the day's hours are still the clock's.
@Test func theHoursAreTheClocksWhenTheClocksChange() {
    let sunday = ms("2026-10-24T22:00:00.000Z")
    let days = togetherBlocks([(ms("2026-10-25T09:00:00.000Z"), ms("2026-10-25T11:00:00.000Z"))], from: sunday, days: 1, zone)
    #expect(days[sunday] == [block(10, 12)])
}

@Test func freeIsWhatNobodyTakes() {
    #expect(togetherFree([[block(8, 16)], [block(9, 17), block(20, 21.5)]]) == [free(17, 20)])
    #expect(togetherFree([[], []]) == [free(8, 23)])
    #expect(togetherFree([[block(8, 23)], []]) == [])
    // Under two hours is not worth showing.
    #expect(togetherFree([[block(8, 16)], [block(17.5, 23)]]) == [])
}

@Test func freeStartsAndEndsOnAHalfHour() {
    // Busy until 16:10 and again from 19:50.
    #expect(togetherFree([[block(8, 16 + 1.0 / 6), block(19 + 5.0 / 6, 23)]]) == [free(16.5, 19.5)])
    // A half hour itself stays.
    #expect(togetherFree([[block(8, 16.5)]]) == [free(16.5, 23)])
}

@Test func whatHasBeenTodayIsNotFree() {
    let earliest = togetherEarliest(wednesday, now: ms("2026-10-14T12:20:00.000Z"), zone)
    #expect(togetherFree([[]], earliest: earliest) == [free(14.5, 23)])
    #expect(togetherEarliest(addDays(wednesday, 1, zone), now: wednesday, zone) == togetherFrom)
    // A day gone has nothing left.
    #expect(togetherFree([[]], earliest: togetherEarliest(wednesday, now: addDays(wednesday, 2, zone), zone)) == [])
}

@Test func withFourTheOneMissingIsSaid() {
    let work = [block(8, 16)]
    let people = [("you", work), ("jonas", work), ("sara", [block(8, 23)]), ("ida", work)]
    #expect(togetherDay(people, you: "you") == [free(16, 23, "sara", near: true)])
    // Three of you is too few to do without one.
    #expect(togetherDay(Array(people.prefix(3)), you: "you") == [])
    // A time for everyone wins over a longer one without somebody.
    let late = [("you", work), ("jonas", work), ("sara", [block(8, 20)]), ("ida", work)]
    #expect(togetherDay(late, you: "you") == [free(20, 23)])
}

@Test func youAreNeverTheOneMissing() {
    let people: [(String, [TogetherBlock])] = [("you", [block(8, 23)]), ("a", []), ("b", []), ("c", [])]
    #expect(togetherDay(people, you: "you") == [])
}

@Test func theFirstGoodTimeIsSuggested() {
    let next = addDays(wednesday, 1, zone)
    let after = addDays(wednesday, 2, zone)
    let short = togetherNext([wednesday: [free(21, 23)], next: [free(17, 23, "sara", near: true)], after: [free(17, 23)]])
    #expect(short?.day == after && short?.free == free(17, 23))
    // Two hours when that is all there is.
    #expect(togetherNext([wednesday: [free(21, 23)], next: [free(17, 23, "sara", near: true)]])?.day == wednesday)
    #expect(togetherNext([next: [free(17, 23, "sara", near: true)]]) == nil)
    // Without Sara when the rule allows it.
    #expect(togetherNext([wednesday: [free(21, 23)], next: [free(17, 23, "sara")]])?.day == next)
}

// MARK: When it is green (#308)

private let work = [block(8, 16)]
/// Six of you: Sara busy all day, Ida until eight, and the rest at work.
private let six: [(id: String, blocks: [TogetherBlock])] = [
    ("you", work), ("jonas", work), ("sara", [block(8, 23)]), ("ida", [block(8, 20)]), ("emil", work), ("freja", work),
]

@Test func asManyMayBeMissingAsInPlanlaeg() {
    #expect((0...8).map(togetherMostWithout) == [0, 0, 0, 1, 1, 2, 2, 2, 3])
}

@Test func theRuleSaysHowManyMayBeMissing() {
    // Everyone: no time, and one missing is a hint.
    #expect(togetherDay(six, you: "you") == [free(20, 23, "sara", near: true)])
    // One may be: the hint is a time.
    #expect(togetherDay(six, you: "you", rule: TogetherRule(without: 1)) == [free(20, 23, "sara")])
    // Two may be, but one is enough for three hours: the fewest missing.
    #expect(togetherDay(six, you: "you", rule: TogetherRule(without: 2)) == [free(20, 23, "sara")])
    let later = six.map { $0.id == "ida" ? (id: "ida", blocks: [block(8, 21)]) : $0 }
    #expect(togetherDay(later, you: "you", rule: TogetherRule(without: 1)) == [free(16, 23, "sara", "ida", near: true)])
    #expect(togetherDay(later, you: "you", rule: TogetherRule(without: 2)) == [free(16, 23, "sara", "ida")])
    // Never more than Planlæg would allow, and no hint past that.
    let busy = later.map { $0.id == "emil" ? (id: "emil", blocks: [block(8, 23)]) : $0 }
    #expect(togetherDay(busy, you: "you", rule: TogetherRule(without: 9)) == [])
}

@Test func somebodyWhoMustBeThereIsNeverMissing() {
    #expect(togetherDay(six, you: "you", rule: TogetherRule(without: 1, must: ["sara"])) == [])
    #expect(togetherDay(six, you: "you", rule: TogetherRule(must: ["sara"])) == [])
    #expect(togetherDay(six, you: "you", rule: TogetherRule(without: 1, must: ["ida"])) == [free(20, 23, "sara")])
    let you = six.map { $0.id == "you" ? (id: "you", blocks: [block(8, 23)]) : $0 }
    #expect(togetherDay(you, you: "you", rule: TogetherRule(without: 2)) == [])
}

@Test func aShortTimeForEveryoneGivesWayToALongerOne() {
    // Everyone from nine, and all but Sara from four.
    let late: [(id: String, blocks: [TogetherBlock])] = [("you", work), ("jonas", work), ("sara", [block(8, 21)]), ("ida", work)]
    #expect(togetherDay(late, you: "you") == [free(21, 23)])
    #expect(togetherDay(late, you: "you", rule: TogetherRule(without: 1)) == [free(16, 23, "sara")])
    // Three hours with everyone is time enough.
    let good: [(id: String, blocks: [TogetherBlock])] = [("you", work), ("jonas", work), ("sara", [block(8, 20)]), ("ida", work)]
    #expect(togetherDay(good, you: "you", rule: TogetherRule(without: 1)) == [free(20, 23)])
}

@Test func twoTimesOnADayMayMissDifferentPeople() {
    let people: [(id: String, blocks: [TogetherBlock])] = [
        ("you", [block(12, 17)]), ("jonas", [block(8, 13)]), ("sara", [block(16, 23)]), ("ida", []),
    ]
    #expect(togetherDay(people, you: "you", rule: TogetherRule(without: 1)) == [free(8, 12, "jonas"), free(17, 23, "sara")])
    #expect(togetherDay(people, you: "you", rule: TogetherRule(without: 1), earliest: 9.25) == [free(17, 23, "sara")])
}

/// Whoever is asked about, with nobody missing it is what everyone has: the two ways of
/// working it out agree, and allowing one more never makes the first good day later.
@Test func allowingMoreNeverGivesLess() {
    var seed: UInt64 = 308
    func random(_ below: Int) -> Int {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int((seed >> 33) % UInt64(below))
    }
    for _ in 0..<300 {
        let people: [(id: String, blocks: [TogetherBlock])] = (0..<(3 + random(6))).map { n in
            let blocks = (0..<random(3)).map { _ in
                let from = 8 + Double(random(56)) / 4
                return block(from, min(23, from + 0.5 + Double(random(24)) / 4))
            }
            return (id: "p\(n)", blocks: blocks)
        }
        var good = false
        for without in 0...togetherMostWithout(people.count) {
            let day = togetherDay(people, you: "p0", rule: TogetherRule(without: without), near: false)
            #expect(!good || day.contains { $0.hours >= togetherOffered })
            good = day.contains { $0.hours >= togetherOffered }
            for time in day {
                let busy = people.filter { $0.blocks.contains { $0.from < time.to - 0.001 && $0.to > time.from + 0.001 } }
                #expect(busy.map(\.id) == time.missing, "who is said to be missing is who is busy")
                #expect(time.missing.count <= without && !time.missing.contains("p0"))
            }
        }
    }
}

@Test func theEveningGetsTheRoomInTheMonth() {
    #expect(togetherMonthScale(8) == 0)
    #expect(togetherMonthScale(23) == 1)
    #expect(togetherMonthScale(16) == 0.34)
    #expect(togetherMonthScale(3) == 0)
    #expect(togetherDayScale(15.5) == 0.5)
}

@Test func aStretchIsSaidShortly() {
    #expect(togetherShape(free(8, 23)) == .allDay)
    #expect(togetherShape(free(17, 23)) == .from)
    #expect(togetherShape(free(8, 12)) == .until)
    #expect(togetherShape(free(12, 15)) == .between)
    #expect(togetherHour(17) == "17")
    #expect(togetherHour(17.5) == "17:30")
}

@Test func planningStartsWhereTheStretchDoes() {
    let base = aiBaseSettings
    let evening = togetherPlan(wednesday, free(17, 23), zone, onto: base)
    #expect(evening.startHour == 17 && evening.durationMinutes == 180 && !evening.anyTime && !evening.multiDay)
    #expect(evening.period?.from == isoString(wednesday) && evening.period?.to == isoString(wednesday))
    // Two hours is two hours.
    #expect(togetherPlan(wednesday, free(21, 23), zone, onto: base).durationMinutes == 120)
    // A whole day starts when people meet: after work, or at noon at the weekend.
    #expect(togetherPlan(wednesday, free(8, 23), zone, onto: base).startHour == 17)
    #expect(togetherPlan(addDays(wednesday, 3, zone), free(8, 23), zone, onto: base).startHour == 12)
    #expect(togetherPlan(wednesday, free(8, 12), zone, onto: base).startHour == 8)
}

@Test func twoWithTheSameFirstNameGoByTheirLast() {
    let names = togetherNames(["Jonas Holm", "Sara Lund", "Jonas Kjeldsen", "Emil"])
    #expect(names.map(\.circle) == ["Holm", "Sara", "Kjeldse", "Emil"])
    #expect(names.map(\.said) == ["Jonas Holm", "Sara", "Jonas Kjeldsen", "Emil"])
    #expect(names.map(\.letter) == ["H", "S", "K", "E"])
    // However they are written, and with a middle name.
    #expect(togetherNames(["jonas bech holm", "JONAS Lund"]).map(\.circle) == ["Holm", "Lund"])
    // Nothing to tell them apart by: as they are.
    #expect(togetherNames(["Jonas", "Jonas Lund"]).map(\.circle) == ["Jonas", "Lund"])
}

@Test func aCircleHasRoomForAShortName() {
    #expect(togetherNames(["Christoffer Bang", "frederik.moe", "Anne-Mette Skov", "Benny"]).map(\.circle) == ["Christo", "Frederi", "Anne", "Benny"])
    #expect(togetherNames(["Anne-Mette Skov", "frederik.moe"]).map(\.said) == ["Anne-Mette", "Frederik"])
    #expect(togetherNames(["sara.lund", "Sara Holm"]).map(\.said) == ["Sara Lund", "Sara Holm"])
}

@Test func aTitleNamesOnlyAnotherYear() {
    let december = wallTime(2026, 11, 31, 23, zone)
    let january = wallTime(2027, 0, 1, 0, zone)
    #expect(monthTitle(january, now: december, .da) == "Januar 2027")
    #expect(monthTitle(january, now: january, .da) == "Januar")
    #expect(monthTitle(december, now: december, .en) == "December")
    #expect(monthTitle(december, now: january, .en) == "December 2026")
}
