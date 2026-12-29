import CasyCore
import CasyUI
import Foundation

/// The widget's face (#345) as the place in the app it is a small copy of: an event is its day,
/// or its week when it goes on for several; an answer owed is the vote's card; nothing is the month.
extension GlanceCard {
    init(_ face: CasyCore.GlanceFace, of glance: Glance?, now: Int64, _ lang: Lang) {
        let drawn = Drawn(glance: glance, now: now, lang: lang)
        switch face {
        case .event(let event) where event.kind == .vacation || glanceSpans(event): self = .trip(drawn.trip(event))
        case .event(let event): self = .day(drawn.day(event))
        case .ask(let ask): self = .vote(drawn.vote(ask))
        case .month: self = .month(drawn.month(finds: false))
        case .nothing: self = .month(drawn.month(finds: true))
        case .answered: self = .word(symbol: "checkmark.circle", CasyStrings.widgetAnswered)
        case .signedOut: self = .word(symbol: "person.crop.circle", CasyStrings.widgetSignedOut)
        }
    }
}

private struct Drawn {
    let glance: Glance?
    let now: Int64
    let lang: Lang

    private static let hour = 3_600_000.0
    private var items: [MonthItem] { glance?.items ?? [] }
    private var today: Int64 { startOfDay(now, appTimeZone) }

    private func people(_ list: [GlanceEvent.Person]) -> [GlancePerson] {
        list.map { GlancePerson(name: $0.name, picture: $0.picture.flatMap { GlanceFile.picture($0) }) }
    }

    private func tone(_ calendarId: String) -> GlanceTone {
        let rgb = calendarId == casyVoteCalendar ? casyRGB : glance?.colors[calendarId] ?? "113, 113, 122"
        func parts(_ rgb: String) -> [Int] {
            let c = rgb.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            return c.count == 3 ? c : [113, 113, 122]
        }
        return GlanceTone(
            fill: CasyColor(parts(tint(rgb)), parts(tint(rgb, dark: true))),
            words: CasyColor(parts(shade(rgb)), parts(shade(rgb, dark: true))), bar: CasyColor(parts(rgb), parts(rgb)))
    }

    private func touching(_ day: Int64) -> [MonthItem] {
        let next = addDays(day, 1, appTimeZone)
        return items.filter { $0.end > day && $0.start < next }
    }

    private func number(_ day: Int64, shown: Int64? = nil, inMonth: Bool = true, marked: Bool = false) -> GlanceNumber {
        let local = localDate(day, appTimeZone)
        let here = marked ? touching(day) : []
        let ours = here.filter { $0.calendarId == casyVoteCalendar }
        var calendars: [String] = []
        for item in here where item.calendarId != casyVoteCalendar && !calendars.contains(item.calendarId) {
            calendars.append(item.calendarId)
        }
        return GlanceNumber(
            number: local.day, letter: String(weekdayShortName(day, lang).prefix(1)).uppercased(), isToday: day == today,
            isShown: day == shown, isWeekend: local.dow == 0 || local.dow == 6, inMonth: inMonth,
            mark: ours.contains { $0.pencil != true } ? .agreed : ours.isEmpty ? .none : .vote, dots: calendars.prefix(3).map(tone))
    }

    private func days(from monday: Int64) -> [Int64] { (0..<7).map { addDays(monday, $0, appTimeZone) } }

    func week(from monday: Int64) -> GlanceWeek {
        let days = days(from: monday)
        let laid = layoutWeek(items, days: days, weekEnd: addDays(monday, 7, appTimeZone), lanes: 2)
        return GlanceWeek(
            days: days.map { number($0) },
            bars: laid.placed.map {
                .init(
                    label: $0.item.label, lane: $0.lane, from: $0.from, to: $0.to, tone: tone($0.item.calendarId),
                    pencil: $0.item.pencil == true)
            })
    }

    func day(_ event: GlanceEvent) -> GlanceDay {
        let midnight = startOfDay(event.start, appTimeZone)
        let next = addDays(midnight, 1, appTimeZone)
        let hours = { (ms: Int64) in Double(ms - event.start) / Self.hour }
        // A whole day of yours has no hours to be drawn in, and a vote's date is not something you have.
        let others = items.filter {
            $0.end > midnight && $0.start < next && !($0.start <= midnight && $0.end >= next) && $0.pencil != true
                && !($0.start == event.start && $0.end == event.end)
        }
        let placed = placeBlocks(
            others.map {
                DaySegment(
                    calendarId: $0.calendarId, start: max($0.start, midnight), end: min($0.end, next), allDay: false,
                    continuesBefore: $0.start < midnight, continuesAfter: $0.end > next,
                    details: EventDetails(title: $0.label, location: "", notes: ""))
            }, midnight: midnight, appTimeZone)
        // Denmark is whole hours from UTC.
        let firstHour = event.start - event.start % Int64(Self.hour)
        let local = localDate(midnight, appTimeZone)
        let time = { (ms: Int64) in formatTime(isoString(ms)) }
        return GlanceDay(
            name: "\(weekdayName(midnight, lang)) \(local.day)\(lang == .da ? "." : "") \(monthShortName(midnight, lang))",
            week: self.days(from: glanceWeek(event.start)).map { number($0, shown: midnight) },
            title: event.title, time: "\(time(event.start))-\(time(event.end))", group: group(event.group, event.title), place: event.place, hours: hours(event.end),
            people: people(event.people),
            lines: (0..<8).map {
                let at = firstHour + Int64($0) * Int64(Self.hour)
                return .init(label: time(at), from: hours(at))
            },
            blocks: placed.map {
                .init(
                    title: $0.segment.details?.title ?? "", from: hours($0.segment.start),
                    hours: Double($0.segment.end - $0.segment.start) / Self.hour, left: $0.left, width: $0.width,
                    tone: tone($0.segment.calendarId))
            })
    }

    func trip(_ event: GlanceEvent) -> GlanceTrip {
        GlanceTrip(
            weekday: weekdayShortName(event.start, lang).replacingOccurrences(of: ".", with: "").uppercased(),
            day: "\(localDate(event.start, appTimeZone).day)", title: event.title,
            when: glanceWhen(event, lang, wholeDay: CasyStrings.widgetWholeDay, until: CasyStrings.widgetUntil),
            group: group(event.group, event.title), place: event.place, people: people(event.people),
            // Under way it is the week you are in.
            week: week(from: glanceWeek(max(event.start, now))))
    }

    /// Not said twice, where the event has its name.
    private func group(_ name: String?, _ title: String) -> String? { name == title || name == "" ? nil : name }

    func vote(_ ask: GlanceAsk) -> GlanceVote {
        let date = ask.date(now) ?? GlanceDate(start: ask.until, end: ask.until)
        let event = GlanceEvent(id: "", title: ask.title, kind: ask.kind, start: date.start, end: date.end)
        let whole = ask.kind == .vacation || glanceSpans(event)
        return GlanceVote(
            title: ask.title, group: group(ask.group, ask.title),
            count: ask.total > 1 ? CasyStrings.voteDateOf(date.number, ask.total) : nil, number: date.number, total: ask.total,
            date: capitalize(formatDate(isoString(date.start), lang)),
            time: whole
                ? glanceWhen(event, lang, wholeDay: CasyStrings.widgetWholeDay, until: CasyStrings.widgetUntil)
                : "\(formatTime(isoString(date.start)))-\(formatTime(isoString(date.end)))",
            people: people(date.people))
    }

    func month(finds: Bool) -> GlanceMonth {
        let local = localDate(now, appTimeZone)
        let monday = glanceWeek(now)
        return GlanceMonth(
            name: capitalize(monthName(now, lang)), finds: finds,
            weeks: monthLayout(local.year, local.month, appTimeZone).weeks.map { $0.map { number($0.date, inMonth: $0.inMonth, marked: true) } },
            near: [week(from: monday), week(from: addDays(monday, 7, appTimeZone))])
    }
}
