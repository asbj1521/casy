import CasyAPI
import CasyCore
import EventKit
import Foundation

/// The named things your rules ask about (#301: "the day after a night shift"),
/// found in this phone's counted calendars, and their times sent. What to look
/// for comes from the server; what anything is or is called stays here
/// (CasyCore's RuleTimes.swift).
///
/// Run when a rule is kept, after each send of the phone's calendars and when
/// new labels are in. A word in a title needs no AI; a kind of thing needs the
/// labels, so without them it isn't answered and the rule takes nothing.
@MainActor
final class RuleTimesWork {
    static let shared = RuleTimesWork()

    /// What the server holds from this launch, so the same isn't sent again.
    private var sent: [RuleTimes]?
    private var sentFor: String?
    private var running: Task<Bool, Never>?

    private init() {}

    /// A look soon, with nobody waiting for it.
    func kick() {
        guard LabelsWork.on else { return }
        Task { await run() }
    }

    /// Looks and sends what changed; true when the server got something new.
    /// `again` sends it even if it is the same: the rules were just saved.
    @discardableResult
    func run(again: Bool = false) async -> Bool {
        let before = running
        let task = Task {
            _ = await before?.value
            return await look(again: again)
        }
        running = task
        return await task.value
    }

    private func look(again: Bool) async -> Bool {
        let access = EKEventStore.authorizationStatus(for: .event)
        guard access == .fullAccess || access == .authorized, let phone = LabelsWork.shared.thisPhone,
            let userId = await SessionBox.shared.current()?.userId, let api = await Native.api(),
            let asks = try? await api.ruleAsks()
        else { return false }
        if sentFor != userId { sent = nil }
        guard !asks.isEmpty else {
            sent = nil
            return false
        }
        let window = searchWindow(now: Native.now)
        guard let end = parseInstant(window.end),
            let overview = try? await api.calendarBusy(from: window.start, to: window.end)
        else { return false }
        let calendars = Set(
            overview.calendars.filter { $0.connectionId == phone && $0.included }.compactMap(\.externalId))
        let events = PhoneCalendarReader.readDetails(
            store: EKEventStore(), from: Double(Native.now - ruleTimesLookBackMs), to: Double(end)
        ).map(LabelsWork.withDetails)
        let times = ruleTimes(asks, events, LabelsWork.shared.book, calendars: calendars, now: Native.now)
        guard again || times != sent else { return false }
        do {
            try await api.sendRuleTimes(times)
            sent = times
            sentFor = userId
            PlanModel.shared.rulesChanged()
            return true
        } catch {
            NSLog("casy rules: sending the times failed: %@", error.localizedDescription)
            return false
        }
    }

    /// Signed out, or the AI's yes withdrawn: the server let go of them too.
    func clear() {
        sent = nil
    }
}
