import CasyCore
import CasyUI
import EventKit
import SwiftUI

/// Where Tilføj til kalender keeps what it made (#283): only in the app (the
/// server's entries, with a category and priority each), or as real events in
/// a calendar on this phone, which the app then keeps no copy of: the phone's
/// sync sends their busy time on like any other event there, with that
/// calendar's category and priority.
enum TellTarget: Hashable {
    case app
    /// A writable calendar on this phone, by its EventKit id.
    case phone(id: String, name: String)

    var name: String {
        switch self {
        case .app: CasyStrings.tellOnlyInApp
        case .phone(_, let name): name
        }
    }

    /// The last one picked, kept for next time; the app when it is gone.
    static var remembered: TellTarget {
        guard let id = UserDefaults.standard.string(forKey: key),
            let calendar = PhoneCalendars.writable().flatMap(\.calendars).first(where: { $0.id == id })
        else { return .app }
        return .phone(id: calendar.id, name: calendar.name)
    }

    static func remember(_ target: TellTarget) {
        if case .phone(let id, _) = target {
            UserDefaults.standard.set(id, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    private static let key = "casy.tell.target"
}

/// This phone's calendars the app may write to, by account.
enum PhoneCalendars {
    struct Account: Identifiable {
        let name: String
        let calendars: [(id: String, name: String)]
        var id: String { name }
    }

    nonisolated(unsafe) private static let store = EKEventStore()

    static func writable() -> [Account] {
        guard PhoneCalendarReader.accessState() == "granted" else { return [] }
        let calendars = PhoneCalendarReader.readable(store).filter {
            $0.allowsContentModifications && !$0.isImmutable && $0.type != .subscription
        }
        let byAccount = Dictionary(grouping: calendars) { $0.source?.title ?? "" }
        return byAccount.keys.sorted().map { account in
            Account(
                name: account,
                calendars: (byAccount[account] ?? []).sorted { $0.title < $1.title }.map {
                    (id: $0.calendarIdentifier, name: $0.title)
                })
        }
    }

    /// Each entry as a real event in its calendar, busy, with its label as the
    /// title, repeating with a place and a reminder where it has them (#348).
    /// All or nothing: committed once every one is in.
    static func write(_ entries: [(entry: CasyEntry, calendarId: String)]) throws {
        do {
            for (entry, calendarId) in entries {
                guard let calendar = store.calendar(withIdentifier: calendarId) else { throw WriteError.noCalendar }
                let event = EKEvent(eventStore: store)
                event.calendar = calendar
                try fill(event, entry)
                try store.save(event, span: .futureEvents, commit: false)
            }
            try store.commit()
        } catch {
            // Nothing half in: what was saved without a commit is let go of.
            store.reset()
            throw error
        }
    }

    private static func fill(_ event: EKEvent, _ entry: CasyEntry) throws {
        guard let start = parseInstant(entry.start), let end = parseInstant(entry.end), end > start else {
            throw WriteError.badTime
        }
        let days = Calendar.current
        event.title = entry.label
        event.location = entry.place
        event.availability = .busy
        if entry.allDay {
            // Danish days, as the phone's own dates: EventKit wants the last day as the end.
            guard let first = phoneDay(dayKey(start, appTimeZone)),
                let last = phoneDay(dayKey(addDays(end, -1, appTimeZone), appTimeZone))
            else { throw WriteError.badTime }
            event.isAllDay = true
            event.timeZone = nil
            event.startDate = first
            event.endDate = days.date(byAdding: .day, value: 1, to: last)?.addingTimeInterval(-1) ?? last
        } else {
            event.startDate = Date(timeIntervalSince1970: Double(start) / 1000)
            event.endDate = Date(timeIntervalSince1970: Double(end) / 1000)
        }
        if let rule = entry.repeat {
            // In Danish time, so 18:00 stays 18:00 over the change of the clocks, wherever the phone is.
            if !entry.allDay { event.timeZone = TimeZone(identifier: appTimeZone) }
            // Its last day whole.
            let last = entry.repeatUntil.flatMap(phoneDay).flatMap { days.date(byAdding: .day, value: 1, to: $0) }
            event.recurrenceRules = [recurrence(rule, from: start, until: last?.addingTimeInterval(-1))]
        }
        if let minutes = entry.reminder {
            // Whole days start at midnight: theirs is at 9 in the morning instead.
            event.addAlarm(EKAlarm(relativeOffset: Double(-minutes * 60) + (entry.allDay ? 9 * 3600 : 0)))
        }
    }

    /// "2026-10-22" as that day on the phone's own calendar.
    private static func phoneDay(_ key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// The rule as EventKit says it, from its first time.
    static func recurrence(_ rule: RepeatRule, from start: Int64, until: Date?) -> EKRecurrenceRule {
        let first = localDate(start, appTimeZone)
        var on: [EKRecurrenceDayOfWeek]?
        var monthDays: [NSNumber]?
        var frequency: EKRecurrenceFrequency
        switch rule.every {
        case .day:
            frequency = .daily
            // Some weekdays ("hverdage"): every week on those.
            if let days = rule.days {
                frequency = .weekly
                on = days.compactMap { EKWeekday(rawValue: $0 + 1) }.map { EKRecurrenceDayOfWeek($0) }
            }
        case .week: frequency = .weekly
        case .month:
            frequency = .monthly
            if rule.monthBy == .date {
                monthDays = [NSNumber(value: first.day)]
            } else if let day = EKWeekday(rawValue: first.dow + 1) {
                // The fifth of a weekday is the last.
                let nth = (first.day - 1) / 7 + 1
                on = [EKRecurrenceDayOfWeek(day, weekNumber: nth >= 5 ? -1 : nth)]
            }
        case .year: frequency = .yearly
        }
        return EKRecurrenceRule(
            recurrenceWith: frequency, interval: rule.interval, daysOfTheWeek: on, daysOfTheMonth: monthDays,
            monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil,
            end: until.map { EKRecurrenceEnd(end: $0) })
    }

    enum WriteError: Error { case noCalendar, badTime }
}

/// "Gem i": only in the app, or one of the phone's calendars, as list rows
/// with a tick (design.md, rule 5). Picking takes effect at once: Færdig.
struct TellTargetSheet: View {
    /// Nil when what is saved goes in several.
    let target: TellTarget?
    let accounts: [PhoneCalendars.Account]
    let onPick: (TellTarget) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    // What the choice means, said here rather than under the row (#283).
                    CardList(footnote: CasyStrings.tellSaveInNote, spaced: false) {
                        pick(.app)
                    }
                    ForEach(accounts) { account in
                        CardList(account.name.isEmpty ? CasyStrings.tellPhoneCalendars : account.name) {
                            ForEach(account.calendars, id: \.id) { calendar in
                                pick(.phone(id: calendar.id, name: calendar.name))
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .casySheetBar(CasyStrings.tellSaveIn, close: CasyStrings.done) { dismiss() }
        }
        .nativeSheetLook(NativePreferences.shared)
        // Below full height, so iOS 26 draws it in glass, as the app's sheets.
        .presentationDetents([.fraction(0.85)])
        .accessibilityIdentifier("tell.targets")
    }

    private func pick(_ option: TellTarget) -> some View {
        PickRow(option.name, picked: target == option) {
            onPick(option)
            dismiss()
        }
    }
}

