import CasyCore
import CasyUI
import Foundation

/// A face of the widget (#345) in words.
extension GlanceCard {
    init(_ face: GlanceFace, now: Int64, _ lang: Lang) {
        switch face {
        case .event(let event):
            let when = glanceWhen(event, lang, wholeDay: CasyStrings.widgetWholeDay, until: CasyStrings.widgetUntil)
            // One that is under way keeps the day it began.
            let date = formatDate(isoString(event.start), lang)
            let soon = event.start < addDays(startOfDay(now, appTimeZone), 7, appTimeZone)
            self.init(
                leaf: Leaf(
                    weekday: weekdayShortName(event.start, lang).replacingOccurrences(of: ".", with: "").uppercased(),
                    day: "\(localDate(event.start, appTimeZone).day)", month: monthName(event.start, lang), date: capitalize(date)),
                title: event.title, when: when, place: event.place,
                people: event.people.map { Face(name: $0.name, picture: $0.picture.flatMap { GlanceFile.picture($0) }) },
                // Within a week the weekday says which; further off the date does.
                line: soon && event.kind == .single
                    ? "\(capitalize(weekdayShortName(event.start, lang))) \(when) \(event.title)" : "\(capitalize(date)) \(event.title)")
        case .ask(let ask, let more) where more > 0:
            self.init(
                symbol: "calendar.badge.exclamationmark", title: CasyStrings.widgetAnswerMore(more + 1), when: ask.title,
                line: CasyStrings.widgetAnswerMore(more + 1))
        case .ask(let ask, _):
            self.init(
                symbol: "calendar.badge.exclamationmark", lead: CasyStrings.widgetAnswer, title: ask.title,
                line: CasyStrings.widgetAnswerLine(ask.title))
        case .nothing:
            self.init(symbol: "calendar.badge.plus", title: CasyStrings.widgetNothing, line: CasyStrings.widgetNothing, isPrivate: false)
        case .signedOut:
            self.init(
                symbol: "person.crop.circle", title: CasyStrings.widgetSignedOut, line: CasyStrings.widgetSignedOut, isPrivate: false)
        }
    }
}
