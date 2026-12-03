import CasyAPI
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

    /// Each entry as a real event in that calendar, busy, with its label as
    /// the title. All or nothing: committed once every one is in.
    static func write(_ entries: [CasyEntry], into calendarId: String) throws {
        guard let calendar = store.calendar(withIdentifier: calendarId) else { throw WriteError.noCalendar }
        let days = Calendar.current
        let format = DateFormatter()
        format.calendar = Calendar(identifier: .gregorian)
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = days.timeZone
        format.dateFormat = "yyyy-MM-dd"
        for entry in entries {
            guard let start = parseInstant(entry.start), let end = parseInstant(entry.end), end > start else {
                throw WriteError.badTime
            }
            let event = EKEvent(eventStore: store)
            event.calendar = calendar
            event.title = entry.label
            event.availability = .busy
            if entry.allDay {
                // Danish days, as the phone's own dates: EventKit wants the last day as the end.
                guard let first = format.date(from: dayKey(start, appTimeZone)),
                    let last = format.date(from: dayKey(addDays(end, -1, appTimeZone), appTimeZone))
                else { throw WriteError.badTime }
                event.isAllDay = true
                event.timeZone = nil
                event.startDate = first
                event.endDate = days.date(byAdding: .day, value: 1, to: last)?.addingTimeInterval(-1) ?? last
            } else {
                event.startDate = Date(timeIntervalSince1970: Double(start) / 1000)
                event.endDate = Date(timeIntervalSince1970: Double(end) / 1000)
            }
            try store.save(event, span: .thisEvent, commit: false)
        }
        try store.commit()
    }

    enum WriteError: Error { case noCalendar, badTime }
}

/// "Gem i": only in the app, or one of the phone's calendars, as list rows
/// with a tick (CLAUDE.md, rule 5). Picking takes effect at once: Færdig.
struct TellTargetSheet: View {
    @Binding var target: TellTarget
    let accounts: [PhoneCalendars.Account]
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
            target = option
            TellTarget.remember(option)
            dismiss()
        }
    }
}

/// One entry's category and priority (#283), guessed by the AI and changed
/// here before saving: list rows with a tick, the change taking effect at once.
struct TellEntrySheet: View {
    @Binding var entry: CasyEntry
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    CardList(CasyStrings.tellCategory, spaced: false) {
                        ForEach(["work", "school", "personal", "other"], id: \.self) { purpose in
                            PickRow(CasyStrings.category(purpose), picked: entry.purpose == purpose) {
                                entry.purpose = purpose
                            }
                        }
                        PickRow(CasyStrings.calendarsNoCategory, picked: entry.purpose == nil) {
                            entry.purpose = nil
                        }
                    }
                    CardList(CasyStrings.tellPriority, footnote: CasyStrings.priorityLevelsHelp) {
                        ForEach(["skip", "normal", "never"], id: \.self) { level in
                            PickRow(CasyStrings.priorityLevel(level), picked: entry.effectivePriority == level) {
                                entry.priority = level
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .casySheetBar(entry.label, close: CasyStrings.done) { dismiss() }
        }
        .nativeSheetLook(NativePreferences.shared)
        // Below full height, so iOS 26 draws it in glass, as the app's sheets.
        .presentationDetents([.fraction(0.85)])
        .accessibilityIdentifier("tell.entry")
    }
}
