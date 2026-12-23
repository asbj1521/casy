import Foundation
import Testing

@testable import CasyCore

// Replays what Vitest wrote (src/lib/parity) for every module but zone, which
// has its own: the Swift must give the TypeScript's answers. An answer's
// missing key and its null are the same thing.

enum JSONValue: Codable, Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let v = try? c.decode(Bool.self) {
            self = .bool(v)
        } else if let v = try? c.decode(Double.self) {
            self = .number(v)
        } else if let v = try? c.decode(String.self) {
            self = .string(v)
        } else if let v = try? c.decode([JSONValue].self) {
            self = .array(v)
        } else {
            self = .object(try c.decode([String: JSONValue].self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    /// Every number to 9 decimals, as the TypeScript's `roundedDeep` writes
    /// answers built with powers, whose last digit differs between engines.
    var rounded: JSONValue {
        switch self {
        case .number(let v): .number((v * 1e9).rounded() / 1e9 + 0)
        case .array(let v): .array(v.map(\.rounded))
        case .object(let v): .object(v.mapValues(\.rounded))
        default: self
        }
    }

    var withoutNulls: JSONValue {
        switch self {
        case .array(let v): .array(v.map(\.withoutNulls))
        case .object(let v): .object(v.compactMapValues { $0 == .null ? nil : $0.withoutNulls })
        default: self
        }
    }

    subscript(key: String) -> JSONValue {
        if case .object(let v) = self { return v[key] ?? .null }
        return .null
    }

    var string: String? {
        if case .string(let v) = self { return v }
        return nil
    }

    var int: Int? {
        if case .number(let v) = self { return Int(v) }
        return nil
    }

    var ms: Int64? {
        if case .number(let v) = self { return Int64(v) }
        return nil
    }

    func decoded<T: Decodable>(_ type: T.Type = T.self) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONEncoder().encode(self))
    }
}

func json<T: Encodable>(_ value: T) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(value))
}

private struct Item: Decodable {
    struct Input: Decodable {
        var fn: String
        var args: JSONValue
    }
    var name: String
    var input: Input
    var output: JSONValue
}

private func check(
    _ module: String,
    atLeast minimum: Int,
    rounded: Bool = false,
    _ run: (String, JSONValue) throws -> JSONValue
) throws {
    let url = try #require(
        Bundle.module.url(forResource: module, withExtension: "json", subdirectory: "Parity"))
    let items = try JSONDecoder().decode([Item].self, from: Data(contentsOf: url))
    #expect(items.count >= minimum)
    for item in items {
        let raw = try run(item.input.fn, item.input.args)
        let answer = rounded ? raw.rounded : raw
        #expect(answer.withoutNulls == item.output.withoutNulls, "\(item.name)")
        // PARITY_DIFF=1 prints what differs, to read beside the fixture.
        if answer.withoutNulls != item.output.withoutNulls, ProcessInfo.processInfo.environment["PARITY_DIFF"] != nil {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            print("PARITYDIFF", String(decoding: try encoder.encode(answer.withoutNulls), as: UTF8.self))
            print("PARITYWANT", String(decoding: try encoder.encode(item.output.withoutNulls), as: UTF8.self))
        }
    }
}

private func lang(_ a: JSONValue) throws -> Lang { try a["lang"].decoded() }
private func text(_ a: JSONValue, _ key: String) throws -> String {
    try #require(a[key].string)
}
private func milliseconds(_ a: JSONValue, _ key: String = "ms") throws -> Int64 {
    try #require(a[key].ms)
}
private func unknown(_ fn: String) -> JSONValue {
    Issue.record("A case for a function this test doesn't know: \(fn)")
    return .null
}

private let headlineWords = HeadlineWords(
    timeRange: { "RANGE \($0) \($1)" },
    tripTimes: { "TRIP \($0) \($1)" },
    days: { "DAYS \($0)" }
)

@Test func formatGivesTheTypeScriptAnswers() throws {
    try check("format", atLeast: 1500) { fn, a in
        switch fn {
        case "dayLabel": return try json(dayLabel(try milliseconds(a), try lang(a)))
        case "personalWords": return try json(personalWords(try a["values"].decoded()))
        case "checkPassword":
            return try json(checkPassword(try text(a, "password"), try a["personal"].decoded()))
        case "breachCount": return try json(breachCount(try text(a, "answer"), suffix: try text(a, "suffix")))
        case "monthName": return try json(monthName(try milliseconds(a), try lang(a)))
        case "monthShortName": return try json(monthShortName(try milliseconds(a), try lang(a)))
        case "weekdayName": return try json(weekdayName(try milliseconds(a), try lang(a)))
        case "weekdayShortName":
            return try json(weekdayShortName(try milliseconds(a), try lang(a)))
        case "formatMonthYear": return try json(formatMonthYear(try text(a, "iso"), try lang(a)))
        case "formatDate":
            return try json(formatDate(try text(a, "iso"), try lang(a), try text(a, "timeZone")))
        case "formatTime": return try json(formatTime(try text(a, "iso"), try text(a, "timeZone")))
        case "formatLongDate": return try json(formatLongDate(try text(a, "iso"), try lang(a)))
        case "formatDaySpan":
            return try json(formatDaySpan(try text(a, "start"), try text(a, "end"), try lang(a)))
        case "formatLongSpanLines":
            return try json(
                formatLongSpanLines(try text(a, "start"), try text(a, "end"), try lang(a)))
        case "formatLongSpan":
            return try json(formatLongSpan(try text(a, "start"), try text(a, "end"), try lang(a)))
        case "formatEventDate":
            return try json(
                formatEventDate(
                    try a["kind"].decoded(), start: try text(a, "start"), end: try text(a, "end"),
                    try lang(a)))
        case "formatHeadline":
            return try json(
                formatHeadline(
                    try a["kind"].decoded(), vacationDays: try #require(a["days"].int),
                    start: try text(a, "start"), end: try text(a, "end"), try lang(a),
                    headlineWords))
        case "formatCountdown": return try json(formatCountdown(try milliseconds(a)))
        case "formatClockMinutes":
            return try json(formatClockMinutes(try #require(a["minutes"].int)))
        case "capitalize": return try json(capitalize(try text(a, "text")))
        case "nameList": return try json(nameList(try a["names"].decoded(), try lang(a)))
        default: return unknown(fn)
        }
    }
}

@Test func holidaysGiveTheTypeScriptAnswers() throws {
    try check("holidays", atLeast: 250) { fn, a in
        switch fn {
        case "easterSunday":
            let e = easterSunday(try #require(a["year"].int))
            return .object(["month": .number(Double(e.month)), "day": .number(Double(e.day))])
        case "danishHolidays":
            return try json(danishHolidays(try #require(a["year"].int), try text(a, "timeZone")))
        case "holidayBlocks":
            return try json(holidayBlocks(try a["years"].decoded(), try text(a, "timeZone")))
        case "withHolidayBlocks":
            return try json(
                withHolidayBlocks(
                    try a["participants"].decoded(), try text(a, "timeZone"),
                    now: try milliseconds(a, "now")))
        case "onNewYearsDay":
            return try json(onNewYearsDay(try text(a, "iso"), try text(a, "timeZone")))
        default: return unknown(fn)
        }
    }
}

private let periodWords = PeriodWords(
    any: "ANY",
    one: { "ONE \($0)" },
    range: { "RANGE \($0)|\($1)" },
    day: { "DAY \($0)" },
    until: { "UNTIL \($0)" }
)

@Test func periodsGiveTheTypeScriptAnswers() throws {
    try check("period", atLeast: 300) { fn, a in
        switch fn {
        case "periodText":
            let value: Period? = a["value"] == .null ? nil : try a["value"].decoded()
            return try json(
                periodText(value, try lang(a), periodWords, now: try milliseconds(a, "now")))
        case "yourTime":
            let answer = yourTime(
                try a["kind"].decoded(), start: try text(a, "start"), end: try text(a, "end"),
                try lang(a), viewerZone: try text(a, "viewerZone"))
            return try answer.map { try json($0) } ?? .null
        default: return unknown(fn)
        }
    }
}

@Test func phoneBusyGivesTheTypeScriptAnswers() throws {
    try check("phoneBusy", atLeast: 200) { fn, a in
        switch fn {
        case "phoneWindow": return try json(phoneWindow(try milliseconds(a, "now")))
        case "busySpan":
            return try busySpan(try a["event"].decoded()).map { try json($0) } ?? .null
        case "guessOf":
            return guessOf(a["takes"].string, days: Int(try a["days"].decoded() as Double)).map { .string($0) } ?? .null
        case "phoneBusy":
            return try json(phoneBusy(try a["read"].decoded(), try a["window"].decoded()))
        default: return unknown(fn)
        }
    }
}

private func ids(_ events: [SuggestedEvent]) -> JSONValue { .array(events.map { .string($0.id) }) }

private func staged(_ list: [StagedEvent]) -> JSONValue {
    .array(
        list.map {
            .object(["stage": .string($0.stage.rawValue), "id": .string($0.event.id)])
        })
}

private func idOrNull(_ date: CandidateDate?) -> JSONValue { date.map { .string($0.id) } ?? .null }

@Test func eventsGiveTheTypeScriptAnswers() throws {
    try check("events", atLeast: 200) { fn, a in
        let now = try milliseconds(a, "now")
        switch fn {
        case "needsYourAnswer":
            return try json(needsYourAnswer(try a["event"].decoded(), now: now))
        case "vote":
            let e: SuggestedEvent = try a["event"].decoded()
            return .object([
                "upcoming": .array(upcomingDates(e, now: now).map { .string($0.id) }),
                "firstUnanswered": .number(Double(firstUnanswered(e, now: now))),
                "allAnswered": .bool(allAnswered(e, now: now)),
                "leader": idOrNull(leader(e, now: now)),
                "bestPick": idOrNull(bestPick(e, now: now)),
                "stage": .string(voteStage(e, now: now).rawValue),
                "stillToAnswer": try json(stillToAnswer(e, now: now)),
                "needsYourAnswer": .bool(needsYourAnswer(e, now: now)),
                "tallies": .array(
                    try e.candidates.map { c in
                        .object([
                            "all": try json(tally(c, e)),
                            "required": try json(tally(c, e, required: true)),
                        ])
                    }),
            ])
        case "homeVotes":
            let events: [SuggestedEvent] = try a["events"].decoded()
            let titleOf = { (e: SuggestedEvent) in "\(e.title) \(e.id)" }
            let waiting = waitingVotes(events, now: now)
            return .object([
                "waiting": ids(waiting),
                "pencils": try json(pencilItems(waiting, titleOf: titleOf, now: now)),
                "scheduled": try json(
                    scheduledItems(events, calendarItems: try a["calendarItems"].decoded(), titleOf: titleOf, now: now)),
                "newlyDecided": ids(newlyDecided(events, seen: Set(try a["seen"].decoded([String].self)), now: now)),
            ])
        case "nextTogether":
            let events: [SuggestedEvent] = try a["events"].decoded()
            return .array(
                ["p1", "p2", "p3"].map { id in
                    nextTogether(events, with: id, now: now).map { .string($0.id) } ?? .null
                })
        case "lists":
            let events: [SuggestedEvent] = try a["events"].decoded()
            let sections = sectionEvents(events, now: now)
            let groups = phoneEventGroups(events, now: now)
            return .object([
                "toSwipe": ids(sections.toSwipe),
                "voting": ids(sections.voting),
                "scheduled": ids(sections.scheduled),
                "closed": ids(sections.closed),
                "answer": staged(groups.answer),
                "coming": staged(groups.coming),
                "past": staged(groups.past),
            ])
        default: return unknown(fn)
        }
    }
}

@Test func pictureCropGivesTheTypeScriptAnswers() throws {
    try check("pictureCrop", atLeast: 500) { fn, a in
        func number(_ key: String) throws -> Double { try a[key].decoded() }
        switch fn {
        case "centredSquare":
            return try json(centredSquare(try number("width"), try number("height")))
        case "moveSquare":
            return try json(
                moveSquare(
                    try a["square"].decoded(), dx: try number("dx"), dy: try number("dy"),
                    frame: try number("frame"), width: try number("width"),
                    height: try number("height")))
        case "zoomSquare":
            return try json(
                zoomSquare(
                    try a["square"].decoded(), factor: try number("factor"), x: try number("x"),
                    y: try number("y"), frame: try number("frame"), width: try number("width"),
                    height: try number("height")))
        default: return unknown(fn)
        }
    }
}

private struct SpanAnswer: Encodable {
    var top: Double
    var height: Double
}

@Test func calendarDayGivesTheTypeScriptAnswers() throws {
    try check("calendarDay", atLeast: 300) { fn, a in
        switch fn {
        case "segmentByDay":
            return try json(
                segmentByDay(
                    try a["blocks"].decoded(), from: try milliseconds(a, "from"), to: try milliseconds(a, "to"),
                    try text(a, "timeZone")))
        case "dayKey": return try json(dayKey(try milliseconds(a), try text(a, "timeZone")))
        case "calendarColors":
            return try json(calendarColors(try a["calendars"].decoded(), own: try a["own"].decoded()))
        case "phoneCalendarIds":
            return try json(phoneCalendarIds(try a["calendars"].decoded(), connectionId: try text(a, "connectionId")))
        case "withPhoneEvents":
            return try json(
                withPhoneEvents(
                    try a["blocks"].decoded(), try a["events"].decoded(), serverIdOf: try a["serverIdOf"].decoded(),
                    from: try milliseconds(a, "from"), to: try milliseconds(a, "to")))
        case "placeSpan":
            let span = placeSpan(
                try milliseconds(a, "start"), try milliseconds(a, "end"), midnight: try milliseconds(a, "midnight"),
                try text(a, "timeZone"))
            return try json(SpanAnswer(top: span.top, height: span.height))
        case "placeBlocks":
            let together: Double? = a["together"] == .null ? nil : try a["together"].decoded()
            return try json(
                placeBlocks(
                    try a["segments"].decoded(), midnight: try milliseconds(a, "midnight"), try text(a, "timeZone"),
                    minHeight: try a["minHeight"].decoded(), together: together))
        case "tint": return try json(tint(try text(a, "rgb"), dark: try a["dark"].decoded()))
        case "shade": return try json(shade(try text(a, "rgb"), dark: try a["dark"].decoded()))
        default: return unknown(fn)
        }
    }
}

@Test func calendarsGiveTheTypeScriptAnswers() throws {
    try check("calendars", atLeast: 400) { fn, a in
        switch fn {
        case "groupCalendarsByBrand": return try json(groupCalendarsByBrand(try a["calendars"].decoded()))
        case "groupVisibility": return try json(groupVisibility(try a["group"].decoded()))
        case "ownCategories": return try json(ownCategories(try a["calendars"].decoded()))
        case "unsortedCalendars":
            return try json(unsortedCalendars(try a["calendars"].decoded(), seen: Set(try a["seen"].decoded([String].self))))
        case "tourSteps":
            return try json(tourSteps(try a["calendars"].decoded(), seen: Set(try a["seen"].decoded([String].self))))
        case "categoryLabel":
            let words = ["work": "W", "school": "S", "personal": "P", "other": "O"]
            return try json(
                categoryLabel(
                    purpose: a["purpose"].string, categoryName: a["categoryName"].string,
                    categories: { words[$0] ?? $0 }, none: "none"))
        case "choiceOf": return try json(choiceOf(try a["calendar"].decoded()))
        case "changesFrom": return try json(changesFrom(try a["calendar"].decoded(), try a["choice"].decoded()))
        case "textOn": return try json(textOn(try text(a, "rgb")))
        case "syncedAgo":
            let ago = syncedAgo(a["iso"].string, now: try milliseconds(a, "now"))
            return try json(
                ago.map { ago -> String in
                    switch ago {
                    case .justNow: "now"
                    case .minutes(let n): "m\(n)"
                    case .hours(let n): "h\(n)"
                    case .days(let n): "d\(n)"
                    }
                })
        case "looksLikeAppSpecificPassword": return try json(looksLikeAppSpecificPassword(try text(a, "value")))
        case "hearSpeech":
            let heard: [String] = try a["heard"].decoded()
            let transcript = heard.reduce(Transcript()) { hearSpeech($0, $1) }
            return try json(["done": transcript.done, "current": transcript.current, "text": transcript.text])
        case "cityName":
            return try json(cityName(try text(a, "key"), legs: try a["legs"].decoded(), try lang(a)))
        case "dayOptions": return try json(dayOptions(try a["question"].decoded(), now: try milliseconds(a, "now")))
        case "stretchShape": return try json(stretchShape(try a["prime"].decoded(), appTimeZone))
        case "primeDatePlan":
            return try json(primeDatePlan(try a["prime"].decoded(), appTimeZone, onto: try a["base"].decoded()))
        case "everyone": return try json(everyone(try a["names"].decoded(), try lang(a)))
        case "entryWhen": return try json(entryWhen(try a["entry"].decoded(), try lang(a)))
        case "holidaysInYearAhead":
            return try json(holidaysInYearAhead(try text(a, "timeZone"), now: try milliseconds(a, "now")))
        default: return unknown(fn)
        }
    }
}

@Test func monthGivesTheTypeScriptAnswers() throws {
    try check("month", atLeast: 350) { fn, a in
        switch fn {
        case "monthLayout":
            return try json(monthLayout(try #require(a["year"].int), try #require(a["month"].int), try text(a, "timeZone")))
        case "isoWeekNumber": return try json(isoWeekNumber(try milliseconds(a), try text(a, "timeZone")))
        case "layoutWeek":
            return try json(
                layoutWeek(
                    try a["items"].decoded(), days: try a["days"].decoded(), weekEnd: try milliseconds(a, "weekEnd"),
                    lanes: try #require(a["lanes"].int)))
        case "calendarItems":
            return try json(
                calendarItems(
                    try a["counted"].decoded(), names: try a["names"].decoded(), from: try milliseconds(a, "from"),
                    to: try milliseconds(a, "to"), try text(a, "timeZone"), try lang(a)))
        case "formatSegmentRange":
            let seg = DaySegment(
                calendarId: "a", start: try milliseconds(a, "start"), end: try milliseconds(a, "end"),
                allDay: a["allDay"] == .bool(true), continuesBefore: false, continuesAfter: false, details: nil)
            return try json(formatSegmentRange(seg, try text(a, "timeZone"), allDay: "Hele dagen"))
        case "formatDuration":
            return try json(formatDuration(try milliseconds(a, "start"), try milliseconds(a, "end"), hourUnit: "t"))
        default: return unknown(fn)
        }
    }
}

@Test func availabilityGivesTheTypeScriptAnswers() throws {
    try check("availability", atLeast: 500) { fn, a in
        switch fn {
        case "findMeetingSlot":
            return try json(findMeetingSlot(try a["search"].decoded()))
        case "onlyMaybe":
            return .bool(onlyMaybe(try a["conflict"].decoded()))
        case "findBestDaySpan":
            return try json(
                findBestDaySpan(
                    try a["participants"].decoded(), try #require(a["days"].int), try text(a, "searchStart"),
                    try text(a, "searchEnd"), try text(a, "timeZone")))
        case "findVacationSuggestions":
            return try json(
                findVacationSuggestions(
                    try a["participants"].decoded(), try #require(a["days"].int), try text(a, "searchStart"),
                    try text(a, "searchEnd"), try text(a, "timeZone")))
        case "findWeeklySpan":
            return try json(
                findWeeklySpan(
                    try a["participants"].decoded(), try a["shape"].decoded(), try text(a, "searchStart"),
                    try text(a, "searchEnd"), try text(a, "timeZone")))
        case "spanAvailability":
            let people: [Participant] = try a["participants"].decoded()
            let found = spanAvailability(people, try milliseconds(a, "start"), try milliseconds(a, "end"))
            return .object([
                "free": .number(Double(found.free)),
                "conditional": .number(Double(found.conditional)),
                "hard": try json(people.map { $0.busy.map(isHardBlock) }),
                "soft": try json(people.map { $0.busy.map(isSoftBlock) }),
            ])
        default:
            return unknown(fn)
        }
    }
}

private func dayList(_ label: DayListLabel) -> JSONValue {
    switch label {
    case .all: .object(["kind": .string("all")])
    case .weekdays: .object(["kind": .string("weekdays")])
    case .weekends: .object(["kind": .string("weekends")])
    case .list(let dows): .object(["kind": .string("list"), "dows": .array(dows.map { .number(Double($0)) })])
    }
}

@Test func eventSearchGivesTheTypeScriptAnswers() throws {
    let zone = "Europe/Copenhagen"
    try check("eventSearch", atLeast: 400) { fn, a in
        switch fn {
        case "findEventSlot":
            let people: [Participant] = try a["participants"].decoded()
            let search: EventSettings = try a["search"].decoded()
            let end = try text(a, "searchEnd")
            let found = findEventSlot(people, search, try text(a, "searchStart"), end, zone)
            let chosen = peopleForSearch(people, search.people)
            let count = try #require(a["count"].int)
            return .object([
                "found": try json(found),
                "people": .object([
                    "searched": try json(chosen.searched),
                    "quorum": chosen.quorum.map { .number(Double($0)) } ?? .null,
                ]),
                "title": .string(fallbackTitleId(search)),
                "later": try json(
                    found.slot.map {
                        laterSlots(people, search, afterStart: $0.start, count: count, searchEnd: end, zone)
                    } ?? []),
                "review": try json(
                    reviewAnswer(found, search, you: a["you"].string, acceptedStart: a["accepted"].string)),
            ])
        case "peopleFromChoice":
            return try json(
                peopleFromChoice(try a["members"].decoded(), try a["choice"].decoded(), meeting: a["meeting"] == .bool(true)))
        case "settings":
            let s: SchedulerSettings = try a["settings"].decoded()
            return .object([
                "search": try json(settingsToSearch(s)),
                "flex": flexOf(s).map { .number(Double($0)) } ?? .null,
                "days": dayList(describeDays(s.dows)),
            ])
        case "period":
            let p: Period? = try? a["period"].decoded()
            let window = periodWindow(p, today: "2026-10-07T08:00:00.000Z", limitEnd: monthIso(12), zone)
            return .object([
                "picked": try json(pickPeriodMonth(p, try text(a, "month"), zone)),
                "window": .object(["start": .string(window.start), "end": .string(window.end)]),
                "bounds": p.map { b in
                    let bounds = periodBounds(b, zone)
                    return .object(["from": .number(Double(bounds.from)), "to": .number(Double(bounds.to))])
                } ?? .null,
            ])
        case "flex":
            let around = flexAround(try a["window"].decoded())
            return .object([
                "around": .object(["startHour": .number(around.startHour), "startWindow": try json(around.startWindow)]),
                "own": try json(flexWindow(Double(try #require(a["hour"].int)), try #require(a["flex"].int))),
            ])
        case "daysUntil":
            return .number(Double(daysUntil(try text(a, "day"), try text(a, "today"))))
        case "answer":
            let bigOn = a["bigOn"].int
            return try json(
                findAnswer(
                    try a["participants"].decoded(), try a["search"].decoded(), from: a["from"].string,
                    day: a["day"] == .bool(true), windowStart: try text(a, "windowStart"),
                    windowEnd: try text(a, "windowEnd"), now: try milliseconds(a, "now"), zone,
                    isBig: { slot in
                        bigOn.map { localDay(slot.start) == $0 } ?? false
                    }))
        default:
            return unknown(fn)
        }
    }
}

private func monthIso(_ n: Int) -> String {
    isoString(startOfMonth(parseInstant("2026-10-07T08:00:00.000Z")!, "Europe/Copenhagen", n))
}

private struct DateRange: Decodable {
    var start: String
    var end: String
}

@Test func comfortGivesTheTypeScriptAnswers() throws {
    let zone = "Europe/Copenhagen"
    let now = parseInstant("2026-10-07T08:00:00.000Z")!
    try check("comfort", atLeast: 250) { fn, a in
        let profile: EventImpact? = try? a["profile"].decoded()
        switch fn {
        case "comfort":
            let settings: EventSettings = try a["settings"].decoded()
            let rate = comfortRater(
                participants: try a["participants"].decoded(), settings: settings, profile: profile, timeZone: zone,
                now: now)
            let dates: [DateRange] = try a["dates"].decoded()
            let scores: [Double?] = try a["scores"].decoded()
            return .array(
                try dates.enumerated().map { k, d in
                    .object([
                        "comfort": try json(rate(d.start, d.end, scores[k])),
                        "impact": try json(impactOn(profile, start: d.start, end: d.end, settings, zone)),
                    ])
                })
        case "day":
            let day = try milliseconds(a, "day")
            let date: DateRange = try a["date"].decoded()
            let settings = EventSettings(kind: .single, durationMinutes: 180, startHour: 18)
            let rate = comfortRater(participants: [], settings: settings, profile: profile, timeZone: zone, now: now)
            return .object([
                "sunset": .number(Double(sunset(day, zone) / 60_000)),
                "comfort": try json(rate(date.start, date.end, nil)),
            ])
        default:
            return unknown(fn)
        }
    }
}

@Test func candidatesGiveTheTypeScriptAnswers() throws {
    let zone = "Europe/Copenhagen"
    let now = parseInstant("2026-12-07T08:00:00.000Z")!
    try check("candidates", atLeast: 100) { fn, a in
        guard fn == "candidates" else { return unknown(fn) }
        let participants: [Participant] = try a["participants"].decoded()
        let searches: [EventSettings] = try a["searches"].decoded()
        let options = CandidateOptions(
            first: try a["first"].decoded(), end: try text(a, "end"), count: try #require(a["count"].int),
            scores: try a["scores"].decoded(), profile: try? a["profile"].decoded(), now: now,
            priority: try text(a, "priority"), everyTime: a["everyTime"] == .bool(true))
        let pool = findPoolAcross(participants, searches, options, zone)
        let ranked = rankFromPool(pool, participants, searches[0], options, zone)
        return .object([
            "pool": .array(ranked.pool.map { .string($0.slot.start) }),
            "chosen": .array(ranked.chosen.map { .string($0.slot.start) }),
            "byPick": .array(ranked.byPick.map { .string($0.slot.start) }),
            "costs": .array(ranked.comfort.map { .number($0.cost) }),
        ])
    }
}

@Test func widenGivesTheTypeScriptAnswers() throws {
    let zone = "Europe/Copenhagen"
    let now = parseInstant("2026-10-07T08:00:00.000Z")!
    try check("widen", atLeast: 100) { fn, a in
        switch fn {
        case "widen":
            let input = WidenInput(
                participants: try a["participants"].decoded(), settings: try a["settings"].decoded(),
                members: try a["members"].decoded(), choice: try a["choice"].decoded(),
                today: isoString(startOfDay(now, zone)), limitEnd: monthIso(12), timeZone: zone, now: now)
            return .object([
                "options": try json(widenOptions(input)),
                "counts": try json(firstDateByCount(input, others: try a["others"].decoded())),
            ])
        case "counts":
            return .object([
                "lowest": .number(Double(lowestCount(try #require(a["of"].int), a["atLeast"].int))),
                "sooner": .number(Double(daysSooner(try text(a, "first"), than: try text(a, "than"), zone))),
            ])
        case "planFromVote":
            return try json(
                planFromVote(
                    try a["settings"].decoded(), invited: try a["invited"].decoded(), group: try a["group"].decoded(),
                    onto: try a["base"].decoded()))
        case "withAnswers":
            return try json(withAnswers(try a["participants"].decoded(), try a["dates"].decoded()))
        default:
            return unknown(fn)
        }
    }
}

@Test func monthAvailabilityGivesTheTypeScriptAnswers() throws {
    try check("monthAvailability", atLeast: 60) { fn, a in
        guard fn == "month" else { return unknown(fn) }
        return try json(
            monthAvailability(
                try a["participants"].decoded(), try a["search"].decoded(), year: try #require(a["year"].int),
                month: try #require(a["month"].int), timeZone: "Europe/Copenhagen",
                todayMs: parseInstant("2026-10-07T08:00:00.000Z")!, windowEndMs: try milliseconds(a, "windowEndMs")))
    }
}

@Test func shortcutsGiveTheTypeScriptAnswers() throws {
    try check("shortcuts", atLeast: 150) { fn, a in
        switch fn {
        case "shortcut":
            let settings: SchedulerSettings = try a["settings"].decoded()
            let times: [ShortcutTime] = try a["times"].decoded()
            let extras = EventExtras(place: "Hos Jonas", answerDays: a["answerDays"].int)
            let raw = try JSONEncoder().encode(a["raw"])
            return .object([
                "read": try json(readShortcutPlan(raw, base: try a["base"].decoded())),
                "labels": .array(times.map { .string(shortcutTimeLabel($0, allDay: "Hele dagen")) }),
                "plan": try json(shortcutPlan(settings, extras, times: times)),
            ])
        case "steps":
            var s = AnswerSteps.restart(a["start"].string)
            let moves: [String] = try a["moves"].decoded()
            for move in moves {
                let parts = move.split(separator: " ").map(String.init)
                switch parts[0] {
                case "jump": s = s.jump(parts[1])
                case "day": s = s.jump(parts[1], day: true)
                case "forward": s = s.forward(parts[1])
                case "back": s = s.back()
                default: s = s.accept(parts[1])
                }
            }
            return .object(["state": try json(s), "current": try json(s.current)])
        default:
            return unknown(fn)
        }
    }
}

@Test func aiPlanGivesTheTypeScriptAnswers() throws {
    let zone = "Europe/Copenhagen"
    try check("aiPlan", atLeast: 200) { fn, a in
        switch fn {
        case "apply":
            let applied = applyPlan(try a["settings"].decoded(), try a["plan"].decoded(), zone)
            return .object(["applied": try json(applied), "back": try json(toPlanSettings(applied, zone))])
        case "plan":
            let plan: AiPlan = try a["plan"].decoded()
            let names = mentionedNames(plan)
            let matches = matchNames(names, try a["members"].decoded())
            let resolved = Dictionary(
                matches.filter { $0.candidates.count == 1 }.map { ($0.written, $0.candidates[0]) },
                uniquingKeysWith: { a, _ in a })
            return .object([
                "names": try json(names),
                "matches": try json(matches),
                "people": try json(applyPeople(try a["choice"].decoded(), plan, resolved: resolved)),
                "guessedFirst": try json(guessedFields(plan, first: true)),
                "guessedLater": try json(guessedFields(plan, first: false)),
                "stated": try json(statedFields(plan.settings, assumed: plan.assumed)),
            ])
        default:
            return unknown(fn)
        }
    }
}

@Test func edgeWarningsGiveTheTypeScriptAnswers() throws {
    let zone = "Europe/Copenhagen"
    let backToBack = BackToBackWords(you: "YOU", oneYou: "B2B-YOU", one: { "B2B-ONE \($0)" }, many: { "B2B-MANY \($0)" })
    let early = EarlyMorningWords(
        you: "YOU", oneYou: { "EARLY-YOU \($0)" }, one: { "EARLY-ONE \($0) \($1)" }, many: { "EARLY-MANY \($0)" })
    let clash = ClashWords(
        and: "AND", when: { "WHEN\($0)" }, nightBefore: { "NIGHT \($0) \($1) \($2)" }, prepDayBefore: { "PREPDAY \($0) \($1)" },
        prep: { "PREP \($0) \($1)" }, recovery: { "RECOVER \($0) \($1)" },
        kinds: ["exam": "EXAM", "deadline": "DEADLINE", "flight": "FLIGHT", "wedding": "WEDDING"],
        avoid: ["lateNight": "LATE", "alcohol": "DRINK", "travel": "TRAVEL", "exercise": "SPORT"])
    try check("earlyMorning", atLeast: 150) { fn, a in
        switch fn {
        case "edge":
            let slot: DateRange = try a["slot"].decoded()
            return try json(
                edgeWarnings(
                    try a["participants"].decoded(), start: slot.start, end: slot.end, zone, you: a["you"].string,
                    try lang(a), backToBack: backToBack, earlyMorning: early, newYearsDay: "NEW-YEAR"))
        case "clashes":
            let clashes = importantClashes(try a["impact"].decoded(), try a["mine"].decoded(), zone)
            return .object([
                "clashes": try json(clashes),
                "sentences": .array(clashes.map { .string(clashSentence($0, clash)) }),
            ])
        default:
            return unknown(fn)
        }
    }
}

/// The UTC day of month of an ISO instant, as the cases' `bigOn` reads it.
private func localDay(_ iso: String) -> Int {
    Calendar(identifier: .gregorian).dateComponents(in: TimeZone(identifier: "UTC")!, from: Date(timeIntervalSince1970: Double(parseInstant(iso) ?? 0) / 1000)).day ?? 0
}

@Test func paperPileGivesTheTypeScriptAnswers() throws {
    let zone = "Europe/Copenhagen"
    let now = parseInstant("2026-10-07T08:00:00.000Z")!
    let words = ComfortWords(
        you: "Du", tightBefore: { "\($0) før" }, tightAfter: { "\($0) efter" }, squeezed: { "\($0) klemt" },
        earlyAfterLate: { "\($0) tidligt" }, schoolNight: "skole", afterDark: "mørke", familyDay: "familie",
        longWeekend: "lang weekend", soon: "snart", farAhead: "langt ude")
    try check("paperPile", atLeast: 300, rounded: true) { fn, a in
        switch fn {
        case "pile":
            let window: DateRange = try a["window"].decoded()
            return try json(
                buildPile(
                    try a["participants"].decoded(), try a["search"].decoded(), you: a["you"].string,
                    year: try #require(a["year"].int), month: try #require(a["month"].int), timeZone: zone,
                    todayMs: now, windowEndMs: parseInstant(window.end)!, window: (window.start, window.end)))
        case "month":
            let m = candidateMonth(try a["starts"].decoded(), fallback: try text(a, "fallback"), zone)
            return .object(["year": .number(Double(m.year)), "month": .number(Double(m.month))])
        case "timeline":
            return try json(
                pileTimeline(
                    try #require(a["others"].int), dates: try #require(a["dates"].int),
                    start: try a["start"].decoded()))
        case "checks":
            return try json(checkTimes(try #require(a["dates"].int)))
        case "layer":
            let others = try #require(a["others"].int)
            let tilt = sheetTilt(others)
            let landed: [Int] = try a["landed"].decoded()
            return .object([
                "alpha": .number(layerAlpha(others)),
                "tilt": .object(["rotate": .number(tilt.rotate), "x": .number(tilt.x), "y": .number(tilt.y)]),
                "jostle": .array(
                    landed.enumerated().map { k, n in
                        let j = jostle(k, n)
                        return .object(["x": .number(j.x), "rotate": .number(j.rotate)])
                    }),
            ])
        case "rank":
            let facts: [RankedFacts] = try a["facts"].decoded()
            let ranked = rankOrder(facts, priority: try text(a, "priority"))
            let live = liveOrder(ranked, checked: try #require(a["checked"].int), offered: facts.map { $0.pickedAt != nil })
            return .object(["ranked": try json(ranked), "live": try json(live)])
        case "comfortNotes":
            let warnings: [EdgeWarning]? = try? a["warnings"].decoded()
            return try json(
                comfortNotes(
                    try a["penalties"].decoded(), nameOf: { "Navn \($0)" }, you: a["youId"].string, .da, words,
                    warnings: warnings))
        default:
            return unknown(fn)
        }
    }
}

@Test func appLinksGiveTheTypeScriptAnswers() throws {
    try check("appLinks", atLeast: 40) { fn, a in
        switch fn {
        case "path": return try json(appLinkPath(try text(a, "url")))
        case "text": return try json(inviteInText(try text(a, "text")))
        default: return unknown(fn)
        }
    }
}

@Test func appVersionGivesTheTypeScriptAnswers() throws {
    try check("appVersion", atLeast: 20) { fn, a in
        switch fn {
        case "parse": return try json(parseVersion(try text(a, "version")))
        case "outdated": return try json(isOutdated(try text(a, "current"), a["minimum"].string))
        default: return unknown(fn)
        }
    }
}

@Test func eventLabelsGiveTheTypeScriptAnswers() throws {
    try check("eventLabels", atLeast: 400) { fn, a in
        switch fn {
        case "hash": return try json(labelHash(try text(a, "text")))
        case "normalise": return try json(normaliseTitle(try text(a, "title")))
        case "labelKey": return try json(labelKey(try text(a, "calendarId"), try text(a, "title")))
        case "clockMinute": return try json(clockMinute(try milliseconds(a, "ms")))
        case "labelCandidates":
            return try json(
                labelCandidates(try a["events"].decoded(), try a["names"].decoded(), now: try milliseconds(a, "now")))
        case "batchesToLabel":
            return try json(
                batchesToLabel(try a["candidates"].decoded(), try a["book"].decoded(), asked: Set(try a["asked"].decoded() as [String])))
        case "presentKeys":
            return try json(presentKeys(try a["events"].decoded()).sorted())
        case "tidyBook":
            let tidied = tidyBook(try a["book"].decoded(), present: Set(try a["present"].decoded() as [String]), try a["candidates"].decoded())
            return try tidied.map { try json($0) } ?? .string("same")
        case "updateBook":
            let added: [AddedLabel] = try a["added"].decoded()
            let present: [String]? = try a["present"].decoded()
            return try json(updateBook(try a["book"].decoded(), added.map { ($0.key, $0.label) }, present: present.map(Set.init)))
        case "markCalendarStale":
            let marked = markCalendarStale(try a["book"].decoded(), try text(a, "calendarId"))
            return .object(["book": try json(marked.book), "keys": try json(marked.keys.sorted())])
        case "labelledEvents":
            return try json(labelledEvents(try a["events"].decoded(), try a["book"].decoded()))
        case "dayFacts":
            return try json(dayFactsOf(try a["events"].decoded(), now: try milliseconds(a, "now")))
        case "addCorrection":
            return try json(addCorrection(try a["corrections"].decoded(), try a["correction"].decoded()))
        case "correctionsToSend":
            return try json(correctionsToSend(try a["corrections"].decoded()))
        default: return unknown(fn)
        }
    }
}

private struct AddedLabel: Decodable {
    var key: String
    var label: StoredLabel
}

@Test func autoCategorizeGivesTheTypeScriptAnswers() throws {
    try check("autoCategorize", atLeast: 150) { fn, a in
        switch fn {
        case "uncategorised": return try json(uncategorised(try a["connections"].decoded()))
        case "phoneSourceIds":
            return try json(phoneSourceIds(try a["connections"].decoded(), try text(a, "connectionId")))
        case "sampleTitles":
            return try json(
                sampleTitles(
                    try a["events"].decoded(), try a["serverIdOf"].decoded(),
                    wanted: Set(try a["wanted"].decoded() as [String]), now: try milliseconds(a, "now")))
        case "accountKindsFor":
            let info: [CalendarKind] = try a["info"].decoded()
            return try json(
                accountKindsFor(
                    info.map { ($0.id, $0.accountKind) }, try a["serverIdOf"].decoded(),
                    pending: Set(try a["pending"].decoded() as [String])))
        default: return unknown(fn)
        }
    }
}

private struct CalendarKind: Decodable {
    var id: String
    var accountKind: String
}

@Test func tripLegBookGivesTheTypeScriptAnswers() throws {
    try check("tripLegBook", atLeast: 150) { fn, a in
        switch fn {
        case "legKey":
            return try json(legKey(try text(a, "calendarId"), try text(a, "title"), try text(a, "location")))
        case "travelCandidates":
            return try json(
                travelCandidates(
                    try a["events"].decoded(), try a["labels"].decoded(), try a["names"].decoded(),
                    now: try milliseconds(a, "now")))
        case "legBatches":
            return try json(
                legBatches(try a["candidates"].decoded(), try a["book"].decoded(), asked: Set(try a["asked"].decoded() as [String])))
        case "presentLegKeys":
            return try json(presentLegKeys(try a["events"].decoded(), try a["labels"].decoded()).sorted())
        case "tidyLegBook":
            let tidy = tidyLegBook(try a["book"].decoded(), present: Set(try a["present"].decoded() as [String]))
            return try tidy.map { try json($0) } ?? .string("same")
        default: return unknown(fn)
        }
    }
}

@Test func primeDatesGiveTheTypeScriptAnswers() throws {
    try check("primeDates", atLeast: 90) { fn, a in
        switch fn {
        case "primeCandidates":
            return try json(primeCandidates(try a["group"].decoded(), now: try milliseconds(a, "now"), "Europe/Copenhagen")).rounded
        case "pickPrimeDates":
            let raw: [String: [String: Double]] = try a["scores"].decoded()
            let scores = raw.mapValues { Dictionary(uniqueKeysWithValues: $0.map { (Int64($0.key)!, $0.value) }) }
            return try json(pickPrimeDates(try a["candidates"].decoded(), scores: scores)).rounded
        default: return unknown(fn)
        }
    }
}

@Test func tripsGiveTheTypeScriptAnswers() throws {
    let words = TripBarWords(pending: { "P:\($0)" }, accepted: { "A:\($0)" }, back: { "R:\($0)" }, outbound: { "O:\($0)" })
    try check("trips", atLeast: 700) { fn, a in
        switch fn {
        case "cityKey":
            return .string(cityKey(try text(a, "name")))
        case "homeOf":
            return homeOf(try a["legs"].decoded(), try a["answers"].decoded()).map { .string($0) } ?? .null
        case "detectTrips":
            return try json(
                detectTrips(
                    try a["legs"].decoded(), try a["answers"].decoded(), now: try milliseconds(a, "now"),
                    inCalendar: try a["inCalendar"].decoded()))
        case "tripMarks":
            let lang: Lang = try text(a, "lang") == "en" ? .en : .da
            return try json(tripMarks(try a["detected"].decoded(), lang))
        case "tripBars":
            let step: Int = try a["step"].decoded()
            return try json(tripBars(try a["marks"].decoded(), words, step: step))
        case "withoutTripsInCalendar":
            let items: [ItemSpan] = try a["items"].decoded()
            let monthItems = items.map { MonthItem(calendarId: $0.calendarId, start: $0.start, end: $0.end, label: "") }
            return try json(withoutTripsInCalendar(try a["marks"].decoded(), items: monthItems))
        case "markOn":
            return markOn(try a["marks"].decoded(), day: try milliseconds(a, "day")).map { .string($0.id) } ?? .null
        case "revealDay":
            return revealDay(try a["marks"].decoded()).map { .number(Double($0)) } ?? .null
        case "phoneLegs":
            return try json(
                phoneLegs(
                    try a["events"].decoded(), try a["labels"].decoded(), try a["book"].decoded(), try a["names"].decoded(),
                    try a["answers"].decoded()))
        case "casyTripSpans":
            return try json(casyTripSpans(try a["events"].decoded()))
        default: return unknown(fn)
        }
    }
}

private struct ItemSpan: Decodable {
    var calendarId: String
    var start: Int64
    var end: Int64
}
