import CasyCore
import CasyUI
import Foundation

/// What the widget says (#345) as a poster: the words in its big letters and the lines under them.
extension GlanceCard {
    init(_ face: CasyCore.GlanceFace, of glance: Glance?, now: Int64, _ lang: Lang, pressed: PushButton? = nil) {
        let drawn = Drawn(glance: glance, now: now, lang: lang, pressed: pressed)
        switch face {
        case .event(let event): self = .event(drawn.event(event))
        case .ask(let ask): self = .vote(drawn.vote(ask))
        case .calendar: self = .calendar(drawn.calendar())
        case .answered: self = .answered(letters(GlanceHeadline(words: CasyStrings.widgetAnswered)))
        case .signedOut: self = .signedOut(letters(GlanceHeadline(words: CasyStrings.widgetSignedOut)))
        }
    }
}

extension GlanceAsk {
    var pushKind: PushKind { asks.flatMap { PushKind(rawValue: $0.rawValue) } ?? .vote }
    /// The yes last, under the right thumb, as on the vote in the app.
    var buttons: [PushButton] { pushKind.buttons.reversed() }
}

private func letters(_ line: GlanceHeadline) -> GlanceLetters {
    GlanceLetters(line.first, line.second, wide: line.wide)
}

private struct Drawn {
    let glance: Glance?
    let now: Int64
    let lang: Lang
    var pressed: PushButton?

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
            hour: line.time, details: [event.place].compactMap { $0 }, faces: faces(event.groupPicture, event.group, event.people))
    }

    func vote(_ ask: GlanceAsk) -> GlancePoster {
        let date = ask.date(now) ?? GlanceDate(start: ask.until, end: ask.until)
        let line = glanceQuestion(date, kind: ask.kind, now: now, lang, words)
        return GlancePoster(
            letters: letters(line), title: ask.title, group: group(ask.group, ask.title), hour: line.time,
            count: ask.total > 1 ? CasyStrings.voteDateOf(date.number, ask.total) : nil,
            faces: faces(ask.groupPicture, ask.group, date.people),
            answers: (ask.carried(now, who: glance?.who) == nil ? [] : ask.buttons).map { GlanceAnswer(answerWords(ask.pushKind, $0), isYes: $0 == .yes, isPressed: $0 == pressed) })
    }

    func calendar() -> GlanceCalendar {
        let weeks = glanceWeeks(glance, now: now, count: 5)
        return GlanceCalendar(
            letters: letters(glanceToday(now, lang)),
            rows: (glance.map { glanceAgenda($0, now: now, words) } ?? []).prefix(20).map {
                GlanceRow($0.title, detail: $0.detail, short: $0.short, color: $0.color, isToday: $0.isToday)
            },
            weekdays: (weeks.first ?? []).map { String(weekdayShortName($0.date, lang).prefix(1)).uppercased() },
            weeks: weeks.map { week in
                week.map { day in
                    GlanceNumber(
                        number: day.number, isToday: day.isToday, isPast: day.isPast,
                        mark: day.mark == .agreed ? .agreed : day.mark == .vote ? .vote : .none, dots: day.colors)
                }
            })
    }
}
