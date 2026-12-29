import CasyAPI
import CasyCore
import CasyUI
import Foundation
import UIKit
import UserNotifications

/// Answering straight from a notification (#344): the buttons iOS shows when it is held
/// down, and sending what was pressed. iOS may start the app in the background for it, with
/// no screen, so the login is made ready first (`AppSession.wake`) and iOS is asked for time.
/// One that couldn't be sent is said in a notification of the app's own, as there is no
/// screen to say it on: an answer is never lost in silence.
@MainActor
enum PushAnswers {
    /// iOS gives about half a minute in the background; by then it must be sent or said.
    private static let giveUpAfter: Duration = .seconds(20)
    private static let catchUpFor: Duration = .seconds(6)

    // MARK: The buttons

    /// The widget's buttons (#345), answered as a notification's.
    static func takeWidget() {
        AnswerVote.send = { button, said in
            guard let kind = said["kind"], let id = said["id"], let who = said["who"] else { return }
            var carried: [String: Any] = ["kind": kind, "who": who, (kind == PushKind.blind.rawValue ? "blind" : "event"): id]
            if let date = said["date"] { carried["dates"] = [date] }
            let isBlind = kind == PushKind.blind.rawValue
            let pressed = Pressed(
                title: said["name"] ?? "", thread: "\(isBlind ? "blind" : "event")-\(id)",
                path: isBlind ? "/blind/\(id)" : kind == PushKind.vote.rawValue ? "/events/\(id)/dates" : "/events/\(id)",
                answer: PushAnswer(button: button, carried: carried))
            press("\(kind) \(id) \(said["date"] ?? "") \(button)", button, pressed)
        }
    }

    private static var sending: Task<Void, Never>?
    private static var under = Set<String>()
    private static var catchingUp: Task<Void, Never>?

    /// The widget moves on at once and the answer is sent after: iOS takes no other press, and
    /// redraws nothing, until this returns. One that doesn't arrive is said, and asked again.
    /// `what` is the question and the button: the same twice is one answer, or the last one to
    /// answer would be told that the event is already decided.
    private static func press(_ what: String, _ button: String, _ pressed: Pressed) {
        guard let answer = pressed.answer, under.insert(what).inserted else { return }
        let time = Time()
        time.begin()
        catchingUp?.cancel()
        let before = GlanceWork.pressed(answer, button: button)
        let earlier = sending
        let mine = Task {
            // One at a time, in the order they were pressed.
            await earlier?.value
            if await !Self.answer(pressed).isKnown, let before { GlanceWork.askAgain(answer, before: before) }
            under.remove(what)
        }
        sending = mine
        // Read again when nothing has been pressed for a while: drawing it all would hold up the
        // next, and iOS loses a press that comes just as the widget is changed.
        let rest = Task {
            try? await Task.sleep(for: .seconds(7))
            await mine.value
            if !Task.isCancelled {
                GlanceWork.isAhead = false
                await catchUp()
            }
            time.end()
        }
        catchingUp = rest
    }

    /// Told to iOS at every launch and when the language changes; the server only names one.
    static func register() {
        // Reads the language kept, which nothing else may have done yet without a screen.
        _ = NativePreferences.shared
        let categories = PushKind.allCases.map { kind in
            UNNotificationCategory(
                identifier: kind.rawValue,
                actions: kind.buttons.map { button in
                    UNNotificationAction(
                        identifier: button.rawValue, title: answerWords(kind, button),
                        // The phone unlocked first, so nobody else can answer.
                        options: [.authenticationRequired],
                        icon: UNNotificationActionIcon(systemImageName: symbol(button)))
                },
                intentIdentifiers: [], hiddenPreviewsBodyPlaceholder: CasyStrings.pushAnswerHidden, options: [])
        }
        UNUserNotificationCenter.current().setNotificationCategories(Set(categories))
    }

    private static func symbol(_ button: PushButton) -> String {
        switch button {
        case .yes: "checkmark"
        case .maybe: "minus"
        case .no: "xmark"
        }
    }

    // MARK: Pressed

    /// What a pressed notification was about, read before leaving iOS's own thread.
    struct Pressed: Sendable {
        var title: String
        var thread: String
        /// Where a tap on it leads: the way to answer in the app if this doesn't work.
        var path: String?
        /// Nil when the button and the notification don't go together.
        var answer: PushAnswer?
    }

    private enum Outcome: Sendable {
        case sent(decided: SuggestedEvent?)
        /// In the server's own words when it said no ("Den dato er allerede begyndt.").
        case failed(String?)
    }

    static func send(_ pressed: Pressed) async {
        let time = Time()
        time.begin()
        defer { time.end() }
        if await answer(pressed).isKnown { await catchUp() }
    }

    /// Whether the server took it, and whether it said anything at all: if not, what waits is as before.
    private static func answer(_ pressed: Pressed) async -> (sent: Bool, isKnown: Bool) {
        let outcome = await withDeadline { await attempt(pressed.answer) }
        switch outcome {
        case .sent(let decided):
            if let answer = pressed.answer { GlanceWork.answered(answer) }
            await clear(pressed.thread)
            // The others are told by the server, which leaves out whoever answered last.
            if let decided, let date = decided.currentDate {
                let lang: Lang = CasyStrings.language == "en" ? .en : .da
                let when = formatEventDate(decided.settings.kind, start: date.start, end: date.end, lang)
                await say(pressed, CasyStrings.pushAnswerDecided(when), path: "/events/\(decided.id)")
            }
            return (true, true)
        case .failed(let why):
            await say(pressed, why ?? CasyStrings.pushAnswerFailed, path: pressed.path)
            return (false, why != nil)
        }
    }

    /// The number on the icon (#345), and the app itself when it is open behind the
    /// notification. Called off in time for iOS, as the answer is in by now.
    private static func catchUp() async {
        LivePulse.shared.touched()
        let work = Task { await WaitingNumber.recount() }
        let limit = Task {
            try? await Task.sleep(for: catchUpFor)
            work.cancel()
        }
        await work.value
        limit.cancel()
    }

    private static func attempt(_ answer: PushAnswer?) async -> Outcome {
        // Nobody signed in any more, or somebody else: never answered on their behalf.
        guard let answer, let me = await AppSession.shared.wake(), me == answer.who, !Task.isCancelled,
            let api = await Native.api()
        else { return .failed(nil) }
        do {
            var decided: SuggestedEvent?
            switch answer.what {
            case .dates(let event, let dates, let button):
                let response: EventResponse =
                    switch button {
                    case .yes: .accepted
                    case .maybe: .maybe
                    case .no: .declined
                    }
                for date in dates {
                    let said = try await api.answerDate(event, dateId: date, response: response)
                    if said.outcome == "scheduled" { decided = said.events.first { $0.id == event } }
                }
            case .blind(let id, let yes):
                _ = try await api.answerBlindDate(id, yes: yes)
            case .ask(let event, let yes):
                _ = try await api.answerEventAsk(event, yes: yes)
                // You have just said so yourself: not said again over the month.
                if yes { AgreedSeen.mark(event) }
            case .keep(let event):
                _ = try await api.keepComing(event)
            }
            if let decided { AgreedSeen.mark(decided.id) }
            return .sent(decided: decided)
        } catch APIError.failed(let status, let message) where [403, 404, 409].contains(status) {
            return .failed(message)
        } catch {
            return .failed(nil)
        }
    }

    /// The answer, or a failure once there is no more time for it. The one still under way is
    /// called off, so nothing goes out after it is said that it didn't.
    private static func withDeadline(_ work: @escaping @MainActor () async -> Outcome) async -> Outcome {
        await withCheckedContinuation { (waiter: CheckedContinuation<Outcome, Never>) in
            let first = First(waiter)
            let sending = Task { first.answer(await work()) }
            Task {
                try? await Task.sleep(for: giveUpAfter)
                if first.answer(.failed(nil)) { sending.cancel() }
            }
        }
    }

    @MainActor private final class First {
        private var waiter: CheckedContinuation<Outcome, Never>?
        init(_ waiter: CheckedContinuation<Outcome, Never>) { self.waiter = waiter }

        @discardableResult func answer(_ outcome: Outcome) -> Bool {
            defer { waiter = nil }
            waiter?.resume(returning: outcome)
            return waiter != nil
        }
    }

    /// iOS told that the app is working, for as long as it is.
    @MainActor private final class Time {
        private var id: UIBackgroundTaskIdentifier = .invalid

        func begin() {
            id = UIApplication.shared.beginBackgroundTask(withName: "answer") {
                MainActor.assumeIsolated { self.end() }
            }
        }

        func end() {
            guard id != .invalid else { return }
            UIApplication.shared.endBackgroundTask(id)
            id = .invalid
        }
    }

    // MARK: Notifications of the app's own

    /// The others about the same event ask for what has just been answered.
    private static func clear(_ thread: String) async {
        guard !thread.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        let same = await center.deliveredNotifications()
            .filter { $0.request.content.threadIdentifier == thread }
            .map(\.request.identifier)
        center.removeDeliveredNotifications(withIdentifiers: same)
    }

    private static func say(_ pressed: Pressed, _ body: String, path: String?) async {
        let content = UNMutableNotificationContent()
        content.title = pressed.title
        content.body = body
        content.sound = .default
        content.threadIdentifier = pressed.thread
        if let path { content.userInfo = ["url": path] }
        try? await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
}
