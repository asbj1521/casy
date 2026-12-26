import CasyAPI
import Foundation
import StoreKit
import UIKit
import UserNotifications

/// When the app asks for the AI (#120), for notifications (#139) and for a rating
/// (#256), decided by the app itself (#202; the web's aiConsent.ts, pushAsk.ts and
/// appReview.ts):
///
/// - that people find each other by name (#334): before all of these, until it is read
///   (`FriendsNewsSheet`); the AI's question waits for another launch then;
/// - the AI: once per wording, when nothing lies over the month and a calendar is
///   connected. A yes to an older wording goes on for what it named (#310), and only
///   what is new is asked about (`AiConsentSheet`);
/// - notifications: iOS's own prompt shows only once ever, so Casy says why
///   first, in its sheet, at a moment someone is waiting on others (dates sent,
///   a vote answered, a group joined); at most three times, a week apart at
///   the least, and only while iOS hasn't been asked;
/// - a rating: at a moment that went well (an agreed date flown into the
///   calendar), at most once every four months; iOS decides whether it shows.
///
/// Kept in UserDefaults; what the page counted before is handed over once.
@MainActor
final class Asks {
    static let shared = Asks()

    static var on: Bool {
        #if DEBUG
            // Under a UI test, only when it asks for it (`-casyAsks YES`), from a clean slate.
            if TestLaunch.isActive { return TestLaunch.asks }
        #endif
        return AppCoordinator.nativeLabels
    }

    /// Every count forgotten: a UI test starts from a phone that was never asked.
    func forget() {
        let ai = store.dictionaryRepresentation().keys.filter { $0.hasPrefix(Self.aiKey) }
        toldTo = nil
        for key in [Self.askedKey, Self.lastKey, Self.reviewKey] + ai { store.removeObject(forKey: key) }
    }

    /// The bridge's: the notifications' sheet for this reason, if nothing is open; true when shown.
    var showPushAsk: (_ reason: String) -> Bool = { _ in false }

    /// The bridge's: that people find each other by name, over the home page, if nothing is open.
    var showFriendsNews: () -> Void = {}
    /// Who it was said to since the app was opened, or who put it off after a failure.
    private var toldTo: String?
    private var toldFriends: Bool { toldTo != nil && toldTo == ProfileModel.shared.userId }
    private var telling = false

    /// The bridge's: the AI's question over the home page, if nothing is open; true when shown.
    var showAiQuestion: () -> Bool = { false }

    /// The wording of the AI's question, raised with CONSENT_VERSION in `_shared/aiAccess.ts`
    /// and AI_CONSENT_VERSION in `src/lib/aiConsent.ts` (a test keeps the three equal).
    static let aiWording = 8
    private static let aiKey = "casy.aiConsent.asked."
    /// A clear beat after the month came free, as before the notifications' ask.
    private static let aiAfter: Duration = .milliseconds(1200)
    private var askingAi = false

    private static let maxPushAsks = 3
    private static let week: TimeInterval = 7 * 86_400
    private static let reviewGap: TimeInterval = 120 * 86_400
    /// A clear beat after what the person did (the web's SHOW_AFTER_MS).
    private static let pushAfter: Duration = .milliseconds(1200)
    /// The agreed date's landing seen first (the web's LANDED_REVIEW_MS).
    private static let reviewAfter: Duration = .milliseconds(600)

    private let store = UserDefaults.standard
    private static let askedKey = "casy.pushAsk.asked"
    private static let lastKey = "casy.pushAsk.last"
    private static let reviewKey = "casy.reviewAsked"
    private var showing = false

    /// What the page counted before the app asked itself: kept unless the app has its own.
    func adopt(pushAsked: Int, pushLast: Double?, reviewAsked: Double?) {
        if store.object(forKey: Self.askedKey) == nil, pushAsked > 0 {
            store.set(pushAsked, forKey: Self.askedKey)
            if let pushLast { store.set(pushLast / 1000, forKey: Self.lastKey) }
        }
        if store.object(forKey: Self.reviewKey) == nil, let reviewAsked {
            store.set(reviewAsked / 1000, forKey: Self.reviewKey)
        }
    }

    // MARK: Friends

    /// The month is free, and they haven't been told that people find each other by name.
    func friends() {
        guard Self.on, !toldFriends, !telling else { return }
        telling = true
        Task {
            defer { telling = false }
            // Who became friends is said by name: without them, only what is new.
            if ProfileModel.shared.whoAmI?.beforeFriends == true {
                if GroupsModel.shared.groups == nil { await GroupsModel.shared.load() }
                if !GroupsModel.shared.friendsRead { await GroupsModel.shared.loadFriends() }
            }
            showFriendsNews()
        }
    }

    /// Its sheet has closed, read or put off.
    func friendsTold() { toldTo = ProfileModel.shared.userId }

    // MARK: The AI

    /// The month is free: the AI's question, if this person hasn't answered this wording.
    func ai() {
        guard Self.on, !askingAi, !toldFriends, Self.unanswered(ProfileModel.shared.whoAmI) else { return }
        askingAi = true
        Task {
            defer { askingAi = false }
            guard let userId = await SessionBox.shared.current()?.userId, !aiAsked(userId) else { return }
            try? await Task.sleep(for: Self.aiAfter)
            // Asked of the server again: a yes given on another phone counts here too.
            guard let api = await Native.api(), Self.unanswered(try? await api.whoAmI()), !aiAsked(userId) else { return }
            _ = showAiQuestion()
        }
    }

    /// Yes, not now, or swiped away: answered for this wording, wherever it was asked.
    /// An AI button still asks (`aiConsentGate`).
    func aiAnswered() {
        Task {
            guard let userId = await SessionBox.shared.current()?.userId else { return }
            store.set(Self.aiWording, forKey: Self.aiKey + userId)
        }
    }

    private func aiAsked(_ userId: String) -> Bool { store.integer(forKey: Self.aiKey + userId) >= Self.aiWording }

    private static func unanswered(_ who: WhoAmI?) -> Bool { who?.aiAllowed == true && who?.aiConsentCurrent == false }

    // MARK: Notifications

    /// A moment worth asking at: "sent", "answered" or "joined".
    func push(_ reason: String) {
        guard !showing else { return }
        showing = true
        Task {
            defer { showing = false }
            guard await permission() == "prompt", mayAsk(now: Date()) else { return }
            try? await Task.sleep(for: Self.pushAfter)
            guard showPushAsk(reason) else { return }
            store.set(store.integer(forKey: Self.askedKey) + 1, forKey: Self.askedKey)
            store.set(Date().timeIntervalSince1970, forKey: Self.lastKey)
        }
    }

    private func mayAsk(now: Date) -> Bool {
        let asked = store.integer(forKey: Self.askedKey)
        guard asked < Self.maxPushAsks else { return false }
        guard let last = store.object(forKey: Self.lastKey) as? Double else { return true }
        return now.timeIntervalSince1970 - last >= Self.week
    }

    /// What iOS says: "prompt" while it has never been asked.
    private func permission() async -> String {
        #if DEBUG
            if let faked = TestLaunch.pushPermission { return faked }
        #endif
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined: return "prompt"
        case .denied: return "denied"
        default: return "granted"
        }
    }

    // MARK: A rating

    /// A date agreed has just flown into the calendar: a rating asked, if it is time.
    func review(in scene: UIWindowScene?) {
        let now = Date().timeIntervalSince1970
        if let last = store.object(forKey: Self.reviewKey) as? Double, now - last < Self.reviewGap { return }
        store.set(now, forKey: Self.reviewKey)
        Task {
            try? await Task.sleep(for: Self.reviewAfter)
            guard let scene else { return }
            AppStore.requestReview(in: scene)
        }
    }
}
