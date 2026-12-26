// Everyone's calendars on top of yours (#288): the month where each day is a
// small timeline, its hours taken by whoever is busy and what is left free for
// everyone. Only the app has it, so there is no TypeScript beside it.
//
// Hours are the clock's in the zone given (8 to 23), as numbers: 17.5 is half
// past five. No clock changes between 8 and 23, so an hour is always an hour.

import Foundation

/// The hours a day shows: from breakfast to late in the evening.
public let togetherFrom = 8.0
public let togetherTo = 23.0
/// The shortest time together worth showing.
public let togetherLeast = 2.0
/// How long one that only one person misses must be, and how many there must be of you.
public let togetherNearLeast = 3.0
public let togetherNearPeople = 4
/// What is offered to plan by itself: time enough for an ordinary get-together.
public let togetherOffered = 3.0

/// Hours of a day somebody is busy, cut to the ones shown.
public struct TogetherBlock: Sendable, Equatable, Hashable {
    public var from: Double
    public var to: Double

    public init(from: Double, to: Double) {
        self.from = from
        self.to = to
    }
}

/// A stretch of a day everyone is free, or everyone but `missing`.
public struct TogetherFree: Sendable, Equatable, Hashable {
    public var from: Double
    public var to: Double
    /// Who can't, in the order of the people asked about.
    public var missing: [String]
    /// One more is missing than the rule allows: a hint, never a time to plan.
    public var near: Bool

    public init(from: Double, to: Double, missing: [String] = [], near: Bool = false) {
        self.from = from
        self.to = to
        self.missing = missing
        self.near = near
    }

    public var hours: Double { to - from }
}

/// When a time is green (#308): how many of you may be missing, never yourself, and who may not.
/// Kept as how many are missing, not how many can, so it still fits when somebody joins.
public struct TogetherRule: Codable, Sendable, Equatable {
    public var without: Int
    public var must: [String]

    public init(without: Int = 0, must: [String] = []) {
        self.without = without
        self.must = must
    }
}

/// The most who may be missing among `count` people: as Planlæg's "Hvor mange skal kunne".
public func togetherMostWithout(_ count: Int) -> Int {
    count > minCount ? count - lowestCount(count) : 0
}

/// One person's busy hours, by the local midnight of each day they are busy on:
/// overlapping ones as one, days they are free on left out.
public func togetherBlocks(
    _ busy: [(start: Int64, end: Int64)], from first: Int64, days: Int, _ timeZone: String
) -> [Int64: [TogetherBlock]] {
    guard days > 0 else { return [:] }
    let spans = busy.filter { $0.end > $0.start }.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
    var out: [Int64: [TogetherBlock]] = [:]
    // A long block (a trip, a rule's quiet week) reaches days ahead, so the first one that
    // may still matter is kept rather than each day's search starting over.
    var open: [(start: Int64, end: Int64)] = []
    var next = 0
    for n in 0..<days {
        let day = addDays(first, n, timeZone)
        let opens = atHour(day, togetherFrom, timeZone)
        let closes = atHour(day, togetherTo, timeZone)
        while next < spans.count, spans[next].start < closes {
            open.append(spans[next])
            next += 1
        }
        open.removeAll { $0.end <= opens }
        var blocks: [TogetherBlock] = []
        for s in open {
            let from = togetherFrom + Double(max(s.start, opens) - opens) / 3_600_000
            let to = togetherFrom + Double(min(s.end, closes) - opens) / 3_600_000
            guard to > from else { continue }
            if let last = blocks.last, from <= last.to {
                blocks[blocks.count - 1].to = max(last.to, to)
            } else {
                blocks.append(TogetherBlock(from: from, to: to))
            }
        }
        if !blocks.isEmpty { out[day] = blocks }
    }
    return out
}

/// The stretches of a day nobody is busy, two hours or more. They start and end on a
/// half hour, as a plan would: free from 16:10 is free from 16:30. `earliest` is the hour
/// it is now, on the day that is today.
public func togetherFree(_ blocks: [[TogetherBlock]], earliest: Double = togetherFrom) -> [TogetherFree] {
    func up(_ h: Double) -> Double { (h * 2 - 0.000_1).rounded(.up) / 2 }
    func down(_ h: Double) -> Double { (h * 2 + 0.000_1).rounded(.down) / 2 }
    var out: [TogetherFree] = []
    var at = max(togetherFrom, earliest)
    func close(_ end: Double) {
        let from = up(at)
        let to = down(end)
        if to - from >= togetherLeast { out.append(TogetherFree(from: from, to: to)) }
    }
    for b in blocks.flatMap({ $0 }).sorted(by: { ($0.from, $0.to) < ($1.from, $1.to) }) {
        if b.from > at { close(b.from) }
        at = max(at, b.to)
    }
    if at < togetherTo { close(togetherTo) }
    return out
}

/// The longest runs of a day that at most `without` of these people miss, three hours or more,
/// `never` those in it; on half hours as `togetherFree`, those that lie over a longer one left out.
private func togetherRuns(
    _ people: [(id: String, blocks: [TogetherBlock])], without: Int, never: Set<String>, earliest: Double
) -> [TogetherFree] {
    // Who is busy in each half hour, by their place in `people`; nil where somebody needed is.
    let slots: [[Int]?] = (0..<Int((togetherTo - togetherFrom) * 2)).map { n in
        let from = togetherFrom + Double(n) / 2
        guard from >= earliest - 0.000_05 else { return nil }
        var out: [Int] = []
        for (k, one) in people.enumerated()
        where one.blocks.contains(where: { $0.from < from + 0.5 - 0.000_05 && $0.to > from + 0.000_05 }) {
            if never.contains(one.id) { return nil }
            out.append(k)
        }
        return out
    }
    var runs: [TogetherFree] = []
    var times = [Int](repeating: 0, count: people.count)
    var missing = 0
    var left = 0
    func close(_ right: Int) {
        guard Double(right - left) / 2 >= togetherNearLeast else { return }
        runs.append(
            TogetherFree(
                from: togetherFrom + Double(left) / 2, to: togetherFrom + Double(right) / 2,
                missing: people.indices.filter { times[$0] > 0 }.map { people[$0].id }))
    }
    func drop() {
        for k in slots[left] ?? [] {
            times[k] -= 1
            if times[k] == 0 { missing -= 1 }
        }
        left += 1
    }
    for (right, slot) in slots.enumerated() {
        let more = slot.map { $0.filter { times[$0] == 0 }.count }
        // As far as it goes before this half hour takes one too many.
        if more.map({ missing + $0 > without }) ?? true { close(right) }
        guard let slot else {
            while left < right { drop() }
            left = right + 1
            continue
        }
        for k in slot {
            times[k] += 1
            if times[k] == 1 { missing += 1 }
        }
        while missing > without { drop() }
    }
    close(slots.count)
    var out: [TogetherFree] = []
    for run in runs.sorted(by: { ($1.hours, $0.from) < ($0.hours, $1.from) })
    where !out.contains(where: { $0.from < run.to && run.from < $0.to }) { out.append(run) }
    return out.sorted { $0.from < $1.from }
}

/// A day for these people (`you` never the one missing), as the rule has it: the fewest missing
/// that gives time enough for an ordinary get-together, else whatever time everyone has. With no
/// time at all and four of you or more, the longest stretch only one more misses (`near`).
public func togetherDay(
    _ people: [(id: String, blocks: [TogetherBlock])], you: String?, rule: TogetherRule = TogetherRule(),
    earliest: Double = togetherFrom, near: Bool = true
) -> [TogetherFree] {
    let all = togetherFree(people.map(\.blocks), earliest: earliest)
    let most = togetherMostWithout(people.count)
    let without = min(rule.without, most)
    if without == 0, !all.isEmpty { return all }
    if all.contains(where: { $0.hours >= togetherOffered }) { return all }
    let never = Set(rule.must + (you.map { [$0] } ?? []))
    func runs(_ n: Int) -> [TogetherFree] { togetherRuns(people, without: n, never: never, earliest: earliest) }
    for n in 0..<without {
        let some = runs(n + 1)
        if !some.isEmpty { return some }
    }
    if !all.isEmpty { return all }
    guard near, people.count >= togetherNearPeople, without < most else { return [] }
    return runs(without + 1).max { ($0.hours, $1.from) < ($1.hours, $0.from) }.map {
        [TogetherFree(from: $0.from, to: $0.to, missing: $0.missing, near: true)]
    } ?? []
}

/// An event already agreed on, on one of the days it touches (#337).
public struct TogetherEvent: Sendable, Equatable, Identifiable {
    public var event: String
    public var title: String
    public var start: Int64
    public var end: Int64
    /// Its hours of this day, cut to the ones shown.
    public var from: Double
    public var to: Double
    /// Everyone going.
    public var who: Set<String>

    public var id: String { "\(event)/\(start)" }
    public var block: TogetherBlock { TogetherBlock(from: from, to: to) }
}

/// The agreed events still to come of the people looked at, by day: those of a group that is
/// exactly them (`groups`), and those all of them are going to. Not one you said no to.
public func togetherEvents(
    _ events: [SuggestedEvent], groups: Set<String>, people: Set<String>, now: Int64, _ timeZone: String,
    titleOf: (SuggestedEvent) -> String
) -> [Int64: [TogetherEvent]] {
    guard !people.isEmpty else { return [:] }
    var out: [Int64: [TogetherEvent]] = [:]
    for e in sectionEvents(expandSeries(events, now: now, timeZone), now: now).scheduled {
        guard let date = e.currentDate, let start = parseInstant(date.start), let end = parseInstant(date.end), end > start,
            e.invitees.allSatisfy({ !$0.isYou || isGoing($0, to: e) })
        else { continue }
        let who = Set(e.invitees.filter { isGoing($0, to: e) }.map(\.profileId))
        guard groups.contains(e.group.id) || people.isSubset(of: who) else { continue }
        let first = startOfDay(start, timeZone)
        var day = first
        while day < end {
            let opens = atHour(day, togetherFrom, timeZone)
            let hour = { (ms: Int64) in min(togetherTo, max(togetherFrom, togetherFrom + Double(ms - opens) / 3_600_000)) }
            var (from, to) = (hour(start), hour(end))
            // All of it before or after the hours shown: at their edge, on the day it begins.
            if to <= from, day == first { (from, to) = from >= togetherTo ? (togetherTo - 0.5, togetherTo) : (from, from + 0.5) }
            if to > from {
                out[day, default: []].append(
                    TogetherEvent(event: e.id, title: titleOf(e), start: start, end: end, from: from, to: to, who: who))
            }
            day = addDays(day, 1, timeZone)
        }
    }
    return out
}

/// The hour it is now on a day: nothing before it can be planned. The day's end for a day gone.
public func togetherEarliest(_ day: Int64, now: Int64, _ timeZone: String) -> Double {
    let opens = atHour(day, togetherFrom, timeZone)
    if now <= opens { return togetherFrom }
    return min(togetherTo, togetherFrom + Double(now - opens) / 3_600_000)
}

/// The first of these days, in order, with a time the rule allows and room in it for an ordinary
/// get-together, else the first with any at all.
public func togetherNext(
    _ days: some Sequence<Int64>, free: (Int64) -> [TogetherFree]
) -> (day: Int64, free: TogetherFree)? {
    var short: (Int64, TogetherFree)?
    for day in days {
        for one in free(day) where !one.near {
            if one.hours >= togetherOffered { return (day, one) }
            if short == nil { short = (day, one) }
        }
    }
    return short
}

/// How far down a day in the month an hour is, 0 to 1. The evening gets the room, as it is
/// when friends meet: 8 to 16 is the top third, 16 to 23 the rest.
public func togetherMonthScale(_ hour: Double) -> Double {
    let h = min(togetherTo, max(togetherFrom, hour))
    return h < 16 ? (h - togetherFrom) / 8 * 0.34 : 0.34 + (h - 16) / 7 * 0.66
}

/// How far down one day up close an hour is, 0 to 1: every hour as tall as the next.
public func togetherDayScale(_ hour: Double) -> Double {
    (min(togetherTo, max(togetherFrom, hour)) - togetherFrom) / (togetherTo - togetherFrom)
}

/// How a stretch is said: the whole day, from an hour on, until one, or between two.
public enum TogetherShape: Sendable, Equatable { case allDay, from, until, between }

public func togetherShape(_ free: TogetherFree) -> TogetherShape {
    switch (free.from <= togetherFrom, free.to >= togetherTo) {
    case (true, true): .allDay
    case (false, true): .from
    case (true, false): .until
    case (false, false): .between
    }
}

/// An hour as short as it can be said in a small day: "17", "17:30".
public func togetherHour(_ hour: Double) -> String {
    let minutes = Int((hour * 60).rounded())
    return minutes % 60 == 0 ? "\(minutes / 60)" : "\(minutes / 60):" + (minutes % 60 < 10 ? "0" : "") + "\(minutes % 60)"
}

/// How somebody is named on the page: in their circle, in a sentence, and by one letter.
public struct TogetherName: Equatable, Sendable {
    /// What a circle has room for: the name's first seven letters.
    public var circle: String
    /// "Jonas", or "Jonas Holm" when there is another Jonas.
    public var said: String
    public var letter: String

    public init(circle: String, said: String, letter: String) {
        self.circle = circle
        self.said = said
        self.letter = letter
    }
}

/// The names of everyone who can be on the page, each told from the others: by first name,
/// and where two share it, by last name. In the order given.
public func togetherNames(_ names: [String]) -> [TogetherName] {
    let words = names.map { name in name.split { " ._-".contains($0) }.map(String.init) }
    let firsts = words.map { fold($0.first ?? "") }
    let shared = Set(firsts.filter { first in firsts.filter { $0 == first }.count > 1 })
    return zip(names, zip(words, firsts)).map { name, parts in
        let (words, first) = parts
        guard let own = words.first else { return TogetherName(circle: name, said: name, letter: "") }
        let last = words.count > 1 && shared.contains(first) ? words.last : nil
        let word = last ?? own
        // A name that is still the start of an email address ("sara.lund") is said as a name too;
        // a double one ("Anne-Mette") stays whole.
        let whole = capitalize(name.split { " ._".contains($0) }.first.map(String.init) ?? own)
        return TogetherName(
            circle: capitalize(String(word.prefix(7))),
            said: last.map { "\(whole) \(capitalize($0))" } ?? whole,
            letter: word.prefix(1).uppercased())
    }
}

private func fold(_ word: String) -> String {
    word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
}
