import XCTest

/// Answering from the notification itself (#344): one like the server's, held down on the home
/// screen and its button pressed, with the app behind it, closed, or without internet.
final class PushAnswerUITests: XCTestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() async throws {
        continueAfterFailure = false
        try await post("reset", #"{"asked":true,"clash":true,"blind":"asking"}"#)
    }

    @discardableResult
    private func post(_ path: String, _ json: String) async throws -> Data {
        var request = URLRequest(url: URL(string: "\(testBackend)/\(path)")!)
        request.httpMethod = "POST"
        request.httpBody = Data(json.utf8)
        return try await URLSession.shared.data(for: request).0
    }

    private let vote: [String: Any] = [
        "title": "Brætspilsaften", "body": "Jonas foreslår ons. 14. okt. kl. 19:00. Kan du?",
        "thread": "event-ev-boardgames", "category": "vote", "url": "/events/ev-boardgames/dates",
        "answer": ["kind": "vote", "who": "test-user", "event": "ev-boardgames", "dates": ["d-bg-1"]],
    ]

    /// The app started and the notification on its way: `after` seconds from when iOS has taken it.
    @MainActor private func start(
        _ notification: [String: Any], after: Double = 6, _ more: [String] = []
    ) throws -> XCUIApplication {
        var said = notification
        said["after"] = after
        let app = XCUIApplication()
        app.launchArguments =
            [
                "-casyBackend", testBackend, "-casyLang", "da", "-casyKeepBackend", "YES",
                // The made-up votes are still to come then.
                "-casyNow", "2026-10-07T08:00:00.000Z",
                "-casyPushLocal", try JSONSerialization.data(withJSONObject: said).base64EncodedString(),
            ] + more
        app.launch()
        waitUntilTaken(app)
        return app
    }

    /// Not left before iOS has the notification: a simulator just started among five others took
    /// two and a half minutes to answer, and an app that is put away asks no more. Its own
    /// question comes the first time on a simulator.
    @MainActor private func waitUntilTaken(_ app: XCUIApplication) {
        let allow = springboard.alerts.buttons.element(boundBy: 1)
        let taken = app.staticTexts.matching(NSPredicate(format: "label == 'push waiting'")).firstMatch
        let limit = Date().addingTimeInterval(240)
        while !taken.waitForExistence(timeout: 2) {
            if allow.exists { allow.tap() }
            if Date() > limit { return XCTFail("iOS never took the notification") }
        }
    }

    /// The widget has the app's name too, and is an icon to iOS.
    @MainActor private var icon: XCUIElement {
        springboard.icons.matching(NSPredicate(format: "label == 'Find en dag' AND NOT value CONTAINS 'Widget'")).firstMatch
    }

    @MainActor private func banner(_ title: String) -> XCUIElement {
        springboard.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == 'NotificationShortLookView' AND label CONTAINS %@", title)
        ).firstMatch
    }

    @MainActor private func hold(_ title: String) {
        let banner = banner(title)
        XCTAssertTrue(banner.waitForExistence(timeout: 30), "the notification")
        banner.press(forDuration: 1.2)
    }

    @MainActor private func press(_ button: String) {
        let action = springboard.buttons[button].firstMatch
        XCTAssertTrue(action.waitForExistence(timeout: 8), button)
        action.tap()
    }

    /// The server's word on Mia's answer to the vote's first date.
    private func answer(is wanted: String?) async throws -> Bool {
        for _ in 0..<30 {
            let data = try await post("functions/v1/events", #"{"action":"list"}"#)
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let events = json?["events"] as? [[String: Any]] ?? []
            let event = events.first { $0["id"] as? String == "ev-boardgames" }
            let invitees = event?["invitees"] as? [[String: Any]] ?? []
            let me = invitees.first { $0["isYou"] as? Bool == true }?["profileId"] as? String ?? ""
            let dates = event?["candidates"] as? [[String: Any]] ?? []
            let now = (dates.first { $0["id"] as? String == "d-bg-1" }?["answers"] as? [String: String])?[me]
            if now == wanted { return true }
            try await Task.sleep(for: .milliseconds(500))
        }
        return false
    }

    @MainActor func testAVoteIsAnsweredWithTheAppBehind() async throws {
        let app = try start(vote)
        XCUIDevice.shared.press(.home)
        hold("Brætspilsaften")
        XCTAssertTrue(springboard.buttons["Kan"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(springboard.buttons["Kan ikke"].firstMatch.exists)
        shot("push-vote")
        press("Helst ikke")
        let sent = try await answer(is: "maybe")
        XCTAssertTrue(sent, "the answer reached the server")
        XCTAssertNotEqual(app.state, .runningForeground, "and the app stayed closed")
    }

    /// The app only put away and opened again, nothing in it changed: the number a notification
    /// brought meanwhile is still put right (#345).
    @MainActor func testTheNumberIsPutRightWhenTheAppIsOpenedAgain() async throws {
        try await post("reset", "{}")
        var brought = vote
        brought["badge"] = 7
        let app = try await startSignedIn(brought, after: 14)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(banner("Brætspilsaften").waitForExistence(timeout: 30))
        XCTAssertTrue((icon.value as? String ?? "").contains("7"), "the notification's number")
        app.activate()
        XCTAssertTrue(app.staticTexts["home.title"].waitForExistence(timeout: 10))
        try await Task.sleep(for: .seconds(2))
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(icon.waitForExistence(timeout: 5))
        let now = icon.value as? String ?? ""
        XCTAssertFalse(now.contains("7"), "still \(now)")
        XCTAssertFalse(now.isEmpty, "the vote still waits")
    }

    /// With a login of its own and the home page, as in real use.
    @MainActor private func startSignedIn(
        _ notification: [String: Any], after: Double
    ) async throws -> XCUIApplication {
        let session = try await URLSession.shared.data(from: URL(string: "\(testBackend)/parity/session")!).0
        let stored = try XCTUnwrap(JSONSerialization.jsonObject(with: session) as? [String: String])
        let login = try XCTUnwrap(stored["sb-localhost-auth-token"])
        let user = try XCTUnwrap((JSONSerialization.jsonObject(with: Data(login.utf8)) as? [String: Any])?["user"] as? [String: Any])
        let id = try XCTUnwrap(user["id"] as? String)
        var mine = notification
        var carried = try XCTUnwrap(notification["answer"] as? [String: Any])
        carried["who"] = id
        mine["answer"] = carried
        let app = try start(
            mine, after: after,
            [
                "-casyPageAuth", "YES", "-casyReadPage", "YES", "-casySeedPage", session.base64EncodedString(),
            ])
        XCTAssertTrue(app.staticTexts["home.title"].waitForExistence(timeout: 15), "signed in")
        return app
    }

    /// iOS starts the app for the button, with no screen and only the login it has kept.
    @MainActor func testAVoteIsAnsweredWithTheAppClosed() async throws {
        let app = try await startSignedIn(vote, after: 12)
        app.terminate()
        hold("Brætspilsaften")
        press("Kan")
        let sent = try await answer(is: "accepted")
        XCTAssertTrue(sent, "the answer reached the server")
    }

    /// No internet: said, never lost in silence, and nothing goes out later.
    @MainActor func testOneThatCouldNotBeSentIsSaid() async throws {
        _ = try start(vote)
        XCUIDevice.shared.press(.home)
        hold("Brætspilsaften")
        try await post("offline", #"{"on":true}"#)
        press("Kan")
        let failed = springboard.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS 'Dit svar kom ikke afsted'")
        ).firstMatch
        XCTAssertTrue(failed.waitForExistence(timeout: 25))
        shot("push-failed")
        try await post("offline", #"{"on":false}"#)
        let none = try await answer(is: nil)
        XCTAssertTrue(none)
    }

    /// Somebody else is signed in by now: never answered on their behalf.
    @MainActor func testSomebodyElsesNotificationIsNotAnswered() async throws {
        var theirs = vote
        theirs["answer"] = ["kind": "vote", "who": "p-oda", "event": "ev-boardgames", "dates": ["d-bg-1"]]
        _ = try start(theirs)
        XCUIDevice.shared.press(.home)
        hold("Brætspilsaften")
        press("Kan")
        let failed = springboard.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS 'Dit svar kom ikke afsted'")
        ).firstMatch
        XCTAssertTrue(failed.waitForExistence(timeout: 25))
        let none = try await answer(is: nil)
        XCTAssertTrue(none)
    }

    /// The other questions, each with the words its own screen has.
    @MainActor func testBlindDate() async throws {
        _ = try start([
            "title": "Skal I ses fredag?", "body": "Blind date med Fredagsbar", "thread": "blind-blind-1",
            "category": "blind", "url": "/blind/blind-1",
            "answer": ["kind": "blind", "who": "test-user", "blind": "blind-1"],
        ])
        XCUIDevice.shared.press(.home)
        hold("Skal I ses fredag?")
        XCTAssertTrue(springboard.buttons["Ikke denne gang"].firstMatch.waitForExistence(timeout: 8))
        shot("push-blind")
        press("Jeg er på, hvis I er")
        try await until { try await self.post("functions/v1/blind-dates", #"{"action":"list"}"#) } holds: {
            $0.contains(#""answered":true"#)
        }
    }

    @MainActor func testAskedToAnAgreedEvent() async throws {
        _ = try start([
            "title": "Middag", "body": "Sara spørger, om du er med: fre. 16. okt. kl. 19:00",
            "thread": "event-ev-asked", "category": "ask", "url": "/events/ev-asked",
            "answer": ["kind": "ask", "who": "test-user", "event": "ev-asked"],
        ])
        XCUIDevice.shared.press(.home)
        hold("Middag")
        shot("push-ask")
        press("Jeg er med")
        try await until { try await self.post("functions/v1/events", #"{"action":"asks"}"#) } holds: {
            !$0.contains("ev-asked")
        }
    }

    /// One press for every date a rule of hers has a yes ready for (#299).
    @MainActor func testAReadyYesGoesToEveryDate() async throws {
        _ = try start(ready)
        XCUIDevice.shared.press(.home)
        hold("Brætspilsaften")
        press("Send dit ja")
        shot("push-ready")
        try await everyDateAnswered()
    }

    private var ready: [String: Any] {
        var ready = vote
        ready["body"] = "Jonas foreslog datoer. Dit ja er klar til at sende."
        ready["category"] = "ready"
        ready["answer"] = [
            "kind": "ready", "who": "test-user", "event": "ev-boardgames", "dates": ["d-bg-1", "d-bg-2", "d-bg-3"],
        ]
        return ready
    }

    private func everyDateAnswered() async throws {
        try await until { try await self.post("functions/v1/events", #"{"action":"list"}"#) } holds: { text in
            guard let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
                let event = (json["events"] as? [[String: Any]])?.first(where: { $0["id"] as? String == "ev-boardgames" }),
                let me = (event["invitees"] as? [[String: Any]])?.first(where: { $0["isYou"] as? Bool == true }),
                let id = me["profileId"] as? String, let dates = event["candidates"] as? [[String: Any]]
            else { return false }
            return dates.count == 3 && dates.allSatisfy { ($0["answers"] as? [String: String])?[id] == "accepted" }
        }
    }

    /// Something new at the same time as the Julefrokost (#343): still coming.
    @MainActor func testStillComing() async throws {
        let before = String(decoding: try await post("functions/v1/events", #"{"action":"list"}"#), as: UTF8.self)
        XCTAssertTrue(before.contains(#""clash":true"#), "there is one to answer")
        _ = try start([
            "title": "Julefrokost", "body": "Du har fået noget andet på samme tid. Kan du stadig?",
            "thread": "event-ev-party", "category": "clash", "url": "/events/ev-party",
            "answer": ["kind": "clash", "who": "test-user", "event": "ev-party"],
        ])
        XCUIDevice.shared.press(.home)
        hold("Julefrokost")
        press("Jeg kommer stadig")
        try await until { try await self.post("functions/v1/events", #"{"action":"list"}"#) } holds: {
            !$0.contains(#""clash":true"#)
        }
    }

    /// The number on the icon (#345): what the notification brings, and right again once the last
    /// vote waiting is answered, with the app away. What else is in Notification Center stays.
    @MainActor func testTheNumberOnTheIconFollows() async throws {
        try await post("reset", "{}")
        var last = ready
        last["badge"] = 7
        last["beside"] = "Løbetur"
        _ = try start(last)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(banner("Brætspilsaften").waitForExistence(timeout: 30))
        let brought = icon.value as? String ?? ""
        XCTAssertTrue(brought.contains("7"), "the notification brought the server's number: \(brought)")
        hold("Brætspilsaften")
        press("Send dit ja")
        try await everyDateAnswered()
        let limit = Date().addingTimeInterval(10)
        XCTAssertTrue(icon.waitForExistence(timeout: 5))
        while icon.value as? String ?? "" != "", Date() < limit { try await Task.sleep(for: .milliseconds(500)) }
        shot("push-number")
        XCTAssertEqual(icon.value as? String ?? "", "", "nothing waits any more")
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0)).press(
            forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.8)))
        let beside = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Løbetur'")).firstMatch
        let there = beside.waitForExistence(timeout: 6)
        shot("push-number-center")
        XCTAssertTrue(there, "the other notification is still there")
    }

    private func until(_ read: () async throws -> Data, holds: (String) -> Bool) async throws {
        for _ in 0..<30 {
            if holds(String(decoding: try await read(), as: UTF8.self)) { return }
            try await Task.sleep(for: .milliseconds(500))
        }
        XCTFail("the answer never reached the server")
    }
}
