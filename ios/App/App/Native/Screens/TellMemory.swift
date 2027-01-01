import CasyCore
import CasyUI
import Foundation

/// What we were asked to remember in Tilføj til kalender (#348): "arbejde" is
/// called KRING and goes in that calendar. Only on this phone, for the one
/// signed in, and gone when they sign out. The names, never the calendar, go
/// with what is written to the AI, which says which of them it was.
@MainActor @Observable
final class TellMemory {
    static let shared = TellMemory()

    struct Item: Codable, Identifiable, Equatable {
        /// As the person says it.
        var when: String
        /// What it is called; empty when only its calendar was said.
        var label: String
        var calendarId: String?
        var calendarName: String?

        var id: String { when.lowercased() }
        /// "KRING · Arbejde og projekter".
        var detail: String { [label, calendarName ?? ""].filter { !$0.isEmpty }.joined(separator: " · ") }

        /// Its calendar, while the phone still has it.
        @MainActor var target: TellTarget? {
            guard let calendarId else { return nil }
            let calendars = PhoneCalendars.writable().flatMap(\.calendars)
            let found = calendars.first { $0.id == calendarId } ?? calendars.first { $0.name == calendarName }
            return found.map { .phone(id: $0.id, name: $0.name) }
        }
    }

    /// The server takes no more.
    private static let most = 30
    private static let prefix = "casy.tell.remembered."
    private(set) var items: [Item] = []
    @ObservationIgnored private var userId: String?

    func signedIn(_ userId: String?) {
        self.userId = userId
        let kept = userId.flatMap { UserDefaults.standard.data(forKey: Self.prefix + $0) }
        items = kept.flatMap { try? JSONDecoder().decode([Item].self, from: $0) } ?? []
    }

    /// Kept, in place of what was remembered of the same thing; the oldest goes when there are too many.
    func keep(_ item: Item) {
        items = (items.filter { $0.id != item.id } + [item]).suffix(Self.most)
        write()
    }

    func remove(_ id: String) {
        items.removeAll { $0.id == id }
        write()
    }

    /// Signed out: nothing of anyone's is left on the phone.
    func forget() {
        let store = UserDefaults.standard
        for key in store.dictionaryRepresentation().keys where key.hasPrefix(Self.prefix) {
            store.removeObject(forKey: key)
        }
        items = []
    }

    private func write() {
        guard let userId, let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data, forKey: Self.prefix + userId)
    }
}

/// Where something goes, found from the words said for it.
struct TellPlace: Equatable {
    /// Nil while it could be several: `options`, for the person to pick from.
    var target: TellTarget?
    var options: [CalendarChoice] = []
    /// The words that fitted no calendar.
    var missing: String?

    /// `said` looked up among the phone's calendars; `other` when nothing was said or found.
    static func meant(_ said: String?, among calendars: [CalendarChoice], other: TellTarget) -> TellPlace {
        guard let said, !said.isEmpty else { return TellPlace(target: other) }
        if meansTheApp(said) { return TellPlace(target: .app) }
        let found = calendarsMeant(said, among: calendars)
        if let only = found.first, found.count == 1 { return TellPlace(target: .phone(id: only.id, name: only.name)) }
        return found.isEmpty ? TellPlace(target: other, missing: said) : TellPlace(target: nil, options: found)
    }
}

/// One entry on its way: what it is, and where it goes.
struct TellDraft: Identifiable, Equatable {
    let id = UUID()
    var entry: CasyEntry
    var place: TellPlace

    /// Picked by hand: what was said for it no longer counts.
    mutating func pick(_ target: TellTarget) {
        place = TellPlace(target: target)
        entry.calendar = nil
    }
}

/// Something about to be remembered, following the entry it was said of.
struct TellRemember: Identifiable, Equatable {
    var habit: TellHabit
    var entryId: UUID?
    var place: TellPlace
    var id: String { habit.when.lowercased() }

    /// With the name and calendar as they stand on the entry now.
    func item(_ drafts: [TellDraft]) -> TellMemory.Item {
        let draft = drafts.first { $0.id == entryId }
        let target = habit.calendar.isEmpty ? nil : draft.map(\.place.target) ?? place.target
        var item = TellMemory.Item(when: habit.when, label: habit.label.isEmpty ? "" : draft?.entry.label ?? habit.label)
        if case .phone(let id, let name) = target {
            item.calendarId = id
            item.calendarName = name
        }
        return item
    }
}
