import CasyCore
import CasyUI
import Foundation

/// What the widget says (#345) as a poster: the words in its big letters and the lines under them.
extension GlanceCard {
    init(_ face: CasyCore.GlanceFace, of glance: Glance?, now: Int64, _ lang: Lang) {
        let drawn = Drawn(glance: glance, now: now, lang: lang)
        switch face {
        case .event(let event): self = .event(drawn.event(event))
        case .ask(let ask): self = .vote(drawn.vote(ask))
        case .month: self = .month(drawn.month(finds: false))
        case .nothing: self = .month(drawn.month(finds: true))
        case .answered: self = .answered(letters(GlanceHeadline(words: CasyStrings.widgetAnswered)))
        case .signedOut: self = .signedOut(letters(GlanceHeadline(words: CasyStrings.widgetSignedOut)))
        }
    }
}

private func letters(_ line: GlanceHeadline) -> GlanceLetters {
    GlanceLetters(line.first, line.second, wide: line.wide)
}

private struct Drawn {
    let glance: Glance?
    let now: Int64
    let lang: Lang

    private var words: GlanceWords {
        GlanceWords(
            today: CasyStrings.homeToday, tomorrow: CasyStrings.widgetTomorrow, ongoing: CasyStrings.widgetNow,
            wholeDay: CasyStrings.widgetWholeDay, canYou: CasyStrings.widgetCanYou, until: { CasyStrings.widgetUntil($0) })
    }

    /// The group's own picture where it has one, as everywhere in the app; else the people.
    private func faces(_ group: String?, _ name: String?, _ people: [GlanceEvent.Person]) -> [GlancePerson] {
        // Its file comes with the app's next look at it.
        if let group, let file = GlanceFile.picture(group), FileManager.default.fileExists(atPath: file.path) {
            return [GlancePerson(name: name ?? "", picture: file, isGroup: true)]
        }
        return people.map { GlancePerson(name: $0.name, picture: $0.picture.flatMap { GlanceFile.picture($0) }) }
    }

    /// Not said twice, where the event has its name.
    private func group(_ name: String?, _ title: String) -> String? { name == title || name == "" ? nil : name }

    func event(_ event: GlanceEvent) -> GlancePoster {
        let line = glanceHeadline(event, now: now, lang, words)
        return GlancePoster(
            letters: letters(line), title: event.title, group: group(event.group, event.title),
            details: [line.time, event.place].compactMap { $0 }, faces: faces(event.groupPicture, event.group, event.people))
    }

    func vote(_ ask: GlanceAsk) -> GlancePoster {
        let date = ask.date(now) ?? GlanceDate(start: ask.until, end: ask.until)
        let line = glanceQuestion(date, kind: ask.kind, now: now, lang, words)
        return GlancePoster(
            letters: letters(line), title: ask.title, group: group(ask.group, ask.title), details: [line.time].compactMap { $0 },
            count: ask.total > 1 ? CasyStrings.voteDateOf(date.number, ask.total) : nil,
            faces: faces(ask.groupPicture, ask.group, date.people))
    }

    func month(finds: Bool) -> GlanceMonth {
        let local = localDate(now, appTimeZone)
        let today = startOfDay(now, appTimeZone)
        let days = glance?.days ?? GlanceDays()
        let agreed = Set(days.agreed)
        let votes = Set(days.votes)
        let busy = Set(days.busy)
        let weeks = monthLayout(local.year, local.month, appTimeZone).weeks
        return GlanceMonth(
            name: capitalize(monthName(now, lang)), short: String(monthName(now, lang).prefix(3)), finds: finds,
            letters: (weeks.first ?? []).map { String(weekdayShortName($0.date, lang).prefix(1)).uppercased() },
            // A neighbouring month's days are left out, and its weeks with them.
            weeks: weeks.filter { $0.contains(where: \.inMonth) }.map { week in
                week.map { day in
                    guard day.inMonth else { return nil }
                    return GlanceNumber(
                        number: localDate(day.date, appTimeZone).day, isToday: day.date == today, isPast: day.date < today,
                        mark: agreed.contains(day.date) ? .agreed : votes.contains(day.date) ? .vote : .none, isBusy: busy.contains(day.date))
                }
            })
    }
}
