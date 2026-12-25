import CasyAPI
import CasyCore
import CasyUI
import EventKit
import Foundation

/// Deleting an event from the day view (#279): something told to the app is
/// deleted on the server; an event on this phone is deleted from its real
/// calendar through iOS (one occurrence of a repeating one), where its
/// calendar allows changes. Every other event says why it can't be.
///
/// The phone's sync hears the change (EKEventStoreChanged, PhoneSyncWork) and
/// sends the new busy times on; an event the app itself wrote (an agreed date)
/// is then reported "gone" by PhoneCalendarWriter and never put back.
enum PhoneEventDelete {
    /// What the day view's sheet can do with an event.
    enum Ability: Equatable {
        /// Told to the app: deleted from it.
        case entry(id: String)
        /// On this phone, in a calendar that allows changes.
        case phone(calendar: String)
        /// On this phone, in a calendar only read (a subscription, holidays, a shared one).
        case readOnly
        /// Known only by its times (a calendar the server reads): deleted where it lives.
        case elsewhere
        /// Nothing to say (the app's own votes and holidays).
        case none
    }

    /// One store for the app's life: making one is costly.
    nonisolated(unsafe) private static let store = EKEventStore()

    /// `phone:<EventKit id>|<start ms>`: the event and which occurrence of it.
    static func ref(of event: EKEvent) -> String {
        let start = Int64((event.startDate?.timeIntervalSince1970 ?? 0) * 1000)
        return "phone:\(event.eventIdentifier ?? "")|\(start)"
    }

    static func ability(_ segment: DaySegment) -> Ability {
        if segment.calendarId == holidayCalendarId { return .none }
        guard let ref = segment.details?.ref else {
            return segment.calendarId == casyCalendarId ? .none : .elsewhere
        }
        if ref.hasPrefix("entry:") { return .entry(id: String(ref.dropFirst("entry:".count))) }
        guard let event = find(ref), let calendar = event.calendar else { return .elsewhere }
        let writable = calendar.allowsContentModifications && !calendar.isImmutable && calendar.type != .subscription
        return writable ? .phone(calendar: calendar.title) : .readOnly
    }

    /// Deletes it, then has the home page read its month again.
    @MainActor
    static func delete(_ segment: DaySegment) async throws {
        switch ability(segment) {
        case .entry(let id):
            guard let api = await Native.api() else { throw DeleteError.noSession }
            try await api.deleteEntry(id, errorMessage: CasyStrings.dayDeleteFailed)
        case .phone:
            guard let ref = segment.details?.ref, let event = find(ref) else { throw DeleteError.gone }
            do {
                try store.remove(event, span: .thisEvent, commit: true)
            } catch {
                throw DeleteError.phone
            }
        default:
            throw DeleteError.gone
        }
        await HomeModel.shared.reload()
    }

    /// The occurrence a ref names: EventKit's id is the whole series', so the
    /// one starting at that moment is looked for among the day's events.
    private static func find(_ ref: String) -> EKEvent? {
        guard PhoneCalendarReader.accessState() == "granted", ref.hasPrefix("phone:") else { return nil }
        let body = ref.dropFirst("phone:".count)
        guard let bar = body.lastIndex(of: "|"), let start = Int64(body[body.index(after: bar)...]) else { return nil }
        let id = String(body[..<bar])
        let at = Date(timeIntervalSince1970: Double(start) / 1000)
        let predicate = store.predicateForEvents(
            withStart: at.addingTimeInterval(-86_400), end: at.addingTimeInterval(86_400), calendars: nil)
        return store.events(matching: predicate).first {
            $0.eventIdentifier == id && Int64(($0.startDate?.timeIntervalSince1970 ?? 0) * 1000) == start
        }
    }

    enum DeleteError: LocalizedError {
        case noSession, gone, phone

        var errorDescription: String? {
            switch self {
            case .noSession, .gone: CasyStrings.dayDeleteGone
            case .phone: CasyStrings.dayDeleteFailed
            }
        }
    }
}
