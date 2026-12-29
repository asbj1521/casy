import CasyAPI
import CasyCore
import CasyUI
import Foundation

/// How a day of a blind date is marked on the month: a ring round its number, a line for each
/// of those asked, whole once it is on.
struct BlindMark: Equatable {
    var lines: Int
    var closed: Bool
    /// You haven't answered: the ring turns and knocks.
    var knocks: Bool
}

/// Blind date (#311): the app asks a group to meet, everyone answers in secret, and it is only
/// told once two are on. Here, your own as the server shows them: what you are asked about, and
/// what is on without you. One you are on is an event, and in EventsModel.
@MainActor @Observable
final class BlindModel {
    static let shared = BlindModel()

    private(set) var list: [BlindDate] = [] { didSet { WaitingNumber.changed() } }
    /// Read since signing in: until then none in the list says nothing.
    private(set) var known = false

    /// Read again; what is known stays when it can't be.
    func load() async {
        guard let api = await Native.api(), let fresh = try? await api.blindDates() else { return }
        show(fresh)
    }

    private func show(_ fresh: [BlindDate]) {
        let first = !known
        known = true
        if fresh != list || first { list = fresh }
    }

    func reset() {
        known = false
        list = []
    }

    // MARK: What there is

    /// Asked about and not settled, soonest first.
    var asking: [BlindDate] { list.filter { $0.state == .asking && $0.starts > Native.now } }
    /// The soonest you haven't answered: the home page's pill.
    var unanswered: BlindDate? { asking.first { $0.answered != true } }
    /// On without you: "Er du med?", in Mine aftaler under Svar nu.
    var joinable: [BlindDate] { list.filter { $0.state == .on && $0.starts > Native.now } }

    func date(_ id: String) -> BlindDate? { list.first { $0.id == id } }

    /// What a press on a day opens: the question, else what is on without you.
    func date(on day: Int64) -> BlindDate? {
        let here = (asking + joinable).filter { $0.day == day }
        return here.first { $0.state == .asking && $0.answered != true } ?? here.first
    }

    /// The rings on the month.
    var marks: [Int64: BlindMark] {
        var marks: [Int64: BlindMark] = [:]
        for event in EventsModel.shared.events ?? [] where event.blind != nil && event.status == .scheduled {
            guard let start = event.currentDate.flatMap({ parseInstant($0.start) }), start > Native.now else { continue }
            marks[startOfDay(start, appTimeZone)] = BlindMark(lines: 1, closed: true, knocks: false)
        }
        for blind in joinable { marks[blind.day] = BlindMark(lines: 1, closed: true, knocks: false) }
        // A question goes over what is on: it is what the day opens.
        for blind in asking where marks[blind.day]?.knocks != true {
            marks[blind.day] = BlindMark(
                lines: blind.people?.count ?? 2, closed: false, knocks: blind.answered != true)
        }
        return marks
    }

    // MARK: Answering

    /// Your secret answer; it can be changed until it is settled.
    func answer(_ id: String, yes: Bool) async throws {
        try await send(CasyStrings.blindAnswerFailed) { try await $0.answerBlindDate(id, yes: yes, errorMessage: CasyStrings.blindAnswerFailed) }
    }

    /// To "Er du med?": with a yes it is an event of yours, there before it leaves this list.
    func join(_ id: String, yes: Bool) async throws {
        try await send(CasyStrings.blindAnswerFailed) {
            let fresh = try await $0.joinBlindDate(id, yes: yes, errorMessage: CasyStrings.blindAnswerFailed)
            if yes {
                let events = try await $0.events()
                // You have just said so yourself: not said again over the month.
                if let event = events.first(where: { $0.blind?.id == id }) { AgreedSeen.mark(event.id) }
                EventsModel.shared.show(events)
            }
            return fresh
        }
        LivePulse.shared.touched()
    }

    private func send(_ failure: String, _ action: (EdgeFunctions) async throws -> [BlindDate]) async throws {
        guard let api = await Native.api() else { throw APIError.failed(status: 401, message: failure) }
        do {
            show(try await action(api))
        } catch {
            // Too late: it has been settled since, so the list is as it is now.
            await load()
            throw error
        }
    }
}

extension BlindDate {
    var starts: Int64 { parseInstant(start) ?? 0 }
    /// Its local midnight.
    var day: Int64 { startOfDay(starts, appTimeZone) }
    var hour: Int { Int(formatTime(start).prefix(2)) ?? 0 }
    /// "fredag", or "fredag den 15." further away.
    @MainActor var dayWords: String { blindDay(starts, now: Native.now, blindLang) }
}

@MainActor var blindLang: Lang { CasyStrings.language == "en" ? .en : .da }

extension SuggestedEvent {
    /// Its name on a screen: one from a blind date has none until somebody writes what they
    /// will do, and says "I ses fredag" until it has been.
    @MainActor var shownTitle: String {
        guard let blind, !blind.named else { return CasyStrings.eventTitle(title) }
        guard let start = currentDate.flatMap({ parseInstant($0.start) }), start > Native.now else { return CasyStrings.blindTitle }
        return CasyStrings.blindMeeting(blindDay(start, now: Native.now, blindLang))
    }

    /// "Fredagsklubben", and for a blind date how many are on: "Fredagsklubben. 3 er med".
    @MainActor var groupLine: String {
        blind == nil ? group.name : "\(group.name). \(CasyStrings.blindGoing(invitees.count))"
    }
}
