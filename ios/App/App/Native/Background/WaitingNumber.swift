import CasyAPI
import CasyCore
import Foundation
import UIKit
import UserNotifications

/// The number on the app's icon (#345): how much in Aftaler waits for your answer, the same as
/// its badge on the home page. A notification brings the server's count of it while the app is
/// closed (events/waiting.ts); here it is put right whenever the app knows better, and the
/// widget (`GlanceWork`) with it.
@MainActor
enum WaitingNumber {
    private static var task: Task<Void, Never>?

    /// Votes without your answer, blind dates on without you, and events you are asked to.
    /// Nil until the events are read.
    static var count: Int? {
        guard let events = EventsModel.shared.events, BlindModel.shared.known else { return nil }
        return count(events, asks: EventsModel.shared.asks.count, blind: BlindModel.shared.joinable.count)
    }

    private static func count(_ events: [SuggestedEvent], asks: Int, blind: Int) -> Int {
        let now = Native.now
        return events.filter { needsYourAnswer($0, now: now) }.count + asks + blind
    }

    /// Something of it changed, or the app was opened: the icon follows, once for all that change together.
    static func changed() {
        task?.cancel()
        task = Task {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, let count else { return }
            await show(count)
            await toWidget()
        }
    }

    /// After an answer given without the app on screen (#344): read again, as nothing of it
    /// may be loaded. Without internet the number stays until the app is opened.
    static func recount() async {
        if HomeModel.shared.shown {
            async let events: Void = EventsModel.shared.load()
            async let blind: Void = BlindModel.shared.load()
            _ = await (events, blind)
            if let count { await show(count) }
            await toWidget()
            return
        }
        guard let api = await Native.api() else { return }
        async let events = api.events()
        async let asks = api.eventAsks()
        async let blind = api.blindDates()
        guard let (events, asks, blind) = try? await (events, asks, blind) else { return }
        let joinable = blind.filter { $0.state == .on && $0.starts > Native.now }
        await show(count(events, asks: asks.count, blind: joinable.count))
        await GlanceWork.write(nextOfSeries(events, now: Native.now, appTimeZone), asks: asks, blind: joinable)
    }

    /// The phone's calendars were read and sent without the app on screen: the widget shows them,
    /// so they are read for it too, or something put in Apple Calendar was missing there until
    /// the app was opened. Waited for a few seconds only, as iOS counts them.
    static func calendarChanged() async {
        guard UIApplication.shared.applicationState != .active, GlanceFile.folder != nil else { return }
        await atMost(.seconds(8)) {
            guard let id = await AppSession.shared.wake() else { return }
            await HomeModel.shared.reload(for: id)
            await recount()
        }
    }

    /// Goes on after that, should iOS let it.
    private static func atMost(_ time: Duration, _ work: @escaping @MainActor () async -> Void) async {
        var waiter: CheckedContinuation<Void, Never>?
        func done() {
            waiter?.resume()
            waiter = nil
        }
        await withCheckedContinuation { (first: CheckedContinuation<Void, Never>) in
            waiter = first
            Task {
                await work()
                done()
            }
            Task {
                try? await Task.sleep(for: time)
                done()
            }
        }
    }

    /// The widget hangs on the same lists.
    private static func toWidget() async {
        guard let events = EventsModel.shared.events, BlindModel.shared.known else { return }
        await GlanceWork.write(events, asks: EventsModel.shared.asks, blind: BlindModel.shared.joinable)
    }

    /// Signed out: nothing waits for whoever has the phone now.
    static func clear() {
        task?.cancel()
        Task { await show(0) }
        GlanceWork.clear()
    }

    /// Refused when numbers are switched off in iPhone's Settings: then there is none to put right.
    private static func show(_ count: Int) async {
        try? await UNUserNotificationCenter.current().setBadgeCount(count)
    }
}
