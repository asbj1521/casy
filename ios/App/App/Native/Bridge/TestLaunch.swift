#if DEBUG
    import CasyCore
    import CasyUI
    import Foundation
    import UIKit
    import UserNotifications

    /// How the UI tests start a native screen signed in, against the fake
    /// backend (scripts/native/ui-tests.sh). A Debug build only: a Release
    /// build can't be pointed anywhere but the real project.
    ///
    /// `-casyBackend <url>` lends a made-up login, `-casyOpenScreen <name>`
    /// opens a screen, `-casyPushPermission <prompt|granted|denied>` answers
    /// for iOS, whose real prompt shows once, `-casyLang <da|en>`, and
    /// `-casyNow <ISO instant>` fixes the clock the event rules read.
    /// `-casyOpenScreen calendars:accounts` opens Kalendere on one of its
    /// screens, and `-casyPhoneSync <synced|denied>` answers for the page when
    /// it is asked to send the phone's calendars.
    enum TestLaunch {
        // UserDefaults is safe from any thread (Apple's documentation).
        nonisolated(unsafe) private static let defaults = UserDefaults.standard

        static var backend: URL? {
            defaults.string(forKey: "casyBackend").flatMap(URL.init(string:))
        }
        static var isActive: Bool { backend != nil }
        /// Started by the test itself, not by iOS afterwards with what `-casyKeepBackend` kept (#344).
        static var byTest: Bool { isActive && ProcessInfo.processInfo.arguments.contains("-casyBackend") }
        /// The welcome opens on its animation, as the page does with
        /// `__casySkipIntro`, unless `-casyKeepIntro YES` asks for the intro.
        static var skipIntro: Bool { isActive && !defaults.bool(forKey: "casyKeepIntro") }
        /// `-casyRealMic YES` (#290): speaking uses the simulator's microphone and
        /// iOS's own questions about it; other tests never start it.
        static var realMic: Bool { defaults.bool(forKey: "casyRealMic") }
        static var screen: String? { defaults.string(forKey: "casyOpenScreen") }
        /// `-casyOpenPath /events`: an address arriving as a notification's tap would (#202).
        static var path: String? { defaults.string(forKey: "casyOpenPath") }
        /// `-casyAsks YES`: the app decides when to ask for notifications and a rating (#202).
        static var asks: Bool { defaults.bool(forKey: "casyAsks") }
        /// `-casyKeepHome YES`: the calendar is kept on the phone between launches (#313), as in real use.
        static var keepHome: Bool { defaults.bool(forKey: "casyKeepHome") }
        /// `-casyLive YES`: the app listens for others' changes itself (#202), on the fake backend's socket.
        static var live: Bool { defaults.bool(forKey: "casyLive") }
        /// `-casyPush YES`: notifications are the app's own (#202), a tap opening its screens.
        static var push: Bool { defaults.bool(forKey: "casyPush") }
        /// `-casyPushTap /events`: a notification's tap launching the app (#202).
        static var pushTap: String? { defaults.string(forKey: "casyPushTap") }
        /// `-casyPushLocal <base64 JSON>` (#344): a notification with buttons, as the server's, shown
        /// `after` seconds from now by the phone itself, so a test can press it on the lock screen.
        /// `-casyKeepBackend YES` keeps this launch's settings for the one iOS makes when the
        /// button is pressed, which has no arguments; any other test launch forgets them.
        @MainActor static func preparePush() {
            let kept = ["casyBackend", "casyLang", "casyPageAuth"]
            guard byTest else { return }
            let keep = defaults.bool(forKey: "casyKeepBackend")
            // Only what this test asks for, never what the one before it left on the simulator.
            let asked = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
            for key in kept {
                let value = asked[key] as? String
                if keep, let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
            guard let encoded = defaults.string(forKey: "casyPushLocal"), let data = Data(base64Encoded: encoded),
                let said = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { return }
            let content = UNMutableNotificationContent()
            content.title = said["title"] as? String ?? ""
            content.body = said["body"] as? String ?? ""
            content.threadIdentifier = said["thread"] as? String ?? ""
            content.categoryIdentifier = said["category"] as? String ?? ""
            content.badge = said["badge"] as? NSNumber
            content.userInfo = said.filter { $0.key == "url" || $0.key == "answer" }
            let request = UNNotificationRequest(
                identifier: "test", content: content,
                trigger: UNTimeIntervalNotificationTrigger(
                    timeInterval: said["after"] as? Double ?? 5, repeats: false))
            Task {
                let center = UNUserNotificationCenter.current()
                center.removeAllDeliveredNotifications()
                _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
                // Another one beside it, about something else.
                if let other = said["beside"] as? String {
                    let beside = UNMutableNotificationContent()
                    beside.title = other
                    try? await center.add(UNNotificationRequest(identifier: "beside", content: beside, trigger: nil))
                }
                try? await center.add(request)
                // Said in the window itself, as such a launch may show no page.
                let mark = UILabel(frame: CGRect(x: 0, y: 200, width: 100, height: 20))
                mark.text = "push waiting"
                mark.alpha = 0.02
                let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                scenes.first?.windows.first?.addSubview(mark)
            }
        }

        /// The made-up login of a test whose app isn't signed (ui-tests.sh), as iOS gives that no
        /// Keychain (#344). Never anything outside a test.
        static var unsignedLogin: Data? {
            get { isActive ? defaults.data(forKey: "casyUnsignedLogin") : nil }
            set {
                if let newValue, isActive {
                    defaults.set(newValue, forKey: "casyUnsignedLogin")
                } else {
                    defaults.removeObject(forKey: "casyUnsignedLogin")
                }
            }
        }

        static var pushPermission: String? { defaults.string(forKey: "casyPushPermission") }
        /// `-casyPushAnswer <granted|denied|failed>`: how turning notifications on goes, without the page.
        static var pushAnswer: String? { defaults.string(forKey: "casyPushAnswer") }
        static var lang: String? { defaults.string(forKey: "casyLang") }
        /// `-casyAgreed <event id>`: that agreed event said on the home page however often it has been (#282).
        static var agreed: String? { defaults.string(forKey: "casyAgreed") }
        /// `-casyNoStamp YES`: no KAN on the card under the thumb, for the App Store's picture of it (#202).
        static var noStamp: Bool { defaults.bool(forKey: "casyNoStamp") }
        /// `-casyTheme <light|dark>`: Casy's own light or dark, for screenshots.
        static var theme: String? { defaults.string(forKey: "casyTheme") }
        static var phoneSync: String { defaults.string(forKey: "casyPhoneSync") ?? "synced" }
        /// `-casySeedPhone YES`: the app labels natively (#282), on a "Casy test"
        /// calendar it fills on this simulator, which the fake backend is told is
        /// this phone's (connection `conn-phone`).
        static var seedPhone: Bool { defaults.bool(forKey: "casySeedPhone") }
        /// `-casyNativeHome YES`: the home page with a vote's pencilled date
        /// and the vote pill played here (`HomePlayed`), and
        /// each press written where the test can read it (`home.lastAction`).
        static var nativeHome: Bool { defaults.bool(forKey: "casyNativeHome") }
        /// `-casyPageAuth YES`: sign-in's steps go to the page, signed out, as in real use (#282).
        static var pageAuth: Bool { defaults.bool(forKey: "casyPageAuth") }

        /// Signed out: `-casyPageAuth YES`, or a parity launch handed an empty login.
        static var signedOut: Bool { pageAuth || (defaults.string(forKey: "casyWebSession") != nil && webPerson == nil) }

        /// A parity launch (#280) with Mia's login handed over (`-casyWebSession`): the app on
        /// its own data, as in real use, opening the screen its address names (`-casyWebPath`).
        static var parityData: Bool { isActive && webPerson != nil }
        static var webPath: String? { defaults.string(forKey: "casyWebPath") }
        /// `-casyCopied <text>`: what "Indsæt link" reads as copied (#282), so a test
        /// never touches the simulator's pasteboard or iOS's question about it.
        static var copied: String? { defaults.string(forKey: "casyCopied") }

        /// What the page would answer a sign-in step (#282): "forkert1" is a
        /// wrong password, "password1" a leaked one, a new account waits for
        /// its email, and Apple signs in.
        static func authAnswer(_ action: String, email: String, password: String, code: String = "") -> AuthAnswer {
            switch action {
            case "password":
                return password == "forkert1"
                    ? .failed("Forkert e-mail eller adgangskode.") : AuthAnswer(outcome: "in")
            case "signUp": return AuthAnswer(outcome: "confirm")
            case "leaked": return AuthAnswer(outcome: "done", count: password == "password1" ? 52_256 : 0)
            case "apple": return AuthAnswer(outcome: "in")
            case "link", "reset", "resend", "resendCode": return AuthAnswer(outcome: "sent")
            // Log ind og sikkerhed (#202): a new password wants the emailed code first.
            case "setPassword": return code.isEmpty ? AuthAnswer(outcome: "code") : AuthAnswer(outcome: "done")
            case "appleLinked": return AuthAnswer(outcome: "done", count: 0)
            default: return AuthAnswer(outcome: "done")
            }
        }

        @MainActor static var homePlayed: HomePlayed {
            var page = HomePlayed()
            page.tell = true
            page.extras = [
                MonthItem(calendarId: "vote:v1", start: day(14, 17), end: day(14, 19), label: "Fredagsbar", pencil: true),
                // An accepted trip, away from a flight on the 11th to one home on the 13th.
                MonthItem(calendarId: casyCalendarId, start: day(11, 12), end: day(13, 13), label: "Rejse til Oslo"),
            ]
            page.colors = ["vote:v1": "234, 88, 12"]
            page.pill = CasyStrings.homeVoteAnswer("Fredagsbar")
            // `-casyImportant YES`: a critical exam the morning after the vote's first date (#114).
            if defaults.bool(forKey: "casyImportant") {
                page.important = [
                    LabelledEvent(
                        title: "Eksamen i statistik", start: day(15, 9), end: day(15, 13), allDay: false,
                        label: EventLabel(
                            kind: "exam", importance: "critical", prepDays: 2, avoidBefore: ["alcohol", "lateNight"],
                            recoveryDays: 0, strain: "heavy", confidence: "high", reason: ""))
                ]
            }
            return page
        }

        /// `-casyTrip <trip|return|home>`: the trip sheet on a made-up trip, as
        /// the page would send it; its answers change it here as the page would.
        @MainActor static var trip: TripMark? { sample(defaults.string(forKey: "casyTrip")) }

        @MainActor private static func sample(_ kind: String?) -> TripMark? {
            let out = Leg(
                id: "leg-out", mode: "flight", from: "copenhagen", to: "rome", start: day(12, 7), end: day(12, 10),
                count: 1, names: .init(from: "Copenhagen", to: "Rome"))
            let home = Leg(
                id: "leg-home", mode: "train", from: "rome", to: "copenhagen", start: day(18, 15), end: day(19, 9),
                count: 1, names: .init(from: "Rome", to: "Copenhagen"))
            switch kind {
            case "trip":
                let trip = Trip(
                    id: out.id, start: out.start, end: home.end, legs: [out, home], answered: false, accepted: false,
                    city: nil, inCalendar: nil)
                return TripMark(kind: "trip", id: out.id, trip: trip, question: nil, start: trip.start, end: trip.end, city: "Rom")
            case "return":
                let question = TripQuestion(
                    kind: "return", id: out.id, legs: [out], cities: nil, earliest: out.end, latest: nil)
                return TripMark(
                    kind: "question", id: out.id, trip: nil, question: question, start: out.start, end: out.end, city: "Rom")
            case "home":
                let question = TripQuestion(
                    kind: "home", id: out.id, legs: [out, home], cities: ["copenhagen", "rome"], earliest: nil, latest: nil)
                return TripMark(
                    kind: "question", id: out.id, trip: nil, question: question, start: out.start, end: home.end,
                    city: "Rom")
            default: return nil
            }
        }

        /// 10:00 on that day of October 2026, Danish time.
        private static func day(_ d: Int, _ hour: Double) -> Int64 { wallTime(2026, 9, d, hour, appTimeZone) }

        /// What the page would do with an answer: the trip as it then is.
        @MainActor static func answer(_ action: TripAction) {
            let model = TripModel.shared
            guard var mark = model.mark else { return }
            switch action {
            case .accept:
                mark.trip?.accepted = true
            case .returned(_, let back), .left(_, let back):
                guard let legs = mark.question?.legs, let first = legs.first else { return }
                mark = TripMark(
                    kind: "trip", id: mark.id,
                    trip: Trip(id: mark.id, start: first.start, end: back, legs: legs, answered: true, accepted: true, city: nil, inCalendar: nil),
                    question: nil, start: first.start, end: back, city: mark.city)
            case .home:
                mark = sample("trip") ?? mark
            case .addToCalendar:
                mark.trip?.inCalendar = true
                model.addedTo = "Kalender"
            case .decline:
                return
            }
            model.show(mark)
        }
        static var now: Int64? { defaults.string(forKey: "casyNow").flatMap(parseInstant) }

        /// `-casyTestPicture YES`: Fotobibliotek hands over a made-up photo, as
        /// the system's photo picker runs outside the app, where tests can't reach.
        static var samplePicture: UIImage? {
            guard defaults.bool(forKey: "casyTestPicture") else { return nil }
            return UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 800)).image { context in
                UIColor.systemOrange.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 1200, height: 800))
                UIColor.systemBlue.setFill()
                context.fill(CGRect(x: 400, y: 200, width: 400, height: 400))
            }
        }

        static func connection() -> SessionBox.Connection? {
            let person = webPerson
            return backend.map {
                SessionBox.Connection(
                    projectURL: $0, apiKey: "test-key", accessToken: "test-token",
                    expiresAt: .distantFuture, userId: person?.id ?? "test-user",
                    email: person?.email ?? "test@example.com")
            }
        }

        /// Who the page is signed in as in a parity launch (#281): Mia, from the
        /// session handed over, so a native screen shows her email as the web's does.
        static var webPerson: (id: String, email: String?)? {
            guard let encoded = defaults.string(forKey: "casyWebSession"),
                let data = Data(base64Encoded: encoded),
                let stored = try? JSONSerialization.jsonObject(with: data) as? [String: String],
                let token = stored.first(where: { $0.key.hasSuffix("-auth-token") })?.value,
                let session = try? JSONSerialization.jsonObject(with: Data(token.utf8)) as? [String: Any],
                let user = session["user"] as? [String: Any],
                let id = user["id"] as? String
            else { return nil }
            return (id, user["email"] as? String)
        }
    }
#endif
