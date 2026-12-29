import CasyAPI
import CasyCore
import CasyUI
import Foundation
import UIKit
import UserNotifications

/// Push notifications done by the app itself (#202, the web's push.ts and
/// PushLinks): iOS's permission, the phone's APNs token registered with the
/// account (again on each sign-in, as it can change, and when the language
/// changes, as the server writes in it), taken back as the person signs out,
/// a notification shown while the app is open, and a tap opening the screen
/// it is about.
///
/// iOS hands it the taps (the notification centre's delegate, set as the app
/// launches, so a tap that launched it isn't lost) and the token (AppDelegate
/// posts it): the app opens its own screen for the address, waiting for its
/// home page when the tap launched it.
@MainActor
final class PushWork: NSObject {
    static let shared = PushWork()

    static var on: Bool {
        #if DEBUG
            if TestLaunch.isActive { return TestLaunch.push }
        #endif
        return AppCoordinator.nativeLabels
    }

    /// The bridge's: the app's own screen for an address; false when it can't show it now.
    var openHere: (String) -> Bool = { _ in false }

    private let store = UserDefaults.standard
    private static let tokenKey = "casy.push.token"
    private static let wakeKey = "casy.push.wakeToken"
    private static let tokenWait: Duration = .seconds(15)

    private var userId: String?
    private var homeSettled = false
    private var waitingPath: String?

    /// An auth email's link that launched the app, before the coordinator could take it.
    private var waitingEmailLink: (hash: String, type: String)?

    /// That link, taken.
    func takeEmailLink() -> (hash: String, type: String)? {
        defer { waitingEmailLink = nil }
        return waitingEmailLink
    }

    /// The address waiting for the home page, taken (signed out, it never comes).
    func takeWaiting() -> String? {
        defer { waitingPath = nil }
        return waitingPath
    }
    private var tokenWaiter: CheckedContinuation<String?, Never>?
    private var observers: [NSObjectProtocol] = []

    /// The token last registered from this phone, to take it back on signing out.
    private(set) var token: String? {
        get { store.string(forKey: Self.tokenKey) }
        set { store.set(newValue, forKey: Self.tokenKey) }
    }

    /// Posted by AppDelegate with what iOS hands it: the token's bytes, or the error.
    static let registered = Notification.Name("casy.push.registered")
    static let failedToRegister = Notification.Name("casy.push.failedToRegister")

    /// iOS's taps and the notifications shown while the app is open come here
    /// (AppDelegate, at launch).
    func takeTaps() {
        UNUserNotificationCenter.current().delegate = self
    }

    // MARK: Signing in and out

    /// Signed in: registered again when notifications are allowed (the token
    /// can change, and the phone may have been someone else's).
    func signedIn(_ id: String?) {
        guard Self.on, id != userId else { return }
        userId = id
        guard id != nil else { return }
        Task {
            if await permission() == "granted" {
                _ = await register()
            } else {
                // Only so the phone can be woken: that shows nothing, so it needs no yes.
                _ = await deviceToken()
            }
        }
    }

    /// Where Apple can wake this phone to send its calendars (#309); sent along with them.
    private(set) var wakeToken: String? {
        get { store.string(forKey: Self.wakeKey) }
        set { store.set(newValue, forKey: Self.wakeKey) }
    }

    /// The language changed: the server writes notifications in the one registered.
    func languageChanged() {
        PushAnswers.register()
        guard Self.on, userId != nil else { return }
        Task { if await permission() == "granted" { _ = await register() } }
    }

    /// Signing out: this phone's token taken back first, while the login can
    /// still say whose it was. Never in the way of signing out.
    func forget() async {
        guard let token, let api = await Native.api() else { return }
        do {
            try await api.unregisterPushToken(token)
            self.token = nil
        } catch {
            // Offline: the server forgets it once Apple says the app is gone,
            // and the next sign-in on this phone moves it.
        }
    }

    // MARK: Turning them on

    /// What iOS says about notifications for the app now: granted, denied or prompt.
    func permission() async -> String {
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

    /// iOS asked (its own question, once ever; after that its answer stands),
    /// and with a yes the phone registered: "granted", "denied" or "failed".
    func enable() async -> String {
        #if DEBUG
            if let answer = TestLaunch.pushAnswer { return answer }
        #endif
        let allowed = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        guard allowed else { return "denied" }
        return await register() ? "granted" : "failed"
    }

    /// The phone's token from iOS, registered with the account.
    private func register() async -> Bool {
        guard let fresh = await deviceToken(), let api = await Native.api() else {
            #if DEBUG
                NSLog("PushWork: no token from iOS")
            #endif
            return false
        }
        let lang: Lang = CasyStrings.language == "en" ? .en : .da
        do {
            try await api.registerPushToken(fresh, lang: lang)
            token = fresh
            #if DEBUG
                NSLog("PushWork: registered %@…, %@", String(fresh.prefix(8)), lang.rawValue)
            #endif
            return true
        } catch {
            #if DEBUG
                NSLog("PushWork: registering failed, %@", "\(error)")
            #endif
            return false
        }
    }

    private func deviceToken() async -> String? {
        if tokenWaiter != nil { return nil }
        watchForToken()
        let answer = await withCheckedContinuation { (waiter: CheckedContinuation<String?, Never>) in
            tokenWaiter = waiter
            UIApplication.shared.registerForRemoteNotifications()
            Task {
                try? await Task.sleep(for: Self.tokenWait)
                self.gotToken(nil)
            }
        }
        return answer
    }

    private func gotToken(_ token: String?) {
        if let token, token != wakeToken {
            wakeToken = token
            PhoneSyncWork.shared.wakeTokenChanged()
        }
        tokenWaiter?.resume(returning: token)
        tokenWaiter = nil
    }

    /// AppDelegate posts what iOS hands it (for the push plugin too, which the page no longer asks).
    private func watchForToken() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: Self.registered, object: nil, queue: .main) { note in
                let hex = (note.object as? Data)?.map { String(format: "%02.2hhx", $0) }.joined()
                MainActor.assumeIsolated { PushWork.shared.gotToken(hex) }
            },
            center.addObserver(forName: Self.failedToRegister, object: nil, queue: .main) {
                _ in
                MainActor.assumeIsolated { PushWork.shared.gotToken(nil) }
            },
        ]
    }

    // MARK: A tap

    /// The home page has settled: a tap that launched the app opens now.
    func settled() {
        homeSettled = true
        if let path = waitingPath {
            waitingPath = nil
            open(path)
        }
    }

    /// Where a notification or a link leads: its screen, the home page first when it
    /// launched the app.
    func open(_ path: String) {
        #if DEBUG
            NSLog("PushWork: tap to %@", path)
        #endif
        // An auth email's link (#202): signed in with, whatever is open; kept until the app can.
        if case .emailLink(let hash, let type) = appRoute(path) {
            if let use = PageFreeLinks.useEmailLink { use(hash, type) } else { waitingEmailLink = (hash, type) }
            return tested(path, "signing in")
        }
        if openHere(path) { return tested(path, "opened") }
        // Without the page, signed out: an invite's own screen over the welcome (#202).
        if PageFreeLinks.openSignedOut?(path) == true { return tested(path, "opened signed out") }
        if !homeSettled {
            waitingPath = path
            return
        }
        tested(path, "not the app's")
    }

    private func tested(_ path: String, _ outcome: String) {
        #if DEBUG
            if TestLaunch.isActive { HomeModel.shared.testAction = "push \(path): \(outcome)" }
        #endif
    }

    /// An address a notification carries: a path inside the app, never elsewhere.
    nonisolated static func path(of content: UNNotificationContent) -> String? {
        guard let url = content.userInfo["url"] as? String, url.hasPrefix("/"), !url.hasPrefix("//") else {
            return nil
        }
        return url
    }
}

extension PushWork: UNUserNotificationCenterDelegate {
    /// Shown while the app is open too (banner, sound, list).
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    /// A tap opens its screen; a button sends its answer (#344), and iOS is only told it is done
    /// once that is over, as it may put the app to sleep then. Told on the main thread, which
    /// the async version of this doesn't promise.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let done = Done(call: completionHandler)
        let content = response.notification.request.content
        let path = Self.path(of: content)
        switch response.actionIdentifier {
        case UNNotificationDefaultActionIdentifier:
            Task { @MainActor in
                if let path { PushWork.shared.open(path) }
                done.call()
            }
        case UNNotificationDismissActionIdentifier:
            completionHandler()
        default:
            let carried = content.userInfo["answer"] as? [String: Any] ?? [:]
            let pressed = PushAnswers.Pressed(
                title: content.title, thread: content.threadIdentifier, path: path,
                answer: PushAnswer(button: response.actionIdentifier, carried: carried))
            Task { @MainActor in
                await PushAnswers.send(pressed)
                done.call()
            }
        }
    }

    /// iOS's own completion handler, which it gives on the main thread and gets back there.
    private struct Done: @unchecked Sendable {
        let call: () -> Void
    }
}
