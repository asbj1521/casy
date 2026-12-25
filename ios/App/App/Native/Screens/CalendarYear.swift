import CasyAPI
import CasyCore
import CasyUI
import Foundation

/// Your calendar for the months every search looks at, as the server has it: read once
/// and shared (#323) by the home month, Kalendere, an event's own day, the labels and the
/// rule times. Each used to read it for itself, up to twenty times as the app opened, and
/// their copies could disagree (#314).
@MainActor
final class CalendarYear {
    static let shared = CalendarYear()

    private var kept: (data: OverviewData, at: Date)?
    private var reading: Task<OverviewData, any Error>?
    /// Counted up by `forget`: a read begun before it says nothing about after.
    private var version = 0

    static var window: (start: String, end: String) { searchWindow(now: Native.now) }

    /// As last read, if that is no older than `maxAge` seconds, else read now. Several
    /// asking meanwhile wait for the same answer.
    func read(maxAge: TimeInterval = 300) async throws -> OverviewData {
        if let kept, Date().timeIntervalSince(kept.at) < maxAge { return kept.data }
        if let reading { return try await reading.value }
        let mine = version
        let task = Task {
            guard let api = await Native.api() else {
                throw APIError.failed(status: 401, message: CasyStrings.loadCalendarsFailed)
            }
            let window = Self.window
            return try await api.calendarBusy(
                from: window.start, to: window.end, errorMessage: CasyStrings.loadCalendarsFailed)
        }
        reading = task
        defer { if mine == version { reading = nil } }
        let data = try await task.value
        if mine == version { kept = (data, Date()) }
        return data
    }

    /// Your calendars changed, or someone else signed in: the next to ask gets it anew.
    func forget() {
        version += 1
        kept = nil
        reading = nil
    }
}
